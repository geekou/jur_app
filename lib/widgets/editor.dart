part of '../application.dart';

const kinds = {
  'litigation': '诉讼',
  'consultation': '咨询',
  'preservation': '保全',
  'filing': '立案',
  'other': '其他',
};
const stages = {
  'intake': '接案',
  'preparation': '准备',
  'trial': '审理',
  'execution': '执行',
  'closed': '已结案',
};
const statuses = {'pending': '待处理', 'completed': '已完成', 'cancelled': '已取消'};

class Field {
  const Field(
    this.id,
    this.label, {
    this.required = false,
    this.secret = false,
    this.lines = 1,
    this.choices,
    this.hint,
    this.initial = '',
    this.date = false,
    this.instant = false,
    this.section,
    this.suggestions = const {},
  });
  final String id, label, initial;
  final bool required, secret, date, instant;
  final int lines;
  final Map<String, String>? choices;
  final String? hint;
  final String? section;
  final Map<String, String> suggestions;
}

Widget input(
  BuildContext c,
  Field f,
  TextEditingController controller, {
  bool enabled = true,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 15),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '${f.label}${f.required ? ' *' : ''}',
        style: AppTextStyle.footnote.of(c, emphasized: true),
      ),
      const SizedBox(height: 6),
      TextField(
        enabled: enabled,
        controller: controller,
        obscureText: f.secret,
        maxLines: f.lines,
        autocorrect: false,
        enableSuggestions: !f.secret,
        decoration: InputDecoration(
          hintText:
              f.hint ??
              (f.instant
                  ? 'YYYY-MM-DD HH:mm'
                  : f.date
                  ? 'YYYY-MM-DD'
                  : f.label),
          filled: true,
          fillColor: SurfaceLevel.block.colorOf(c.colorScheme),
        ),
      ),
    ],
  ),
);
Future<bool> edit(
  BuildContext c,
  String title,
  List<Field> fields,
  Future<void> Function(Json) save, {
  Json initial = const {},
  String? note,
  String submit = '保存',
  bool bottomSheet = false,
  WidgetBuilder? extra,
}) async {
  final editor = Editor(fields, save, initial, note, submit, extra: extra);
  if (!bottomSheet) return await showPage<bool>(c, title, editor) ?? false;

  // Use the bottom presentation on desktop too; showFormSheet centers it there.
  return await sheetNavigatorOf(c).push<bool>(
        SnapSheetRoute<bool>(
          fitsContent: true,
          detents: const [0.76, 0.9],
          sheetBarrierColor: c.colorScheme.modalScrim,
          barrierLabel: UiLocalizations.of(c).close,
          builder: (context, _) => SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SheetToolBar(
                  appBar: SizedBox(
                    height: sheetToolbarHeight,
                    child: AppBar(
                      toolbarHeight: sheetToolbarHeight,
                      centerTitle: true,
                      title: Text(title),
                      leading: Center(
                        child: TonalButtonTheme(
                          size: TonalButtonSize.section,
                          child: icon(
                            Glyphs.close,
                            '关闭',
                            () => Navigator.maybePop(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                Flexible(child: editor),
              ],
            ),
          ),
        ),
      ) ??
      false;
}

class Editor extends StatefulWidget {
  const Editor(
    this.fields,
    this.save,
    this.initial,
    this.note,
    this.submit, {
    super.key,
    this.extra,
  });
  final List<Field> fields;
  final Future<void> Function(Json) save;
  final Json initial;
  final String? note;
  final String submit;
  final WidgetBuilder? extra;
  @override
  State<Editor> createState() => _EditorState();
}

class _EditorState extends State<Editor> {
  String initialText(Field field) {
    final text = widget.initial[field.id]?.toString() ?? field.initial;
    // A calendar date may arrive as midnight UTC. Keep the original day.
    return field.date ? text.split('T').first : text;
  }

  late final values = {
    for (final f in widget.fields)
      f.id: TextEditingController(text: initialText(f)),
  };
  bool busy = false;
  String? error;
  @override
  void dispose() {
    for (final v in values.values) {
      v.dispose();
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
      final body = <String, dynamic>{};
      for (final f in widget.fields) {
        var v = values[f.id]!.text;
        if (!f.secret) {
          v = v.trim();
        }
        if (f.required && v.trim().isEmpty) {
          throw Failure('请填写${f.label}');
        }
        if (f.instant || f.date) {
          if (v.isEmpty) {
            // PATCH: omit absent dates, explicitly clear a previously set date.
            if ((widget.initial[f.id] ?? '').toString().isNotEmpty) {
              body[f.id] = null;
            }
            continue;
          }
          final d = DateTime.tryParse(v);
          if (d == null ||
              (f.instant ? timeOf(v) : day(d)) != v ||
              v.length != (f.instant ? 16 : 10)) {
            throw Failure('请检查${f.label}格式');
          }
          if (f.instant) {
            v = d.toUtc().toIso8601String();
          }
        }
        if (v.isNotEmpty || (!f.secret && widget.initial.containsKey(f.id))) {
          body[f.id] = v;
        }
      }
      await widget.save(body);
      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = explain(e);
          busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Align(
      heightFactor: 1,
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 570),
          child: panel(
            context,
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.note != null) ...[muted(context, widget.note!), gap],
                for (final f in widget.fields) ...[
                  if (f.section case final section?) heading(context, section),
                  if (f.choices == null)
                    input(context, f, values[f.id]!, enabled: !busy)
                  else ...[
                    muted(context, f.label),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final x in f.choices!.entries)
                          if (values[f.id]!.text == x.key)
                            FilledButton(
                              onPressed: busy
                                  ? null
                                  : () => setState(
                                      () => values[f.id]!.text = x.key,
                                    ),
                              child: Text(x.value),
                            )
                          else
                            OutlinedButton(
                              onPressed: busy
                                  ? null
                                  : () => setState(
                                      () => values[f.id]!.text = x.key,
                                    ),
                              child: Text(x.value),
                            ),
                      ],
                    ),
                    gap,
                  ],
                  if (f.suggestions.isNotEmpty) ...[
                    PopupAnchor(
                      targetBuilder: (open) => TonalButton(
                        label: '选择常用${f.label}',
                        onPressed: busy ? null : open,
                      ),
                      popupBuilder: (_) => PopupMenu(
                        items: [
                          for (final item in f.suggestions.entries)
                            PopupMenuItem(
                              label: item.value,
                              onPressed: () => values[f.id]!.text = item.key,
                            ),
                        ],
                      ),
                    ),
                    gap,
                  ],
                ],
                if (widget.extra case final extra?) ...[
                  AbsorbPointer(absorbing: busy, child: extra(context)),
                  gap,
                ],
                if (error != null) ...[
                  Text(
                    error!,
                    style: TextStyle(color: context.colorScheme.error),
                  ),
                  gap,
                ],
                FilledButton(
                  key: ValueKey(busy),
                  onPressed: busy ? null : submit,
                  child: busy ? const ActivityIndicator() : Text(widget.submit),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
