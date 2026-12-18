// PC 端云端配置 JSON（ANTGAMER_MONITOR_CONFIG v3）与显示器 VCP 的映射
// 字段名/结构与 PC APP 从云端下载的档案一致（2026-12-15 样例）
import 'dart:math';

import 'ble.dart';
import 'param_state.dart';
import 'params.dart';
import 'protocol.dart';

class ApplyResult {
  final int ok;
  final int fail;
  final int skipped;
  const ApplyResult(this.ok, this.fail, this.skipped);
}

class PcProfile {
  static const String format = 'ANTGAMER_MONITOR_CONFIG';
  static const int version = 3;

  /// sceneSettings 字段 -> VCP
  static const Map<String, int> sceneVcps = {
    'brightness': 0x10,
    'contrast': 0x12,
    'saturation': 0x84,
    'gamma': 0x23,
    'colorTemperature': 0x14,
    'responseTime': 0x1C,
    'responseTimeCustom': 0x1E,
    'dic': 0x1D,
    'lowBlueLight': 0x01,
    'hdr': 0x21,
    'darkFieldEffect': 0x98,
    'red': 0x16,
    'green': 0x18,
    'blue': 0x1A,
    'sharpness': 0x87,
  };

  /// gameAssist 字段 -> VCP
  static const Map<String, int> gameAssistVcps = {
    'realtimeRefreshState': 0x32,
    'realtimeRefreshPosition': 0x33,
    'realtimeRefreshHorizontalPosition': 0x99,
    'realtimeRefreshVerticalPosition': 0x9A,
    'antiflicker': 0x1F,
    'antiflickerMode': 0x54,
    'tacticalScope': 0x1B,
    'vrr': 0xFD,
    'timerDuration': 0x34,
    'stopwatch': 0x35,
    'crosshairStyle': 0x36,
    'crosshairColor': 0x38,
    'sniperPosition': 0x95,
    'sniperEnabled': 0x3A,
    'sniperSize': 0x3B,
    'sniperScale': 0x3C,
    'ambientMode': 0x89,
  };

  /// commonSettings 字段 -> VCP
  static const Map<String, int> commonVcps = {
    'volume': 0x62,
    'powerIndicator': 0x85,
    'inputSource': 0x60,
    'aspectRatio': 0x24,
  };

  /// desktop 字段 -> VCP
  static const Map<String, int> desktopVcps = {
    'pipMode': 0x25,
    'pipPbpSubSource': 0x29,
    'pipWindowSize': 0x27,
    'pipPosition': 0x28,
  };

  static const Map<int, String> pipModeLabels = {1: 'PIP', 2: 'PBP', 3: '关闭'};
  static const Map<String, int> pipModeValues = {'PIP': 1, 'PBP': 2, '关闭': 3};

  static const int vAiView = 0x8B;
  static const int vKvm = 0x31;
  static const int vDarkField = 0x98;

  /// 0x98 读回值 -> 有符号值（128+|v| 表示负值/0，BIT7=1 表示负数）
  static int decodeDark(int raw) => raw >= 128 ? -(raw - 128) : raw;

  /// 单项 VCP GET，返回 16 位值
  static Future<int?> readVcp(DdcBle ble, int vcp,
      {Duration timeout = const Duration(milliseconds: 900)}) async {
    final ack = await ble.sendAndWait(
      DdcCmd.getVcp(vcp),
      (a) => a.type == DdcCmd.typeGet && a.vcp == vcp,
      timeout: timeout,
    );
    if (ack == null || !ack.ok) return null;
    return ack.value;
  }

  static Future<int?> _readOrScene(ParamState st, DdcBle ble, int vcp) async {
    final v = st.values[vcp];
    if (v != null) return v;
    return readVcp(ble, vcp);
  }

  static Future<Map<String, dynamic>> _readBlock(
    ParamState st,
    DdcBle ble,
    Map<String, int> map, {
    String? boolKey,
    String? enumKey,
  }) async {
    final out = <String, dynamic>{};
    for (final e in map.entries) {
      final v = await _readOrScene(st, ble, e.value);
      if (v == null) {
        out[e.key] = null;
      } else if (e.key == boolKey) {
        out[e.key] = v == 1;
      } else if (e.key == enumKey) {
        out[e.key] = pipModeLabels[v] ?? '$v';
      } else {
        out[e.key] = v;
      }
    }
    return out;
  }

  static String _rand4() =>
      Random().nextInt(0x10000).toRadixString(16).padLeft(4, '0');

