// 本地文本存储（Android / iOS / 桌面：应用文档目录下的文件）
import 'dart:io';

import 'package:path_provider/path_provider.dart';

Future<File> _file(String name) async {
  final dir = await getApplicationDocumentsDirectory();
  return File('${dir.path}/$name');
}

Future<String?> readText(String name) async {
  try {
    final f = await _file(name);
    if (!await f.exists()) return null;
    return await f.readAsString();
  } catch (_) {
    return null;
  }
}

Future<void> writeText(String name, String text) async {
  try {
    final f = await _file(name);
    await f.writeAsString(text);
  } catch (_) {}
}
