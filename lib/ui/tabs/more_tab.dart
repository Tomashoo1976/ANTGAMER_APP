import 'package:flutter/material.dart';

import '../../core/param_state.dart';
import '../../core/profile_store.dart';
import '../debug_page.dart';
import '../theme.dart';

/// 更多：我的配置 / 职业玩家参数 / 调试入口
class MoreTab extends StatefulWidget {
  const MoreTab({super.key});

  @override
  State<MoreTab> createState() => _MoreTabState();
}

class _MoreTabState extends State<MoreTab> {
  final ParamState _st = ParamState.i;
  final List<DdcProfile> _profiles = [];
  final List<DdcProfile> _proProfiles = [];
  final TextEditingController _urlCtrl = TextEditingController();
  bool _fetching = false;
  String _msg = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final list = await ProfileStore.load();
    final url = await ProfileStore.loadApiUrl();
    if (!mounted) return;
    setState(() {
      _profiles
        ..clear()
        ..addAll(list);
      _urlCtrl.text = url;
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<String?> _askName() {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存配置'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '配置名称，如 PUBG 我的设置'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('保存')),
        ],
      ),
    );
  }

  Future<void> _saveCurrent() async {
    if (!_st.hasData) {
      _snack('请先同步读取显示器参数');
      return;
    }
    final name = await _askName();
    if (name == null || name.trim().isEmpty) return;
    _profiles.add(DdcProfile(name: name.trim(), values: Map<int, int>.from(_st.values)));
    await ProfileStore.save(_profiles);
    if (mounted) setState(() {});
    _snack('已保存到手机');
  }

  Future<void> _saveProToPhone(DdcProfile p) async {
    _profiles.add(DdcProfile(
      name: p.name,
      values: Map<int, int>.from(p.values),
      author: p.author,
      game: p.game,
      model: p.model,
    ));
    await ProfileStore.save(_profiles);
    if (mounted) setState(() {});
    _snack('已保存到手机');
  }

  Future<void> _delete(DdcProfile p) async {
    _profiles.removeWhere((e) => e.id == p.id);
    await ProfileStore.save(_profiles);
    if (mounted) setState(() {});
  }

  Future<void> _fetchPro() async {
    if (_fetching) return;
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      _snack('请填写后台地址');
      return;
    }
    setState(() {
      _fetching = true;
      _msg = '正在获取…';
    });
    try {
      final list = await ProfileStore.fetchPro(url);
      await ProfileStore.saveApiUrl(url);
      if (!mounted) return;
      setState(() {
        _proProfiles
          ..clear()
          ..addAll(list);
        _msg = '已获取 ${list.length} 套职业玩家参数';
      });
    } catch (e) {
      if (mounted) setState(() => _msg = '获取失败：$e');
    } finally {
      if (mounted) setState(() => _fetching = false);
    }
  }

  Widget _profileTile(DdcProfile p, {required bool pro}) {
    final who = [p.author, p.game].where((e) => e != null && e.isNotEmpty).join(' · ');
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
      decoration: BoxDecoration(
        color: kPanel,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kLine),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  '${p.values.length} 项${who.isNotEmpty ? ' · $who' : ''}',
                  style: const TextStyle(fontSize: 10.5, color: kDim),
                ),
              ],
            ),
          ),
          FilledButton.tonal(
            style: FilledButton.styleFrom(
              backgroundColor: kBrand.withOpacity(0.18),
              foregroundColor: kBrand,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: _st.busy
                ? null
                : () => _st.applyProfile(Map<int, int>.from(p.values), p.name),
            child: const Text('应用', style: TextStyle(fontSize: 12)),
          ),
          IconButton(
            tooltip: pro ? '保存到手机' : '删除',
            visualDensity: VisualDensity.compact,
            icon: Icon(pro ? Icons.save_alt : Icons.delete_outline, size: 18),
            onPressed: _st.busy
                ? null
                : () {
                    if (pro) {
                      _saveProToPhone(p);
                    } else {
                      _delete(p);
                    }
                  },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _st,
      builder: (context, _) => ListView(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
        children: [
          Row(
            children: [
              const Text('我的配置',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const Spacer(),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  backgroundColor: kBrand.withOpacity(0.18),
                  foregroundColor: kBrand,
                  minimumSize: const Size(0, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _st.busy ? null : _saveCurrent,
                child: const Text('保存当前参数', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_profiles.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('还没有保存过配置：同步后点「保存当前参数」',
                  style: TextStyle(fontSize: 11.5, color: kDim)),
            )
          else
            for (final p in _profiles) _profileTile(p, pro: false),
          const SizedBox(height: 18),
          const Text('职业玩家参数',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _urlCtrl,
                  style: const TextStyle(fontSize: 12),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'https://…/pro_profiles.json',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonal(
                style: FilledButton.styleFrom(
                  backgroundColor: kPanel2,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _fetching ? null : _fetchPro,
                child: Text(_fetching ? '获取中…' : '获取',
                    style: const TextStyle(fontSize: 12)),
              ),
            ],
          ),
          if (_msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(_msg, style: const TextStyle(fontSize: 11, color: kDim)),
            ),
          if (_proProfiles.isNotEmpty)
            for (final p in _proProfiles) _profileTile(p, pro: true),
          const SizedBox(height: 18),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bug_report_outlined, size: 20),
            title: const Text('调试界面', style: TextStyle(fontSize: 14)),
            subtitle: const Text('日志 / 能力表 / 命令 / 序列号（调试 Tab 可在其中开关）',
                style: TextStyle(fontSize: 11)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const DebugPage()),
            ),
          ),
        ],
      ),
    );
  }
}
