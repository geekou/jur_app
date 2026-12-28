part of '../application.dart';

class _AdminSettings extends StatelessWidget {
  const _AdminSettings(this.api);
  final JurionaApi api;

  Future<void> invite(BuildContext c) async {
    Json? invitation;
    final created = await edit(
      c,
      '生成邀请码',
      const [Field('email', '受邀律师的邮箱', required: true)],
      (body) async {
        invitation = await api.post('/admin/invitations', body) as Json;
      },
      note: '受邀律师须使用该邮箱和邀请码注册。生成后由你转交。',
      submit: '生成邀请码',
    );
    if (!created || !c.mounted || invitation == null) return;
    final data = invitation!;
    final code = data['token'] as String;
    await showPage<void>(
      c,
      '邀请码已生成',
      Builder(
        builder: (ctx) => page([
          heading(ctx, '${data['email']}'),
          muted(ctx, '有效期至 ${timeOf(data['expiresAt'])}'),
          gap,
          panel(ctx, SelectableText(code)),
          gap,
          CommitButton('复制邀请码', () async {
            await Clipboard.setData(ClipboardData(text: code));
            if (ctx.mounted) await notify(ctx, '已复制邀请码');
          }),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext c) {
    if (apiUser(c)['isAdmin'] != true) {
      return const Center(child: Text('没有系统管理权限'));
    }
    return page([
      heading(c, '账号与审计'),
      tile(c, '生成邀请码', glyph: mailIcon, sub: '按邮箱邀请律师注册', tap: () => invite(c)),
      tile(
        c,
        '用户管理',
        glyph: personIcon,
        sub: '查看、停用或启用账号',
        tap: () => showPage(c, '用户管理', _AdminUsers(api)),
      ),
      tile(
        c,
        '审计日志',
        glyph: lawIcon,
        sub: '查看近期系统操作',
        tap: () => showPage(c, '审计日志', _AdminAudit(api)),
      ),
      heading(c, '内容管理'),
      tile(
        c,
        '全员默认导航',
        glyph: _shortcutGlyph,
        sub: '配置对所有账号可见的常用入口',
        tap: () =>
            showPage(c, '全员默认导航', _NavigationPage(api, null, defaults: true)),
      ),
      tile(
        c,
        '法规目录同步',
        glyph: refreshIcon,
        sub: '同步国家法律法规数据库并查看进度',
        tap: () => showPage(c, '法规目录同步', _LawSync(api)),
      ),
      heading(c, '备份与安全'),
      tile(
        c,
        '加密备份',
        glyph: caseIcon,
        sub: '创建备份并查看状态',
        tap: () => showPage(c, '加密备份', _AdminBackups(api)),
      ),
      tile(
        c,
        '恢复校验',
        glyph: Glyphs.check,
        sub: '隔离验证备份和查看校验记录',
        tap: () => showPage(c, '恢复校验', _AdminBackups(api, restores: true)),
      ),
      tile(
        c,
        '密钥管理',
        glyph: settingsIcon,
        sub: '查看加密配置和版本；支持时可轮换',
        tap: () => showPage(c, '密钥管理', _AdminKey(api)),
      ),
    ]);
  }
}

class _AdminUsers extends StatelessWidget {
  const _AdminUsers(this.api);
  final JurionaApi api;

  @override
  Widget build(BuildContext context) => Remote(
    () => api.items('/admin/users'),
    (c, rows, reload) => page([
      heading(c, '最近注册的账号', icon(refreshIcon, '刷新用户', reload)),
      if (rows.isEmpty) muted(c, '暂无用户'),
      for (final row in rows)
        tile(
          c,
          row['displayName'] ?? row['email'] ?? '未命名用户',
          glyph: personIcon,
          sub: join([
            row['email'],
            if (row['isAdmin'] == true) '管理员',
            row['status'] == 'disabled' ? '已停用' : '已启用',
          ]),
          tap: () async {
            final changed = await showPage<bool>(
              c,
              '用户详情',
              Builder(
                builder: (ctx) {
                  final enabling = row['status'] == 'disabled';
                  final action = enabling ? '启用账号' : '停用账号';
                  return page([
                    heading(ctx, row['displayName'] ?? row['email'] ?? '未命名用户'),
                    _adminDetails(ctx, row, const {
                      'email': '邮箱',
                      'id': '用户编号',
                      'createdAt': '注册时间',
                    }),
                    gap,
                    muted(
                      ctx,
                      '管理权限：${row['isAdmin'] == true ? '管理员' : '普通律师'} · ${enabling ? '已停用' : '已启用'}',
                    ),
                    gap,
                    CommitButton(action, () async {
                      if (!await confirm(
                            ctx,
                            '$action？',
                            enabling
                                ? '将允许此账号重新登录。'
                                : '该账号的登录会话将失效，正在排队或运行的相关任务也会停止。',
                            action: action,
                            danger: !enabling,
                          ) ||
                          !ctx.mounted) {
                        return;
                      }
                      await api.request(
                        'PATCH',
                        '/admin/users/${row['id']}/status',
                        data: {'status': enabling ? 'active' : 'disabled'},
                      );
                      if (ctx.mounted) Navigator.pop(ctx, true);
                    }),
                  ]);
                },
              ),
            );
            if (changed == true) reload();
          },
        ),
    ]),
  );
}

class _AdminAudit extends StatelessWidget {
  const _AdminAudit(this.api);
  final JurionaApi api;

  @override
  Widget build(BuildContext context) => Remote(
    () => api.items('/admin/audit-events'),
    (c, rows, reload) => page([
      heading(c, '最近的审计事件', icon(refreshIcon, '刷新审计日志', reload)),
      if (rows.isEmpty) muted(c, '暂无审计事件'),
      for (final row in rows)
        tile(
          c,
          join([row['action'], row['resourceType']]),
          glyph: lawIcon,
          sub: join([timeOf(row['createdAt']), row['result']]),
          tap: () => showPage(
            c,
            '审计事件',
            page([
              _adminDetails(c, row, const {
                'action': '操作',
                'resourceType': '资源类型',
                'resourceId': '资源编号',
                'actorId': '操作者编号',
                'result': '结果',
                'requestId': '请求编号',
                'createdAt': '时间',
              }),
            ]),
          ),
        ),
    ]),
  );
}

const _adminStatuses = {
  'queued': '排队中',
  'running': '处理中',
  'validating': '正在校验',
  'succeeded': '已成功',
  'completed': '已完成',
  'failed': '失败',
  'awaiting_approval': '待审批',
  'cancelled': '已取消',
};

class _AdminBackups extends StatelessWidget {
  const _AdminBackups(this.api, {this.restores = false});
  final JurionaApi api;
  final bool restores;

  @override
  Widget build(BuildContext context) => Remote(
    () => api.items(restores ? '/restores' : '/backups'),
    (c, rows, reload) => page([
      heading(
        c,
        restores ? '恢复校验记录' : '加密备份记录',
        icon(refreshIcon, '刷新记录', reload),
      ),
      if (restores) ...[
        muted(c, '可从成功的备份发起隔离校验。校验不会切换生产数据库。'),
        gap,
      ] else ...[
        CommitButton('创建加密备份', () async {
          if (!await confirm(
                c,
                '创建加密备份？',
                '服务器将把数据库和附件备份任务加入队列。',
                action: '创建备份',
              ) ||
              !c.mounted) {
            return;
          }
          final result = await api.post('/admin/backups', {}) as Json;
          if (!c.mounted) return;
          await showPage(
            c,
            '备份详情',
            _AdminBackupDetail(api, result['id'] as String),
          );
          reload();
        }),
        gap,
      ],
      if (rows.isEmpty) muted(c, '暂无记录'),
      for (final row in rows)
        tile(
          c,
          '${restores ? '恢复校验' : '加密备份'} · ${timeOf(row['createdAt'])}',
          glyph: caseIcon,
          sub: join([
            _adminStatuses[row['status']] ?? row['status'],
            row['id'],
          ]),
          tap: () async {
            await showPage(
              c,
              restores ? '恢复校验详情' : '备份详情',
              _AdminBackupDetail(api, row['id'], restores: restores),
            );
            reload();
          },
        ),
    ]),
  );
}

class _AdminBackupDetail extends StatelessWidget {
  const _AdminBackupDetail(this.api, this.id, {this.restores = false});
  final JurionaApi api;
  final String id;
  final bool restores;

  @override
  Widget build(BuildContext context) => Remote(
    () => api.get('/admin/${restores ? 'restores' : 'backups'}/$id'),
    (c, row, reload) => page([
      heading(
        c,
        _adminStatuses[row['status']] ?? '${row['status']}',
        icon(refreshIcon, '刷新状态', reload),
      ),
      _adminDetails(c, row, const {
        'id': '记录编号',
        'backupId': '关联备份',
        'createdAt': '提交时间',
        'completedAt': '完成时间',
        'sha256': '备份摘要',
        'errorMessage': '错误信息',
      }),
      gap,
      if (restores)
        muted(c, '恢复模式：隔离校验。生产数据库不受影响。')
      else if (row['artifactsReady'] == true)
        CommitButton('发起恢复校验', () async {
          if (!await confirm(
                c,
                '校验该备份？',
                '只在隔离环境中检查备份，不覆盖现有数据。',
                action: '开始校验',
              ) ||
              !c.mounted) {
            return;
          }
          final result =
              await api.post('/admin/restores', {'backupId': id}) as Json;
          if (c.mounted) {
            await showPage(
              c,
              '恢复校验详情',
              _AdminBackupDetail(api, result['id'] as String, restores: true),
            );
          }
        }),
    ]),
  );
}

class _AdminKey extends StatelessWidget {
  const _AdminKey(this.api);
  final JurionaApi api;

  @override
  Widget build(BuildContext context) => Remote(
    () => api.get('/admin/security/key'),
    (c, row, reload) => page([
      heading(c, '服务器密钥状态', icon(refreshIcon, '刷新密钥状态', reload)),
      _adminDetails(
        c,
        {
          ...row,
          'mode':
              const {
                'local_aes_gcm': '本地 AES-GCM',
                'vault_transit': 'Vault Transit',
              }[row['mode']] ??
              row['mode'],
        },
        const {'mode': '管理方式', 'keyVersion': '当前版本', 'description': '说明'},
      ),
      gap,
      muted(c, row['configured'] == true ? '已配置' : '未配置'),
      gap,
      if (row['configured'] == true && row['rotatable'] == true)
        CommitButton('轮换密钥', () async {
          if (!await confirm(
                c,
                '轮换服务器密钥？',
                '后续加密将使用新版本，已有数据仍需使用原密钥版本解密。',
                action: '确认轮换',
                danger: true,
              ) ||
              !c.mounted) {
            return;
          }
          final result = await api.post('/admin/security/key/rotate', {
            'confirmed': true,
          }) as Json;
          if (c.mounted) {
            await notify(c, '已轮换至版本 ${result['keyVersion'] ?? '—'}');
            reload();
          }
        })
      else
        muted(c, '当前配置不支持通过 App 轮换。'),
    ]),
  );
}

Widget _adminDetails(
  BuildContext c,
  Json row,
  Map<String, String> labels,
) => panel(
  c,
  Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 8,
    children: [
      for (final entry in labels.entries)
        if (row[entry.key] case final Object value
            when value.toString().isNotEmpty)
          SelectableText(
            '${entry.value}：${entry.key.endsWith('At') ? timeOf(value) : value}',
          ),
    ],
  ),
);
