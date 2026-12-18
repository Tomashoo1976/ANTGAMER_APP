// HCM111Z BLE-DDC 桥 —— 协议层
// 与固件 code/ddc_cmd.c / code/ddc_ble_link.c 的实现在字节级对齐。
//
// 下发（写 FFF3）两种形式，任选：
//   文本：整条命令都是可打印 ASCII，如 "10"、"12 32"、"SCENE"、"CAPALL"、"SN"、"SN 1234567890123"
//   二进制：首字节为命令码
//        02 <vcp>              读 VCP
//        01 <vcp> <hi> <lo>    写 VCP
//        03 <ofs_h> <ofs_l>    读能力表一段（≤32 字节）
//        04                    读场景块（等价 GET vcp=0x59，25 字节）
//
// 应答（FFF4 通知）：
//   A5 01 <st>                          SET 结果
//   A5 02 <st> <vcp> <hi> <lo>          GET 单值（6 字节）
//   A5 02 <st> <vcp> <len> <data[len]>  GET 多字节（SN=0x56/13、SCENE=0x59/25）
//   A5 03 <st> <data...>                能力表一段（≤32 字节；空段/不满 32 字节表示结束）
//   A5 00 <st>                          原始帧透传结果
import 'dart:convert';

/// 应答状态码
class DdcStatus {
  static const ok = 0x00;
  static const i2cErr = 0x01;
  static const badLen = 0x02;
  static const unknown = 0x03;
  static const replyErr = 0x04;
  static const shortData = 0x05;
  static const notBond = 0x06;

  static String text(int st) {
    switch (st) {
      case ok:
        return '成功';
      case i2cErr:
        return 'I2C 无应答';
      case badLen:
        return '长度不足';
      case unknown:
        return '未知命令';
      case replyErr:
        return '屏返回错误';
      case shortData:
        return '数据不足';
      case notBond:
        return '未绑定';
      default:
        return '状态 0x${st.toRadixString(16).padLeft(2, '0')}';
    }
  }
}

/// 常用 VCP
class Vcp {
  static const brightness = 0x10;
  static const contrast = 0x12;
  static const volume = 0x62;
  static const sharpness = 0x87; // 注意：与饱和度同码，按机型而定
  static const sn = 0x56;
  static const scene = 0x59;

  static const known = <int, String>{
    0x02: '新控制值',
    0x10: '亮度',
    0x12: '对比度',
    0x14: '颜色饱和度',
    0x16: '红增益',
    0x18: '绿增益',
    0x1A: '蓝增益',
    0x1E: '自动设置',
    0x60: '输入源',
    0x62: '音量',
    0x6C: '色温',
    0x6E: '水平位置',
    0x70: '垂直位置',
    0x72: '水平尺寸',
    0x74: '垂直尺寸',
    0x8D: '色调',
    0x87: '锐度/饱和度',
    0x56: '序列号',
    0x59: '场景块',
    0xDF: '版本',
    0xAC: '水平频率',
    0xAE: '垂直频率',
  };

  static String name(int vcp) =>
      known[vcp] ?? 'VCP 0x${vcp.toRadixString(16).padLeft(2, '0')}';
}

/// 场景块 25 字节的字段名（前 17 字节为主 VCP，后 8 字节为扩展）
const List<String> sceneMainNames = [
  '亮度',
  '对比度',
  '六轴-红',
  '六轴-绿',
  '六轴-蓝',
  '六轴-青',
  '六轴-品红',
  '六轴-黄',
  '饱和度',
  '色温',
  '伽马',
  '锐度',
  '过驱 OD',
  'MPRT/DIC',
  '低蓝光',
  '黑位',
  '保留',
];

const List<int> sceneExtraVcps = [0x26, 0x21, 0x55, 0xFD, 0x3A, 0x25, 0x1F, 0x24];

/// 命令编码
class DdcCmd {
  static const typeRaw = 0x00;
  static const typeSet = 0x01;
  static const typeGet = 0x02;
  static const typeCaps = 0x03;
  static const typeScene = 0x04;

  static List<int> getVcp(int vcp) => [typeGet, vcp];

  static List<int> setVcp(int vcp, int value) =>
      [typeSet, vcp, (value >> 8) & 0xFF, value & 0xFF];

  static List<int> getCaps(int offset) =>
      [typeCaps, (offset >> 8) & 0xFF, offset & 0xFF];

  static List<int> getScene() => [typeScene];

  /// 文本命令：整条 ASCII
  static List<int> text(String s) => ascii.encode(s);

