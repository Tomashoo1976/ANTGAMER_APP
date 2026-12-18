// 本地文本存储（Web / 模拟模式：内存，仅当前会话有效）
final Map<String, String> _mem = {};

Future<String?> readText(String name) async => _mem[name];

Future<void> writeText(String name, String text) async {
  _mem[name] = text;
}
