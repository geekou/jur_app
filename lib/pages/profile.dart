part of '../application.dart';

Json apiUser(BuildContext c) => c.findAncestorStateOfType<_AppState>()!.user!;

class Profile extends StatelessWidget {
  const Profile(this.api, this.user, {super.key});
  final JurionaApi api;
  final Json user;
  @override
  Widget build(BuildContext context) {
    final app = context.findAncestorStateOfType<_AppState>()!;
    return page([
      panel(
        context,
        Column(
          children: [
            if (user['hasAvatar'] == true)
              SizedBox.square(
                dimension: 84,
                child: Remote(
                  () async => await api.request(
                    'GET',
                    '/me/avatar',
                    type: ResponseType.bytes,
                  ) as Uint8List,
                  (c, data, _) =>
                      ClipOval(child: Image.memory(data, fit: BoxFit.cover)),
                ),
              )
            else
              GlyphIcon(
                personIcon,
                size: 68,
                color: context.colorScheme.primary,
              ),
            gap,
            Text(
              user['displayName'] ?? '',
              style: AppTextStyle.title2.of(context),
            ),
            muted(context, user['email'] ?? ''),
            gap,
            Wrap(
              spacing: 8,
              children: [
                TonalButton(
                  label: '编辑资料',
                  onPressed: () => edit(
                    context,
                    '编辑资料',
                    const [Field('displayName', '昵称', required: true)],
                    (b) async {
                      final result = await api.request('PATCH', '/me', data: b);
                      app.update(result);
                    },
                    initial: user,
                  ),
                ),
                TonalButton(
                  label: '更换头像',
                  onPressed: () => guard(
                    context,
                    () => upload(
                      context,
                      api,
                      '/me/avatar',
                      () => guard(context, () async {
                        app.update(await api.get('/me'));
                      }),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      gap,
      tile(
        context,
        '我的邮箱',
        glyph: mailIcon,
        tap: () => showPage(context, '我的邮箱', Mailbox(api)),
      ),
      tile(
        context,
        '工具箱',
        glyph: scales,
        tap: () => showPage(context, '工具箱', Tools(api)),
      ),
      tile(
        context,
        '设置',
        glyph: settingsIcon,
        tap: () => showPage(context, '设置', Settings(api)),
      ),
    ]);
  }
}

class Settings extends StatelessWidget {
  const Settings(this.api, {super.key});
  final JurionaApi api;
  @override
  Widget build(BuildContext context) {
    final c = context;
    Future<void> profile(bool ai) async {
      final url = ai ? '/me/ai-profile' : '/me/mail-profile';
      final x = await api.get(url);
      if (!c.mounted) {
        return;
      }
      await edit(
        c,
        ai ? 'AI 服务' : '邮箱授权',
        ai
            ? [
                Field(
                  'apiKey',
                  'DeepSeek API Key',
                  secret: true,
                  required: x['apiKeyConfigured'] != true,
                  hint: x['apiKeyConfigured'] == true ? '留空沿用已保存的密钥' : '输入密钥',
                ),
                const Field('model', '模型', required: true),
                const Field('baseUrl', '服务地址', required: true),
                const Field(
                  'enabled',
                  '启用 AI',
                  initial: 'true',
                  choices: {'true': '开启', 'false': '关闭'},
                ),
              ]
            : const [
                Field(
                  'provider',
                  '邮箱服务商',
                  initial: 'qq',
                  choices: {
                    'qq': 'QQ',
                    '163': '163',
                    '126': '126',
                    'yeah': 'Yeah',
                  },
                ),
                Field('email', '收发信邮箱', required: true),
                Field(
                  'authorizationCode',
                  '邮箱授权码',
                  secret: true,
                  required: true,
                ),
              ],
        (b) async {
          if (!api.base.startsWith('https://')) {
            throw const Failure('提交密钥或授权码需要 HTTPS 后端');
          }
          if (ai) {
            b['enabled'] = b['enabled'] == 'true';
            b['thinkingDefault'] = x['thinkingDefault'] ?? 'high';
          }
          await api.request('PUT', url, data: b);
        },
        initial: {
          ...x,
          if (ai && x['apiKeyConfigured'] != true) 'enabled': true,
        },
        note: ai ? '服务地址决定对话内容发送到哪里，请核实后保存。' : '请先开启 IMAP 与 SMTP。收发信邮箱独立于登录邮箱。',
      );
    }

    return page([
      heading(c, '当前服务器'),
      SelectableText(api.base),
      heading(c, '服务授权'),
      tile(
        c,
        'AI 服务与 API Key',
        glyph: aiIcon,
        tap: () => guard(c, () => profile(true)),
      ),
      tile(
        c,
        '邮箱授权码',
        glyph: mailIcon,
        tap: () => guard(c, () => profile(false)),
      ),
      heading(c, '账号安全'),
      for (final mail in [true, false])
        tile(
          c,
          mail ? '更换登录邮箱' : '修改密码',
          tap: () async {
            if (await edit(
              c,
              mail ? '更换登录邮箱' : '修改密码',
              [
                const Field(
                  'currentPassword',
                  '当前密码',
                  secret: true,
                  required: true,
                ),
                if (mail)
                  const Field('email', '新邮箱', required: true)
                else
                  const Field(
                    'newPassword',
                    '新密码',
                    secret: true,
                    required: true,
                  ),
              ],
              (b) async {
                await api.request(
                  'PUT',
                  mail ? '/me/email' : '/me/password',
                  data: b,
                );
              },
              note: '保存成功后所有设备都需要重新登录。',
            )) {
              await api.clear();
            }
          },
        ),
      if (apiUser(c)['isAdmin'] == true)
        tile(
          c,
          '管理员设置',
          glyph: settingsIcon,
          tap: () => showPage(c, '管理员设置', _AdminSettings(api)),
        ),
      gap,
      OutlinedButton(
        onPressed: () => guard(c, () async {
          if (await confirm(c, '退出登录', '下次登录时可以更换服务器。')) {
            await api.clear(revoke: true);
          }
        }),
        child: const Text('退出登录'),
      ),
    ]);
  }
}

Future<void> conflict(BuildContext c, JurionaApi api, [String? id]) async {
  Json? result;
  if (await edit(
        c,
        '利益冲突检查',
        const [Field('names', '姓名或名称，每行一个', lines: 5, required: true)],
        (b) async {
          result = await api.post('/conflict-checks', {
            'names': b['names'].toString().split('\n'),
            'caseId': ?id,
          });
        },
        submit: '检查',
      ) &&
      c.mounted) {
    final matches = result!['candidates'] as List;
    await showPage(
      c,
      '检查结果',
      page([
        Text(result!['scope']),
        gap,
        if (matches.isEmpty) const Text('未发现匹配项'),
        for (final x in matches)
          tile(
            c,
            x['caseTitle'],
            sub: join([x['matchedName'], x['partyRole']]),
          ),
      ]),
    );
  }
}

class Tools extends StatelessWidget {
  const Tools(this.api, {super.key});
  final JurionaApi api;
  @override
  Widget build(BuildContext context) => page([
    tile(
      context,
      '利益冲突检查',
      glyph: Glyphs.search,
      tap: () => conflict(context, api),
    ),
    tile(
      context,
      '录音转写',
      glyph: aiIcon,
      tap: () => showPage(context, '录音转写', Recordings(api)),
    ),
    tile(
      context,
      '写入提案',
      glyph: Glyphs.check,
      tap: () => showPage(context, '写入提案', Proposals(api)),
    ),
    for (final x in const {
      'litigation_fee': '诉讼费',
      'preservation_fee': '保全费',
      'delay_interest': '迟延履行利息',
    }.entries)
      tile(
        context,
        x.value,
        glyph: cashIcon,
        tap: () async {
          Json? result;
          if (await edit(
                context,
                x.value,
                x.key == 'delay_interest'
                    ? const [
                        Field('principal', '本金（元）', required: true),
                        Field('startDate', '开始日期', date: true, required: true),
                        Field('endDate', '结束日期', date: true, required: true),
                      ]
                    : const [Field('amount', '金额（元）', required: true)],
                (b) async {
                  result = await api.post('/calculators/${x.key}/calculate', b);
                },
                submit: '计算',
              ) &&
              context.mounted) {
            await showPage(context, '计算明细', Calculation(x.value, result!));
          }
        },
      ),
  ]);
}
