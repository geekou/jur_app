part of '../application.dart';

String minorUnits(Object value) {
  final number = BigInt.parse(value.toString());
  final digits = number.abs().toString().padLeft(3, '0');
  return '${number.isNegative ? '-' : ''}${digits.substring(0, digits.length - 2)}.${digits.substring(digits.length - 2)}';
}

class Calculation extends StatelessWidget {
  const Calculation(this.title, this.result, {super.key});
  final String title;
  final Json result;
  @override
  Widget build(BuildContext context) {
    final c = context;
    final input = result['input'] as Json? ?? {};
    final lines = <String>[
      title,
      '${result['result']} 元',
      for (final entry in input.entries)
        '${const {'amount': '标的金额', 'principal': '本金', 'startDate': '起始日期', 'endDate': '结束日期'}[entry.key] ?? entry.key}：${entry.value}',
      if (result['days'] != null) '计息天数：${result['days']}',
      for (final item in result['detail'] ?? [])
        join([
          item['basis'],
          if (item['fromMinor'] != null)
            '${minorUnits(item['fromMinor'])} 至 ${minorUnits(item['toMinor'])} 元',
          if (item['rateBps'] != null) '费率 ${minorUnits(item['rateBps'])}%',
          if (item['fee'] != null) '费用 ${item['fee']} 元',
          if (item['amount'] != null) '${item['amount']} 元',
          if (item['dailyRate'] != null) '日利率 ${item['dailyRate']}',
        ]),
      if (result['rounding'] != null) result['rounding'],
      '计算结果仅供参考，请由律师复核。',
    ];
    return page([
      heading(c, title),
      panel(
        c,
        Text(
          lines[1],
          style: AppTextStyle.title1
              .of(c)
              .copyWith(color: c.colorScheme.primary),
        ),
      ),
      gap,
      for (final line in lines.skip(2)) ...[SelectableText(line), gap],
      TonalButton(
        label: '复制明细',
        glyph: Glyphs.copy,
        onPressed: () => guard(c, () async {
          await Clipboard.setData(ClipboardData(text: lines.join('\n')));
          if (c.mounted) await notify(c, '已复制明细');
        }),
      ),
    ]);
  }
}
