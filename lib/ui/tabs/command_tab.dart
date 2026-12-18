import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/protocol.dart';
import '../widgets/common.dart';

/// 原始命令面板：任意 hex / 文本下发，最近应答实时显示
class CommandTab extends StatefulWidget {
  const CommandTab({super.key});

  @override
  State<CommandTab> createState() => _CommandTabState();
}

class _CommandTabState extends State<CommandTab> {
  final DdcBle _ble = DdcBle.i;
  final TextEditingController _input = TextEditingController(text: '02 10');
  StreamSubscription<DdcAck>? _sub;

  bool _asText = false;
  DdcAck? _last;

  @override
  void initState() {
    super.initState();
    _sub = _ble.ackStream.listen((a) {
      if (mounted) setState(() => _last = a);
    });
  }

  Future<void> _send() async {
    final raw = _input.text.trim();
    if (raw.isEmpty) return;
    if (_asText) {
      await _ble.send(DdcCmd.text(raw));
    } else {
      final bytes = Hex.parse(raw);
      if (bytes == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('十六进制格式不正确，示例：02 10')),
        );
        return;
      }
      await _ble.send(bytes);
    }
  }

  void _quick(List<int> bytes, String label) {
    _input.text = Hex.of(bytes);
    setState(() => _asText = false);
    _ble.send(bytes);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final quick = <List<Object>>[
      ['读亮度 0x10', DdcCmd.getVcp(Vcp.brightness)],
      ['读对比度 0x12', DdcCmd.getVcp(Vcp.contrast)],
      ['读场景 0x59', DdcCmd.getScene()],
      ['读 SN', DdcCmd.text('SN')],
      ['读表 0x0000', DdcCmd.getCaps(0)],
      ['读表 0x0020', DdcCmd.getCaps(0x20)],
      ['CAPALL', DdcCmd.text('CAPALL')],
      ['SCENE(文本)', DdcCmd.text('SCENE')],
      ['SN(文本)', DdcCmd.text('SN')],
    ];

    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Section(
          title: '下发命令',
          hint: '首字节 0x51 以外的可打印 ASCII 会被当作文本命令解析',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('格式：', style: TextStyle(fontSize: 12)),
                  ChoiceChip(
                    label: const Text('HEX', style: TextStyle(fontSize: 11)),
                    selected: !_asText,
                    onSelected: (_) => setState(() => _asText = false),
                  ),
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: const Text('文本', style: TextStyle(fontSize: 11)),
                    selected: _asText,
                    onSelected: (_) => setState(() => _asText = true),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _input,
                style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  isDense: true,
                  labelText: _asText ? '文本命令，如：10 / 10 32 / CAPALL' : '十六进制，如：02 10',
                ),
                onSubmitted: (_) => _send(),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  FilledButton.icon(
                    onPressed: _send,
                    icon: const Icon(Icons.send, size: 16),
                    label: const Text('发送'),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () => _input.clear(),
                    child: const Text('清空'),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () => _ble.readCapsAll(),
                    child: const Text('CAPALL', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
            ],
          ),
        ),
        Section(
          title: '最近应答',
          hint: '完整帧见底部日志',
          child: _last == null
              ? const Text('（还没有收到应答）',
                  style: TextStyle(fontSize: 12, color: Color(0xFF8A93A0)))
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Kv('摘要', _last!.summary,
                        color: _last!.ok ? Colors.greenAccent : Colors.redAccent),
                    Kv('原始', Hex.of(_last!.raw)),
                    Kv('类型', '${_last!.typeName} (0x${_last!.type.toRadixString(16)})'),
                    Kv('状态', '0x${_last!.status.toRadixString(16).padLeft(2, '0')} '
                        '${DdcStatus.text(_last!.status)}'),
                    if (_last!.vcp != null)
                      Kv('VCP', '0x${_last!.vcp!.toRadixString(16).padLeft(2, '0')} '
                          '${Vcp.name(_last!.vcp!)}'),
                    if (_last!.value != null) Kv('值', '${_last!.value}'),
                    if (_last!.data.isNotEmpty) ...[
                      Kv('数据', Hex.of(_last!.data)),
                      Kv('ASCII', Hex.asciiOf(_last!.data)),
                    ],
                  ],
                ),
        ),
        Section(
          title: '快捷命令',
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final q in quick)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: () => _quick(q[1] as List<int>, q[0] as String),
                  child: Text(q[0] as String, style: const TextStyle(fontSize: 11.5)),
                ),
            ],
          ),
        ),
        Section(
          title: '协议速查',
          child: const Text(
            '二进制：02 <vcp> 读　01 <vcp> <hi> <lo> 写　03 <ofs_h> <ofs_l> 读表　04 读场景\n'
            '文本：10 读亮度　10 32 写亮度50　SCENE　CAP　CAPALL　SN　SN <13字符>\n'
            '应答：A5 01 st / A5 02 st vcp hi lo / A5 02 st vcp len data / A5 03 st data\n'
            '状态：00 成功　01 I2C无应答　02 长度不足　03 未知命令　04 屏返回错误　05 数据不足　06 未绑定',
            style: TextStyle(fontSize: 11, fontFamily: 'monospace', height: 1.7),
          ),
        ),
      ],
    );
  }
}
