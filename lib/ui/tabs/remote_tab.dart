import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/protocol.dart';
import '../theme.dart';

/// 遥控器：方向盘 + 返回 + 信号源（参考 ZOWIE Sync 遥控模式）
/// OSD 按键注入依赖 SOC 的 MENU_KEY_* VCP（0x6A~0x6E，受 ENABLE_HKC_OSD_TOOL 控制），
/// 这里通过读取能力表判断是否支持；不支持时置灰并提示。
class RemoteTab extends StatefulWidget {
  const RemoteTab({super.key});

  @override
  State<RemoteTab> createState() => _RemoteTabState();
}

class _RemoteTabState extends State<RemoteTab> {
  final DdcBle _ble = DdcBle.i;
  bool _checked = false;
  bool _supported = false;

  static const Map<int, String> _inputs = {
    0x11: 'HDMI1',
    0x12: 'HDMI2',
    0x0F: 'DP',
    0x0E: 'DP2',
    0x15: 'Type-C',
  };

  @override
  void initState() {
    super.initState();
    _checkSupport();
  }

  Future<void> _checkSupport() async {
    final buf = <int>[];
    for (var off = 0; off < 512; off += 32) {
      final ack = await _ble.sendAndWait(
        DdcCmd.getCaps(off),
        (a) => a.type == DdcCmd.typeCaps && a.ok,
        timeout: const Duration(seconds: 1),
      );
      if (ack == null) break;
      buf.addAll(ack.data);
      if (ack.data.length < 32) break;
    }
    final s = Hex.asciiOf(buf);
    var ok = false;
    final i = s.indexOf('vcp(');
    if (i >= 0) {
      var j = i + 3;
      var depth = 0;
      for (; j < s.length; j++) {
        if (s[j] == '(') {
          depth++;
        } else if (s[j] == ')') {
          depth--;
          if (depth == 0) break;
        }
      }
      final seg = s.substring(i + 4, j < s.length ? j : s.length);
      final set = <int>{};
      for (final m in RegExp(r'[0-9A-Fa-f]{2}').allMatches(seg)) {
        final v = int.tryParse(m.group(0)!, radix: 16);
        if (v != null) set.add(v);
      }
      ok = set.containsAll([0x6B, 0x6C, 0x6D, 0x6E]);
    }
    if (!mounted) return;
    setState(() {
      _checked = true;
      _supported = ok;
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _key(int vcp) async {
    if (!_supported) {
      _snack('当前固件未启用 OSD 遥控按键（能力表中没有 VCP 0x6B~0x6E）');
      return;
    }
    final ok = await _ble.setVcpAck(vcp, 1);
    if (!ok) _snack('按键下发失败');
  }

  Future<void> _pickInput() async {
    final v = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: kPanel,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('信号源', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            for (final e in _inputs.entries)
              ListTile(
                dense: true,
                title: Text(e.value),
                onTap: () => Navigator.pop(ctx, e.key),
              ),
          ],
        ),
      ),
    );
    if (v == null) return;
    final ok = await _ble.setVcpAck(0x60, v);
    _snack(ok ? '已切换到 ${_inputs[v]}' : '信号源切换失败');
  }

  Widget _padKey(IconData icon, int vcp) {
    final on = _supported;
    return IconButton(
      onPressed: on ? () => _key(vcp) : null,
      iconSize: 34,
      color: Colors.white,
      disabledColor: Colors.white24,
      icon: Icon(icon),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_checked) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        if (!_supported)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: kWarn.withOpacity(0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Text(
              '当前固件未启用 OSD 遥控按键（需 SOC 打开 ENABLE_HKC_OSD_TOOL，提供 VCP 0x6A~0x6E）。方向键暂不可用，信号源切换可用。',
              style: TextStyle(fontSize: 11.5, color: kWarn, height: 1.5),
            ),
          ),
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  kBrand.withOpacity(_supported ? 0.55 : 0.18),
                  kBrand.withOpacity(_supported ? 0.15 : 0.05),
                ],
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(alignment: Alignment.topCenter, child: _padKey(Icons.keyboard_arrow_up, 0x6C)),
                Align(alignment: Alignment.bottomCenter, child: _padKey(Icons.keyboard_arrow_down, 0x6D)),
                Align(alignment: Alignment.centerLeft, child: _padKey(Icons.keyboard_arrow_left, 0x6B)),
                Align(alignment: Alignment.centerRight, child: _padKey(Icons.keyboard_arrow_right, 0x6E)),
                // 中间：确认
                Material(
                  color: _supported ? kBrand : kBrand.withOpacity(0.35),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _supported ? () => _key(0x6B) : null,
                    child: const SizedBox(
                      width: 96,
                      height: 96,
                      child: Center(
                        child: Text('确认',
                            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 42)),
                onPressed: _supported ? () => _key(0x6E) : null,
                icon: const Icon(Icons.undo, size: 18),
                label: const Text('返回'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                    backgroundColor: kPanel2, minimumSize: const Size(0, 42)),
                onPressed: _pickInput,
                icon: const Icon(Icons.input, size: 18),
                label: const Text('信号源'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          '· 方向键映射：上 0x6C / 下 0x6D / 左 0x6B / 右 0x6E / 确认 0x6B / 返回 0x6E（SOC MENU_KEY_*）\n'
          '· 信号源走 VCP 0x60（HDMI1 0x11 / HDMI2 0x12 / DP 0x0F / DP2 0x0E / Type-C 0x15）',
          style: TextStyle(fontSize: 11, color: kDim, height: 1.6),
        ),
      ],
    );
  }
}
