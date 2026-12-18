// 用户界面共享参数状态：同步读取 / 只写变化项 / 切换玩家模式 / 重置模式 / 应用配置
import 'package:flutter/foundation.dart';

import 'ble.dart';
import 'params.dart';
import 'protocol.dart';

class ParamState extends ChangeNotifier {
  ParamState._();
  static final ParamState i = ParamState._();

  final DdcBle ble = DdcBle.i;

  /// 当前值（显示或编辑中）
  final Map<int, int> values = {};

  /// 最近一次从显示器读到的值
  final Map<int, int> monitor = {};

  /// 各玩家模式最近一次读到的参数（首页卡片摘要用）
  final Map<int, Map<int, int>> modeCache = {};

  bool busy = false;

  /// 单项写入进行中（不置 busy，避免整块参数面板被禁用而闪动）
  bool _writing = false;
  String status = '';
  DateTime? syncedAt;

  static const List<int> gamerModes = [0x12, 0x13, 0x14];

  /// 能力表里 0x26（色彩模式）支持的取值；为空表示未知（不过滤）
  Set<int> colorModeOptions = {};

  /// 能力表里支持的所有 VCP 码
  Set<int> supportedVcps = {};

  /// 能力表里各 VCP 的取值列表：vcp -> {取值...}（如 OD 0x1C(02 03 04 05)、Gamma 0x23(03..07)）
  final Map<int, Set<int>> vcpOptions = {};

  /// 能力表里的型号，例如 "M10 Ultra"（prot(...)）
  String model = '';
  bool _capsTried = false;

  bool get hasData => values.isNotEmpty;

  /// 读取能力表，解析 vcp(... 26(...)) 支持的色彩模式取值
  Future<void> _loadCaps() async {
    if (_capsTried) return;
    _capsTried = true;
    final buf = <int>[];
    for (var off = 0; off < 1024; off += 32) {
      final ack = await ble.sendAndWait(
        DdcCmd.getCaps(off),
        (a) => a.type == DdcCmd.typeCaps && a.ok,
        timeout: const Duration(seconds: 2),
      );
      if (ack == null) break;
      buf.addAll(ack.data);
      if (ack.data.length < 32) break;
    }
    final s = Hex.asciiOf(buf);
    final pm = RegExp(r'prot\(([^)]*)\)').firstMatch(s);
    model = pm?.group(1)?.trim() ?? '';
    final i = s.indexOf('vcp(');
    if (i < 0) {
      _capsTried = false;
      return;
    }
    var j = i + 3;
    var depth = 0;
    for (; j < s.length; j++) {
      if (s[j] == '(') {
        depth++;
      } else if (s[j] == ')') {
        depth--;
        if (depth == 0) break;
      }
    }
    final seg = s.substring(i + 4, j < s.length ? j : s.length);
    // 解析 vcp(...) 段：`XX(options) XX ...`
    final supported = <int>{};
    var p = 0;
    while (p < seg.length) {
      final ch = seg[p];
      if (ch == '(') {
        p++;
        var depth = 1;
        while (p < seg.length && depth > 0) {
          if (seg[p] == '(') {
            depth++;
          } else if (seg[p] == ')') {
            depth--;
          }
          p++;
        }
        continue;
      }
      if (!RegExp(r'[0-9A-Fa-f]').hasMatch(ch)) {
        p++;
        continue;
      }
      final start = p;
      while (p < seg.length && RegExp(r'[0-9A-Fa-f]').hasMatch(seg[p])) {
        p++;
      }
      final tok = seg.substring(start, p);
      if (tok.length != 2) continue;
      final code = int.tryParse(tok, radix: 16);
      if (code == null) continue;
      supported.add(code);
      var q = p;
      while (q < seg.length && seg[q] == ' ') {
        q++;
      }
      if (q < seg.length && seg[q] == '(') {
        var depth = 0;
        var k = q;
        while (k < seg.length) {
          if (seg[k] == '(') {
            depth++;
          } else if (seg[k] == ')') {
            depth--;
            if (depth == 0) break;
          }
          k++;
        }
        final set = <int>{};
        for (final t in seg.substring(q + 1, k).trim().split(RegExp(r'\s+'))) {
          final v = int.tryParse(t, radix: 16);
          if (v != null) set.add(v);
        }
        if (set.isNotEmpty) vcpOptions[code] = set;
        if (code == 0x26 && set.isNotEmpty) colorModeOptions = set;
        p = k + 1;
      }
    }
    supportedVcps = supported;
  }

