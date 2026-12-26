part of '../application.dart';

class AuthPage extends StatefulWidget {
  const AuthPage(this.api, this.signedIn, {super.key, this.warning});
  final JurionaApi api;
  final ValueChanged<Json> signedIn;
  final String? warning;
  @override
  State<AuthPage> createState() => _AuthState();
}

class _AuthState extends State<AuthPage> {
  late final address = TextEditingController(text: widget.api.base);
  final email = TextEditingController(),
      password = TextEditingController(),
      name = TextEditingController(),
      invite = TextEditingController();
  bool register = false, busy = false;
  late String? error = widget.warning;
  @override
  void dispose() {
    for (final x in [address, email, password, name, invite]) {
      x.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final url = normalize(address.text);
      if (!email.text.contains('@') || password.text.isEmpty) {
        throw const Failure('请填写邮箱和密码');
      }
      if (register &&
          (name.text.trim().isEmpty ||
              invite.text.trim().isEmpty ||
              password.text.length < 10)) {
        throw const Failure('请填写姓名、邀请码和至少 10 位密码');
      }
      if (url.startsWith('http:') &&
          !await confirm(
            context,
            '未加密连接',
            '仅限受信任的开发环境。账号、密码和案件数据将通过明文传输至 $url。',
            action: '继续',
          )) {
        return;
      }
      final user = await widget.api.authenticate(url, register, {
        'email': email.text.trim(),
        'password': password.text,
        if (register) ...{
          'displayName': name.text.trim(),
          'invitationToken': invite.text.trim(),
        },
      });
      if (mounted) {
        widget.signedIn(user);
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = explain(e));
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context;
    final wide = !ViewScope.isMobileOf(c) && MediaQuery.sizeOf(c).width >= 840;
    final brand = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        BrandMark(wide ? 98 : 68),
        gap,
        Text('智律通', style: AppTextStyle.largeTitle.of(c)),
        Text(
          'J U R I O N A',
          style: AppTextStyle.caption1
              .of(c, emphasized: true)
              .copyWith(color: c.colorScheme.primary),
        ),
      ],
    );
    final form = panel(
      c,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            register ? '邀请注册' : '登录',
            style: AppTextStyle.title2.of(c, emphasized: true),
          ),
          const SizedBox(height: 20),
          input(
            c,
            const Field('server', '后端地址', hint: 'https://law.example.com'),
            address,
            enabled: !busy,
          ),
          input(c, const Field('email', '登录邮箱'), email, enabled: !busy),
          if (register) ...[
            input(c, const Field('name', '姓名'), name, enabled: !busy),
            input(c, const Field('invite', '邀请码'), invite, enabled: !busy),
          ],
          input(
            c,
            Field(
              'password',
              '密码',
              secret: true,
              hint: register ? '至少 10 个字符' : '请输入密码',
            ),
            password,
            enabled: !busy,
          ),
          if (error != null) ...[
            Text(error!, style: TextStyle(color: c.colorScheme.error)),
            gap,
          ],
          SizedBox(
            height: 48,
            child: FilledButton(
              key: ValueKey(busy),
              onPressed: busy ? null : submit,
              child: busy
                  ? const ActivityIndicator()
                  : Text(register ? '注册并登录' : '进入工作台'),
            ),
          ),
          gap,
          TextButton(
            onPressed: busy
                ? null
                : () => setState(() {
                    register = !register;
                    error = null;
                  }),
            child: Text(register ? '返回登录' : '使用邀请码注册'),
          ),
        ],
      ),
      inset: 24,
    );
    return screen(
      c,
      Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: wide
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(width: 300, child: brand),
                    const SizedBox(width: 60),
                    SizedBox(width: 416, child: form),
                  ],
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    children: [brand, const SizedBox(height: 24), form],
                  ),
                ),
        ),
      ),
    );
  }
}
