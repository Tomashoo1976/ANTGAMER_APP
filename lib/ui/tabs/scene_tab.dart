import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/protocol.dart';
import '../widgets/common.dart';

/// 场景块：一次读回 25 字节（VCP 0x59）
class SceneTab extends StatefulWidget {
  const SceneTab({super.key});

  @override
  State<SceneTab> createState() => _SceneTabState();
}

class _SceneTabState extends State<SceneTab> {
  final DdcBle _ble = DdcBle.i;
  StreamSubscription<DdcAck>? _sub;

  List<int> _data = const [];
  bool _busy = false;
  DateTime? _at;

  @override
  void initState() {
    super.initState();
    _sub = _ble.ackStream.listen(_onAck);
  }

  void _onAck(DdcAck ack) {
    if (!mounted) return;
    if (ack.type != DdcCmd.typeGet) return;
    if (ack.vcp != Vcp.scene) return;
    setState(() {
      _busy = false;
      if (ack.ok && ack.data.isNotEmpty) {
        _data = ack.data;
        _at = DateTime.now();
      }
    });
  }

  Future<void> _read() async {
    setState(() => _busy = true);
    await _ble.readScene();
  }

  bool get _isSceneDataShape => _data.length >= 25;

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
          title: '读取场景块',
          hint: '发送 04（= GET vcp 0x59），返回 25 字节',
          actions: [MiniButton('读取', filled: true, onTap: _busy ? null : _read)],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Kv('状态', _data.isEmpty ? '未读取' : '已读取 ${_data.length} 字节'),
              Kv('原始', _data.isEmpty ? '-' : Hex.of(_data)),
              Kv('ASCII', _data.isEmpty ? '-' : Hex.asciiOf(_data)),
              if (_at != null)
                Kv('时间', _at!.toString().substring(11, 19)),
            ],
          ),
        ),
        if (_data.isNotEmpty)
          Section(
            title: '字段解析（前 17 字节主 VCP，后 8 字节扩展 VCP）',
            hint: _isSceneDataShape ? '' : '数据不足 25 字节，仅显示已有部分',
            child: Column(
              children: [
                for (var i = 0; i < _data.length; i++)
                  Kv(
                    i < sceneMainNames.length
                        ? '[${i.toString().padLeft(2, '0')}] ${sceneMainNames[i]}'
                        : '[${i.toString().padLeft(2, '0')}] VCP 0x'
                            '${sceneExtraVcps[i - sceneMainNames.length].toRadixString(16).toUpperCase()}',
                    '${_data[i]}  (0x${_data[i].toRadixString(16).toUpperCase().padLeft(2, '0')})',
                  ),
              ],
            ),
          ),
        Section(
          title: '说明',
          child: const Text(
            '· 第 0 字节=当前亮度、第 1 字节=当前对比度\n'
            '· 第 2~7 字节为六轴色彩（红/绿/蓝/青/品红/黄）\n'
            '· 后 8 字节对应 VCP 0x26 0x21 0x55 0xFD 0x3A 0x25 0x1F 0x24\n'
            '· 场景读取相当于一次性拿到 25 个 VCP，比逐个读快得多',
            style: TextStyle(fontSize: 11.5, height: 1.6),
          ),
        ),
      ],
    );
  }
}