  /// 用单 VCP GET 校准场景块里的个别字段（Gamma 0x23、暗场亮效 0x98）：
  /// 不同机型 0x59 场景块里这两个字节的编码可能与真实 VCP 读数不同。
  Future<void> _overlayDirect(Map<int, int> m) async {
    for (final vcp in const [0x23, 0x98]) {
      final ack = await ble.sendAndWait(
        DdcCmd.getVcp(vcp),
        (a) => a.type == DdcCmd.typeGet && a.vcp == vcp,
        timeout: const Duration(milliseconds: 900),
      );
      final raw = (ack != null && ack.ok) ? ack.value : null;
      if (raw == null) continue;
      if (vcp == 0x98) {
        m[vcp] = raw >= 128 ? -(raw - 128) : raw;
      } else {
        m[vcp] = raw;
      }
    }
  }
  bool changed(int vcp) => values[vcp] != monitor[vcp];

  void _cacheMode() {
    final cm = values[0x26];
    if (cm != null && gamerModes.contains(cm)) {
      modeCache[cm] = Map<int, int>.from(values);
    }
  }

  Future<void> sync() async {
    if (busy || _writing) return;
    busy = true;
    status = '正在读取显示器参数…';
    notifyListeners();
    await _loadCaps();
    final data = await ble.syncScene();
    if (data != null) {
      final m = sceneToValues(data);
      await _overlayDirect(m);
      monitor
        ..clear()
        ..addAll(m);
      values
        ..clear()
        ..addAll(m);
      syncedAt = DateTime.now();
      status = '已同步（${values.length} 项）';
      _cacheMode();
    } else {
      status = '同步失败（未连接或读取超时）';
    }
    busy = false;
    notifyListeners();
  }

  void setValue(int vcp, int v) {
    if (values[vcp] == v) return;
    values[vcp] = v;
    notifyListeners();
  }

  /// 单项写入：只有该值与从显示器读到的值不同才向 SOC 写（SET VCP）
  Future<void> writeVcp(int vcp) async {
    if (busy || _writing) return;
    final v = values[vcp];
    if (v == null) return;
    if (monitor[vcp] == v) return;
    final name = defByVcp(vcp)?.name ?? '参数';
    _writing = true;
    status = '正在写入 $name…';
    notifyListeners();
    final ok = await ble.setVcpAck(vcp, v);
    if (ok) {
      monitor[vcp] = v;
      status = '已写入 $name：$v';
    } else {
      status = '写入失败（$name，VCP 0x${vcp.toRadixString(16).toUpperCase()}）';
    }
    _writing = false;
    notifyListeners();
  }

