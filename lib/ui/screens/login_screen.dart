import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../state/app_controller.dart';
import '../liquid_glass/liquid_glass.dart';
import '../widgets/captcha_dialog.dart';
import 'webview_portal_screen.dart';

class LoginScreen extends StatefulWidget {
  final AppController controller;

  const LoginScreen({super.key, required this.controller});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _studentIdCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _baseUrlCtrl = TextEditingController();

  bool _obscurePassword = true;
  bool _rememberAutoLogin = true;
  bool _showAdvanced = false;
  bool _allowBadCert = false;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final saved = widget.controller.savedCredentials;
    if (saved != null) {
      _studentIdCtrl.text = saved.studentId;
      _passwordCtrl.text = saved.password;
      _rememberAutoLogin = saved.autoLogin;
    }
    _baseUrlCtrl.text = widget.controller.baseUrl;
    _allowBadCert = widget.controller.allowBadCert;
  }

  @override
  void dispose() {
    _studentIdCtrl.dispose();
    _passwordCtrl.dispose();
    _baseUrlCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() => _errorText = null);

    if (_showAdvanced) {
      await widget.controller.updateServerConfig(
        baseUrl: _baseUrlCtrl.text.trim().isEmpty
            ? JwxtConstants.defaultBaseUrl
            : _baseUrlCtrl.text.trim(),
        allowBadCert: _allowBadCert,
      );
    }

    final err = await widget.controller.loginWithCredentials(
      studentId: _studentIdCtrl.text.trim(),
      password: _passwordCtrl.text,
      rememberAndAutoLogin: _rememberAutoLogin,
    );

    if (!mounted) return;
    if (widget.controller.pendingCaptcha != null) {
      await showLiquidDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => CaptchaDialog(controller: widget.controller),
      );
      return;
    }
    if (err != null) {
      setState(() => _errorText = err);
    }
  }

  Future<void> _openWebViewLogin() async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => WebViewPortalScreen(
          controller: widget.controller,
          loginMode: true,
        ),
      ),
    );
    if (result != null && result.isNotEmpty && mounted) {
      final err = await widget.controller.completeWebViewLogin(
        rawCookieHeader: result,
        studentIdHint: _studentIdCtrl.text.trim(),
      );
      if (err != null && mounted) {
        setState(() => _errorText = err);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final busy = widget.controller.isBusy;

    return Scaffold(
      body: ShuichiAmbientBackdrop(
        primaryGlow: const Color(0xFF38BDF8),
        secondaryGlow: const Color(0xFF6366F1),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 18),
                  // Luminous minimalist brand header
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      children: [
                        SizedBox(
                          width: 78,
                          height: 78,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Positioned.fill(
                                child: Padding(
                                  padding: const EdgeInsets.all(5),
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(18),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFF0EA5E9)
                                              .withValues(alpha: 0.28),
                                          blurRadius: 22,
                                          spreadRadius: -2,
                                          offset: const Offset(0, 10),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Image.asset(
                                JwxtConstants.logoAssetPath,
                                width: 78,
                                height: 78,
                                fit: BoxFit.contain,
                                filterQuality: FilterQuality.medium,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          JwxtConstants.appName,
                          style: TextStyle(
                            fontSize: 25,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          JwxtConstants.schoolName,
                          style: TextStyle(
                            color: Colors.black45,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 22),

                  // Real-time Refracting Liquid Glass Login Panel
                  LiquidGlassSurface(
                    borderRadius: BorderRadius.circular(28),
                    style: LiquidGlassStyle.panel,
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '教务登录',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: _studentIdCtrl,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: '学号',
                            prefixIcon: Icon(Icons.badge_outlined),
                          ),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? '请输入学号' : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: _obscurePassword,
                          textInputAction: TextInputAction.done,
                          onFieldSubmitted: (_) => _handleLogin(),
                          decoration: InputDecoration(
                            labelText: '密码',
                            prefixIcon: const Icon(Icons.lock_outline),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                              ),
                              onPressed: () => setState(
                                () => _obscurePassword = !_obscurePassword,
                              ),
                            ),
                          ),
                          validator: (v) =>
                              (v == null || v.isEmpty) ? '请输入密码' : null,
                        ),
                        const SizedBox(height: 10),
                        LiquidSwitchTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          value: _rememberAutoLogin,
                          onChanged: (v) =>
                              setState(() => _rememberAutoLogin = v),
                          title: const Text(
                            '自动免登',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        if (_errorText != null) ...[
                          const SizedBox(height: 8),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50.withValues(alpha: 0.9),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: Colors.red.shade200),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  size: 18,
                                  color: Colors.red.shade700,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorText!,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: Colors.red.shade800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: busy ? null : _handleLogin,
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 15),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.login_rounded),
                          label: Text(
                            busy ? '正在加密登录...' : '立即登录并同步',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: busy ? null : _openWebViewLogin,
                                style: OutlinedButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                icon: const Icon(Icons.public, size: 18),
                                label: const Text('内置网页登录'),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: busy
                                    ? null
                                    : () => widget.controller.enterDemoMode(),
                                style: OutlinedButton.styleFrom(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                                icon: const Icon(Icons.visibility_outlined,
                                    size: 18),
                                label: const Text('离线体验演示'),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 14),

                  // Expandable campus / WebVPN server settings
                  TextButton.icon(
                    onPressed: () =>
                        setState(() => _showAdvanced = !_showAdvanced),
                    icon: Icon(
                      _showAdvanced ? Icons.expand_less : Icons.tune_rounded,
                      size: 18,
                    ),
                    label:
                        Text(_showAdvanced ? '收起教务连接设置' : '自定义教务地址 / 校园网设置'),
                  ),

                  if (_showAdvanced)
                    LiquidGlassCard(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextFormField(
                            controller: _baseUrlCtrl,
                            decoration: const InputDecoration(
                              labelText: '教务系统地址 (Base URL)',
                              hintText: JwxtConstants.defaultBaseUrl,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LiquidSwitchTile(
                            contentPadding: EdgeInsets.zero,
                            value: _allowBadCert,
                            onChanged: (v) =>
                                setState(() => _allowBadCert = v),
                            title: const Text(
                              '兼容校内自签 HTTPS 证书',
                              style: TextStyle(fontSize: 13.5),
                            ),
                            subtitle: const Text(
                              '仅当提示证书校验失败时开启',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
