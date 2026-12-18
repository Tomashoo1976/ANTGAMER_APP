import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/cloud_api.dart';
import '../../core/param_state.dart';
import '../../core/params.dart';
import '../../core/pc_profile.dart';
import '../../core/profile_store.dart';
import '../../core/protocol.dart';
import '../share_page.dart';
import '../theme.dart';
import '../widgets/cloud_login.dart';
import '../widgets/param_panel.dart';

typedef _CloudItem = ({String title, String sub, Map<String, dynamic> profile});

/// 首页：选择模式（只有 玩家模式1/2/3）+ 参数设置 + 保存/导入/上传/下载
class HomeTab extends StatefulWidget {
  const HomeTab({super.key});

  @override
  State<HomeTab> createState() => _HomeTabState();
}

class _HomeTabState extends State<HomeTab> {
  final ParamState _st = ParamState.i;
  static const List<int> _customModes = [0x12, 0x13, 0x14]; // 玩家模式1/2/3

  List<int> get _modes {
    final supported = _st.colorModeOptions;
    if (supported.isEmpty) return _customModes;
    return _customModes.where(supported.contains).toList();
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<String?> _askText({
    required String title,
    String hint = '',
    String initial = '',
  }) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: const TextStyle(fontSize: 13),
          decoration: InputDecoration(hintText: hint, isDense: true),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('确定')),
        ],
      ),
    );
  }

  Future<DdcProfile?> _pickProfile(List<DdcProfile> list, String title) {
    return showModalBottomSheet<DdcProfile>(
      context: context,
      backgroundColor: kPanel,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(title,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final p in list)
                    ListTile(
                      dense: true,
                      title: Text(p.name, style: const TextStyle(fontSize: 13)),
                      subtitle: Text('${p.values.length} 项',
                          style: const TextStyle(fontSize: 10.5, color: kDim)),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: () => Navigator.pop(ctx, p),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 保存到手机本地文件 ----------
  Future<void> _saveLocal() async {
    if (!_st.hasData) {
      _snack('请先同步读取显示器参数');
      return;
    }
    final name = await _askText(title: '保存到手机', hint: '配置名称');
    if (name == null || name.trim().isEmpty) return;
    final list = await ProfileStore.load();
    list.add(DdcProfile(name: name.trim(), values: Map<int, int>.from(_st.values)));
    await ProfileStore.save(list);
    _snack('已保存到手机本地文件（共 ${list.length} 套）');
  }

  // ---------- 导入手机本地文件 ----------
  Future<void> _importLocal() async {
    final list = await ProfileStore.load();
    if (list.isEmpty) {
      _snack('手机本地还没有保存过配置');
      return;
    }
    final p = await _pickProfile(list, '导入本地配置（点击应用到显示器）');
    if (p == null) return;
    await _st.applyProfile(Map<int, int>.from(p.values), p.name);
    _snack(_st.status);
  }

  // ================= 云端（OSDC 平台，需要手机号短信登录） =================

  String _modelName() => _st.model.isEmpty ? 'M10 Ultra' : _st.model;

  String _defaultName() {
    final sm = _st.values[0x26];
    if (sm == null) return '玩家模式1';
    return defByVcp(0x26)?.label(sm) ?? '玩家模式1';
  }

  Future<String> _readFullSn() async {
    final ack = await _st.ble.sendAndWait(
      DdcCmd.text('SN'),
      (a) => a.type == DdcCmd.typeGet && a.vcp == 0x56,
      timeout: const Duration(seconds: 2),
    );
    if (ack != null && ack.ok && ack.data.isNotEmpty) {
      final s = String.fromCharCodes(
              ack.data.where((c) => c >= 0x20 && c < 0x7F))
          .trim();
      if (s.isNotEmpty) return s;
    }
    return '';
  }

  Future<Map<String, String>?> _ensureSession(String sn) async {
    final token = await ProfileStore.loadCloudToken();
    if (token.isNotEmpty) {
      return {
        'token': token,
        'account': await ProfileStore.loadCloudAccount(),
        'phone': await ProfileStore.loadCloudPhone(),
      };
    }
    if (!mounted) return null;
    final data = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => CloudLoginDialog(sn: sn),
    );
    if (data == null) return null;
    final token2 = (data['token'] ?? '').toString();
    final account = (data['loginName'] ?? data['phone'] ?? '').toString();
    final phone = (data['phone'] ?? '').toString();
    if (token2.isEmpty) return null;
    await ProfileStore.saveCloudSession(token: token2, account: account, phone: phone);
    return {'token': token2, 'account': account, 'phone': phone};
  }

  // ---------- 上传到云端 ----------
  Future<void> _upload() async {
    if (!_st.hasData) {
      _snack('请先同步读取显示器参数');
      return;
    }
    final sn = await _readFullSn();
    if (sn.isEmpty) {
      _snack('读取显示器 SN 失败');
      return;
    }
    final session = await _ensureSession(sn);
    if (session == null) return;
    final name = await _askText(title: '上传到云端', hint: '配置名称', initial: _defaultName());
    if (name == null || name.trim().isEmpty) return;
    _snack('正在读取参数并生成配置…');
    final model = _modelName();
    final profile = await PcProfile.build(st: _st, ble: _st.ble, name: name.trim(), model: model);
    final profileText = const JsonEncoder.withIndent('  ').convert(profile);
    final scenarioMode = _st.values[0x26] ?? 0x12;
    final userMode = {0x12: 1, 0x13: 2, 0x14: 3}[scenarioMode] ?? 1;
    final sceneLabel = defByVcp(0x26)?.label(scenarioMode) ?? '玩家模式1';
    final body = <String, dynamic>{
      'sn': sn,
      'uaccount': session['account'] ?? '',
      'type': 1,
      'userMode': userMode,
      'monitor': 'ANTGAMER',
      'monitorType': model,
      'gpu': '',
      'gpuType': '',
      'os': '',
      'scene': sceneLabel,
      'profile': profileText,
      'functions': <Map<String, dynamic>>[],
      'ports': <Map<String, dynamic>>[],
      'softwares': <Map<String, dynamic>>[],
    };
    try {
      await CloudApi.saveConfig(token: session['token']!, body: body);
      _snack('已上传到云端：${name.trim()}');
    } catch (e) {
      if (e is CloudException && e.code == 401) {
        await ProfileStore.clearCloudSession();
        _snack('登录已失效，请重新登录后上传');
      } else {
        _snack('上传失败：$e');
      }
    }
  }

  Future<Map<String, dynamic>?> _pickCloudProfile(List<_CloudItem> items) {
    return showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: kPanel,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text('云端配置（点击应用到显示器）',
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final it in items)
                    ListTile(
                      dense: true,
                      title: Text(it.title, style: const TextStyle(fontSize: 13)),
                      subtitle: Text(it.sub,
                          style: const TextStyle(fontSize: 10.5, color: kDim)),
                      trailing: const Icon(Icons.chevron_right, size: 18),
                      onTap: () => Navigator.pop(ctx, it.profile),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------- 下载云端参数文件并应用 ----------
  Future<void> _download() async {
    final sn = await _readFullSn();
    if (sn.isEmpty) {
      _snack('读取显示器 SN 失败');
      return;
    }
    final session = await _ensureSession(sn);
    if (session == null) return;
    List<Map<String, dynamic>> rows;
    try {
      rows = await CloudApi.queryConfigs(
          token: session['token']!, sn: sn, uaccount: session['account'] ?? '');
    } catch (e) {
      if (e is CloudException && e.code == 401) {
        await ProfileStore.clearCloudSession();
        _snack('登录已失效，请重新登录后下载');
      } else {
        _snack('下载失败：$e');
      }
      return;
    }
    final items = <_CloudItem>[];
    for (final r in rows) {
      final raw = r['profile'];
      if (raw is! String || raw.trim().isEmpty) continue;
      try {
        final j = jsonDecode(raw);
        if (j is! Map) continue;
        final p = Map<String, dynamic>.from(j);
        final title = (p['name'] ?? '未命名').toString();
        final scene = PcProfile.sceneOf(p);
        final um = r['userMode'];
        final ct = r['createTime'] ?? '';
        items.add((title: title, sub: '$scene · userMode=$um · $ct', profile: p));
      } catch (_) {}
    }
    if (items.isEmpty) {
      _snack('云端没有可用配置');
      return;
    }
    if (!mounted) return;
    final sel = await _pickCloudProfile(items);
    if (sel == null) return;
    _snack('正在应用到显示器…');
    final res = await PcProfile.apply(profile: sel, st: _st, ble: _st.ble);
    await _st.sync();
    _snack('已应用：写入 ${res.ok} 项，失败 ${res.fail}，跳过 ${res.skipped}');
  }

  Future<void> _openShare() async {
    final sn = await _readFullSn();
    if (sn.isEmpty) {
      _snack('读取显示器 SN 失败');
      return;
    }
    final session = await _ensureSession(sn);
    if (session == null || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SharePage(
        token: session['token']!,
        account: session['account'] ?? '',
        sn: sn,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([_st, DdcBle.i]),
      builder: (context, _) {
        final cur = _st.values[0x26];
        final modes = _modes;
        return Stack(
          children: [
            ListView(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 24),
          children: [
            Row(
              children: [
                const Text('选择模式',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const Spacer(),
                IconButton(
                  tooltip: '同步读取',
                  icon: const Icon(Icons.sync, size: 20),
                  onPressed: _st.busy ? null : () => _st.sync(),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (modes.isEmpty)
              const Text('显示器不支持玩家模式',
                  style: TextStyle(fontSize: 11.5, color: kDim))
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in modes)
                    _modeButton(defByVcp(0x26)!, v, v == cur,
                        _st.busy ? null : () => _st.switchMode(v)),
                ],
              ),
            const SizedBox(height: 14),
            if (_st.values.isNotEmpty) ...[
              ParamPanel(st: _st, title: '画质', vcps: kQualityVcps),
              ParamPanel(st: _st, title: '颜色', vcps: kColorVcps),
            ],
            if (_st.status.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(_st.status,
                    style: const TextStyle(fontSize: 11, color: kDim)),
              ),
            const SizedBox(height: 14),
            _actionRow(),
            const SizedBox(height: 8),
            _actionButton('共享配置（共享广场 / 我的分享 / 发布）', Icons.public, _openShare),
          ],
        ),
            if (_st.busy)
              Positioned.fill(
                child: IgnorePointer(
                  child: Container(
                    color: Colors.black.withOpacity(0.35),
                    alignment: Alignment.center,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const SizedBox(
                          width: 30,
                          height: 30,
                          child: CircularProgressIndicator(strokeWidth: 3, color: kBrand),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '数据加载中...',
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// 保存 / 导入 / 上传 / 下载 横排
  Widget _actionRow() {
    return Row(
      children: [
        Expanded(child: _miniAction('保存', Icons.save_outlined, _saveLocal)),
        const SizedBox(width: 8),
        Expanded(child: _miniAction('导入', Icons.file_open_outlined, _importLocal)),
        const SizedBox(width: 8),
        Expanded(child: _miniAction('上传', Icons.cloud_upload_outlined, _upload)),
        const SizedBox(width: 8),
        Expanded(child: _miniAction('下载', Icons.cloud_download_outlined, _download)),
      ],
    );
  }

  Widget _miniAction(String label, IconData icon, VoidCallback? onTap) {
    return SizedBox(
      height: 50,
      child: OutlinedButton(
        onPressed: _st.busy ? null : onTap,
        style: OutlinedButton.styleFrom(
          foregroundColor: kText,
          side: const BorderSide(color: kLine),
          padding: const EdgeInsets.symmetric(horizontal: 2),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16),
            const SizedBox(height: 2),
            Text(label,
                style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _modeButton(ParamDef d, int v, bool selected, VoidCallback? onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? kBrand : kPanel,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? kBrand : kLine),
        ),
        child: Text(
          d.label(v),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: selected ? Colors.black : kText,
          ),
        ),
      ),
    );
  }

  Widget _actionButton(String label, IconData icon, VoidCallback? onTap) {
    return SizedBox(
      width: double.infinity,
      height: 44,
      child: OutlinedButton.icon(
        onPressed: _st.busy ? null : onTap,
        icon: Icon(icon, size: 18),
        label: Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        style: OutlinedButton.styleFrom(
          foregroundColor: kText,
          side: const BorderSide(color: kLine),
        ),
      ),
    );
  }
}
