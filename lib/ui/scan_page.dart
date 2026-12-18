import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';

import '../core/ble.dart';
import '../core/app_info.dart';
import '../core/deep_link.dart';
import 'debug_page.dart';
import 'theme.dart';
import 'user_shell.dart';

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  final DdcBle _ble = DdcBle.i;
  StreamSubscription<List<ScanResult>>? _sub;
  final List<ScanResult> _results = [];
  bool _onlyTarget = true;
  String _err = '';
  String _ver = '';

  @override
  void initState() {
    super.initState();
    appVersion().then((v) {
      if (mounted) setState(() => _ver = v);
    });
    _sub = _ble.scanResults.listen((list) {
      if (!mounted) return;
      setState(() {
        for (final r in list) {
          final name = r.device.platformName.isNotEmpty
              ? r.device.platformName
              : r.advertisementData.advName;
          if (name.isEmpty && !r.advertisementData.serviceUuids.contains(DdcBle.svcUuid)) {
            continue; // 无名且不含本服务，忽略
          }
          final i = _results.indexWhere((e) => e.device.remoteId == r.device.remoteId);
          if (i >= 0) {
            _results[i] = r;
          } else {
            _results.add(r);
          }
        }
        _results.sort((a, b) => b.rssi.compareTo(a.rssi));
      });
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scan());
  }

  Future<void> _scan() async {
    setState(() {
      _results.clear();
      _err = '';
    });
    if (kIsWeb) return; // 浏览器里不扫描蓝牙，用右上角「模拟模式」看界面
    try {
      await _ble.startScan();
    } catch (e) {
      setState(() => _err = '扫描失败：$e\n（请确认已打开蓝牙与定位服务，并授予「附近设备」权限）');
    }
  }

  /// iOS：App 内主动读 NFC（A 方案）——读到 URI 后走统一深链入口
  Future<void> _nfcConnect() async {
    try {
      final uri = await startNfcScan();
      if (uri == null || uri.isEmpty) return;
      await handleDeepLink(uri);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('NFC 读取失败：$e')),
      );
    }
  }

  Future<void> _enterSim() async {
    await _ble.stopScan();
    await _ble.connectSimulated();
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const UserShell()),
    );
  }

  Future<void> _connect(ScanResult r) async {
    await _ble.stopScan();
    final ok = await _ble.connect(r.device);
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const UserShell()));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('连接失败，请检查日志')),
      );
    }
  }

  bool _isTarget(ScanResult r) {
    final name = (r.device.platformName.isNotEmpty
            ? r.device.platformName
            : r.advertisementData.advName)
        .toUpperCase();
    // 新命名：机型 + "-" + SN 后 6 位，如 M10ULTRA-890123
    if (RegExp(r'^[A-Z0-9._ -]+-\d{6}$').hasMatch(name)) return true;
    // 旧命名 / 服务 UUID 兜底
    return name.contains('ANTGAMER') ||
        r.advertisementData.serviceUuids.contains(DdcBle.svcUuid);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = _onlyTarget ? _results.where(_isTarget).toList() : _results;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: kPanel,
        elevation: 0,
        foregroundColor: const Color(0xFFE6E9EF),
        title: Row(
          children: [
            Image.asset('assets/antgamer_logo.png', height: 24),
            const SizedBox(width: 8),
            const Text('扫描', style: TextStyle(fontSize: 14)),
          ],
        ),
        actions: [
          Row(
            children: [
              const Text('只看目标', style: TextStyle(fontSize: 12)),
              Switch(
                value: _onlyTarget,
                onChanged: (v) => setState(() => _onlyTarget = v),
              ),
            ],
          ),
          IconButton(
            tooltip: '调试日志',
            icon: const Icon(Icons.bug_report_outlined, size: 20),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const DebugPage()),
              );
            },
          ),
          IconButton(
            tooltip: '模拟模式（不连设备，PC 看界面）',
            icon: const Icon(Icons.smart_toy_outlined),
            onPressed: _enterSim,
          ),
          IconButton(
            tooltip: '重新扫描',
            icon: const Icon(Icons.refresh),
            onPressed: _scan,
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            color: kPanel2,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Text(
              '目标设备名：机型-SN后6位　服务 0xFFF0（FFF3 写 / FFF4 通知）',
              style: TextStyle(fontSize: 11, color: Colors.white.withOpacity(0.65)),
            ),
          ),
          if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: SizedBox(
                width: double.infinity,
                height: 40,
                child: OutlinedButton.icon(
                  onPressed: _nfcConnect,
                  icon: const Icon(Icons.nfc, size: 18),
                  label: const Text('NFC 碰一碰连接（读取标签）'),
                ),
              ),
            ),
          if (_err.isNotEmpty)
            Container(
              width: double.infinity,
              color: kErr.withOpacity(0.15),
              padding: const EdgeInsets.all(10),
              child: Text(_err, style: const TextStyle(fontSize: 12, color: kErr)),
            ),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Text(
                        kIsWeb
                            ? '浏览器里不扫描蓝牙\n点右上角「模拟模式」按钮看界面'
                            : '正在扫描…\n若一直为空：打开手机定位服务、检查蓝牙权限',
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 13, color: Color(0xFF8A93A0))),
                  )
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final r = list[i];
                      final name = r.device.platformName.isNotEmpty
                          ? r.device.platformName
                          : (r.advertisementData.advName.isNotEmpty
                              ? r.advertisementData.advName
                              : '(无名设备)');
                      return ListTile(
                        dense: true,
                        title: Text(name,
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                        subtitle: Text('${r.device.remoteId.str}   RSSI ${r.rssi} dBm',
                            style: const TextStyle(fontSize: 11)),
                        trailing: FilledButton.tonal(
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            minimumSize: Size.zero,
                          ),
                          onPressed: () => _connect(r),
                          child: const Text('连接', style: TextStyle(fontSize: 12)),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              _ver.isEmpty ? 'ANTGAMER Nest' : 'ANTGAMER Nest $_ver',
              style: const TextStyle(fontSize: 11, color: Color(0xFF6B7280)),
            ),
          ),
        ],
      ),
    );
  }
}
