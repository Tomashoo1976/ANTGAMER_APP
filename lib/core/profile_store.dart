// 参数配置（档案）模型 + 本地存储 + 后台（职业玩家）拉取
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'params.dart';
import 'storage.dart';

class DdcProfile {
  String id;
  String name;
  String source; // user = 手机保存, pro = 后台职业玩家
  final Map<int, int> values; // vcp -> value
  String? author;
  String? game;
  String? model;
  DateTime createdAt;

  DdcProfile({
    String? id,
    required this.name,
    this.source = 'user',
    Map<int, int>? values,
    this.author,
    this.game,
    this.model,
    DateTime? createdAt,
  })  : id = id ?? DateTime.now().microsecondsSinceEpoch.toString(),
        values = values ?? {},
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() {
    final vals = <String, dynamic>{};
    for (final d in kParamDefs) {
      final v = values[d.vcp];
      if (v != null) vals[d.key] = v;
    }
    return {
      'id': id,
      'name': name,
      'source': source,
      'author': author,
      'game': game,
      'model': model,
      'createdAt': createdAt.toIso8601String(),
      'values': vals,
    };
  }

  static Map<int, int> parseValues(Map<String, dynamic> raw) {
    final out = <int, int>{};
    raw.forEach((k, v) {
      ParamDef? def = defByKey(k);
      int? vcp = def?.vcp;
      if (vcp == null) {
        final kk = k.toLowerCase();
        vcp = kk.startsWith('0x') ? int.tryParse(kk.substring(2), radix: 16) : int.tryParse(kk);
      }
      final int? n = v is num ? v.toInt() : int.tryParse(v.toString());
      if (vcp != null && n != null && defByVcp(vcp) != null) out[vcp] = n;
    });
    return out;
  }

  static DdcProfile fromJson(Map<String, dynamic> j) {
    final vals = j['values'];
    return DdcProfile(
      id: j['id']?.toString(),
      name: (j['name'] ?? '未命名').toString(),
      source: (j['source'] ?? 'pro').toString() == 'user' ? 'user' : 'pro',
      values: vals is Map<String, dynamic> ? parseValues(vals) : <int, int>{},
      author: j['author']?.toString(),
      game: j['game']?.toString(),
      model: j['model']?.toString(),
      createdAt: DateTime.tryParse((j['createdAt'] ?? '').toString()),
    );
  }
}

class ProfileStore {
  static Future<List<DdcProfile>> load() async {
    try {
      final text = await readText('hcm111z_profiles.json');
      if (text == null) return [];
      final raw = jsonDecode(text);
      if (raw is! List) return [];
      return raw
          .whereType<Map>()
          .map((e) => DdcProfile.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<DdcProfile> list) async {
    await writeText('hcm111z_profiles.json',
        jsonEncode(list.map((e) => e.toJson()).toList()));
  }

  static Future<Map<String, dynamic>> _loadSettingsMap() async {
    try {
      final text = await readText('hcm111z_settings.json');
      if (text != null) {
        final raw = jsonDecode(text);
        if (raw is Map) return Map<String, dynamic>.from(raw);
      }
    } catch (_) {}
    return <String, dynamic>{};
  }

  static Future<void> _saveSettingsMap(Map<String, dynamic> m) async {
    await writeText('hcm111z_settings.json', jsonEncode(m));
  }

  static Future<String> loadApiUrl() async {
    final m = await _loadSettingsMap();
    return (m['proUrl'] ?? '').toString();
  }

  static Future<void> saveApiUrl(String url) async {
    final m = await _loadSettingsMap();
    m['proUrl'] = url;
    await _saveSettingsMap(m);
  }

  // ---- 云端登录会话（Sa-Token）----
  static Future<String> loadCloudToken() async {
    final m = await _loadSettingsMap();
    return (m['cloudToken'] ?? '').toString();
  }

  static Future<String> loadCloudAccount() async {
    final m = await _loadSettingsMap();
    return (m['cloudAccount'] ?? '').toString();
  }

  static Future<String> loadCloudPhone() async {
    final m = await _loadSettingsMap();
    return (m['cloudPhone'] ?? '').toString();
  }

  static Future<void> saveCloudSession({
    required String token,
    required String account,
    required String phone,
  }) async {
    final m = await _loadSettingsMap();
    m['cloudToken'] = token;
    m['cloudAccount'] = account;
    m['cloudPhone'] = phone;
    await _saveSettingsMap(m);
  }

  static Future<void> clearCloudSession() async {
    final m = await _loadSettingsMap();
    m.remove('cloudToken');
    m.remove('cloudAccount');
    m.remove('cloudPhone');
    await _saveSettingsMap(m);
  }

  /// 调试 Tab（前 5 个）是否显示；默认隐藏，可在调试页右上角开关
  static Future<bool> loadShowDebugTabs() async {
    final m = await _loadSettingsMap();
    return m['showDebugTabs'] == true;
  }

  static Future<void> saveShowDebugTabs(bool v) async {
    final m = await _loadSettingsMap();
    m['showDebugTabs'] = v;
    await _saveSettingsMap(m);
  }

  /// 上传参数到云端：POST JSON  {"profiles":[ {name,values,...} ]}
  /// （云端下载仍用 fetchPro，接受 {"profiles":[…]} 或 […] 的 JSON）
  static Future<void> upload(String url, DdcProfile p) async {
    final body = jsonEncode({'profiles': [p.toJson()]});
    final resp = await http
        .post(Uri.parse(url),
            headers: {'Content-Type': 'application/json'}, body: body)
        .timeout(const Duration(seconds: 15));
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('HTTP ${resp.statusCode}');
    }
  }

  /// 从后台拉取职业玩家参数
  /// 支持两种 JSON 结构：
  ///   {"profiles":[{...}]}   或   [{...}]
  /// 每条：{"name":"...","author":"...","game":"...",
  ///        "values":{"brightness":60,"contrast":50,...}}
  static Future<List<DdcProfile>> fetchPro(String url) async {
    final resp = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 10));
    if (resp.statusCode != 200) {
      throw Exception('HTTP ${resp.statusCode}');
    }
    final raw = jsonDecode(utf8.decode(resp.bodyBytes));
    final List list;
    if (raw is List) {
      list = raw;
    } else if (raw is Map && raw['profiles'] is List) {
      list = raw['profiles'] as List;
    } else {
      throw Exception('JSON 格式不对');
    }
    return list
        .whereType<Map>()
        .map((e) {
          final p = DdcProfile.fromJson(Map<String, dynamic>.from(e));
          p.source = 'pro';
          p.id = 'pro_${p.id}';
          return p;
        })
        .where((e) => e.values.isNotEmpty)
        .toList();
  }
}
