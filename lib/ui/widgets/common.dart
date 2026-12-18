import 'package:flutter/material.dart';

import '../theme.dart';

/// 带标题的分区块
class Section extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget child;
  final List<Widget>? actions;

  const Section({
    super.key,
    required this.title,
    this.hint,
    required this.child,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF2E333C)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: const BoxDecoration(
              color: kPanel2,
              borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 13, fontWeight: FontWeight.w600)),
                      if (hint != null)
                        Text(hint!,
                            style: const TextStyle(
                                fontSize: 10.5, color: Color(0xFF8A93A0))),
                    ],
                  ),
                ),
                if (actions != null) ...actions!,
              ],
            ),
          ),
          Padding(padding: const EdgeInsets.all(10), child: child),
        ],
      ),
    );
  }
}

/// 一行 键:值
class Kv extends StatelessWidget {
  final String k;
  final String v;
  final Color? color;
  const Kv(this.k, this.v, {super.key, this.color});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(k,
                style: const TextStyle(fontSize: 12, color: Color(0xFF8A93A0))),
          ),
          Expanded(
            child: SelectableText(v,
                style: TextStyle(
                    fontSize: 12.5,
                    fontFamily: 'monospace',
                    color: color ?? const Color(0xFFD5DAE3))),
          ),
        ],
      ),
    );
  }
}

/// 参数滑条：读 / 写
class ParamSlider extends StatelessWidget {
  final String label;
  final int vcp;
  final int value;
  final int min;
  final int max;
  final ValueChanged<int> onChanged;
  final VoidCallback onRead;
  final VoidCallback onWrite;
  final bool busy;

  const ParamSlider({
    super.key,
    required this.label,
    required this.vcp,
    required this.value,
    required this.onChanged,
    required this.onRead,
    required this.onWrite,
    this.min = 0,
    this.max = 100,
    this.busy = false,
  });

  @override
  Widget build(BuildContext context) {
    final text = value < 0 ? '未读' : '$value';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('$label  ',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            Text('VCP 0x${vcp.toRadixString(16).toUpperCase().padLeft(2, '0')}',
                style: const TextStyle(fontSize: 10.5, color: Color(0xFF8A93A0))),
            const Spacer(),
            Text(text,
                style: TextStyle(
                    fontSize: 15,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w700,
                    color: value < 0 ? const Color(0xFF8A93A0) : kAccent)),
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                  minimumSize: const Size(56, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: busy ? null : onRead,
              child: const Text('读', style: TextStyle(fontSize: 12)),
            ),
            const SizedBox(width: 6),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: const Size(56, 30),
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: busy ? null : onWrite,
              child: const Text('写', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        Slider(
          value: value.clamp(min, max).toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: max - min,
          label: '$value',
          onChanged: busy ? null : (v) => onChanged(v.round()),
        ),
      ],
    );
  }
}

/// 小按钮
class MiniButton extends StatelessWidget {
  final String text;
  final VoidCallback? onTap;
  final bool filled;
  const MiniButton(this.text, {super.key, this.onTap, this.filled = false});

  @override
  Widget build(BuildContext context) {
    const size = Size(0, 30);
    const pad = EdgeInsets.symmetric(horizontal: 10);
    const ts = TextStyle(fontSize: 12);
    return Padding(
      padding: const EdgeInsets.only(left: 6),
      child: filled
          ? FilledButton(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                  minimumSize: size, padding: pad, textStyle: ts),
              child: Text(text))
          : OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                  minimumSize: size, padding: pad, textStyle: ts),
              child: Text(text)),
    );
  }
}
