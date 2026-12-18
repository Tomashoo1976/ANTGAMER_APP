import 'package:flutter/material.dart';

import '../../core/param_state.dart';
import '../../core/params.dart';
import '../theme.dart';

/// 画质 / 颜色 分组
/// 画质不显示 HDR（0x21）；颜色 = 色彩饱和度 + 六轴校色（替换了滤蓝光）+ 色温
const List<int> kQualityVcps = [0x10, 0x12, 0x87, 0x1C, 0x1D, 0x98, 0x23];
const List<int> kColorVcps = [0x84, 0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8, 0x14];
const List<int> kSixAxisVcps = [0xB3, 0xB4, 0xB5, 0xB6, 0xB7, 0xB8];
const Set<int> kHiddenParamVcps = {0x21, 0x01};

/// 参数面板：绿色分组标题 + 每个参数一行（数值滑块 / 下拉）
/// 数值变化即写显示器（只写有变化的项）
class ParamPanel extends StatelessWidget {
  final ParamState st;
  final String title;
  final List<int> vcps;

  const ParamPanel({super.key, required this.st, required this.title, required this.vcps});

  @override
  Widget build(BuildContext context) {
    final defs = vcps
        .map((v) => defByVcp(v))
        .whereType<ParamDef>()
        .where((d) => st.values[d.vcp] != null)
        .toList();
    if (defs.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF10140F),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: kLine),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: kBrand.withOpacity(0.14),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            ),
            child: Text(title,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          ),
          for (final d in defs) _row(d),
          const SizedBox(height: 4),
        ],
      ),
    );
  }

  Widget _row(ParamDef d) {
    final v = st.values[d.vcp];
    if (v == null) return const SizedBox.shrink();
    final changed = st.changed(d.vcp);
    final enabled = !st.busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 10, 4),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(d.name,
                style: TextStyle(
                    fontSize: 13, color: changed ? kBrand : const Color(0xFFC9CED6))),
          ),
          Expanded(
            child: d.isEnum
                ? Align(
                    alignment: Alignment.centerLeft,
                    child: _enumBox(d, v, enabled, changed),
                  )
                : Row(
                    children: [
                      Expanded(child: _slider(d, v, enabled)),
                      SizedBox(
                        width: 36,
                        child: Text('$v',
                            textAlign: TextAlign.right,
                            style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: changed ? kBrand : kText)),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _slider(ParamDef d, int v, bool enabled) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: kBrand,
        inactiveTrackColor: kLine,
        thumbColor: const Color(0xFFD5DAE3),
        overlayColor: kBrand.withOpacity(0.12),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
      ),
      child: Slider(
        value: v.clamp(d.min, d.max).toDouble(),
        min: d.min.toDouble(),
        max: d.max.toDouble(),
        divisions: (d.max - d.min) <= 0 ? null : (d.max - d.min),
        onChanged: enabled ? (x) => st.setValue(d.vcp, x.round()) : null,
        onChangeEnd: (x) {
          st.setValue(d.vcp, x.round());
          st.writeVcp(d.vcp);
        },
      ),
    );
  }

  Widget _enumBox(ParamDef d, int v, bool enabled, bool changed) {
    final opts = d.options!;
    // 按能力表里该 VCP 的取值列表匹配档位（如 OD 0x1C(02 03 04 05)、Gamma 0x23(03..07)）；
    // 当前值即使不在能力表列表里，也保留并按档位表显示文字（不显示裸数字）
    final allowed = st.vcpOptions[d.vcp];
    final entries = [
      for (final e in opts.entries)
        if (allowed == null ||
            allowed.isEmpty ||
            allowed.contains(e.key) ||
            e.key == v)
          e,
    ];
    final inList = entries.any((e) => e.key == v);
    final rawLabel = opts[v] ?? '0x${v.toRadixString(16).toUpperCase()}';
    return Container(
      height: 34,
      constraints: const BoxConstraints(minWidth: 150),
      padding: const EdgeInsets.only(left: 10, right: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF14181C),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: changed ? kBrand.withOpacity(0.6) : kLine),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: inList ? v : null,
          hint: Text(inList ? '' : rawLabel,
              style: const TextStyle(fontSize: 13, color: kText)),
          isExpanded: true,
          isDense: true,
          dropdownColor: kPanel2,
          style: TextStyle(
              fontSize: 13, color: changed ? kBrand : const Color(0xFFE6E9EF)),
          items: [
            for (final e in entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: enabled
              ? (x) {
                  if (x == null) return;
                  st.setValue(d.vcp, x);
                  st.writeVcp(d.vcp);
                }
              : null,
        ),
      ),
    );
  }
}
