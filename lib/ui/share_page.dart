// 共享配置（云端配置广场）：查询/应用/点赞/保存本地；我的分享（改名/删除）；发布共享
import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/ble.dart';
import '../core/cloud_api.dart';
import '../core/param_state.dart';
import '../core/params.dart';
import '../core/pc_profile.dart';
import '../core/profile_store.dart';
import 'theme.dart';

class SharePage extends StatefulWidget {
  final String token;
  final String account;
  final String sn;
  const SharePage({
    super.key,
    required this.token,
    required this.account,
    required this.sn,
  });

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  int _tab = 0;

  List<String> _categories = const ['FPS', 'MOBA', 'HDR', '办公'];
  List<String> _games = const ['CS2', 'LOL', 'Valorant'];
  List<String> _scenes = const ['竞技', '娱乐', '办公'];
  List<String> _orders = const ['综合评分', '官方推荐', '热门', '下载量'];
  List<String> _scopes = const ['公开', '仅好友', '自己'];

  String _category = '';
  String _game = '';
  String _scene = '';
  String _order = '综合评分';

  final List<Map<String, dynamic>> _items = [];
  bool _loading = false;
  int _page = 0;

  // 发布表单
  final _fName = TextEditingController();
  final _fAuthor = TextEditingController();
  final _fGame = TextEditingController();
  final _fDesc = TextEditingController();
  String _pCategory = '办公';
  String _pScene = '办公';
  String _pScope = '公开';

  @override
  void initState() {
    super.initState();
    _loadOptions();
    _load(reset: true);
  }

