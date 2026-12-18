import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'core/deep_link.dart';
import 'ui/scan_page.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Hcm111zApp());
}

class Hcm111zApp extends StatefulWidget {
  const Hcm111zApp({super.key});

  @override
  State<Hcm111zApp> createState() => _Hcm111zAppState();
}

class _Hcm111zAppState extends State<Hcm111zApp> {
  static const MethodChannel _linkChannel = MethodChannel('hcm111z/deeplink');

  @override
  void initState() {
    super.initState();
    _linkChannel.setMethodCallHandler(_onMethodCall);
    _readInitialLink();
  }

  Future<void> _readInitialLink() async {
    try {
      final link = await _linkChannel.invokeMethod<String>('getInitialLink');
      if (link != null && link.isNotEmpty) {
        handleDeepLink(link);
      }
    } catch (_) {
      // 不是从深链启动的
    }
  }

  Future<dynamic> _onMethodCall(MethodCall call) async {
    if (call.method == 'onLink' && call.arguments is String) {
      handleDeepLink(call.arguments as String);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ANTGAMER Nest',
      debugShowCheckedModeBanner: false,
      theme: buildDarkTheme(),
      navigatorKey: appNavKey,
      home: const ScanPage(),
    );
  }
}
