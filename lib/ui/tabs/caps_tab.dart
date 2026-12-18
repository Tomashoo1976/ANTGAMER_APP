import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/protocol.dart';
import '../widgets/common.dart';

/// 能力表：CAP（单段，≤32 字节）/ CAPALL（一次推完整张表）
class CapsTab extends StatefulWidget {
  const CapsTab({super.key});

  @override
  State<CapsTab> createState() => _CapsTabState();
}

class _CapsTabState extends State<CapsTab> {
  final DdcBle _ble = DdcBle.i;
  StreamSubscription<DdcAck>? _sub;

  final List<int> _capAll = [];
  bool _collecting = false;
  bool _single = false; // true=单段读取，收到第一条应答即结束
  String _text = '';
  int _segs = 0;
  String _state = '未读取';
  List<int> _vcps = const [];

  @override
  void initState() {
    super.initState();
    _sub = _ble.ackStream.listen(_onAck);
  }

  void _onAck(DdcAck ack) {
    if (!mounted) return;
    if (ack.type != DdcCmd.typeCaps) return;

    if (!ack.ok) {
      setState(() {
        _collecting = false;
        _state = '失败：${DdcStatus.text(ack.status)}（已收到 ${_capAll.length} 字节）';
      });
      return;
    }

    // 单段读取：收到一条就结束（避免恰好 32 字节时一直等结束标记）
    if (_single) {
      setState(() {
        _single = false;
        _collecting = false;
        _segs = 1;
        _capAll.addAll(ack.data);
        _text = Hex.asciiOf(_capAll);
        _vcps = _parseVcps(_capAll);
        _state = '单段读取完成 · ${_capAll.length} 字节';
      });
      return;
    }

    setState(() {
      _segs++;
      if (ack.data.isEmpty) {
        // A5 03 00 —— 空段，表结束
        _collecting = false;
        _finish('完成（收到空段结束标记）');
        return;
      }
      _capAll.addAll(ack.data);
      if (ack.data.length < 32) {
        _collecting = false;
        _finish('完成（最后一段 ${ack.data.length} 字节）');
        return;
      }
      _state = '接收中：${_capAll.length} 字节 / $_segs 段';
    });
  }

  void _finish(String why) {
    _text = Hex.asciiOf(_capAll);
    _vcps = _parseVcps(_capAll);
    _state = '$why · 共 ${_capAll.length} 字节 / $_segs 段 · 解析出 ${_vcps.length} 个 VCP';
  }

  /// 从能力表文本里提取 vcp(...) 段的编号
  List<int> _parseVcps(List<int> bytes) {
    final s = Hex.asciiOf(bytes);
    final i = s.indexOf('vcp(');
    if (i < 0) return const [];
    var j = s.indexOf(')', i);
    if (j < 0) j = s.length;
    final seg = s.substring(i + 4, j);
    final out = <int>[];
    for (final m in RegExp(r'(?:^|[\s(])([0-9A-Fa-f]{2})').allMatches(seg)) {
      final v = int.tryParse(m.group(1)!, radix: 16);
      if (v != null) out.add(v);
    }
    return out;
  }

  Future<void> _readAll() async {
    setState(() {
      _capAll.clear();
      _segs = 0;
      _text = '';
      _vcps = const [];
      _collecting = true;
      _single = false;
      _state = '已下发 CAPALL，等待分段…';
    });
    await _ble.readCapsAll();
  }

  Future<void> _readOne(int offset) async {
    setState(() {
      _capAll.clear();
      _segs = 0;
      _text = '';
      _vcps = const [];
      _collecting = false;
      _single = true;
      _state = '读取偏移 0x${offset.toRadixString(16).toUpperCase()} 的单段…';
    });
    await _ble.readCaps(offset);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Section(
          title: '读取能力表',
          hint: 'CAPALL 一次推完（本机型约 759 字节 / 24 段，耗时 1~3 秒）',
          actions: [
            MiniButton('CAPALL', filled: true, onTap: _collecting ? null : _readAll),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final off in [0x0000, 0x0020, 0x0040, 0x0080, 0x0100])
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 30),
                          padding: const EdgeInsets.symmetric(horizontal: 10)),
                      onPressed: _collecting
                          ? null
                          : () => _readOne(off),
                      child: Text('单段 0x${off.toRadixString(16).toUpperCase().padLeft(4, '0')}',
                          style: const TextStyle(fontSize: 11.5)),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (_collecting) ...[
                    const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(_state,
                        style: TextStyle(
                            fontSize: 11.5,
                            color: _state.startsWith('失败') ? Colors.redAccent : null)),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (_vcps.isNotEmpty)
          Section(
            title: '支持的 VCP（${_vcps.length} 项）',
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final v in _vcps)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFF23272F),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(color: const Color(0xFF2E333C)),
                    ),
                    child: Text(
                      '0x${v.toRadixString(16).toUpperCase().padLeft(2, '0')} ${Vcp.name(v)}',
                      style: const TextStyle(fontSize: 11, fontFamily: 'monospace'),
                    ),
                  ),
              ],
            ),
          ),
        if (_text.isNotEmpty)
          Section(
            title: '原始文本（${_capAll.length} 字节）',
            child: SelectableText(
              _text.replaceAll('\u0000', ' '),
              style: const TextStyle(fontSize: 11, fontFamily: 'monospace', height: 1.5),
            ),
          ),
        Section(
          title: '说明',
          child: const Text(
            '· CAPALL 每段一条通知 A5 03 00 <数据>，最后一段不足 32 字节即结束\n'
            '· 若恰好整除 32 字节，会收到一条空段 A5 03 00 作为结束标记\n'
            '· 能力表是文本格式，形如 (prot(...)type(...)vcp(02(...) 10 12 ...))',
            style: TextStyle(fontSize: 11.5, height: 1.6),
          ),
        ),
      ],
    );
  }
}
