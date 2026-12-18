import 'package:flutter/material.dart';

import '../core/ble.dart';
import '../core/param_state.dart';
import 'debug_page.dart';
import 'tabs/home_tab.dart';
import 'theme.dart';

/// 用户界面：只有一个首页（选择模式 + 参数设置 + 保存/导入/上传/下载）
class UserShell extends StatefulWidget {
  final int initialTab;
  const UserShell({super.key, this.initialTab = 0});

  @override
  State<UserShell> createState() => _UserShellState();
}

class _UserShellState extends State<UserShell> {
  final DdcBle _ble = DdcBle.i;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_ble.isConnected && !ParamState.i.hasData) ParamState.i.sync();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kPanel,
        elevation: 0,
        foregroundColor: const Color(0xFFE6E9EF),
        title: Row(
          children: [
            Image.asset('assets/antgamer_logo.png', height: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _ble.isConnected ? _ble.deviceName : '未连接',
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '调试界面',
            icon: const Icon(Icons.bug_report_outlined, size: 18),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DebugPage()),
            ),
          ),
        ],
      ),
      body: const HomeTab(),
    );
  }
}
