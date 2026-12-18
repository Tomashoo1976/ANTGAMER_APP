import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/protocol.dart';
import '../widgets/common.dart';

/// 序列号：读（SN）与写（SN + 13 个字符）
class SnTab extends StatefulWidget {
  const SnTab({super.key});

  @override
  State<SnTab> createState() => _SnTabState();
}

class _SnTabState extends State<SnTab> {
  final DdcBle _ble = DdcBle.i;
  StreamSubscription<DdcAck>? _sub;
  final TextEditingController _edit = TextEditingController();

  bool _busy = false;
  String _sn = '';
  String _status = '未读取';

  @override
  void initState() {
    super.initState();
    _sub = _ble.ackStream.listen(_onAck);
  }

  void _onAck(DdcAck ack) {
    if (!mounted) return;
    if (ack.type == DdcCmd.typeGet && ack.vcp == Vcp.sn) {
      setState(() {
        _busy = false;
        if (ack.ok && ack.data.isNotEmpty) {
          _sn = String.fromCharCodes(ack.data).replaceAll('\u0000', '');
          _edit.text = _sn;
          _status = '读取成功（${ack.data.length} 字节）';
        } else {
          _status = '读取失败：${DdcStatus.text(ack.status)}';
        }
      });
    } else if (ack.type == DdcCmd.typeSet) {
      setState(() {
        _busy = false;
        _status = ack.ok ? '写入成功，建议再读一次确认' : '写入失败：${DdcStatus.text(ack.status)}';
      });
    }
  }

  Future<void> _read() async {
    setState(() {
      _busy = true;
      _status = '读取中…';
    });
    await _ble.readSn();
  }

  Future<void> _write() async {
    final v = _edit.text.trim();
    if (v.length != 13) {
      setState(() => _status = '序列号必须是 13 个字符（当前 ${v.length} 个）');
      return;
    }
    for (final c in v.codeUnits) {
      if (c < 0x20 || c > 0x7E) {
        setState(() => _status = '只能使用可打印 ASCII 字符');
        return;
      }
    }
    setState(() {
      _busy = true;
      _status = '写入中…';
    });
    await _ble.writeSn(v);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _edit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Section(
          title: '读取序列号',
          hint: '应答：A5 02 00 56 0D <13 字节 ASCII>',
          actions: [MiniButton('读取', filled: true, onTap: _busy ? null : _read)],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Kv('当前值', _sn.isEmpty ? '未读取' : _sn,
                  color: _sn.isEmpty ? null : Colors.greenAccent),
              Kv('十六进制',
                  _sn.isEmpty ? '-' : Hex.of(_sn.codeUnits)),
              Kv('状态', _status,
                  color: _status.contains('失败') ? Colors.redAccent : null),
            ],
          ),
        ),
        Section(
          title: '写入序列号',
          hint: '必须正好 13 个可打印字符；写入不可逆，确认后再操作',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _edit,
                maxLength: 13,
                style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  isDense: true,
                  labelText: '新序列号（13 字符）',
                ),
                onChanged: (_) => setState(() {}),
              ),
              Row(
                children: [
                  FilledButton(
                    onPressed: _busy ? null : _write,
                    child: const Text('写入'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _read,
                    child: const Text('先读取'),
                  ),
                  const Spacer(),
                  Text('${_edit.text.trim().length} / 13',
                      style: TextStyle(
                          fontSize: 11.5,
                          color: _edit.text.trim().length == 13
                              ? Colors.greenAccent
                              : const Color(0xFF8A93A0))),
                ],
              ),
            ],
          ),
        ),
        Section(
          title: '说明',
          child: const Text(
            '· 读：文本命令 "SN"；写：文本命令 "SN 1234567890123"\n'
            '· 写入走 13 字节长帧（SET VCP 0x56），应答是简短的 A5 01 00\n'
            '· 部分机型序列号写在 EEPROM，写入次数有限，不要反复测试',
            style: TextStyle(fontSize: 11.5, height: 1.6),
          ),
        ),
      ],
    );
  }
}
