part of '../application.dart';

const gap = SizedBox(height: 12);
Widget icon(Glyph g, String label, VoidCallback? tap) =>
    IconButton(tooltip: label, onPressed: tap, icon: GlyphIcon(g));
Widget muted(BuildContext c, String text) => Text(
  text,
  style: AppTextStyle.footnote
      .of(c)
      .copyWith(color: c.colorScheme.onSurfaceVariant),
);
Widget heading(BuildContext c, String text, [Widget? action]) => Padding(
  padding: const EdgeInsets.only(top: 18, bottom: 9),
  child: Row(
    children: [
      Expanded(child: Text(text, style: AppTextStyle.headline.of(c))),
      ?action,
    ],
  ),
);
Widget panel(
  BuildContext c,
  Widget child, {
  double inset = 16,
  bool active = false,
}) => SurfaceScope(
  level: SurfaceLevel.card,
  child: Surface(
    shape: AppShape.lg,
    color: active
        ? c.colorScheme.primaryContainer
        : SurfaceLevel.card.colorOf(c.colorScheme),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: EdgeInsets.all(inset), child: child),
  ),
);
Widget tile(
  BuildContext c,
  String title, {
  String? sub,
  Glyph? glyph,
  VoidCallback? tap,
  Widget? end,
  bool selected = false,
  Widget? titleWidget,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 7),
  child: panel(
    c,
    PressRegion(
      onTap: tap,
      shape: AppShape.lg,
      child: ListRow(
        minHeight: 56,
        leading: glyph == null
            ? null
            : GlyphIcon(glyph, color: c.colorScheme.primary),
        title:
            titleWidget ??
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: sub == null || sub.isEmpty
            ? null
            : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing:
            end ??
            (tap == null
                ? null
                : const GlyphIcon(Glyphs.chevronForward, size: 16)),
      ),
    ),
    inset: 0,
    active: selected,
  ),
);
Widget page(List<Widget> children) => Align(
  alignment: Alignment.topCenter,
  child: ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 960),
    child: ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 28),
      children: children,
    ),
  ),
);
Widget bar(
  BuildContext c,
  String name, {
  Widget? leading,
  List<Widget> actions = const [],
}) => _topBarRow(c, [
  ?leading,
  const SizedBox(width: 5),
  Expanded(
    child: Text(
      name,
      style: AppTextStyle.pageTitle.of(c),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  ),
  ...actions,
]);

Widget _topBarRow(BuildContext c, List<Widget> children) {
  final title = AppTextStyle.pageTitle;
  final scaledLeading =
      MediaQuery.textScalerOf(c).scale(title.size) * title.leading / title.size;
  return Padding(
    padding: const EdgeInsets.fromLTRB(12, 7, 12, 7),
    child: ConstrainedBox(
      // Reserve the same space even on tabs without a leading button.
      constraints: BoxConstraints(
        minHeight: ViewScope.isMobileOf(c)
            ? math.max(kMinInteractiveDimension, scaledLeading)
            : 0,
      ),
      child: Row(children: children),
    ),
  );
}

Widget screen(BuildContext c, Widget child) => Surface(
  color: SurfaceLevel.page.colorOf(c.colorScheme),
  child: SafeArea(
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(c).bottom),
      child: child,
    ),
  ),
);
Future<T?> showPage<T>(BuildContext c, String title, Widget body) =>
    Navigator.of(c).push<T>(
      HomeRoute<T>(
        builder: (ctx) => screen(
          ctx,
          Column(
            children: [
              bar(
                ctx,
                title,
                leading: icon(
                  Glyphs.chevronBack,
                  '返回',
                  () => Navigator.pop(ctx),
                ),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
Future<bool> confirm(
  BuildContext c,
  String title,
  String content, {
  String action = '确定',
  bool danger = false,
}) async =>
    await showFloatingDialog<bool>(
      context: c,
      child: Builder(
        builder: (ctx) => AlertDialog(
          title: title,
          destructive: danger,
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(action),
            ),
          ],
          child: Text(content),
        ),
      ),
    ) ??
    false;
Future<void> notify(BuildContext c, String message) => showFloatingDialog<void>(
  context: c,
  child: Builder(
    builder: (ctx) => AlertDialog(
      title: '提示',
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('知道了'),
        ),
      ],
      child: Text(message),
    ),
  ),
);
Future<void> guard(BuildContext c, Future<void> Function() job) async {
  try {
    await job();
  } catch (e) {
    if (c.mounted) {
      await notify(c, explain(e));
    }
  }
}

class Remote<T> extends StatefulWidget {
  const Remote(this.load, this.render, {super.key});
  final Future<T> Function() load;
  final Widget Function(BuildContext, T, VoidCallback) render;
  @override
  State<Remote<T>> createState() => _RemoteState<T>();
}

class _RemoteState<T> extends State<Remote<T>> {
  late Future<T> result = widget.load();
  void refresh() {
    if (mounted) {
      final next = widget.load();
      setState(() {
        result = next;
      });
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: result,
    builder: (c, s) {
      if (s.connectionState != ConnectionState.done) {
        return const Center(child: ActivityIndicator());
      }
      if (s.hasError) {
        return Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(explain(s.error!)),
                gap,
                TonalButton(label: '重试', onPressed: refresh),
              ],
            ),
          ),
        );
      }
      return widget.render(c, s.requireData, refresh);
    },
  );
}

