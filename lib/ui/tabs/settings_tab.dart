import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/param_state.dart';
import '../../core/params.dart';
import '../theme.dart';
import '../widgets/param_panel.dart';

/// 设置：参数设置面板（画质 / 颜色 / 更多参数），每项一行、单独设定，变化即写显示器
class SettingsTab extends StatelessWidget {
  const SettingsTab({super.key});

  @override
  Widget build(BuildContext context) {
    final st = ParamState.i;
    return ListenableBuilder(
      listenable: Listenable.merge([st, DdcBle.i]),
      builder: (context, _) {
        if (!st.hasData) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('尚未读取显示器参数',
                    style: TextStyle(fontSize: 13, color: kDim)),
                const SizedBox(height: 10),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: kBrand, foregroundColor: Colors.black),
                  onPressed: st.busy ? null : () => st.sync(),
                  child: const Text('同步读取'),
                ),
              ],
            ),
          );
        }
        final modeName = defByVcp(0x26)!.label(st.values[0x26] ?? 0);
        final others = kParamDefs
            .where((d) =>
                d.vcp != 0x26 &&
                !kHiddenParamVcps.contains(d.vcp) &&
                !kQualityVcps.contains(d.vcp) &&
                !kColorVcps.contains(d.vcp) &&
                !kSixAxisVcps.contains(d.vcp))
            .map((d) => d.vcp)
            .toList();
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 2),
              child: Row(
                children: [
                  const Text('参数设置',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      modeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600, color: kBrand),
                    ),
                  ),
                  IconButton(
                    tooltip: '同步读取',
                    icon: const Icon(Icons.sync, size: 18),
                    onPressed: st.busy ? null : () => st.sync(),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                children: [
                  ParamPanel(st: st, title: '画质', vcps: kQualityVcps),
                  ParamPanel(st: st, title: '颜色', vcps: kColorVcps),
                  ParamPanel(st: st, title: '六轴校色', vcps: kSixAxisVcps),
                  ParamPanel(st: st, title: '更多参数', vcps: others),
                ],
              ),
            ),
            _bottomBar(context, st),
          ],
        );
      },
    );
  }

  Widget _bottomBar(BuildContext context, ParamState st) {
    return Container(
      color: kPanel,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 40)),
              onPressed: st.busy ? null : () => _confirmReset(context, st),
              child: const Text('重置参数'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                  backgroundColor: kBrand,
                  foregroundColor: Colors.black,
                  minimumSize: const Size(0, 40)),
              onPressed: st.busy ? null : () => st.saveChanges(),
              child: const Text('保存', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmReset(BuildContext context, ParamState st) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重置参数'),
        content: const Text('将把显示器当前模式的画面参数恢复为默认值（VCP 0x57）。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('重置')),
        ],
      ),
    );
    if (ok == true) st.resetMode();
  }
}
