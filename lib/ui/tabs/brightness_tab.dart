import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/protocol.dart';
import '../widgets/common.dart';

/// 亮度 / 对比度：读（VCP 0x10 / 0x12）与写
class BrightnessTab extends StatefulWidget {
  const BrightnessTab({super.key});

  @override
  State<BrightnessTab> createState() => _BrightnessTabState();
}

class _BrightnessTabState extends State<BrightnessTab> {
  final DdcBle _ble = DdcBle.i;
  StreamSubscription<DdcAck>? _sub;

  int _bri = -1;
  int _con = -1;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _sub = _ble.ackStream.listen(_onAck);
  }

  void _onAck(DdcAck ack) {
    if (!mounted) return;
    if (ack.type != DdcCmd.typeGet || !ack.ok || ack.value == null) return;
    setState(() {
      _busy = false;
      if (ack.vcp == Vcp.brightness) _bri = ack.value!;
      if (ack.vcp == Vcp.contrast) _con = ack.value!;
    });
  }

  Future<void> _read(int vcp) async {
    setState(() => _busy = true);
    await _ble.readVcp(vcp);
  }

  Future<void> _write(int vcp, int value) async {
    setState(() => _busy = true);
    final ok = await _ble.writeVcp(vcp, value);
    if (!ok) setState(() => _busy = false);
    // 写完回读一次，确认真实生效
    if (ok) {
      await Future<void>.delayed(const Duration(milliseconds: 120));
      await _ble.readVcp(vcp);
    }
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
          title: '读取',
          hint: 'GET 应答：A5 02 00 <vcp> <hi> <lo>',
          actions: [
            MiniButton('全部读取', filled: true, onTap: () async {
              await _read(Vcp.brightness);
              await Future<void>.delayed(const Duration(milliseconds: 150));
              await _read(Vcp.contrast);
            }),
          ],
          child: Column(
            children: [
              ParamSlider(
                label: '亮度',
                vcp: Vcp.brightness,
                value: _bri,
                busy: _busy,
                onChanged: (v) => setState(() => _bri = v),
                onRead: () => _read(Vcp.brightness),
                onWrite: () => _write(Vcp.brightness, _bri < 0 ? 50 : _bri),
              ),
              const Divider(height: 14),
              ParamSlider(
                label: '对比度',
                vcp: Vcp.contrast,
                value: _con,
                busy: _busy,
                onChanged: (v) => setState(() => _con = v),
                onRead: () => _read(Vcp.contrast),
                onWrite: () => _write(Vcp.contrast, _con < 0 ? 50 : _con),
              ),
            ],
          ),
        ),
        Section(
          title: '快捷值',
          hint: '点击直接写入（写完自动回读校验）',
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final v in [0, 20, 50, 80, 100])
                OutlinedButton(
                  onPressed: _busy ? null : () => _write(Vcp.brightness, v),
                  child: Text('亮度 $v'),
                ),
              for (final v in [0, 25, 50, 75, 100])
                OutlinedButton(
                  onPressed: _busy ? null : () => _write(Vcp.contrast, v),
                  child: Text('对比度 $v'),
                ),
            ],
          ),
        ),
        Section(
          title: '说明',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              Text('· 0x10 亮度、0x12 对比度，取值范围以能力表为准（常见 0~100）',
                  style: TextStyle(fontSize: 11.5)),
              Text('· 写入会立即改变显示器实际画面，请注意现场影响',
                  style: TextStyle(fontSize: 11.5)),
              Text('· 若返回「I2C 无应答」，检查显示器是否上电、DDC 线是否接好',
                  style: TextStyle(fontSize: 11.5)),
            ],
          ),
        ),
      ],
    );
  }
}
