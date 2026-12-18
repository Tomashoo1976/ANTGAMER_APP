import 'package:flutter/material.dart';

// 调试工具风配色（深色、高对比、信息密集）
const Color kBg = Color(0xFF14161A);
const Color kPanel = Color(0xFF1C1F26);
const Color kPanel2 = Color(0xFF23272F);
const Color kLine = Color(0xFF2E333C);
const Color kTx = Color(0xFF4FC3F7); // 发送
const Color kRx = Color(0xFF81C784); // 接收
const Color kWarn = Color(0xFFFFB74D);
const Color kErr = Color(0xFFE57373);
const Color kAccent = Color(0xFF64B5F6);
const Color kDim = Color(0xFF8A93A0);
const Color kText = Color(0xFFD5DAE3);
const Color kBrand = Color(0xFF2BE04B); // 用户界面主题色（ANTGAMER 绿，与 PC 端一致）

/// 只设置跨版本稳定的项（不碰 AppBarTheme/TabBarTheme，避免新旧 Flutter 类型差异）
ThemeData buildDarkTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: kBg,
    colorScheme: base.colorScheme.copyWith(
      primary: kAccent,
      surface: kPanel,
      onSurface: const Color(0xFFE6E9EF),
    ),
    textTheme: base.textTheme.apply(
      bodyColor: kText,
      displayColor: const Color(0xFFE6E9EF),
    ),
  );
}
