import 'dart:async';

import 'package:flutter/material.dart';

import '../core/ble.dart';
import '../core/profile_store.dart';
import 'theme.dart';
import 'tabs/brightness_tab.dart';
import 'tabs/caps_tab.dart';
import 'tabs/command_tab.dart';
import 'tabs/scene_tab.dart';
import 'tabs/sn_tab.dart';
import 'tabs/profile_tab.dart';

class DebugPage extends StatefulWidget {
  final int initialTab;
  const DebugPage({super.key, this.initialTab = 0});

  @override
  State<DebugPage> createState() => _DebugPageState();
}

class _DebugPageState extends State<DebugPage> {
  final DdcBle _ble = DdcBle.i;
  StreamSubscription<void>? _lostSub;
  bool _showLog = false;
  bool _debugTabs = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _ble.addListener(_tick);
    _lostSub = _ble.onDisconnected.listen((_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('连接已断开')),
        );
      }
    });
    _restoreDebugTabs();
  }

  Future<void> _restoreDebugTabs() async {
    final on = await ProfileStore.loadShowDebugTabs();
    if (!mounted) return;
    setState(() {
      _debugTabs = on;
      _showLog = on;
      _ready = true;
    });
  }

  void _toggleDebugTabs() {
    setState(() {
      _debugTabs = !_debugTabs;
      _showLog = _debugTabs;
    });
    ProfileStore.saveShowDebugTabs(_debugTabs);
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ble.removeListener(_tick);
    _lostSub?.cancel();
    super.dispose();
  }

  Future<void> _disconnect() async {
    await _ble.disconnect();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final conn = _ble.isConnected;
    if (!_ready) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final debug = _debugTabs;
    final tabs = debug
        ? const [
            Tab(text: '亮度/对比度'),
            Tab(text: '场景'),
            Tab(text: '能力表'),
            Tab(text: '序列号'),
            Tab(text: '命令'),
            Tab(text: '参数配置'),
          ]
        : const [Tab(text: '参数配置')];
    final pages = debug
        ? const [
            BrightnessTab(),
            SceneTab(),
            CapsTab(),
            SnTab(),
            CommandTab(),
            ProfileTab(),
          ]
        : const [ProfileTab()];
    final initial = debug ? widget.initialTab.clamp(0, pages.length - 1) : 0;
    return DefaultTabController(
      key: ValueKey(debug ? 'debug-$initial' : 'user'),
      length: pages.length,
      initialIndex: initial,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: kPanel,
          elevation: 0,
          foregroundColor: const Color(0xFFE6E9EF),
          titleSpacing: 8,
          title: Row(
            children: [
              Icon(Icons.bluetooth_connected,
                  size: 16, color: conn ? kRx : kErr),
              const SizedBox(width: 6),
              Flexible(
                child: Text(_ble.deviceName,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              ),
              if (debug) ...[
                const SizedBox(width: 8),
                _chip('MTU ${_ble.mtu}'),
                const SizedBox(width: 4),
                _chip('RSSI ${_ble.rssi}'),
                const SizedBox(width: 4),
                _chip('${_ble.acks.length} 帧'),
              ],
            ],
          ),
          actions: [
            IconButton(
              tooltip: _debugTabs ? '隐藏调试 Tab' : '显示调试 Tab',
              icon: Icon(_debugTabs ? Icons.bug_report : Icons.bug_report_outlined,
                  size: 18, color: _debugTabs ? kAccent : null),
              onPressed: _toggleDebugTabs,
            ),
            if (debug)
              IconButton(
                tooltip: _showLog ? '隐藏日志' : '显示日志',
                icon: Icon(_showLog ? Icons.vertical_split : Icons.view_agenda_outlined,
                    size: 18),
                onPressed: () => setState(() => _showLog = !_showLog),
              ),
            IconButton(
              tooltip: '断开',
              icon: const Icon(Icons.link_off, size: 18),
              onPressed: _disconnect,
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            labelColor: kAccent,
            unselectedLabelColor: kDim,
            indicatorColor: kAccent,
            labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            unselectedLabelStyle: const TextStyle(fontSize: 13),
            tabs: tabs,
          ),
        ),
        body: Column(
          children: [
            Expanded(
              flex: 3,
              child: TabBarView(children: pages),
            ),
            if (debug && _showLog) ...[
              const Divider(height: 1),
              Expanded(flex: 2, child: _LogPanel()),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(String s) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: kPanel2,
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(s,
            style: const TextStyle(fontSize: 10.5, fontFamily: 'monospace')),
      );
}

/// 底部日志面板：TX/RX 原始字节
class _LogPanel extends StatefulWidget {
  @override
  State<_LogPanel> createState() => _LogPanelState();
}

class _LogPanelState extends State<_LogPanel> {
  final ScrollController _sc = ScrollController();
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    DdcBle.i.addListener(_autoScroll);
  }

  void _autoScroll() {
    if (!mounted) return;
    final n = DdcBle.i.logs.length;
    if (n != _lastCount) {
      _lastCount = n;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_sc.hasClients) {
          _sc.jumpTo(_sc.position.maxScrollExtent);
        }
      });
    }
  }

  @override
  void dispose() {
    DdcBle.i.removeListener(_autoScroll);
    _sc.dispose();
    super.dispose();
  }

  Color _color(LogKind k) {
    switch (k) {
      case LogKind.tx:
        return kTx;
      case LogKind.rx:
        return kRx;
      case LogKind.ok:
        return kRx;
      case LogKind.err:
        return kErr;
      case LogKind.info:
        return const Color(0xFF9AA4B2);
    }
  }

  @override
  Widget build(BuildContext context) {
    final logs = DdcBle.i.logs;
    return Container(
      color: const Color(0xFF101215),
      child: Column(
        children: [
          Container(
            color: kPanel2,
            padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
            child: Row(
              children: [
                const Text('日志（W:发 / R:收）',
                    style: TextStyle(fontSize: 11, color: Color(0xFF8A93A0))),
                const Spacer(),
                IconButton(
                  tooltip: '清空',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.delete_sweep, size: 16),
                  onPressed: () => DdcBle.i.clearLog(),
                ),
              ],
            ),
          ),
          Expanded(
            child: logs.isEmpty
                ? const Center(
                    child: Text('（暂无日志）',
                        style: TextStyle(fontSize: 11, color: Color(0xFF5C6470))))
                : ListView.builder(
                    controller: _sc,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    itemCount: logs.length,
                    itemBuilder: (_, i) {
                      final e = logs[i];
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.time,
                              style: const TextStyle(
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                  color: Color(0xFF5C6470))),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              e.text,
                              style: TextStyle(
                                fontSize: 11,
                                fontFamily: 'monospace',
                                color: _color(e.kind),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
