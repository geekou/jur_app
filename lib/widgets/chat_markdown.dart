part of '../application.dart';

class _ChatMarkdown extends StatefulWidget {
  const _ChatMarkdown(this.text, {this.sources = const []});
  final String text;
  final List<_AiSource> sources;

  @override
  State<_ChatMarkdown> createState() => _ChatMarkdownState();
}

class _ChatMarkdownState extends State<_ChatMarkdown> {
  late var nodes = parse();
  final links = <TapGestureRecognizer>[];

  List<md.Node> parse() =>
      md.Document(extensionSet: md.ExtensionSet.gitHubFlavored)
          .parse(widget.text);

  @override
  void didUpdateWidget(covariant _ChatMarkdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.text != oldWidget.text) nodes = parse();
  }

  void clearLinks() {
    for (final link in links) {
      link.dispose();
    }
    links.clear();
  }

  @override
  void dispose() {
    clearLinks();
    super.dispose();
  }

  TextSpan inline(
    md.Node node, {
    TextStyle? style,
    TapGestureRecognizer? link,
    bool citations = true,
  }) {
    if (node is! md.Element) {
      if (link == null && citations && widget.sources.isNotEmpty) {
        final spans = <TextSpan>[];
        node.textContent.splitMapJoin(
          RegExp(r'\[(\d{1,2})\]'),
          onMatch: (match) {
            final number = int.parse(match[1]!);
            final source = widget.sources
                .where((item) => item.number == number)
                .firstOrNull;
            if (source == null) {
              spans.add(TextSpan(text: match[0]));
            } else {
              final tap = TapGestureRecognizer()
                ..onTap = () => _openAiSource(context, source);
              links.add(tap);
              spans.add(
                TextSpan(
                  text: match[0],
                  style: TextStyle(
                    color: context.colorScheme.primary,
                    decoration: TextDecoration.underline,
                  ),
                  recognizer: tap,
                ),
              );
            }
            return '';
          },
          onNonMatch: (text) {
            if (text.isNotEmpty) spans.add(TextSpan(text: text));
            return '';
          },
        );
        return TextSpan(style: style, children: spans);
      }
      return TextSpan(text: node.textContent, style: style, recognizer: link);
    }
    final c = context;
    style = switch (node.tag) {
      'strong' => style?.merge(AppTextStyle.emphasis) ?? AppTextStyle.emphasis,
      'em' => (style ?? const TextStyle()).copyWith(
        fontStyle: FontStyle.italic,
      ),
      'del' => (style ?? const TextStyle()).copyWith(
        decoration: TextDecoration.lineThrough,
      ),
      'code' => (style ?? const TextStyle()).copyWith(
        fontFamily: 'monospace',
        backgroundColor: SurfaceLevel.block.colorOf(c.colorScheme),
      ),
      _ => style,
    };
    if (node.tag == 'br') return const TextSpan(text: '\n');
    if (node.tag == 'img') {
      return TextSpan(text: node.attributes['alt'] ?? '图片', style: style);
    }
    if (node.tag == 'a') {
      final uri = Uri.tryParse(node.attributes['href'] ?? '');
      if (uri != null &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          ['http', 'https'].contains(uri.scheme)) {
        style = (style ?? const TextStyle()).copyWith(
          color: c.colorScheme.primary,
          decoration: TextDecoration.underline,
        );
        link = TapGestureRecognizer()
          ..onTap = () => guard(c, () async {
            if (!await confirm(c, '打开外部链接？', uri.toString(), action: '打开')) {
              return;
            }
            if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
              throw const Failure('无法打开链接');
            }
          });
        links.add(link);
      }
    }
    return TextSpan(
      style: style,
      children: [
        for (final child in node.children ?? const [])
          inline(
            child,
            link: link,
            citations: citations && node.tag != 'code' && node.tag != 'a',
          ),
      ],
    );
  }

  Widget block(md.Node node) {
    final c = context;
    if (node is! md.Element) return Text(node.textContent);
    final children = node.children ?? const [];
    switch (node.tag) {
      case 'h1':
      case 'h2':
      case 'h3':
      case 'h4':
      case 'h5':
      case 'h6':
        return Text.rich(
          inline(node),
          style:
              (node.tag == 'h1' ? AppTextStyle.title3 : AppTextStyle.headline)
                  .of(c, emphasized: true),
        );
      case 'ul':
      case 'ol':
        final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            for (final (i, item) in children.indexed)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  Text(node.tag == 'ol' ? '${start + i}.' : '•'),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: 4,
                      children: [
                        for (final child
                            in (item as md.Element).children ?? const [])
                          block(child),
                      ],
                    ),
                  ),
                ],
              ),
          ],
        );
      case 'blockquote':
        return panel(
          c,
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 6,
            children: [for (final child in children) block(child)],
          ),
          inset: 12,
        );
      case 'pre':
        return panel(
          c,
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              node.textContent.trimRight(),
              style: AppTextStyle.callout
                  .of(c)
                  .copyWith(fontFamily: 'monospace'),
            ),
          ),
          inset: 12,
        );
      case 'hr':
        return const Divider();
      case 'table':
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Table(
            defaultColumnWidth: const FixedColumnWidth(156),
            border: TableBorder(
              horizontalInside: BorderSide(color: c.colorScheme.outlineVariant),
            ),
            children: [
              for (final section in children.whereType<md.Element>())
                for (final row
                    in (section.children ?? const []).whereType<md.Element>())
                  TableRow(
                    children: [
                      for (final cell in row.children ?? const [])
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Text.rich(
                            inline(cell),
                            style: AppTextStyle.footnote.of(
                              c,
                              emphasized: section.tag == 'thead',
                            ),
                          ),
                        ),
                    ],
                  ),
            ],
          ),
        );
      default:
        return Text.rich(inline(node));
    }
  }

  @override
  Widget build(BuildContext c) {
    clearLinks();
    return SelectionArea(
      child: DefaultTextStyle.merge(
        style: AppTextStyle.body.of(c),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [for (final node in nodes) block(node)],
        ),
      ),
    );
  }
}
