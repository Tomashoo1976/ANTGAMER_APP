// 显示器可保存/写入的参数定义
//   vcp       : DDC/CI VCP 码（逐项 SET 用）
//   sceneIndex: 25 字节场景块（VCP 0x59）中的下标（同步读取用）
// 25 个场景字段全部收录。VCP 码按 M10 Ultra 的 CAPS / SOC 源码：
//   六轴 R/G/B/C/M/Y = 0xB3..0xB8 (Adj_CustomHue_*)；伽马 0x23；ULMB/DIC 0x1D；低蓝光 0x01。
// 不同机型若 VCP 码不同，改这张表即可（参数名/JSON 格式不变）。

class ParamDef {
  final int vcp;
  final String key;
  final String name;
  final int sceneIndex;
  final int min;
  final int max;
  final Map<int, String>? options;

  const ParamDef({
    required this.vcp,
    required this.key,
    required this.name,
    required this.sceneIndex,
    required this.min,
    required this.max,
    this.options,
  });

  bool get isEnum => options != null;

  String label(int v) {
    if (options != null) {
      final s = options![v];
      if (s != null) return s;
    }
    return '$v';
  }
}

const List<ParamDef> kParamDefs = [
  ParamDef(vcp: 0x10, key: 'brightness', name: '亮度', sceneIndex: 0, min: 0, max: 100),
  ParamDef(vcp: 0x12, key: 'contrast', name: '对比度', sceneIndex: 1, min: 0, max: 100),
  ParamDef(vcp: 0xB3, key: 'hueR', name: '六轴-红', sceneIndex: 2, min: 0, max: 100),
  ParamDef(vcp: 0xB4, key: 'hueG', name: '六轴-绿', sceneIndex: 3, min: 0, max: 100),
  ParamDef(vcp: 0xB5, key: 'hueB', name: '六轴-蓝', sceneIndex: 4, min: 0, max: 100),
  ParamDef(vcp: 0xB6, key: 'hueC', name: '六轴-青', sceneIndex: 5, min: 0, max: 100),
  ParamDef(vcp: 0xB7, key: 'hueM', name: '六轴-品红', sceneIndex: 6, min: 0, max: 100),
  ParamDef(vcp: 0xB8, key: 'hueY', name: '六轴-黄', sceneIndex: 7, min: 0, max: 100),
  ParamDef(vcp: 0x83, key: 'hue', name: '色相', sceneIndex: 8, min: 0, max: 100),
  ParamDef(vcp: 0x84, key: 'saturation', name: '色彩饱和度', sceneIndex: 9, min: 0, max: 100),
  ParamDef(
      vcp: 0x14,
      key: 'colorTemp',
      name: '色温',
      sceneIndex: 10,
      min: 0,
      max: 255,
      options: {0x0B: '标准', 0x08: '冷色', 0x05: '暖色', 0x0C: '用户'}),
  ParamDef(
      vcp: 0x23,
      key: 'gamma',
      name: 'Gamma',
      sceneIndex: 11,
      min: 0,
      max: 7,
      options: {1: 'Gamma1', 2: 'Gamma2', 3: 'Gamma1.8', 4: 'Gamma2.0', 5: 'Gamma2.2', 6: 'Gamma2.4', 7: 'Gamma2.6'}),
  ParamDef(vcp: 0x87, key: 'sharpness', name: '锐利度', sceneIndex: 12, min: 0, max: 10),
  ParamDef(
      vcp: 0x1C,
      key: 'od',
      name: 'OD响应时间',
      sceneIndex: 13,
      min: 1,
      max: 5,
      options: {1: '关闭', 2: '普通', 3: '快速', 4: '极速', 5: '自定义', 6: '高速'}),
  ParamDef(
      vcp: 0x1D,
      key: 'mprt',
      name: 'DIC',
      sceneIndex: 14,
      min: 1,
      max: 5,
      options: {1: '开启', 2: '关闭', 3: '一档', 4: '二挡', 5: '三挡'}),
  ParamDef(
      vcp: 0x01,
      key: 'lowBlue',
      name: '滤蓝光',
      sceneIndex: 15,
      min: 1,
      max: 5,
      options: {1: '关闭', 2: '1级', 3: '2级', 4: '3级', 5: '4级'}),
  ParamDef(vcp: 0x98, key: 'blackLevel', name: '暗场亮效', sceneIndex: 16, min: -10, max: 10),
  ParamDef(
      vcp: 0x26,
      key: 'colorMode',
      name: '色彩模式',
      sceneIndex: 17,
      min: 0,
      max: 255,
      options: {
        0x01: '标准模式',
        0x02: 'FPS模式',
        0x03: 'RPG模式',
        0x04: 'RCG模式',
        0x05: '电影模式',
        0x06: '护眼模式',
        0x07: '阅读模式',
        0x08: 'DCI-P3',
        0x09: 'sRGB',
        0x0A: 'Adobe RGB',
        0x0B: 'E-Book',
        0x0C: 'For Mac',
        0x0D: 'BT.2020',
        0x0E: 'ProPhoto RGB',
        0x0F: 'NTSC',
        0x10: 'DICOM',
        0x11: 'Display-P3',
        0x12: '玩家模式1',
        0x13: '玩家模式2',
        0x14: '玩家模式3',
        0x15: '黑白模式2.0',
        0x16: 'CAD/CAM模式',
        0x17: '暗房模式',
        0x18: '编程模式',
        0x19: 'Photography (P3-D65)',
        0x1A: 'Design & Print (P3-D50)',
        0x1B: 'Digital Cinema (P3-DCI)',
        0x1C: 'Digital Cinema (P3-D65)',
        0x1D: 'HDTV Video (BT.709-BT.1886)',
        0x1E: 'Rec.709',
        0x1F: 'HDR_PQ_DCI',
        0x21: 'HDR_PQ_BT2020',
        0x22: 'HDR_HLG_REC2100',
        0x23: 'HDR_Dolby_Vision',
        0x24: 'Internet & Web (sRGB)',
        0x25: 'HDR_HLG_DCI',
      }),
  ParamDef(
      vcp: 0x21,
      key: 'hdr',
      name: 'HDR',
      sceneIndex: 18,
      min: 0,
      max: 255,
      options: {0x01: '游戏模式', 0x02: '电影模式', 0x03: '开启', 0x04: '关闭', 0x05: '自动', 0x06: 'HDR400', 0x07: 'HDR600', 0x08: 'HDR1000', 0x09: 'HDR1400', 0x10: 'HDR_PQ DCI', 0x11: 'HDR_PQ BT.2020', 0x12: 'HDR_HLG REC.2100', 0x13: 'HDR_HLG DCI', 0x14: 'HDR_Dolby Vision'}),
  ParamDef(
      vcp: 0x55,
      key: 'winHdr',
      name: 'WIN HDR',
      sceneIndex: 19,
      min: 1,
      max: 2,
      options: {1: '开', 2: '关'}),
  ParamDef(
      vcp: 0xFD,
      key: 'freeSync',
      name: 'FreeSync',
      sceneIndex: 20,
      min: 1,
      max: 2,
      options: {1: '开', 2: '关'}),
  ParamDef(
      vcp: 0x3A,
      key: 'magnifier',
      name: '放大镜',
      sceneIndex: 21,
      min: 1,
      max: 2,
      options: {1: '关', 2: '开'}),
  ParamDef(
      vcp: 0x25,
      key: 'pxp',
      name: 'PXP 多窗口',
      sceneIndex: 22,
      min: 1,
      max: 3,
      options: {1: 'PIP', 2: 'POP', 3: '关'}),
  ParamDef(
      vcp: 0x1F,
      key: 'optiFlash',
      name: 'OptiFlash',
      sceneIndex: 23,
      min: 1,
      max: 2,
      options: {1: '开', 2: '关'}),
  ParamDef(
      vcp: 0x24,
      key: 'aspect',
      name: '画面比例',
      sceneIndex: 24,
      min: 0,
      max: 255,
      options: {0x01: '自动', 0x02: '16:9', 0x03: '16:10', 0x04: '4:3'}),
];

/// 由 25 字节场景块提取可写参数：vcp -> value
Map<int, int> sceneToValues(List<int> scene) {
  final m = <int, int>{};
  for (final d in kParamDefs) {
    if (d.sceneIndex >= scene.length) continue;
    final raw = scene[d.sceneIndex];
    // 0x98 暗场亮效：读回值 128+|v| 表示 <=0（BIT7=1 表示负数），其余 0..10 为正值
    if (d.vcp == 0x98) {
      m[d.vcp] = raw >= 128 ? -(raw - 128) : raw;
    } else {
      m[d.vcp] = raw;
    }
  }
  return m;
}

ParamDef? defByVcp(int vcp) {
  for (final d in kParamDefs) {
    if (d.vcp == vcp) return d;
  }
  return null;
}

ParamDef? defByKey(String key) {
  for (final d in kParamDefs) {
    if (d.key == key) return d;
  }
  return null;
}
