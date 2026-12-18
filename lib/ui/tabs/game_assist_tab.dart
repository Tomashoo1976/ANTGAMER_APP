import 'package:flutter/material.dart';

import '../../core/ble.dart';
import '../../core/param_state.dart';
import '../../core/protocol.dart';
import '../theme.dart';

/// 游戏辅助：显示设置 / 计时设置 / 准星设置 / 放大镜设置 / 氛围灯设置
/// 布局、VCP 码、选项标签都对齐 ANTGAMER Nest PC 端「游戏辅助」页
class GameAssistTab extends StatefulWidget {
  const GameAssistTab({super.key});

  @override
  State<GameAssistTab> createState() => _GameAssistTabState();
}

class _GameAssistTabState extends State<GameAssistTab> {
  final DdcBle _ble = DdcBle.i;
  final ParamState _ps = ParamState.i;

  final Map<int, int> _vals = {};
  bool _loading = false;
  int _sub = 0;

  static const _subs = ['显示设置', '计时设置', '准星设置', '放大镜设置', '氛围灯设置'];

  // ---- VCP 码（PC 端 VCPCommands）----
  static const int vRefresh = 0x32; // 实时刷新率
  static const int vRefreshPos = 0x33; // 位置
  static const int vRefreshH = 0x99; // 水平位置
  static const int vRefreshV = 0x9A; // 垂直位置
  static const int vFreeSync = 0xFD; // FreeSync 开关
  static const int vFreeSyncType = 0xFE; // FreeSync 类型标签
  static const int vMultiMode = 0xA1; // 多模显示模式
  static const int vAntiFlicker = 0x1F; // 蚂蚁破闪
  static const int vTacticalScope = 0x1B; // 战术目镜
  static const int vFpsCustom = 0xA2; // FPS Custom
  static const int vTimer = 0x34; // 计时器
  static const int vStopwatch = 0x35; // 秒表
  static const int vCross = 0x36; // 准星样式
  static const int vCrossPos = 0x37; // 准星位置
  static const int vCrossColor = 0x38; // 准星颜色
  static const int vScope = 0x3A; // 放大镜
  static const int vScopeSize = 0x3B; // 放大镜大小
  static const int vScopeScale = 0x3C; // 放大倍数
  static const int vScopePos = 0x95; // 放大镜位置
  static const int vAmbientMode = 0x89; // 氛围灯模式（9 = 关闭，即开/关）

  static const List<int> _allVcps = [
    vRefresh, vRefreshPos, vRefreshH, vRefreshV, vFreeSync, vFreeSyncType,
    vMultiMode, vAntiFlicker, vTacticalScope, vFpsCustom,
    vTimer, vStopwatch,
    vCross, vCrossPos, vCrossColor,
    vScope, vScopeSize, vScopeScale, vScopePos,
    vAmbientMode,
  ];

