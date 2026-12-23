// BLE 通信层：扫描 / 连接 / 订阅通知 / 写命令 / 日志
// 另含「模拟模式」：不连接真实设备，用本地假数据跑完整界面流程（PC 上看界面用）。
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import 'params.dart';
import 'protocol.dart';

enum LogKind { tx, rx, info, ok, err }

class LogEntry {
  final DateTime at;
  final LogKind kind;
  final String text;
  LogEntry(this.kind, this.text) : at = DateTime.now();

  String get time {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}.'
        '${at.millisecond.toString().padLeft(3, '0')}';
  }
}

class DdcBle extends ChangeNotifier {
  DdcBle._();
  static final DdcBle i = DdcBle._();

  // 0xFFF0 服务下的两个特征
  static final Guid svcUuid = Guid('0000fff0-0000-1000-8000-00805f9b34fb');
  static final Guid charWrite = Guid('0000fff3-0000-1000-8000-00805f9b34fb');
  static final Guid charNotify = Guid('0000fff4-0000-1000-8000-00805f9b34fb');

  BluetoothDevice? _device;
  BluetoothCharacteristic? _w;
  BluetoothCharacteristic? _n;
  StreamSubscription<List<int>>? _notifySub;
  StreamSubscription<BluetoothConnectionState>? _connSub;

  final List<LogEntry> logs = [];
  final List<DdcAck> acks = [];

  int mtu = 0;
  int rssi = 0;
  bool connecting = false;

  // ---------- 模拟模式（仅界面演示，不连接真实设备）----------
  bool _sim = false;
  bool get simulated => _sim;
  final Map<int, int> _simVals = {};
  final List<int> _simScene = List<int>.filled(25, 50);
  String _simSn = '1234567890123';
  static const String _simCapsStr =
      '(prot(M10 Ultra)type(LED)M10 Ultracmds(01 03 30)vcp(02(01 02) 03 04 05 06 07 08 10 12 14(05 08 0B 0C) 16 18 1A 1B(01 02) 1C(02 03 04 05) 1D(02 03 04 05 ) 1E 1F(01 02 ) 20(01 02 ) 21(01 02 04 ) 23(03 04 05 06 07 ) 24(01 02 03 04 05 06 07 08 09 10 11 12 13) 25(01 02 03) 26(01 02 03 04 05 06 08 09 0A 0B 12 13 14) 27(01 02 03) 28(01 02 03 04) 29(0F 11 12 15) 2C (01 02) 2D 2E(01 02) 31(01 02 03) 32(01 02) 33(01 02 03 04) 34(01 02 03 04 05 06 07) 36 (01 02 03 04 05) 37 (00 01 02 03 04 ) 38 (01 04 08 09) 3A(01 02) 3B(01 02 03) 3C(01 02 03) 52(01) 53(02) 54(02) 56 57 58(01 02 03 04) 59 60 (11 12 0F 15) 61(01 02) 62 68 84 85(01 02 ) 86 87 89(01 02 03 04 05 06 09) 98 CC (01 02 03 04 05 06 07 08 09 0A 0B 0C 0D 0E 10 ) FD(01 02) FE(02) 6A 6B 6C 6D 6E )mccs_ver("2.1")mswhql(1))';

  final _ackCtrl = StreamController<DdcAck>.broadcast();
  Stream<DdcAck> get ackStream => _ackCtrl.stream;

  final _lostCtrl = StreamController<void>.broadcast();
  Stream<void> get onDisconnected => _lostCtrl.stream;

  bool get isConnected => _sim || (_device?.isConnected ?? false);
  String get deviceName => _sim
      ? 'M10Ultra-890123（模拟）'
      : (_device?.platformName.isNotEmpty == true
          ? _device!.platformName
          : (_device?.remoteId.str ?? '-'));

  void log(LogKind k, String s) {
    logs.add(LogEntry(k, s));
    if (logs.length > 800) logs.removeRange(0, logs.length - 800);
    notifyListeners();
  }

  void clearLog() {
    logs.clear();
    notifyListeners();
  }

