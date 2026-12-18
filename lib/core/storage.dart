// 条件导出：原生平台用文件存储，Web 用内存存储
export 'storage_web.dart' if (dart.library.io) 'storage_io.dart';
