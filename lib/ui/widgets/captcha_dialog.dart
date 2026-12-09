import 'package:flutter/material.dart';

import '../../state/app_controller.dart';

class CaptchaDialog extends StatefulWidget {
  final AppController controller;

  const CaptchaDialog({super.key, required this.controller});

  @override
  State<CaptchaDialog> createState() => _CaptchaDialogState();
}

class _CaptchaDialogState extends State<CaptchaDialog> {
  final _codeCtrl = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      setState(() => _error = '请输入图片中的验证码');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final err = await widget.controller.submitPendingCaptcha(code);
    if (!mounted) return;
    if (err == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = err;
        _codeCtrl.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final challenge = widget.controller.pendingCaptcha;
        return AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Row(
            children: [
              Icon(Icons.verified_user_outlined),
              SizedBox(width: 8),
              Text('安全验证', style: TextStyle(fontSize: 18)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                challenge?.message ?? '教务系统本次需要图形验证码（已自动填充账号密码）',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: _submitting
                    ? null
                    : () => widget.controller.refreshPendingCaptchaImage(),
                borderRadius: BorderRadius.circular(12),
                child: Container(
                  height: 64,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade300),
                  ),
                  alignment: Alignment.center,
                  child: challenge?.imageBytes != null
                      ? ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: Image.memory(
                            challenge!.imageBytes!,
                            fit: BoxFit.contain,
                          ),
                        )
                      : const Text('点击刷新验证码'),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                '看不清？点击图片刷新',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _codeCtrl,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  hintText: '输入图中的字符',
                  errorText: _error,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: _submitting
                  ? null
                  : () {
                      widget.controller.dismissPendingCaptcha();
                      Navigator.of(context).pop(false);
                    },
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('确认登录'),
            ),
          ],
        );
      },
    );
  }
}
