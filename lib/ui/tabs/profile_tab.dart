import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/params.dart';
import '../../core/profile_store.dart';
import '../widgets/common.dart';

/// 参数配置：同步读取当前显示器参数 / 保存到手机 / 导入显示器 / 职业玩家参数
class ProfileTab extends StatefulWidget {
  const ProfileTab({super.key});

  @override
  State<ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<ProfileTab> {
  final DdcBle _ble = DdcBle.i;
  final Map<int, int> _values = {};
  final List<DdcProfile> _profiles = [];
  final List<DdcProfile> _proProfiles = [];
  final TextEditingController _urlCtrl = TextEditingController();

  bool _busy = false;
  bool _fetchingPro = false;
  String _status = '';
  DateTime? _syncedAt;

  @override
  void initState() {
    super.initState();
    _loadLocal();
    _loadSettings();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_ble.isConnected && _values.isEmpty) _sync();
    });
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLocal() async {
    final list = await ProfileStore.load();
    if (!mounted) return;
    setState(() {
      _profiles
        ..clear()
        ..addAll(list);
    });
  }

  Future<void> _loadSettings() async {
    final url = await ProfileStore.loadApiUrl();
    if (!mounted) return;
    _urlCtrl.text = url;
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  // ---------- 同步读取 ----------
  Future<void> _sync() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = '正在读取显示器参数…';
    });
    final data = await _ble.syncScene();
    if (!mounted) return;
    if (data == null) {
      setState(() {
        _busy = false;
        _status = '同步失败（未连接或读取超时）';
      });
      return;
    }
    final vals = sceneToValues(data);
    setState(() {
      _values
        ..clear()
        ..addAll(vals);
      _syncedAt = DateTime.now();
      _busy = false;
      _status = '已同步 ${_syncedAt!.toString().substring(11, 19)} · ${vals.length} 项';
    });
  }

  // ---------- 逐项写入 ----------
  Future<void> _apply(Map<int, int> vals, String label) async {
    if (_busy) return;
    if (!_ble.isConnected) {
      _snack('未连接，无法写入');
      return;
    }
    setState(() {
      _busy = true;
      _status = '读取显示器当前值…';
    });

    // 先读显示器当前值，逐项比较：只有数值变化的项才写入 SOC
    final curData = await _ble.syncScene();
    if (curData == null) {
      if (mounted) {
        setState(() {
          _busy = false;
          _status = '读取当前值失败，未写入';
        });
      }
      _snack('读取当前值失败，未写入');
      return;
    }
    final cur = sceneToValues(curData);

    final entries = <(ParamDef, int)>[];
    int unchanged = 0;
    for (final d in kParamDefs) {
      final v = vals[d.vcp];
      if (v == null) continue;
      if (cur[d.vcp] == v) {
        unchanged++;
      } else {
        entries.add((d, v));
      }
    }

    if (entries.isEmpty) {
      if (mounted) {
        setState(() {
          _values
            ..clear()
            ..addAll(cur);
          _syncedAt = DateTime.now();
          _busy = false;
          _status = '$label：全部相同（$unchanged 项），未写入';
        });
      }
      _snack('$label：参数没有变化，未写入');
      return;
    }

    if (mounted) {
      setState(() => _status = '正在写入 $label：0/${entries.length}（跳过 $unchanged 项）');
    }

    int ok = 0, fail = 0;
    for (var i = 0; i < entries.length; i++) {
      final (d, v) = entries[i];
      final r = await _ble.setVcpAck(d.vcp, v);
      if (r) {
        ok++;
      } else {
        fail++;
      }
      if (mounted) {
        setState(() => _status = '正在写入 $label：${i + 1}/${entries.length}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    // 回读校验
    final data = await _ble.syncScene();
    int mismatch = 0;
    if (data != null) {
      final now = sceneToValues(data);
      for (final (d, v) in entries) {
        if (now[d.vcp] != v) mismatch++;
      }
      if (mounted) {
        setState(() {
          _values
            ..clear()
            ..addAll(now);
          _syncedAt = DateTime.now();
        });
      }
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _status = '写入 $label 完成：变化 ${entries.length} 项（成功 $ok / 失败 $fail / 跳过 $unchanged）'
            '${data == null ? '' : '，回读不一致 $mismatch'}';
      });
    }
    _snack('完成：变化 ${entries.length} 项，成功 $ok，失败 $fail，跳过 $unchanged'
        '${data == null ? '' : '，不一致 $mismatch'}');
  }

  // ---------- 保存到手机 ----------
  Future<void> _saveCurrent() async {
    if (_values.isEmpty) {
      _snack('请先同步读取显示器参数');
      return;
    }
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存参数到手机'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '给这套参数起个名字'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('保存')),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.isEmpty) return;
    final p = DdcProfile(name: name, source: 'user', values: Map.from(_values));
    setState(() => _profiles.insert(0, p));
    await ProfileStore.save(_profiles);
    _snack('已保存「$name」');
  }

  Future<void> _deleteProfile(DdcProfile p) async {
    setState(() => _profiles.removeWhere((e) => e.id == p.id));
    await ProfileStore.save(_profiles);
  }

  // ---------- 职业玩家参数（后台） ----------
  Future<void> _fetchPro() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) {
      _snack('请先填写后台地址');
      return;
    }
    await ProfileStore.saveApiUrl(url);
    setState(() {
      _fetchingPro = true;
      _status = '正在获取职业玩家参数…';
    });
    try {
      final list = await ProfileStore.fetchPro(url);
      if (!mounted) return;
      setState(() {
        _proProfiles
          ..clear()
          ..addAll(list);
        _fetchingPro = false;
        _status = '已获取 ${list.length} 套职业玩家参数';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _fetchingPro = false;
        _status = '获取失败：$e';
      });
    }
  }

  Future<void> _saveProToPhone(DdcProfile p) async {
    final copy = DdcProfile(
      name: p.name,
      source: 'pro',
      values: Map.from(p.values),
      author: p.author,
      game: p.game,
      model: p.model,
    );
    setState(() => _profiles.insert(0, copy));
    await ProfileStore.save(_profiles);
    _snack('已保存「${p.name}」到手机');
  }

  // ---------- 单项编辑 ----------
  void _setValue(int vcp, int v) {
    setState(() => _values[vcp] = v);
  }

  Widget _paramRow(ParamDef d, int value) {
    if (d.isEnum) {
      final opts = <int, String>{...d.options!};
      opts.putIfAbsent(value, () => '0x${value.toRadixString(16)}');
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text('${d.name}  ',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            ),
            DropdownButton<int>(
              value: value,
              isDense: true,
              underline: const SizedBox.shrink(),
              items: opts.entries
                  .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value, style: const TextStyle(fontSize: 13))))
                  .toList(),
              onChanged: _busy
                  ? null
                  : (v) {
                      if (v != null) _setValue(d.vcp, v);
                    },
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(d.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
            const Spacer(),
            Text('$value', style: const TextStyle(fontSize: 14, fontFamily: 'monospace', fontWeight: FontWeight.w700)),
          ],
        ),
        Slider(
          value: value.clamp(d.min, d.max).toDouble(),
          min: d.min.toDouble(),
          max: d.max.toDouble(),
          divisions: (d.max - d.min) <= 0 ? null : (d.max - d.min),
          onChanged: _busy ? null : (v) => _setValue(d.vcp, v.round()),
        ),
      ],
    );
  }

  Widget _profileCard(DdcProfile p, {required bool pro}) {
    final who = [p.author, p.game].where((e) => e != null && e.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                Text(
                  '${p.values.length} 项'
                  '${who.isNotEmpty ? ' · $who' : ''}'
                  ' · ${p.createdAt.month}/${p.createdAt.day}',
                  style: const TextStyle(fontSize: 10.5, color: Color(0xFF8A93A0)),
                ),
              ],
            ),
          ),
          MiniButton('导入', onTap: _busy ? null : () => _apply(p.values, p.name), filled: true),
          if (pro)
            IconButton(
              tooltip: '保存到手机',
              icon: const Icon(Icons.save_alt, size: 18),
              onPressed: _busy ? null : () => _saveProToPhone(p),
            )
          else
            IconButton(
              tooltip: '删除',
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: _busy ? null : () => _deleteProfile(p),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(10),
      children: [
        Section(
          title: '同步读取',
          hint: '读取显示器当前参数（场景块 25 字节 → 25 项参数）',
          actions: [
            MiniButton(_busy ? '处理中…' : '同步读取', filled: true, onTap: _busy ? null : _sync),
          ],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_status.isEmpty ? '尚未同步' : _status,
                  style: const TextStyle(fontSize: 12, color: Color(0xFFB8C0CC))),
              const SizedBox(height: 4),
              const Text(
                '· 同步只读；「写入显示器」才修改显示器',
                style: TextStyle(fontSize: 10.5, color: Color(0xFF8A93A0)),
              ),
            ],
          ),
        ),
        if (_values.isNotEmpty)
          Section(
            title: '当前参数',
            hint: '可拖动/选择后写入（仅数值变化的项才写入 SOC）',
            actions: [
              MiniButton('保存到手机', onTap: _busy ? null : _saveCurrent),
              MiniButton('写入显示器', filled: true, onTap: _busy ? null : () => _apply(Map.from(_values), '当前参数')),
            ],
            child: Column(
              children: [
                for (final d in kParamDefs)
                  if (_values.containsKey(d.vcp)) _paramRow(d, _values[d.vcp]!),
              ],
            ),
          ),
        Section(
          title: '我的配置（保存在手机）',
          hint: _profiles.isEmpty ? '还没有保存过配置' : '共 ${_profiles.length} 套',
          child: Column(
            children: _profiles.isEmpty
                ? [const Text('同步后点「保存到手机」即可建立自己的参数档案', style: TextStyle(fontSize: 11.5, color: Color(0xFF8A93A0)))]
                : [for (final p in _profiles) _profileCard(p, pro: false)],
          ),
        ),
        Section(
          title: '职业玩家参数（后台）',
          hint: '填写后台地址后获取，JSON：{"profiles":[{"name":..,"values":{..}}]}',
          child: Column(
            children: [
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
                  MiniButton(_fetchingPro ? '获取中…' : '获取', filled: true, onTap: _fetchingPro ? null : _fetchPro),
                ],
              ),
              if (_proProfiles.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('暂无数据', style: TextStyle(fontSize: 11.5, color: Color(0xFF8A93A0))),
                )
              else
                for (final p in _proProfiles) _profileCard(p, pro: true),
            ],
          ),
        ),
      ],
    );
  }
}