  @override
  void dispose() {
    _fName.dispose();
    _fAuthor.dispose();
    _fGame.dispose();
    _fDesc.dispose();
    super.dispose();
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _loadOptions() async {
    try {
      final c = await CloudApi.mconfig('mconfig_category', token: widget.token);
      final g = await CloudApi.mconfig('mconfig_game', token: widget.token);
      final s = await CloudApi.mconfig('mconfig_scene', token: widget.token);
      final sc = await CloudApi.mconfig('mconfig_share_scope', token: widget.token);
      final o = await CloudApi.mconfig('mconfig_orderBy', token: widget.token);
      if (!mounted) return;
      setState(() {
        if (c.isNotEmpty) _categories = c;
        if (g.isNotEmpty) _games = g;
        if (s.isNotEmpty) _scenes = s;
        if (sc.isNotEmpty) _scopes = sc;
        if (o.isNotEmpty) _orders = o;
        if (!_scopes.contains(_pScope)) _pScope = _scopes.first;
        if (!_categories.contains(_pCategory)) _pCategory = _categories.first;
        if (!_scenes.contains(_pScene)) _pScene = _scenes.first;
      });
    } catch (_) {}
  }

  Future<void> _load({required bool reset}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      if (reset) {
        _items.clear();
        _page = 0;
      }
    });
    try {
      final list = await CloudApi.shareList(
        token: widget.token,
        self: _tab == 1,
        category: _category,
        game: _game,
        scene: _scene,
        orderBy: _order,
        index: _page + 1,
        size: 20,
      );
      if (!mounted) return;
      setState(() {
        _items.addAll(list);
        _page += 1;
      });
    } catch (e) {
      _snack('查询失败：$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _applyRecord(Map<String, dynamic> r) async {
    final id = (r['id'] ?? '').toString();
    final confStr = (r['conf'] ?? '').toString();
    Map<String, dynamic> prof;
    try {
      final j = jsonDecode(confStr);
      if (j is! Map) {
        _snack('配置格式不对');
        return;
      }
      prof = Map<String, dynamic>.from(j);
      if (!prof.containsKey('sceneSettings') &&
          !prof.containsKey('scenarioMode') &&
          prof.containsKey('brightness')) {
        prof = {'sceneSettings': prof};
      }
    } catch (e) {
      _snack('解析配置失败：$e');
      return;
    }
    if (ParamState.i.busy) {
      _snack('正在操作中，请稍候');
      return;
    }
    _snack('正在应用共享配置…');
    final res =
        await PcProfile.apply(profile: prof, st: ParamState.i, ble: ParamState.i.ble);
    await ParamState.i.sync();
    try {
      await CloudApi.shareDownload(token: widget.token, id: id);
      await CloudApi.shareUse(token: widget.token, id: id);
    } catch (_) {}
    _snack('已应用：写入 ${res.ok} 项，失败 ${res.fail}，跳过 ${res.skipped}');
  }

  Future<void> _likeRecord(Map<String, dynamic> r) async {
    final id = (r['id'] ?? '').toString();
    try {
      await CloudApi.shareLike(token: widget.token, id: id);
      _snack('已点赞');
      await _load(reset: true);
    } catch (e) {
      _snack('点赞失败：$e');
    }
  }

  Future<void> _saveLocalRecord(Map<String, dynamic> r) async {
    final confStr = (r['conf'] ?? '').toString();
    final name = (r['name'] ?? '共享配置').toString();
    try {
      final j = jsonDecode(confStr);
      if (j is! Map) {
        _snack('配置格式不对');
        return;
      }
      final prof = Map<String, dynamic>.from(j);
      final scene = prof['sceneSettings'] is Map
          ? Map<String, dynamic>.from(prof['sceneSettings'] as Map)
          : prof;
      final vals = <int, int>{};
      for (final e in PcProfile.sceneVcps.entries) {
        final raw = scene[e.key];
        if (raw is! num) continue;
        var v = raw.toInt();
        // 0x98 在 JSON 里是带符号值（本地 DdcProfile 存 DdcProfile.value 原样带符号）
        vals[e.value] = v;
      }
      if (prof['scenarioMode'] is num) {
        vals[0x26] = (prof['scenarioMode'] as num).toInt();
      }
      final list = await ProfileStore.load();
      list.add(DdcProfile(name: name, values: vals));
      await ProfileStore.save(list);
      _snack('已保存到手机本地（共 ${list.length} 套）');
    } catch (e) {
      _snack('保存失败：$e');
    }
  }

  Future<String?> _askText({required String title, String initial = ''}) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctrl, autofocus: true, style: const TextStyle(fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('确定')),
        ],
      ),
    );
  }

  Future<void> _renameRecord(Map<String, dynamic> r) async {
    final id = (r['id'] ?? '').toString();
    final name = await _askText(title: '修改配置名称', initial: (r['name'] ?? '').toString());
    if (name == null || name.trim().isEmpty) return;
    try {
      await CloudApi.shareUpdate(token: widget.token, id: id, name: name.trim());
      _snack('已修改');
      await _load(reset: true);
    } catch (e) {
      _snack('修改失败：$e');
    }
  }

  Future<void> _deleteRecord(Map<String, dynamic> r) async {
    final id = (r['id'] ?? '').toString();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除共享配置'),
        content: Text('确定删除「${r['name'] ?? ''}」吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await CloudApi.shareDelete(token: widget.token, id: id);
      _snack('已删除');
      await _load(reset: true);
    } catch (e) {
      _snack('删除失败：$e');
    }
  }

  Future<void> _publish() async {
    if (ParamState.i.busy) {
      _snack('正在操作中，请稍候');
      return;
    }
    if (!ParamState.i.hasData) {
      _snack('请先在首页同步读取显示器参数');
      return;
    }
    final name = _fName.text.trim();
    if (name.isEmpty) {
      _snack('请填写配置名称');
      return;
    }
    final model = ParamState.i.model.isEmpty ? 'M10 Ultra' : ParamState.i.model;
    _snack('正在生成配置…');
    final profile = await PcProfile.build(
        st: ParamState.i, ble: ParamState.i.ble, name: name, model: model);
    final conf = const JsonEncoder.withIndent('  ').convert(profile);
    final bytes = utf8.encode(conf);
    final share = <String, dynamic>{
      'sn': widget.sn,
      'deviceModel': model,
      'name': name,
      'conf': conf,
      'shareScope': _pScope,
      'scene': _pScene,
      'game': _fGame.text.trim(),
      'category': _pCategory,
      'description': _fDesc.text.trim(),
      'author': _fAuthor.text.trim().isEmpty ? widget.account : _fAuthor.text.trim(),
    };
    try {
      await CloudApi.shareSave(
          token: widget.token,
          monitorShare: share,
          fileBytes: bytes,
          fileName: '$name.json');
      _snack('已发布共享配置：$name');
      if (mounted) setState(() => _tab = 1);
      await _load(reset: true);
    } catch (e) {
      _snack('发布失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBg,
      appBar: AppBar(
        backgroundColor: kPanel,
        foregroundColor: const Color(0xFFE6E9EF),
        title: const Text('共享配置', style: TextStyle(fontSize: 15)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),
          child: Row(
            children: [
              for (final t in ['共享广场', '我的分享', '发布'])
                Expanded(
                  child: GestureDetector(
                    onTap: () {
                      final idx = ['共享广场', '我的分享', '发布'].indexOf(t);
                      setState(() => _tab = idx);
                      if (idx != 2) _load(reset: true);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                              color: _tab == ['共享广场', '我的分享', '发布'].indexOf(t)
                                  ? kBrand
                                  : Colors.transparent,
                              width: 2),
                        ),
                      ),
                      child: Text(
                        t,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: _tab == ['共享广场', '我的分享', '发布'].indexOf(t)
                                ? kBrand
                                : kText),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
      body: _tab == 2 ? _buildPublish() : _buildList(),
    );
  }

  Widget _dd(String value, List<String> opts, ValueChanged<String> onChanged) {
    final merged = ['', ...opts];
    final v = merged.contains(value) ? value : '';
    return Container(
      height: 34,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
          color: const Color(0xFF14181C),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: kLine)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: v,
          isDense: true,
          dropdownColor: kPanel2,
          style: const TextStyle(fontSize: 12, color: kText),
          items: [
            for (final o in merged)
              DropdownMenuItem(value: o, child: Text(o.isEmpty ? '全部' : o)),
          ],
          onChanged: (x) => onChanged(x ?? ''),
        ),
      ),
    );
  }

  Widget _buildList() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
          child: Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _dd(_category, _categories, (v) => setState(() => _category = v)),
              _dd(_game, _games, (v) => setState(() => _game = v)),
              _dd(_scene, _scenes, (v) => setState(() => _scene = v)),
              _dd(_order, _orders, (v) => setState(() => _order = v)),
              TextButton(
                onPressed: _loading ? null : () => _load(reset: true),
                child: const Text('查询', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        if (_loading && _items.isEmpty) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _items.isEmpty
              ? Center(
                  child: Text(_loading ? '正在加载…' : '暂无共享配置',
                      style: const TextStyle(fontSize: 12, color: kDim)))
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
                  itemCount: _items.length + 1,
                  itemBuilder: (ctx, i) {
                    if (i == _items.length) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Center(
                          child: TextButton(
                            onPressed: _loading ? null : () => _load(reset: false),
                            child: const Text('加载更多', style: TextStyle(fontSize: 12)),
                          ),
                        ),
                      );
                    }
                    return _recordTile(_items[i]);
                  },
                ),
        ),
      ],
    );
  }

  Widget _recordTile(Map<String, dynamic> r) {
    final meta = [
      if ((r['author'] ?? '').toString().isNotEmpty) '作者:${r['author']}',
      if ((r['deviceModel'] ?? '').toString().isNotEmpty) '${r['deviceModel']}',
      if ((r['scene'] ?? '').toString().isNotEmpty) '场景:${r['scene']}',
      if ((r['category'] ?? '').toString().isNotEmpty) '分类:${r['category']}',
      if ((r['game'] ?? '').toString().isNotEmpty) '游戏:${r['game']}',
    ].join(' · ');
    final desc = (r['description'] ?? '').toString();
    final dl = r['downloadCount'] ?? 0;
    final lk = r['likeCount'] ?? 0;
    final use = r['useCount'] ?? 0;
    final score = r['score'] ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 8, 6),
      decoration: BoxDecoration(
          color: kPanel,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: kLine)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text((r['name'] ?? '未命名').toString(),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w700, color: kText)),
              ),
              Text('评分 $score',
                  style: const TextStyle(fontSize: 10.5, color: kBrand)),
            ],
          ),
          if (meta.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(meta,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 10.5, color: kDim)),
            ),
          if (desc.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(desc,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: kText)),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text('下载 $dl · 点赞 $lk · 应用 $use',
                    style: const TextStyle(fontSize: 10.5, color: kDim)),
              ),
              TextButton(
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: () => _applyRecord(r),
                child: const Text('应用', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: () => _likeRecord(r),
                child: const Text('点赞', style: TextStyle(fontSize: 12)),
              ),
              TextButton(
                style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                onPressed: () => _saveLocalRecord(r),
                child: const Text('存本地', style: TextStyle(fontSize: 12)),
              ),
              if (_tab == 1) ...[
                TextButton(
                  style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => _renameRecord(r),
                  child: const Text('改名', style: TextStyle(fontSize: 12)),
                ),
                TextButton(
                  style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 28),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                  onPressed: () => _deleteRecord(r),
                  child: const Text('删除', style: TextStyle(fontSize: 12, color: kErr)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _field(TextEditingController ctrl, String label, {String? hint}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: ctrl,
        style: const TextStyle(fontSize: 13),
        decoration: InputDecoration(
          labelText: label,
          hintText: hint,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _buildPublish() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
      children: [
        _field(_fName, '配置名称'),
        _field(_fAuthor, '作者', hint: '留空则用登录账号'),
        const Text('配置分类',
            style: TextStyle(fontSize: 11.5, color: kDim)),
        const SizedBox(height: 4),
        DropdownButton<String>(
          value: _categories.contains(_pCategory) ? _pCategory : _categories.first,
          isExpanded: true,
          dropdownColor: kPanel2,
          style: const TextStyle(fontSize: 13, color: kText),
          items: [
            for (final c in _categories) DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: (v) => setState(() => _pCategory = v ?? _pCategory),
        ),
        const SizedBox(height: 8),
        const Text('适用场景', style: TextStyle(fontSize: 11.5, color: kDim)),
        const SizedBox(height: 4),
        DropdownButton<String>(
          value: _scenes.contains(_pScene) ? _pScene : _scenes.first,
          isExpanded: true,
          dropdownColor: kPanel2,
          style: const TextStyle(fontSize: 13, color: kText),
          items: [
            for (final c in _scenes) DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: (v) => setState(() => _pScene = v ?? _pScene),
        ),
        const SizedBox(height: 8),
        const Text('分享范围', style: TextStyle(fontSize: 11.5, color: kDim)),
        const SizedBox(height: 4),
        DropdownButton<String>(
          value: _scopes.contains(_pScope) ? _pScope : _scopes.first,
          isExpanded: true,
          dropdownColor: kPanel2,
          style: const TextStyle(fontSize: 13, color: kText),
          items: [
            for (final c in _scopes) DropdownMenuItem(value: c, child: Text(c)),
          ],
          onChanged: (v) => setState(() => _pScope = v ?? _pScope),
        ),
        const SizedBox(height: 10),
        _field(_fGame, '适用游戏', hint: '如 CS2,LOL'),
        _field(_fDesc, '配置简介'),
        const SizedBox(height: 6),
        FilledButton(
          style: FilledButton.styleFrom(
              backgroundColor: kBrand, foregroundColor: Colors.black, minimumSize: const Size(0, 42)),
          onPressed: _publish,
          child: const Text('发布当前参数到共享广场',
              style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}