  /// "10"、"10 32" 这类文本形式（便于在调试面板里手输）
  static List<int> textVcp(int vcp, [int? value]) => ascii.encode(
      value == null
          ? vcp.toRadixString(16).toUpperCase()
          : '${vcp.toRadixString(16).toUpperCase()} ${value.toRadixString(16).toUpperCase()}');
}

/// 解析后的应答
class DdcAck {
  final int type;
  final int status;
  final int? vcp;
  final int? value; // GET 单值
  final int? len; // GET 多字节长度
  final List<int> data; // 多字节数据 / 能力表片段
  final List<int> raw;

  DdcAck({
    required this.type,
    required this.status,
    required this.raw,
    this.vcp,
    this.value,
    this.len,
    this.data = const [],
  });

  bool get ok => status == DdcStatus.ok;

  String get typeName {
    switch (type) {
      case DdcCmd.typeSet:
        return 'SET';
      case DdcCmd.typeGet:
        return 'GET';
      case DdcCmd.typeCaps:
        return 'CAPS';
      case DdcCmd.typeScene:
        return 'SCENE';
      case DdcCmd.typeRaw:
        return 'RAW';
      default:
        return '0x${type.toRadixString(16)}';
    }
  }

  /// 一行摘要
  String get summary {
    final b = StringBuffer('$typeName ${DdcStatus.text(status)}');
    if (!ok) return b.toString();
    if (type == DdcCmd.typeGet && vcp != null) {
      b.write(' · ${Vcp.name(vcp!)}');
      if (value != null) {
        b.write(' = $value (0x${value!.toRadixString(16).toUpperCase()})');
      } else if (data.isNotEmpty) {
        b.write(' · ${data.length} 字节');
      }
    } else if (type == DdcCmd.typeCaps) {
      b.write(' · ${data.length} 字节');
    }
    return b.toString();
  }

  /// 解析通知字节；不是合法应答返回 null
  static DdcAck? parse(List<int> b) {
    if (b.length < 3) return null;
    if (b[0] != 0xA5) return null;
    final type = b[1];
    final status = b[2];

    if (type == DdcCmd.typeGet) {
      if (b.length == 6) {
        // A5 02 st vcp hi lo
        return DdcAck(
          type: type,
          status: status,
          raw: b,
          vcp: b[3],
          value: (b[4] << 8) | b[5],
        );
      }
      if (b.length > 6) {
        // A5 02 st vcp len data[len]
        final n = b[4];
        final data = b.sublist(5, (5 + n) <= b.length ? 5 + n : b.length);
        return DdcAck(
          type: type,
          status: status,
          raw: b,
          vcp: b[3],
          len: n,
          data: data,
        );
      }
      return DdcAck(type: type, status: status, raw: b, vcp: b.length > 3 ? b[3] : null);
    }

    if (type == DdcCmd.typeCaps) {
      return DdcAck(
        type: type,
        status: status,
        raw: b,
        data: b.length > 3 ? b.sublist(3) : const [],
      );
    }

    return DdcAck(type: type, status: status, raw: b);
  }
}

/// 十六进制工具
class Hex {
  static String of(List<int> d, {String sep = ' '}) =>
      d.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(sep);

  static String asciiOf(List<int> d) => String.fromCharCodes(
      d.map((b) => (b >= 0x20 && b < 0x7F) ? b : 0x2E));

  /// 解析 "02 10" / "0210" / "02,10"，非法字符返回 null
  static List<int>? parse(String s) {
    final cleaned = s.replaceAll(RegExp(r'0[xX]'), ' ').replaceAll(RegExp(r'[,;:\s\-]+'), ' ').trim();
    if (cleaned.isEmpty) return null;
    final out = <int>[];
    for (final token in cleaned.split(' ')) {
      if (token.isEmpty) continue;
      if (token.length <= 2) {
        final v = int.tryParse(token, radix: 16);
        if (v == null) return null;
        out.add(v & 0xFF);
      } else {
        if (token.length.isOdd) return null;
        for (var i = 0; i < token.length; i += 2) {
          final v = int.tryParse(token.substring(i, i + 2), radix: 16);
          if (v == null) return null;
          out.add(v & 0xFF);
        }
      }
    }
    return out.isEmpty ? null : out;
  }

  /// 判断整条是否为可打印 ASCII（固件按此路由到文本命令解析）
  static bool isPrintable(List<int> d) {
    if (d.isEmpty) return false;
    for (final b in d) {
      if (b < 0x20 || b > 0x7E) return false;
    }
    return true;
  }
}