  /// 从当前显示器参数生成 PC 同款配置 JSON
  static Future<Map<String, dynamic>> build({
    required ParamState st,
    required DdcBle ble,
    required String name,
    required String model,
  }) async {
    final scene = <String, dynamic>{};
    for (final e in sceneVcps.entries) {
      final v = await _readOrScene(st, ble, e.value);
      // st.values 里 0x98 已是带符号值；从 GET 读到的原始值需解码
      if (e.key == 'darkFieldEffect' && st.values[e.value] == null && v != null) {
        scene[e.key] = decodeDark(v);
      } else if (e.key == 'darkFieldEffect' && st.values[e.value] != null) {
        scene[e.key] = st.values[e.value];
      } else {
        scene[e.key] = v;
      }
    }

    final game = await _readBlock(st, ble, gameAssistVcps);
    final gameOrdered = <String, dynamic>{'lastCrosshairStyle': null, ...game};

    final common = await _readBlock(st, ble, commonVcps, boolKey: 'powerIndicator');
    final desktop = await _readBlock(st, ble, desktopVcps, enumKey: 'pipMode');
    desktop['partitionEnabled'] = false;
    desktop['pipPbpEnabled'] = false;
    desktop['tab'] = 'partition';
    desktop['selectedLayout'] = '';

    final aiView = await _readOrScene(st, ble, vAiView);
    final kvm = await _readOrScene(st, ble, vKvm);
    final now = DateTime.now().toUtc().toIso8601String().replaceFirst('Z', 'Z');
    final id = 'profile-${DateTime.now().millisecondsSinceEpoch}-${_rand4()}';

    return {
      'format': format,
      'version': version,
      'id': id,
      'name': name,
      'createdAt': now,
      'monitor': {'model': model},
      'display': {'resolution': '', 'refreshRate': ''},
      'sceneSettings': scene,
      'scenarioMode': st.values[0x26],
      'gameAssist': gameOrdered,
      'commonSettings': common,
      'desktop': desktop,
      'deviceFeatures': {
        'aiView': {'mode': aiView},
        'kvm': {'mode': kvm},
        'oled': {
          'brightnessMode': null,
          'lowPower': null,
          'pixelShift': null,
          'logoBrightness': null,
          'screenProtection': null,
          'temperatureCompensation': null,
          'imageCompensation': null,
          'overcurrentProtectionCalibration': null,
        },
      },
      'category': '',
      'updatedAt': now,
    };
  }

  /// 把云端 JSON 应用到显示器：先切 scenarioMode，再逐项只写有变化的 VCP
  static Future<ApplyResult> apply({
    required Map<String, dynamic> profile,
    required ParamState st,
    required DdcBle ble,
  }) async {
    var ok = 0, fail = 0, skipped = 0;

    Future<void> setOne(int vcp, int? desired, {bool dark = false}) async {
      if (desired == null) {
        skipped++;
        return;
      }
      if (st.supportedVcps.isNotEmpty && !st.supportedVcps.contains(vcp)) {
        skipped++;
        return;
      }
      final curRaw = await readVcp(ble, vcp);
      if (curRaw != null) {
        final cur = dark ? decodeDark(curRaw) : curRaw;
        if (cur == desired) return;
      }
      final r = await ble.setVcpAck(vcp, desired);
      if (r) {
        ok++;
      } else {
        fail++;
      }
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    // 1) 先切玩家模式（0x26）
    final sm = profile['scenarioMode'];
    if (sm is num) {
      final mode = sm.toInt();
      final ack = await ble.sendAndWait(
        DdcCmd.getVcp(0x26),
        (a) => a.type == DdcCmd.typeGet && a.vcp == 0x26,
        timeout: const Duration(milliseconds: 900),
      );
      final cur = ack?.value;
      if (cur != mode) {
        final r = await ble.setVcpAck(0x26, mode);
        if (r) {
          ok++;
        } else {
          fail++;
        }
        await Future<void>.delayed(const Duration(milliseconds: 60));
      }
    }

    // 2) sceneSettings
    final scene = profile['sceneSettings'];
    if (scene is Map) {
      for (final e in sceneVcps.entries) {
        if (!scene.containsKey(e.key)) continue;
        final raw = scene[e.key];
        if (raw is! num) {
          skipped++;
          continue;
        }
        final isDark = e.key == 'darkFieldEffect';
        await setOne(e.value, raw.toInt(), dark: isDark);
      }
    }

    // 3) gameAssist
    final game = profile['gameAssist'];
    if (game is Map) {
      for (final e in gameAssistVcps.entries) {
        if (!game.containsKey(e.key)) continue;
        final raw = game[e.key];
        if (raw is! num) {
          skipped++;
          continue;
        }
        await setOne(e.value, raw.toInt());
      }
    }

    // 4) commonSettings
    final common = profile['commonSettings'];
    if (common is Map) {
      for (final e in commonVcps.entries) {
        if (!common.containsKey(e.key)) continue;
        final raw = common[e.key];
        if (raw is num) {
          await setOne(e.value, raw.toInt());
        } else if (raw is bool) {
          await setOne(e.value, raw ? 1 : 2);
        } else {
          skipped++;
        }
      }
    }

    // 5) desktop
    final desktop = profile['desktop'];
    if (desktop is Map) {
      for (final e in desktopVcps.entries) {
        if (!desktop.containsKey(e.key)) continue;
        final raw = desktop[e.key];
        if (e.key == 'pipMode') {
          if (raw is String) {
            final v = pipModeValues[raw];
            if (v == null) {
              skipped++;
            } else {
              await setOne(e.value, v);
            }
          } else if (raw is num) {
            await setOne(e.value, raw.toInt());
          } else {
            skipped++;
          }
        } else if (raw is num) {
          await setOne(e.value, raw.toInt());
        } else {
          skipped++;
        }
      }
    }

    // 6) deviceFeatures
    final dev = profile['deviceFeatures'];
    if (dev is Map) {
      final ai = dev['aiView'];
      if (ai is Map && ai['mode'] is num) {
        await setOne(vAiView, (ai['mode'] as num).toInt());
      }
      final kvm = dev['kvm'];
      if (kvm is Map && kvm['mode'] is num) {
        await setOne(vKvm, (kvm['mode'] as num).toInt());
      }
    }

    return ApplyResult(ok, fail, skipped);
  }

  /// 取配置名/场景名等显示信息
  static String nameOf(Map<String, dynamic> profile) =>
      (profile['name'] ?? '').toString();
  static String sceneOf(Map<String, dynamic> profile) {
    final sm = profile['scenarioMode'];
    if (sm is num) {
      final d = defByVcp(0x26);
      if (d != null) return d.label(sm.toInt());
    }
    return (profile['scene'] ?? '').toString();
  }
}
