// 后台云端接口（OSDC 平台）：手机号短信登录 / 保存配置（上传）/ 查询配置（下载）
// 服务器/接口以 OSDC-后端代码 为准：base = http://47.112.11.87:8080，
// 上下文 /osdc，鉴权头 Sa-Token（application.properties: sa-token.token-name=Sa-Token）
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

class CloudException implements Exception {
  final String message;
  final int? code;
  CloudException(this.message, {this.code});
  @override
  String toString() => message;
}

class CloudApi {
  static const String base = 'http://47.112.11.87:8080';
  static const String tokenHeader = 'Sa-Token';

  static Map<String, String> _headers([String? token]) => {
        'Content-Type': 'application/json; charset=utf-8',
        if (token != null && token.isNotEmpty) tokenHeader: token,
      };

  static Map<String, dynamic> _decode(http.Response r) {
    final txt = utf8.decode(r.bodyBytes);
    final j = jsonDecode(txt);
    if (j is Map) return Map<String, dynamic>.from(j);
    throw CloudException('返回格式错误');
  }

  static Never _fail(Map<String, dynamic> j, String fallback) {
    final msg = (j['message'] ?? fallback).toString();
    final code = j['code'] is num ? (j['code'] as num).toInt() : null;
    throw CloudException(msg, code: code);
  }

  /// 图形验证码：GET /osdc/app/imgcode/{phone}
  /// 返回 data: {captchaEnabled, uuid, img}
  static Future<Map<String, dynamic>> imageCaptcha(String phone) async {
    final r = await http
        .get(Uri.parse('$base/osdc/app/imgcode/${Uri.encodeComponent(phone)}'))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '获取图形验证码失败');
    final data = j['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// 发送短信验证码：POST /osdc/app/smscode  {phone, imgCode}
  static Future<void> sendSmsCode(String phone, String imgCode) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/smscode'),
            headers: _headers(), body: jsonEncode({'phone': phone, 'imgCode': imgCode}))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '发送短信验证码失败');
  }

  /// 手机验证码登录：POST /osdc/app/login  {type:2, phone, smsCode, sn}
  /// 返回 data: {token, phone, loginName, autoUpdate}
  static Future<Map<String, dynamic>> login({
    required String phone,
    required String smsCode,
    required String sn,
  }) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/login'),
            headers: _headers(),
            body: jsonEncode({'type': 2, 'phone': phone, 'smsCode': smsCode, 'sn': sn}))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '登录失败');
    final data = j['data'];
    return data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
  }

  /// 保存配置（上传）：POST /osdc/app/config（需 Sa-Token）
  static Future<void> saveConfig({
    required String token,
    required Map<String, dynamic> body,
  }) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/config'), headers: _headers(token), body: jsonEncode(body))
        .timeout(const Duration(seconds: 15));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '上传失败');
  }

  /// 查询配置（下载）：POST /osdc/app/config/get（需 Sa-Token）
  /// body {sn, uaccount}；返回 Monitor 列表（含 profile 文本）
  static Future<List<Map<String, dynamic>>> queryConfigs({
    required String token,
    required String sn,
    required String uaccount,
  }) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/config/get'),
            headers: _headers(token),
            body: jsonEncode({'sn': sn, 'uaccount': uaccount}))
        .timeout(const Duration(seconds: 15));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '下载失败');
    final data = j['data'];
    if (data is List) {
      return data.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return [];
  }

  // ================= 共享配置（V1.11~V1.15） =================

  /// 查询共享配置：POST /osdc/app/share/list-all 或 /share/list-self
  /// 返回 data.records 列表
  static Future<List<Map<String, dynamic>>> shareList({
    required String token,
    required bool self,
    String name = '',
    String scene = '',
    String game = '',
    String category = '',
    String orderBy = '综合评分',
    int index = 1,
    int size = 20,
  }) async {
    final url = '$base/osdc/app/share/${self ? 'list-self' : 'list-all'}';
    final r = await http
        .post(Uri.parse(url),
            headers: _headers(token),
            body: jsonEncode({
              'name': name,
              'scene': scene,
              'game': game,
              'category': category,
              'orderBy': orderBy,
              'index': index,
              'size': size,
            }))
        .timeout(const Duration(seconds: 15));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '查询共享配置失败');
    final data = j['data'];
    if (data is Map && data['records'] is List) {
      return (data['records'] as List)
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    }
    return [];
  }

  /// 保存共享配置：POST /osdc/app/share/save
  /// multipart：file = 配置 JSON 文件；monitorShare = JSON 文本（application/json）
  static Future<void> shareSave({
    required String token,
    required Map<String, dynamic> monitorShare,
    required List<int> fileBytes,
    required String fileName,
  }) async {
    final req = http.MultipartRequest('POST', Uri.parse('$base/osdc/app/share/save'));
    req.headers[tokenHeader] = token;
    req.files.add(http.MultipartFile.fromBytes('file', fileBytes, filename: fileName));
    req.files.add(http.MultipartFile.fromString(
      'monitorShare',
      jsonEncode(monitorShare),
      contentType: MediaType('application', 'json'),
    ));
    final streamed = await req.send().timeout(const Duration(seconds: 20));
    final bodyBytes = await streamed.stream.toBytes();
    final j = _decode(http.Response.bytes(bodyBytes, streamed.statusCode));
    if (j['code'] != 200) _fail(j, '发布共享配置失败');
  }

  /// 编辑共享配置名称：POST /osdc/app/share/update
  static Future<void> shareUpdate({
    required String token,
    required String id,
    required String name,
  }) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/share/update'),
            headers: _headers(token), body: jsonEncode({'id': id, 'name': name}))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '修改失败');
  }

  /// 删除共享配置：POST /osdc/app/share/delete/{id}
  static Future<void> shareDelete({required String token, required String id}) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/share/delete/$id'), headers: _headers(token))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '删除失败');
  }

  /// 共享配置下载记录：POST /osdc/app/share/download/{id}
  static Future<void> shareDownload({required String token, required String id}) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/share/download/$id'), headers: _headers(token))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '记录下载失败');
  }

  /// 共享配置应用记录：POST /osdc/app/share/use/{id}
  static Future<void> shareUse({required String token, required String id}) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/share/use/$id'), headers: _headers(token))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '记录应用失败');
  }

  /// 共享配置点赞记录：POST /osdc/app/share/like/{id}
  static Future<void> shareLike({required String token, required String id}) async {
    final r = await http
        .post(Uri.parse('$base/osdc/app/share/like/$id'), headers: _headers(token))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '点赞失败');
  }

  /// 基础数据：GET /osdc/app/data/mconfig_category|mconfig_game|mconfig_scene|
  /// mconfig_share_scope|mconfig_orderBy → List<String>
  static Future<List<String>> mconfig(String key, {required String token}) async {
    final r = await http
        .get(Uri.parse('$base/osdc/app/data/$key'), headers: _headers(token))
        .timeout(const Duration(seconds: 10));
    final j = _decode(r);
    if (j['code'] != 200) _fail(j, '获取基础数据失败');
    final data = j['data'];
    if (data is List) return data.map((e) => e.toString()).toList();
    return [];
  }
}