class Lookup extends StatefulWidget {
  const Lookup(this.hint, this.buildResults, {super.key});
  final String hint;
  final Widget Function(String) buildResults;
  @override
  State<Lookup> createState() => _LookupState();
}

class _LookupState extends State<Lookup> {
  Timer? timer;
  String query = '';
  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
        child: SearchField(
          hintText: widget.hint,
          onChanged: (s) {
            timer?.cancel();
            timer = Timer(
              const Duration(milliseconds: 300),
              () => setState(() => query = s.trim()),
            );
          },
        ),
      ),
      Expanded(
        child: KeyedSubtree(
          key: ValueKey(query),
          child: widget.buildResults(query),
        ),
      ),
    ],
  );
}

Future<T?> drawer<T>(BuildContext c, Widget child) {
  final mobile = ViewScope.isMobileOf(c);
  return showGeneralDialog<T>(
    context: c,
    barrierDismissible: true,
    barrierLabel: '收起菜单',
    barrierColor: c.colorScheme.modalScrim,
    transitionDuration: const Duration(milliseconds: 240),
    transitionBuilder: (_, a, _, w) => SlideTransition(
      position: Tween(
        begin: const Offset(-1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: a, curve: Easing.standard)),
      child: w,
    ),
    pageBuilder: (ctx, _, _) {
      final colors = ctx.colorScheme;
      final panel = Align(
        alignment: Alignment.centerLeft,
        child: SizedBox(
          width: math.min(316, MediaQuery.sizeOf(ctx).width * .84),
          height: double.infinity,
          child: Surface(
            color:
                (mobile ? SurfaceLevel.floatingOf(colors) : SurfaceLevel.page)
                    .colorOf(colors),
            shape: mobile
                ? AppShape.xl.copyWith(
                    side: BorderSide(color: colors.outlineVariant),
                  )
                : AppShape.xl,
            clipBehavior: mobile ? Clip.antiAlias : Clip.none,
            child: mobile ? child : SafeArea(child: child),
          ),
        ),
      );
      return mobile
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: panel,
              ),
            )
          : panel;
    },
  );
}

Widget menuBody(BuildContext c, String title, List<Widget> children) => Column(
  children: [
    bar(
      c,
      title,
      actions: [icon(Glyphs.close, '收起菜单', () => Navigator.pop(c))],
    ),
    Expanded(child: page(children)),
  ],
);
String join(Iterable<dynamic> parts) =>
    parts.where((e) => e != null && e.toString().isNotEmpty).join(' · ');
String day(DateTime d) => d.toIso8601String().substring(0, 10);
String timeOf(dynamic raw) {
  if (raw == null) {
    return '';
  }
  final text = raw.toString();
  if (text.length <= 10) {
    return text;
  }
  final local = DateTime.tryParse(text)?.toLocal();
  return local == null ? text : local.toString().substring(0, 16);
}