  /// 保存：先读显示器当前值，只写数值变化的项
  Future<void> saveChanges() async {
    if (busy || _writing) return;
    busy = true;
    status = '读取显示器当前值…';
    notifyListeners();

    final curData = await ble.syncScene();
    if (curData == null) {
      busy = false;
      status = '读取当前值失败，未写入';
      notifyListeners();
      return;
    }
    final cur = sceneToValues(curData);
    await _overlayDirect(cur);
    monitor
      ..clear()
      ..addAll(cur);

    final entries = <(ParamDef, int)>[];
    for (final d in kParamDefs) {
      final v = values[d.vcp];
      if (v == null) continue;
      if (cur[d.vcp] == v) continue;
      entries.add((d, v));
    }
    if (entries.isEmpty) {
      values
        ..clear()
        ..addAll(cur);
      busy = false;
      status = '没有变化，未写入';
      notifyListeners();
      return;
    }

    int ok = 0, fail = 0;
    for (var i = 0; i < entries.length; i++) {
      final (d, v) = entries[i];
      final r = await ble.setVcpAck(d.vcp, v);
      if (r) {
        ok++;
      } else {
        fail++;
      }
      status = '正在写入：${i + 1}/${entries.length}';
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    final data = await ble.syncScene();
    int mismatch = 0;
    if (data != null) {
      final now = sceneToValues(data);
      await _overlayDirect(now);
      for (final (d, v) in entries) {
        if (now[d.vcp] != v) mismatch++;
      }
      monitor
        ..clear()
        ..addAll(now);
      values
        ..clear()
        ..addAll(now);
      _cacheMode();
    }
    busy = false;
    status = '保存完成：写入 ${entries.length} 项，成功 $ok / 失败 $fail'
        '${data == null ? '' : '，不一致 $mismatch'}';
    notifyListeners();
  }

  /// 应用一份配置：只写与显示器当前值不同的项
  Future<void> applyProfile(Map<int, int> prof, String label) async {
    if (busy || _writing) return;
    busy = true;
    status = '读取显示器当前值…';
    notifyListeners();

    final curData = await ble.syncScene();
    if (curData == null) {
      busy = false;
      status = '读取当前值失败，未写入';
      notifyListeners();
      return;
    }
    final cur = sceneToValues(curData);
    await _overlayDirect(cur);
    monitor
      ..clear()
      ..addAll(cur);

    final entries = <(ParamDef, int)>[];
    for (final d in kParamDefs) {
      final v = prof[d.vcp];
      if (v == null) continue;
      if (cur[d.vcp] == v) continue;
      entries.add((d, v));
    }
    if (entries.isEmpty) {
      values
        ..clear()
        ..addAll(cur);
      busy = false;
      status = '$label：参数没有变化，未写入';
      notifyListeners();
      return;
    }

    int ok = 0, fail = 0;
    for (var i = 0; i < entries.length; i++) {
      final (d, v) = entries[i];
      final r = await ble.setVcpAck(d.vcp, v);
      if (r) {
        ok++;
      } else {
        fail++;
      }
      status = '正在写入 $label：${i + 1}/${entries.length}';
      notifyListeners();
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    final data = await ble.syncScene();
    int mismatch = 0;
    if (data != null) {
      final now = sceneToValues(data);
      await _overlayDirect(now);
      for (final (d, v) in entries) {
        if (now[d.vcp] != v) mismatch++;
      }
      monitor
        ..clear()
        ..addAll(now);
      values
        ..clear()
        ..addAll(now);
      _cacheMode();
    }
    busy = false;
    status = '$label：写入 ${entries.length} 项，成功 $ok / 失败 $fail'
        '${data == null ? '' : '，不一致 $mismatch'}';
    notifyListeners();
  }

  /// 切换玩家模式（色彩模式 0x26 = 0x12/0x13/0x14）
  Future<void> switchMode(int mode) async {
    if (busy || _writing) return;
    busy = true;
    status = '切换模式…';
    notifyListeners();
    if (values[0x26] != mode) {
      final ok = await ble.setVcpAck(0x26, mode);
      if (!ok) {
        busy = false;
        status = '切换模式失败';
        notifyListeners();
        return;
      }
    }
    final data = await ble.syncScene();
    if (data != null) {
      final m = sceneToValues(data);
      await _overlayDirect(m);
      monitor
        ..clear()
        ..addAll(m);
      values
        ..clear()
        ..addAll(m);
      syncedAt = DateTime.now();
      _cacheMode();
      status = '已切换到 ${defByVcp(0x26)?.label(mode) ?? mode}';
    } else {
      status = '切换后读取失败';
    }
    busy = false;
    notifyListeners();
  }

  /// 重置当前模式（ResetPictureMode 0x57）
  Future<void> resetMode() async {
    if (busy || _writing) return;
    busy = true;
    status = '正在重置当前模式…';
    notifyListeners();
    final ok = await ble.setVcpAck(0x57, 0);
    final data = ok ? await ble.syncScene() : null;
    if (data != null) {
      final m = sceneToValues(data);
      await _overlayDirect(m);
      monitor
        ..clear()
        ..addAll(m);
      values
        ..clear()
        ..addAll(m);
      syncedAt = DateTime.now();
      _cacheMode();
      status = '已重置当前模式';
    } else {
      status = ok ? '重置后读取失败' : '重置失败';
    }
    busy = false;
    notifyListeners();
  }
}
