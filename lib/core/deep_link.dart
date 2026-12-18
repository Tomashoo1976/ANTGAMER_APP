import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../ui/user_shell.dart';
import 'ble.dart';

/// 全局 Navigator key：深链连接成功后要从任何页面切到首页
final GlobalKey<NavigatorState> appNavKey = GlobalKey<NavigatorState>();
bool _handlingLink = false;

/// NFC 标签 / 深链入口：
///   antgamermnt://pair?mac=AABBCCDDEEFF
///   https://域名/pair?mac=AABBCCDDEEFF（以后 Universal Link 用）
/// 解析 mac 后连接该 BLE 设备并进入首页。
/// Android 系统 NDEF 分发、iOS App 内 CoreNFC 读卡、以后 Universal Link 共用此入口。
Future<void> handleDeepLink(String link) async {
  if (_handlingLink) return;
  final uri = Uri.tryParse(link);
  if (uri == null) return;
  final mac = (uri.queryParameters['mac'] ?? '')
      .replaceAll(RegExp(r'[^0-9a-fA-F]'), '')
      .toUpperCase();
  if (mac.length != 12) return;

  _handlingLink = true;
  final ble = DdcBle.i;
  try {
    final buf = StringBuffer();
    for (var i = 0; i < 12; i += 2) {
      if (i > 0) buf.write(':');
      buf.write(mac.substring(i, i + 2));
    }
    final remoteId = buf.toString();
    ble.log(LogKind.info, 'NFC 标签：$remoteId');
    if (!await ble.ensurePermissions()) return;
    if (!await ble.adapterReady()) return;
    await ble.stopScan();
    final dev = BluetoothDevice.fromId(remoteId);
    final ok = await ble.connect(dev);
    if (!ok) return;
    appNavKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const UserShell()),
      (_) => false,
    );
  } finally {
    _handlingLink = false;
  }
}