  // ---- 选项标签（PC 端枚举表）----
  static const Map<int, String> _pos4 = {1: '左上', 2: '右上', 3: '左下', 4: '右下'};
  static const Map<int, String> _multiMode = {
    1: '高清流畅(QHD)',
    2: '全能电竞(FHD)',
    3: '极速电竞(HD)',
    4: '超高清(UHD)',
  };
  static const Map<int, String> _timerMin = {
    1: '15min',
    2: '30min',
    3: '45min',
    4: '60min',
    5: '90min',
    6: '120min',
    7: '关闭',
  };
  static const Map<int, String> _timerMinOn = {
    1: '15min',
    2: '30min',
    3: '45min',
    4: '60min',
    5: '90min',
    6: '120min',
  };
  static const Map<int, String> _stopwatch = {
    1: '15s',
    2: '30s',
    3: '45s',
    4: '60s',
    5: '90s',
    6: '120s',
    7: '关闭',
  };
  static const Map<int, String> _stopwatchOn = {
    1: '15s',
    2: '30s',
    3: '45s',
    4: '60s',
    5: '90s',
    6: '120s',
  };
  static const Map<int, String> _crossColor = {
    9: '白',
    1: '红',
    2: '橙',
    3: '黄',
    4: '绿',
    5: '青',
    6: '蓝',
    7: '紫',
    8: '自动',
  };
  static const Map<int, String> _scopeSize = {1: '小', 2: '中', 3: '大'};
  static const Map<int, String> _scopeScale = {1: '1.5倍', 2: '2.0倍', 3: '4.0倍', 4: '8.0倍'};
  static const Map<int, String> _scopePos = {1: '自动', 2: '居中', 3: '左中', 4: '右中'};
  static const Map<int, String> _ambientMode = {
    1: '静态红',
    2: '静态绿',
    3: '静态蓝',
    4: '呼吸灯',
    5: '炫彩灯',
    6: '跑马灯',
    7: '光声同步',
    8: '光色同步',
    9: '关闭',
  };
  static const Map<int, String> _freesyncTypes = {
    1: 'FreeSync',
    2: 'FreeSync Premium',
    3: 'FreeSync Premium Pro',
    4: 'Adaptive-Sync',
    5: 'VRR',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _read());
  }

  bool _supported(int vcp) =>
      _ps.supportedVcps.isEmpty || _ps.supportedVcps.contains(vcp);

  Future<void> _read() async {
    if (_loading) return;
    setState(() => _loading = true);
    if (!_ble.isConnected) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (_ps.supportedVcps.isEmpty) await _ps.sync();
    final got = <int, int>{};
    for (final v in _allVcps) {
      if (_ps.supportedVcps.isNotEmpty && !_ps.supportedVcps.contains(v)) continue;
      final ack = await _ble.sendAndWait(
        DdcCmd.getVcp(v),
        (a) => a.type == DdcCmd.typeGet && a.vcp == v,
        timeout: const Duration(seconds: 1),
      );
      if (ack != null && ack.ok && ack.value != null) got[v] = ack.value!;
    }
    if (!mounted) return;
    setState(() {
      _vals
        ..clear()
        ..addAll(got);
      _loading = false;
    });
  }

  void _snack(String s) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> _set(int vcp, int v) async {
    final ok = await _ble.setVcpAck(vcp, v);
    if (!ok) {
      _snack('写入失败（VCP 0x${vcp.toRadixString(16).toUpperCase()}）');
      return;
    }
    if (mounted) setState(() => _vals[vcp] = v);
  }

  List<Widget> _controlsFor(int sub) {
    switch (sub) {
      case 0:
        return [
          _switchRow(vRefresh, '实时刷新率'),
          if (_vals[vRefresh] == 1) _chipsRow(vRefreshPos, '位置', _pos4),
          _sliderRow(vRefreshH, '水平位置'),
          _sliderRow(vRefreshV, '垂直位置'),
          const Divider(color: kLine, height: 20),
          _switchRow(vFreeSync, _freeSyncLabel()),
          _dropRow(vMultiMode, '多模显示模式', _multiMode),
          const Divider(color: kLine, height: 20),
          _switchRow(vAntiFlicker, '蚂蚁破闪'),
          _switchRow(vTacticalScope, '战术目镜'),
          _switchRow(vFpsCustom, 'FPS Custom'),
        ];
      case 1:
        final onT = _vals[vTimer] != null && _vals[vTimer] != 7;
        final onS = _vals[vStopwatch] != null && _vals[vStopwatch] != 7;
        return [
          _switchRow(vTimer, '计时器', onValue: 1, offValue: 7),
          _dropRow(vTimer, '时间设置', _timerMinOn, enabled: onT),
          const Divider(color: kLine, height: 24),
          _switchRow(vStopwatch, '秒表', onValue: 1, offValue: 7),
          _dropRow(vStopwatch, '时间设置', _stopwatchOn, enabled: onS),
        ];
      case 2:
        final on = _vals[vCross] != null && _vals[vCross] != 5;
        return [
          _switchRow(vCross, '开/关', onValue: 1, offValue: 5),
          _crossStyleTiles('图标选择', enabled: on),
          _dropRow(vCrossColor, '颜色选择', _crossColor, enabled: on),
          _crossPad('设置准星位置', enabled: on),
        ];
      case 3:
        final on = _vals[vScope] == 2;
        return [
          _switchRow(vScope, '开/关', onValue: 2, offValue: 1),
          _dropRow(vScopeSize, '放大镜大小', _scopeSize, enabled: on),
          _dropRow(vScopeScale, '放大倍数', _scopeScale, enabled: on),
          _dropRow(vScopePos, '放大镜位置', _scopePos, enabled: on),
        ];
      default:
        final v = _vals[vAmbientMode];
        final on = v != null && v != 9;
        return [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Text('开/关',
                      style: TextStyle(
                          fontSize: 13,
                          color: _supported(vAmbientMode) ? kText : kDim)),
                ),
                _pillSwitch(
                  on: on,
                  enabled: _supported(vAmbientMode) && v != null,
                  onTap: (_supported(vAmbientMode) && v != null)
                      ? () => _set(vAmbientMode, on ? 9 : 1)
                      : null,
                ),
              ],
            ),
          ),
          const Divider(color: kLine, height: 20),
          _ambientTiles(enabled: on),
        ];
    }
  }

  String _freeSyncLabel() {
    final t = _vals[vFreeSyncType];
    if (t != null && _freesyncTypes.containsKey(t)) return _freesyncTypes[t]!;
    return 'FreeSync Premium';
  }

  /// PC 风格开关：胶囊形，ON 绿框 + 亮点 / OFF 灰框
  Widget _pillSwitch({required bool on, required bool enabled, VoidCallback? onTap}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 68,
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 9),
        decoration: BoxDecoration(
          color: on ? kBrand.withOpacity(0.15) : const Color(0xFF12151A),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
              color: on ? kBrand : (enabled ? kLine : kLine.withOpacity(0.45))),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(on ? 'ON' : 'OFF',
                style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: on ? kBrand : (enabled ? kDim : kDim.withOpacity(0.4)))),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: on ? kBrand : (enabled ? kDim : kDim.withOpacity(0.4)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _switchRow(int vcp, String title, {int onValue = 1, int offValue = 2}) {
    final ok = _supported(vcp);
    final v = _vals[vcp];
    final on = v != null && v != offValue;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(title,
                style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
          ),
          _pillSwitch(
            on: on,
            enabled: ok && v != null,
            onTap: (!ok || v == null) ? null : () => _set(vcp, on ? offValue : onValue),
          ),
        ],
      ),
    );
  }

  Widget _dropRow(int vcp, String title, Map<int, String> opts, {bool enabled = true}) {
    final ok = _supported(vcp) && enabled;
    final v = _vals[vcp];
    final valid = ok && v != null && opts.containsKey(v);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(
            child: Text(title,
                style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
          ),
          SizedBox(
            width: 168,
            child: DropdownButton<int>(
              value: valid ? v : null,
              isExpanded: true,
              isDense: true,
              underline: const SizedBox.shrink(),
              dropdownColor: kPanel2,
              style: TextStyle(fontSize: 13, color: ok ? Colors.white : kDim),
              hint: Text('请选择',
                  style: TextStyle(fontSize: 13, color: ok ? kDim : Colors.white24)),
              items: [
                for (final e in opts.entries)
                  DropdownMenuItem(
                      value: e.key,
                      child: Text(e.value, style: const TextStyle(fontSize: 13))),
              ],
              onChanged: (!ok || v == null)
                  ? null
                  : (x) {
                      if (x != null) _set(vcp, x);
                    },
            ),
          ),
        ],
      ),
    );
  }

  Widget _chipsRow(int vcp, String title, Map<int, String> opts) {
    final ok = _supported(vcp);
    final v = _vals[vcp];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(title,
              style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in opts.entries)
              ChoiceChip(
                label: Text(e.value, style: const TextStyle(fontSize: 12)),
                selected: v == e.key,
                selectedColor: kBrand.withOpacity(0.35),
                onSelected: (!ok || v == null) ? null : (_) => _set(vcp, e.key),
              ),
          ],
        ),
      ],
    );
  }

  Widget _sliderRow(int vcp, String title) {
    final ok = _supported(vcp);
    final v = _vals[vcp];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title,
                  style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
            ),
            Text(v == null ? '--' : '$v',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: ok ? kBrand : kDim)),
          ],
        ),
        Slider(
          value: (v ?? 0).clamp(0, 100).toDouble(),
          min: 0,
          max: 100,
          divisions: 100,
          activeColor: kBrand,
          onChanged:
              (!ok || v == null) ? null : (x) => setState(() => _vals[vcp] = x.round()),
          onChangeEnd: (!ok || v == null) ? null : (x) => _set(vcp, x.round()),
        ),
      ],
    );
  }

  /// 准星图标选择：4 个样式方块（0x36 = 1~4）
  Widget _crossStyleTiles(String title, {bool enabled = true}) {
    final ok = _supported(vCross) && enabled;
    final v = _vals[vCross];
    const icons = [
      Icons.crop_square,
      Icons.add,
      Icons.close,
      Icons.radio_button_unchecked,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(title,
              style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < icons.length; i++)
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: GestureDetector(
                  onTap: ok ? () => _set(vCross, i + 1) : null,
                  child: Container(
                    width: 70,
                    height: 56,
                    decoration: BoxDecoration(
                      color: kPanel,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: v == i + 1 ? kBrand : kLine,
                          width: v == i + 1 ? 1.5 : 1),
                    ),
                    child: Icon(icons[i],
                        size: 22, color: ok ? (v == i + 1 ? kBrand : kText) : kDim),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// 准星位置方向键（0x37：0 复位 / 1 上 / 2 下 / 3 左 / 4 右）
  Widget _crossPad(String title, {bool enabled = true}) {
    final ok = _supported(vCrossPos) && enabled;
    Widget btn(IconData icon, int v) => IconButton(
          onPressed: ok ? () => _set(vCrossPos, v) : null,
          color: kBrand,
          disabledColor: Colors.white24,
          icon: Icon(icon, size: 24),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(title,
              style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
        ),
        const SizedBox(height: 4),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              btn(Icons.keyboard_arrow_up, 1),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  btn(Icons.keyboard_arrow_left, 3),
                  IconButton(
                    tooltip: '复位',
                    onPressed: ok ? () => _set(vCrossPos, 0) : null,
                    color: kText,
                    disabledColor: Colors.white24,
                    icon: const Icon(Icons.adjust, size: 20),
                  ),
                  btn(Icons.keyboard_arrow_right, 4),
                ],
              ),
              btn(Icons.keyboard_arrow_down, 2),
            ],
          ),
        ),
      ],
    );
  }

  /// 氛围灯模式色块（0x89：1~6），4 个一行、选中绿框
  Widget _ambientTiles({bool enabled = true}) {
    final ok = _supported(vAmbientMode) && enabled;
    final v = _vals[vAmbientMode];
    const modes = [1, 2, 3, 4, 5, 6];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 10),
          child: Text('模式选择',
              style: TextStyle(fontSize: 13, color: ok ? kText : kDim)),
        ),
        LayoutBuilder(builder: (context, c) {
          const gap = 8.0;
          final w = (c.maxWidth - gap * 3) / 4;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final m in modes)
                GestureDetector(
                  onTap: ok ? () => _set(vAmbientMode, m) : null,
                  child: Container(
                    width: w,
                    height: w,
                    decoration: BoxDecoration(
                      color: const Color(0xFF12161B),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                          color: v == m ? kBrand : kLine,
                          width: v == m ? 1.5 : 1),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Opacity(
                          opacity: ok ? 1 : 0.35,
                          child: _ambientSwatch(m),
                        ),
                        const SizedBox(height: 10),
                        Text(_ambientMode[m] ?? '',
                            style: TextStyle(
                                fontSize: 11, color: ok ? kText : kDim)),
                      ],
                    ),
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }

  Widget _ambientSwatch(int m) {
    switch (m) {
      case 1:
        return Container(width: 36, height: 16, color: const Color(0xFFFF1A1A));
      case 2:
        return Container(width: 36, height: 16, color: const Color(0xFF2BFF3A));
      case 3:
        return Container(width: 36, height: 16, color: const Color(0xFF2F6BFF));
      case 4:
        return Container(
          width: 36,
          height: 16,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFFFFF7D6), Color(0xFFE9E0C2)]),
          ),
        );
      case 5:
        return Container(
          width: 36,
          height: 16,
          decoration: const BoxDecoration(
            gradient: LinearGradient(colors: [Color(0xFFFFC400), Color(0xFFFF7A00)]),
          ),
        );
      default:
        return Container(
          width: 36,
          height: 16,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
                colors: [Color(0xFF8A3CFF), Color(0xFF33B6FF), Color(0xFF4DFF6A)]),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _ps,
      builder: (context, _) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 2),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < _subs.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(_subs[i],
                                    style: const TextStyle(fontSize: 12)),
                                selected: _sub == i,
                                selectedColor: kBrand.withOpacity(0.35),
                                onSelected: (_) => setState(() => _sub = i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '读取',
                    icon: const Icon(Icons.sync, size: 18),
                    onPressed: _loading ? null : _read,
                  ),
                ],
              ),
            ),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
                children: _controlsFor(_sub),
              ),
            ),
          ],
        );
      },
    );
  }
}
