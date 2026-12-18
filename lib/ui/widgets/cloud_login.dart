// 云端登录对话框：手机号 + 图形验证码 + 短信验证码（POST /osdc/app/login type=2）
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/cloud_api.dart';
import '../theme.dart';

class CloudLoginDialog extends StatefulWidget {
  final String sn;
  const CloudLoginDialog({super.key, required this.sn});

  @override
  State<CloudLoginDialog> createState() => _CloudLoginDialogState();
}

class _CloudLoginDialogState extends State<CloudLoginDialog> {
  final _phone = TextEditingController();
  final _imgCode = TextEditingController();
  final _smsCode = TextEditingController();
  Uint8List? _imgBytes;
  bool _busy = false;
  String? _msg;

  @override
  void dispose() {
    _phone.dispose();
    _imgCode.dispose();
    _smsCode.dispose();
    super.dispose();
  }

  void _set(String m) {
    if (mounted) setState(() => _msg = m);
  }

  Future<void> _loadImg() async {
    final phone = _phone.text.trim();
    if (phone.isEmpty) {
      _set('请先输入手机号');
      return;
    }
    setState(() {
      _busy = true;
      _msg = '正在获取图形验证码…';
    });
    try {
      final data = await CloudApi.imageCaptcha(phone);
      final img = (data['img'] ?? '').toString();
      if (img.isEmpty) {
        _set('图形验证码为空');
      } else {
        var b64 = img;
        final i = b64.indexOf(',');
        if (i >= 0) b64 = b64.substring(i + 1);
        final bytes = base64Decode(b64);
        if (mounted) {
          setState(() {
            _imgBytes = bytes;
            _msg = '请输入图形验证码';
          });
        }
      }
    } catch (e) {
      _set('获取图形验证码失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendSms() async {
    final phone = _phone.text.trim();
    final imgCode = _imgCode.text.trim();
    if (phone.isEmpty || imgCode.isEmpty) {
      _set('请先输入手机号和图形验证码');
      return;
    }
    setState(() {
      _busy = true;
      _msg = '正在发送短信验证码…';
    });
    try {
      await CloudApi.sendSmsCode(phone, imgCode);
      _set('短信验证码已发送，请查收');
    } catch (e) {
      _set('发送失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _login() async {
    final phone = _phone.text.trim();
    final smsCode = _smsCode.text.trim();
    if (phone.isEmpty || smsCode.isEmpty) {
      _set('请输入手机号和短信验证码');
      return;
    }
    setState(() {
      _busy = true;
      _msg = '正在登录…';
    });
    try {
      final data = await CloudApi.login(phone: phone, smsCode: smsCode, sn: widget.sn);
      if (!mounted) return;
      Navigator.pop(context, data);
    } catch (e) {
      _set('登录失败：$e');
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: kPanel,
      title: const Text('手机号登录（云端）', style: TextStyle(fontSize: 15)),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                style: const TextStyle(fontSize: 13),
                decoration: const InputDecoration(
                  labelText: '手机号',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _imgCode,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: '图形验证码',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _loadImg,
                    child: const Text('获取', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              if (_imgBytes != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: GestureDetector(
                    onTap: _loadImg,
                    child: Image.memory(_imgBytes!, height: 44, fit: BoxFit.contain),
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _smsCode,
                      keyboardType: TextInputType.number,
                      style: const TextStyle(fontSize: 13),
                      decoration: const InputDecoration(
                        labelText: '短信验证码',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _sendSms,
                    child: const Text('发送', style: TextStyle(fontSize: 12)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_msg != null)
                Text(_msg!, style: const TextStyle(fontSize: 11.5, color: kDim)),
              const SizedBox(height: 6),
              if (_busy) const LinearProgressIndicator(minHeight: 2),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _busy ? null : _login,
          child: const Text('登录'),
        ),
      ],
    );
  }
}
