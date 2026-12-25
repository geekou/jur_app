part of '../application.dart';

class MonthView extends StatefulWidget {
  const MonthView(this.selected, this.counts, this.changed, {super.key});
  final DateTime? selected;
  final Map<String, int> counts;
  final ValueChanged<DateTime?> changed;
  @override
  State<MonthView> createState() => _MonthState();
}

class _MonthState extends State<MonthView> {
  late DateTime month = widget.selected ?? DateTime.now();
  void move(int offset) {
    setState(() => month = DateTime(month.year, month.month + offset));
    widget.changed(null);
  }

  @override
  Widget build(BuildContext c) {
    final first = DateTime(month.year, month.month);
    final skip = first.weekday - 1;
    final n = DateTime(first.year, first.month + 1, 0).day;
    final today = day(DateTime.now());
    final scheme = c.colorScheme;
    Widget cell(int i) {
      final d = DateTime(first.year, first.month, i);
      final id = day(d);
      final selected = widget.selected != null && id == day(widget.selected!);
      final count = widget.counts[id] ?? 0;
      return Expanded(
        child: i < 1 || i > n
            ? const SizedBox.shrink()
            : Semantics(
                label: '$id，$count 项',
                selected: selected,
                button: true,
                child: PressRegion(
                  shape: AppShape.md,
                  fill: selected
                      ? scheme.primary
                      : today == id
                      ? scheme.primaryContainer
                      : null,
                  onTap: () => widget.changed(selected ? null : d),
                  child: SizedBox(
                    height: 40,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          '$i',
                          style: AppTextStyle.subheadline
                              .of(c, emphasized: today == id)
                              .copyWith(
                                color: selected
                                    ? scheme.onPrimary
                                    : scheme.onSurface,
                              ),
                        ),
                        const SizedBox(height: 3),
                        SizedBox.square(
                          dimension: 5,
                          child: count == 0
                              ? null
                              : Surface(
                                  shape: AppShape.circle,
                                  color: selected
                                      ? scheme.onPrimary
                                      : scheme.primary,
                                  child: const SizedBox.expand(),
                                ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
      );
    }

    return panel(
      c,
      Column(
        children: [
          Row(
            children: [
              icon(Glyphs.chevronBack, '上个月', () => move(-1)),
              Expanded(
                child: Center(
                  child: Text(
                    '${month.year} 年 ${month.month} 月',
                    style: AppTextStyle.headline.of(c),
                  ),
                ),
              ),
              icon(Glyphs.chevronForward, '下个月', () => move(1)),
            ],
          ),
          Row(
            children: [
              for (final d in '一二三四五六日'.split(''))
                Expanded(child: Center(child: muted(c, d))),
            ],
          ),
          for (int i = 1 - skip; i <= n; i += 7)
            Row(children: [for (var j = 0; j < 7; j++) cell(i + j)]),
          Row(
            children: [
              TextButton(
                onPressed: () {
                  setState(() => month = DateTime.now());
                  widget.changed(month);
                },
                child: const Text('今天'),
              ),
              const Spacer(),
              TextButton(
                onPressed: () => widget.changed(null),
                child: Text(widget.selected == null ? '显示全部日期' : '清除日期筛选'),
              ),
            ],
          ),
        ],
      ),
      inset: 8,
    );
  }
}

Future<void> saveTemplate(BuildContext c, JurionaApi api, Json template) async {
  final target = await showPage<String>(
    c,
    '选择我的案件',
    Lookup(
      '搜索案件',
      (q) => Remote(
        () => api.items('/cases', {'q': q}),
        (ctx, rows, _) => page([
          for (final x in rows)
            if (x['isOwner'] == true)
              caseTile(ctx, x, () => Navigator.pop(ctx, x['id'])),
          if (!rows.any((x) => x['isOwner'] == true)) muted(ctx, '暂无本人主办的案件'),
        ]),
      ),
    ),
  );
  if (target == null || !c.mounted) return;
  if (await edit(
        c,
        '编辑文书副本',
        [
          Field('title', '文书名称', required: true, initial: template['name']),
          Field(
            'content',
            '文书正文',
            lines: 16,
            required: true,
            initial: template['content'] ?? '',
          ),
        ],
        (b) async {
          await api.request(
            'POST',
            '/cases/$target/documents',
            data: FormData.fromMap({
              'title': b['title'],
              'visibility': 'private',
              'downloadAllowed': 'false',
              'file': MultipartFile.fromBytes(
                utf8.encode(b['content']),
                filename:
                    '${b['title'].toString().replaceAll(RegExp(r'[/\\]'), '_')}.txt',
                contentType: DioMediaType('text', 'plain'),
              ),
            }),
          );
        },
        note: '保存为该案的私人 TXT 材料，原始模板保持不变。',
      ) &&
      c.mounted) {
    await notify(c, '已提交到案件材料，等待文件扫描。');
  }
}
