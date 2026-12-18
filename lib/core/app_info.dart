import 'package:flutter/services.dart';

/// 平台通道（Android: MainActivity.kt / iOS: AppDelegate.swift）
/// 方法：getInitialLink / onLink / getVersion / startNfcScan
const MethodChannel _appInfoChannel = MethodChannel('hcm111z/deeplink');

Future<String> appVersion() async {
  try {
    final v = await _appInfoChannel.invokeMethod<String>('getVersion');
    if (v != null && v.isNotEmpty) return v;
  } catch (_) {}
  return 'v1.1.0';
}

/// iOS：弹出系统 NFC 读卡界面，读 NDEF 的 URI 记录
/// 返回 null 表示用户取消；平台不支持/读取失败时抛 PlatformException。
Future<String?> startNfcScan() async {
  final uri = await _appInfoChannel.invokeMethod<String>('startNfcScan');
  if (uri == null || uri.isEmpty) return null;
  return uri;
}