  /// 申请 BLE 运行时权限。
  /// Android 12+ 需要 SCAN/CONNECT（旧版本需要定位）。
  /// iOS 没有「附近设备」权限名：bluetoothScan / bluetoothConnect 在 iOS 上是未知权限组，
  /// permission_handler 会直接返回永久拒绝，导致从未真正发起 BLE 扫描、系统也不弹蓝牙授权窗。
  /// iOS 必须请求 Permission.bluetooth（首次扫描时弹系统「允许使用蓝牙」）。
  Future<bool> ensurePermissions() async {
    if (_sim) return true;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
      final st = await Permission.bluetooth.request();
      if (!st.isGranted) {
        log(LogKind.err, '缺少蓝牙权限：请在 设置 → 隐私与安全性 → 蓝牙 中允许 ANTGAMER Nest');
        return false;
      }
      return true;
    }
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final scanOk = statuses[Permission.bluetoothScan]?.isGranted ?? true;
    final connOk = statuses[Permission.bluetoothConnect]?.isGranted ?? true;
    final locOk = statuses[Permission.locationWhenInUse]?.isGranted ?? true;

    if (!scanOk || !connOk) {
      log(LogKind.err, '缺少蓝牙权限，请在系统设置里授予「附近设备」权限');
      return false;
    }
    if (!locOk) {
      log(LogKind.info, '未授予定位权限：Android 11 及以下可能扫不到设备');
    }
    return true;
  }

  Future<bool> adapterReady() async {
    if (_sim) return true;
    final st = await FlutterBluePlus.adapterState.first;
    if (st != BluetoothAdapterState.on) {
      log(LogKind.err, '蓝牙未开启（$st）');
      return false;
    }
    return true;
  }

  /// 扫描结果流（由页面订阅）
  Stream<List<ScanResult>> get scanResults => FlutterBluePlus.onScanResults;
  bool get isScanning => FlutterBluePlus.isScanningNow;

  Future<void> startScan() async {
    if (_sim) return;
    if (!await ensurePermissions()) return;
    if (!await adapterReady()) return;
    log(LogKind.info, '开始扫描（20 秒）…');
    await FlutterBluePlus.startScan(timeout: const Duration(seconds: 20));
    notifyListeners();
  }

  Future<void> stopScan() async {
    if (_sim) return;
    await FlutterBluePlus.stopScan();
    notifyListeners();
  }

  Future<bool> connect(BluetoothDevice dev) async {
    if (_sim) return true;
    if (connecting) return false;
    connecting = true;
    notifyListeners();
    try {
      log(LogKind.info, '正在连接 ${dev.remoteId.str} …');
      await dev.connect(timeout: const Duration(seconds: 20), autoConnect: false);

      _device = dev;
      _connSub?.cancel();
      _connSub = dev.connectionState.listen((s) {
        if (s == BluetoothConnectionState.disconnected) {
          log(LogKind.err, '连接已断开');
          _w = null;
          _n = null;
          mtu = 0;
          notifyListeners();
          _lostCtrl.add(null);
        }
      });

      try {
        mtu = await dev.requestMtu(247);
      } catch (_) {
        mtu = dev.mtuNow;
      }
      log(LogKind.ok, '已连接，MTU=$mtu');

      final services = await dev.discoverServices();
      BluetoothCharacteristic? cw, cn;
      for (final s in services) {
        for (final c in s.characteristics) {
          if (c.uuid == charWrite) cw = c;
          if (c.uuid == charNotify) cn = c;
        }
      }
      if (cw == null || cn == null) {
        log(LogKind.err, '未找到 0xFFF3 / 0xFFF4，请确认是对的设备');
        await dev.disconnect();
        return false;
      }
      _w = cw;
      _n = cn;

      _notifySub?.cancel();
      _notifySub = cn.onValueReceived.listen(_onNotify);
      await cn.setNotifyValue(true);
      log(LogKind.ok, '已订阅 0xFFF4 通知');

      // 固件要求加密链路：未配对时所有 DDC 命令都会返回 06「未绑定」。
      // 这里主动发起配对并等到 bonded 再返回，避免用户还没点“允许”就读取。
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          final bs = await dev.bondState.first;
          if (bs != BluetoothBondState.bonded) {
            log(LogKind.info, '等待配对：请在系统弹窗中点击「允许」…');
            await dev.createBond(timeout: 30);
          }
          log(LogKind.ok, '配对完成（加密链路已建立）');
        } catch (e) {
          log(LogKind.err, '配对未完成：$e');
          log(LogKind.info, '读取若提示「未绑定」：请断开后重连，并在系统弹窗点「允许」');
        }
      }

      // 读一次 RSSI（加超时，避免个别机型不回包时卡住 connect 的返回）
      try {
        rssi = await dev.readRssi().timeout(const Duration(seconds: 2));
      } catch (_) {}

      notifyListeners();
      return true;
    } catch (e) {
      log(LogKind.err, '连接失败：$e');
      return false;
    } finally {
      connecting = false;
      notifyListeners();
    }
  }

  /// 进入模拟模式：不连接真实设备，命令由本地假数据应答
  Future<void> connectSimulated() async {
    if (_sim) {
      notifyListeners();
      return;
    }
    _simVals
      ..clear()
      ..addAll({
        0x10: 60, 0x12: 50,
        0xB3: 50, 0xB4: 50, 0xB5: 50, 0xB6: 50, 0xB7: 50, 0xB8: 50,
        0x83: 50, 0x84: 50, 0x14: 0x05, 0x23: 5, 0x87: 5,
        0x1C: 3, 0x1D: 2, 0x01: 1, 0x98: 128,
        0x26: 0x02, 0x21: 0x04, 0x55: 2, 0xFD: 1,
        0x3A: 1, 0x25: 3, 0x1F: 1, 0x24: 1,
        0x62: 30, 0x60: 0x0F,
        // 游戏辅助
        0x32: 2, 0x33: 1, 0xFD: 1, 0xFE: 2, 0x1B: 2,
        0x34: 7, 0x36: 5, 0x37: 0, 0x38: 9,
        0x3B: 2, 0x3C: 2, 0x89: 5,
        // 云端配置档案用到的其它 VCP
        0x1E: 0, 0x16: 0, 0x18: 0, 0x1A: 0, 0x85: 1,
        0x24: 1, 0x25: 3, 0x29: 0x11, 0x27: 2, 0x28: 2,
        0x8B: 1, 0x31: 3, 0x54: 2, 0x1F: 2, 0x99: 99, 0x9A: 98,
        0x35: 7, 0x3A: 2, 0x95: 1,
      });
    _simScene.fillRange(0, _simScene.length, 0);
    for (final d in kParamDefs) {
      final v = _simVals[d.vcp];
      if (v != null && d.sceneIndex < _simScene.length) {
        _simScene[d.sceneIndex] = v & 0xFF;
      }
    }
    _sim = true;
    mtu = 247;
    rssi = -50;
    log(LogKind.info, '模拟模式已开启（不连接真实设备）');
    notifyListeners();
  }

  Future<void> disconnect() async {
    if (_sim) {
      _sim = false;
      _simVals.clear();
      mtu = 0;
      rssi = 0;
      log(LogKind.info, '已退出模拟模式');
      notifyListeners();
      return;
    }
    await _notifySub?.cancel();
    await _connSub?.cancel();
    _notifySub = null;
    _connSub = null;
    try {
      await _device?.disconnect();
    } catch (_) {}
    _device = null;
    _w = null;
    _n = null;
    mtu = 0;
    log(LogKind.info, '已断开');
    notifyListeners();
  }

  void _onNotify(List<int> value) {
    log(LogKind.rx, '← ${Hex.of(value)}');
    final ack = DdcAck.parse(value);
    if (ack == null) {
      log(LogKind.info, '（无法解析为应答帧，长度 ${value.length}）');
      return;
    }
    acks.add(ack);
    if (acks.length > 400) acks.removeRange(0, acks.length - 400);
    if (!ack.ok) {
      log(LogKind.err,
          '状态：${DdcStatus.text(ack.status)}'
          '${ack.status == DdcStatus.notBond ? '（请在系统配对弹窗点「允许」，或断开重连）' : ''}');
    }
    _ackCtrl.add(ack);
    notifyListeners();
  }

  /// 发送命令（二进制或文本，固件按首字节自动区分）
  Future<bool> send(List<int> bytes) async {
    if (bytes.isEmpty) return false;
    if (_sim) {
      log(LogKind.tx, '→ ${Hex.of(bytes)}'
          '${Hex.isPrintable(bytes) ? '  "${String.fromCharCodes(bytes)}"' : ''}');
      _simHandle(bytes);
      return true;
    }
    final c = _w;
    if (c == null || !isConnected) {
      log(LogKind.err, '未连接，无法发送');
      return false;
    }
    log(LogKind.tx, '→ ${Hex.of(bytes)}'
        '${Hex.isPrintable(bytes) ? '  "${String.fromCharCodes(bytes)}"' : ''}');
    try {
      await c.write(bytes, withoutResponse: false);
      return true;
    } catch (e) {
      try {
        await c.write(bytes, withoutResponse: true);
        return true;
      } catch (e2) {
        log(LogKind.err, '发送失败：$e2');
        return false;
      }
    }
  }

  Future<bool> sendText(String s) => send(DdcCmd.text(s));

  Future<bool> readVcp(int vcp) => send(DdcCmd.getVcp(vcp));

  Future<bool> writeVcp(int vcp, int value) =>
      send(DdcCmd.setVcp(vcp, value));

  Future<bool> readCaps([int offset = 0]) => send(DdcCmd.getCaps(offset));

  Future<bool> readScene() => send(DdcCmd.getScene());

  Future<bool> readSn() => sendText('SN');

  Future<bool> writeSn(String sn13) => sendText('SN $sn13');

  Future<bool> readCapsAll() => sendText('CAPALL');

  // ===== 同步等待型命令（参数同步 / 逐项写入用）=====
  Future<void> _cmdTail = Future.value();

  Future<T> _serialized<T>(Future<T> Function() action) async {
    final prev = _cmdTail;
    final done = Completer<void>();
    _cmdTail = done.future;
    await prev;
    try {
      return await action();
    } finally {
      done.complete();
    }
  }

  Future<DdcAck?> sendAndWait(
    List<int> bytes,
    bool Function(DdcAck ack) match, {
    Duration timeout = const Duration(seconds: 2),
  }) {
    return _serialized(() async {
      final completer = Completer<DdcAck?>();
      late StreamSubscription<DdcAck> sub;
      sub = _ackCtrl.stream.listen((ack) {
        if (!completer.isCompleted && match(ack)) completer.complete(ack);
      });
      try {
        final ok = await send(bytes);
        if (!ok) return null;
        return await completer.future.timeout(timeout);
      } on TimeoutException {
        return null;
      } finally {
        await sub.cancel();
      }
    });
  }

  /// 读取场景块（VCP 0x59，25 字节）
  Future<List<int>?> syncScene() async {
    final ack = await sendAndWait(
      [DdcCmd.typeScene],
      (a) => a.type == DdcCmd.typeGet && a.vcp == Vcp.scene,
    );
    if (ack == null || !ack.ok || ack.data.length < 25) return null;
    return ack.data;
  }

  /// 写单个 VCP 并等待 SET 应答
  Future<bool> setVcpAck(int vcp, int value) async {
    final ack = await sendAndWait(
      DdcCmd.setVcp(vcp, value),
      (a) => a.type == DdcCmd.typeSet,
    );
    return ack != null && ack.ok;
  }

  // ===== 模拟模式：本地应答（与真实固件的帧格式一致）=====
  void _simReply(List<int> bytes) {
    Future<void>.delayed(const Duration(milliseconds: 15), () {
      if (_sim) _onNotify(bytes);
    });
  }

  void _simSet(int vcp, int value) {
    var raw = value;
    // 暗场亮效 0x98：读回 128+|v| 表示负值（BIT7=1），正值直接 0..10
    if (vcp == 0x98) raw = value < 0 ? 128 + (-value) : value;
    _simVals[vcp] = raw & 0xFFFF;
    for (final d in kParamDefs) {
      if (d.vcp == vcp && d.sceneIndex < _simScene.length) {
        _simScene[d.sceneIndex] = raw & 0xFF;
      }
    }
  }

  void _simGet(int vcp) {
    if (vcp == Vcp.sn) {
      _simSnReply();
      return;
    }
    if (vcp == Vcp.scene) {
      _simSceneReply();
      return;
    }
    final v = _simVals[vcp] ?? 0;
    _simReply([0xA5, DdcCmd.typeGet, 0x00, vcp, (v >> 8) & 0xFF, v & 0xFF]);
  }

  void _simSnReply() {
    final ascii = _simSn.codeUnits;
    _simReply(
        [0xA5, DdcCmd.typeGet, 0x00, Vcp.sn, ascii.length, ...ascii]);
  }

  void _simSceneReply() {
    _simReply(
        [0xA5, DdcCmd.typeGet, 0x00, Vcp.scene, _simScene.length, ..._simScene]);
  }

  void _simCaps(int offset) {
    final data = _simCapsStr.codeUnits;
    if (offset >= data.length) {
      _simReply([0xA5, DdcCmd.typeCaps, 0x00]);
      return;
    }
    final end = (offset + 32 < data.length) ? offset + 32 : data.length;
    _simReply([0xA5, DdcCmd.typeCaps, 0x00, ...data.sublist(offset, end)]);
  }

  void _simHandle(List<int> bytes) {
    if (Hex.isPrintable(bytes)) {
      _simHandleText(String.fromCharCodes(bytes));
      return;
    }
    final cmd = bytes[0];
    if (cmd == DdcCmd.typeSet && bytes.length >= 4) {
      _simSet(bytes[1], (bytes[2] << 8) | bytes[3]);
      _simReply([0xA5, DdcCmd.typeSet, 0x00]);
    } else if (cmd == DdcCmd.typeGet && bytes.length >= 2) {
      _simGet(bytes[1]);
    } else if (cmd == DdcCmd.typeCaps && bytes.length >= 3) {
      _simCaps((bytes[1] << 8) | bytes[2]);
    } else if (cmd == DdcCmd.typeScene) {
      _simSceneReply();
    } else {
      _simReply([0xA5, cmd, DdcStatus.unknown]);
    }
  }

  void _simHandleText(String s) {
    final t = s.trim();
    final up = t.toUpperCase();
    if (up == 'SN') {
      _simSnReply();
      return;
    }
    if (up.startsWith('SN ')) {
      _simSn = t.substring(3).trim();
      _simReply([0xA5, DdcCmd.typeSet, 0x00]);
      return;
    }
    if (up == 'SCENE') {
      _simSceneReply();
      return;
    }
    if (up == 'CAPALL') {
      final data = _simCapsStr.codeUnits;
      var off = 0;
      while (off < data.length) {
        final end = (off + 32 < data.length) ? off + 32 : data.length;
        _simReply([0xA5, DdcCmd.typeCaps, 0x00, ...data.sublist(off, end)]);
        off = end;
      }
      return;
    }
    if (up == 'CAP' || up.startsWith('CAP ')) {
      var off = 0;
      if (up.startsWith('CAP ')) {
        off = int.tryParse(t.substring(4).trim(), radix: 16) ?? 0;
      }
      _simCaps(off);
      return;
    }
    final parts = up.split(RegExp(r'\s+'));
    final vals = <int>[];
    for (final p in parts) {
      final v = int.tryParse(p, radix: 16);
      if (v == null) {
        _simReply([0xA5, DdcCmd.typeGet, DdcStatus.badLen]);
        return;
      }
      vals.add(v);
    }
    if (vals.length == 1) {
      _simGet(vals[0]);
    } else if (vals.length == 2) {
      _simSet(vals[0], vals[1]);
      _simReply([0xA5, DdcCmd.typeSet, 0x00]);
    } else {
      _simSet(vals[0], (vals[1] << 8) | vals[2]);
      _simReply([0xA5, DdcCmd.typeSet, 0x00]);
    }
  }
}
