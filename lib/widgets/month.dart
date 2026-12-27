part of '../application.dart';

class MonthView extends StatefulWidget {
  const MonthView({
    required this.month,
    required this.selected,
    required this.marker,
    required this.countOn,
    required this.onDateChanged,
    required this.onMonthChanged,
    super.key,
  });
  final DateTime month;
  final DateTime? selected;
  final Glyph marker;
  final int Function(DateTime) countOn;
  final ValueChanged<DateTime?> onDateChanged;
  final ValueChanged<DateTime> onMonthChanged;
  @override
  State<MonthView> createState() => _MonthState();
}

class _MonthState extends State<MonthView> with SingleTickerProviderStateMixin {
  static const _paperRadius = BorderRadius.all(Radius.circular(24));
  static const _headerHeight = 54.0;
  static const _paperHeight = 351.0;
  static const _dragDistance = _paperHeight * .88;
  static const _turnDuration = Duration(milliseconds: 440);
  final _paperKey = GlobalKey();
  late final _lift = AnimationController(vsync: this);
  DateTime? _target;
  ui.Image? _sheet;

  @override
  void dispose() {
    _lift.dispose();
    _sheet?.dispose();
    super.dispose();
  }

  DateTime adjacentMonth(int direction) =>
      DateTime(widget.month.year, widget.month.month + direction);

  void startTurn(DateTime target) {
    final paper = _paperKey.currentContext?.findRenderObject();
    if (context.motionDuration(_turnDuration) != Duration.zero &&
        paper is RenderRepaintBoundary &&
        paper.hasSize) {
      _sheet = paper.toImageSync(
        pixelRatio: math.min(MediaQuery.devicePixelRatioOf(context), 2),
      );
    }
    _lift.value = 0;
    setState(() => _target = target);
  }

  void turnTo(DateTime target, {DateTime? select}) {
    if (_target != null) return;
    if (target == widget.month) {
      if (select != null) widget.onDateChanged(select);
      return;
    }
    if (target != adjacentMonth(1) && target != adjacentMonth(-1)) {
      widget.onMonthChanged(target);
      if (select != null) widget.onDateChanged(select);
      return;
    }
    startTurn(target);
    finishTurn(true, select: select);
  }

  void finishTurn(bool changeMonth, {DateTime? select}) {
    final target = _target;
    if (target == null || _lift.isAnimating) return;
    void complete() {
      if (!mounted) return;
      final sheet = _sheet;
      setState(() {
        _sheet = null;
        _target = null;
      });
      sheet?.dispose();
      if (changeMonth) widget.onMonthChanged(target);
      if (select != null) widget.onDateChanged(select);
    }

    if (_sheet == null) {
      complete();
      return;
    }
    unawaited(
      _lift
          .animateTo(
            changeMonth ? 1 : 0,
            duration: changeMonth
                ? _turnDuration * (1 - _lift.value * .65)
                : const Duration(milliseconds: 260),
            curve: Easing.standardDecelerate,
          )
          .then((_) => complete()),
    );
  }

  @override
  Widget build(BuildContext c) {
    final colors = c.colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final paper = Color.alphaBlend(
      dark ? const Color(0x0CDEC8AA) : const Color(0x14E8D1A9),
      SurfaceLevel.card.colorOf(colors),
    );
    final edge = colors.outlineVariant.withValues(alpha: dark ? .58 : .35);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final sheet = _sheet;
    final turning = _target != null;
    return Column(
      children: [
        SizedBox(
          height: _paperHeight + 21,
          child: Stack(
            children: [
              for (final (inset, bottom) in const [(8.0, 0.0), (4.0, 4.0)])
                Positioned(
                  left: inset,
                  right: inset,
                  top: 20,
                  bottom: bottom,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Color.alphaBlend(edge, paper),
                      borderRadius: _paperRadius,
                      border: Border.all(color: edge),
                      boxShadow: [
                        if (bottom == 0)
                          BoxShadow(
                            color: colors.shadow.withValues(
                              alpha: dark ? .36 : .16,
                            ),
                            offset: const Offset(0, 8),
                            blurRadius: 18,
                          ),
                      ],
                    ),
                  ),
                ),
              Positioned(
                top: 13,
                left: 0,
                right: 0,
                height: _paperHeight,
                child: IgnorePointer(
                  ignoring: turning,
                  child: ExcludeSemantics(
                    excluding: turning,
                    child: RepaintBoundary(
                      key: _paperKey,
                      child: monthPage(
                        c,
                        sheet == null ? widget.month : _target!,
                        today,
                        paper,
                        edge,
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 13,
                left: 0,
                right: 0,
                height: _paperHeight,
                child: IgnorePointer(
                  child: sheet == null
                      ? const SizedBox.shrink()
                      : RepaintBoundary(
                          child: CustomPaint(
                            key: const ValueKey('calendar-turning-paper'),
                            painter: _PaperCurl(_lift, sheet, paper, dark),
                          ),
                        ),
                ),
              ),
              Positioned(
                top: 18,
                left: 8,
                right: 8,
                height: _headerHeight,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    icon(
                      Glyphs.chevronBack,
                      '上个月',
                      turning ? null : () => turnTo(adjacentMonth(-1)),
                    ),
                    icon(
                      Glyphs.chevronForward,
                      '下个月',
                      turning ? null : () => turnTo(adjacentMonth(1)),
                    ),
                  ],
                ),
              ),
              Positioned(
                key: const ValueKey('calendar-page-edge'),
                left: 8,
                right: 8,
                bottom: 1,
                height: 34,
                child: Semantics(
                  label: '向上拖动纸页底边，翻到下个月',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    dragStartBehavior: DragStartBehavior.down,
                    onTap: () => turnTo(adjacentMonth(1)),
                    onVerticalDragStart: (_) {
                      if (_target == null) startTurn(adjacentMonth(1));
                    },
                    onVerticalDragUpdate: (details) {
                      if (_target == null || _lift.isAnimating) return;
                      _lift.value =
                          (_lift.value - details.delta.dy / _dragDistance)
                              .clamp(0.0, .99);
                    },
                    onVerticalDragEnd: (details) {
                      final velocity = details.primaryVelocity ?? 0;
                      finishTurn(
                        _lift.value > .42 ||
                            (_lift.value > .09 && velocity < -500),
                      );
                    },
                    onVerticalDragCancel: () => finishTurn(false),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 18,
                right: 18,
                height: 27,
                child: IgnorePointer(
                  child: CustomPaint(painter: _CalendarRings(dark)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            TextButton(
              onPressed: turning
                  ? null
                  : () => turnTo(
                      DateTime(today.year, today.month),
                      select: today,
                    ),
              child: const Text('今天'),
            ),
            if (widget.selected != null)
              TextButton(
                onPressed: turning ? null : () => widget.onDateChanged(null),
                child: const Text('清除日期筛选'),
              ),
          ],
        ),
      ],
    );
  }

  Widget monthPage(
    BuildContext c,
    DateTime first,
    DateTime today,
    Color paper,
    Color edge,
  ) {
    final skip = first.weekday - 1;
    final days = DateTime(first.year, first.month + 1, 0).day;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: paper,
        borderRadius: _paperRadius,
        border: Border.all(color: edge),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
        child: Column(
          children: [
            SizedBox(
              height: _headerHeight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(43, 10, 43, 0),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text.rich(
                      TextSpan(
                        text: '${first.month} 月',
                        children: [
                          TextSpan(
                            text: '   ${first.year} 年',
                            style: AppTextStyle.footnote
                                .of(c)
                                .copyWith(
                                  color: c.colorScheme.onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                      style: AppTextStyle.title2.of(c, emphasized: true),
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(
              height: 26,
              child: Row(
                children: [
                  for (final weekday in '一二三四五六日'.split(''))
                    Expanded(
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: muted(c, weekday),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              height: 1,
              child: ColoredBox(color: edge, child: const SizedBox.expand()),
            ),
            const SizedBox(height: 4),
            for (var week = 0; week < 6; week++)
              Expanded(
                child: Row(
                  children: [
                    for (var weekday = 0; weekday < 7; weekday++)
                      Expanded(
                        child: dateCell(
                          c,
                          first,
                          week * 7 + weekday - skip + 1,
                          days,
                          today,
                        ),
                      ),
                  ],
                ),
              ),
            SizedBox(
              height: 24,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: c.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: const SizedBox(width: 28, height: 3),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget dateCell(
    BuildContext c,
    DateTime month,
    int number,
    int days,
    DateTime today,
  ) {
    if (number < 1 || number > days) return const SizedBox.shrink();
    final date = DateTime(month.year, month.month, number);
    final selected = widget.selected == date;
    final isToday = date == today;
    final count = widget.countOn(date);
    final colors = c.colorScheme;
    final accent = selected ? colors.onPrimary : colors.primary;
    return Semantics(
      label: '${day(date)}，$count 项${isToday ? '，今天' : ''}',
      selected: selected,
      button: true,
      child: Padding(
        padding: const EdgeInsets.all(2),
        child: PressRegion(
          shape: AppShape.md,
          fill: selected
              ? colors.primary
              : isToday || count > 0
              ? colors.primaryContainer.withValues(alpha: isToday ? .85 : .5)
              : null,
          onTap: () => widget.onDateChanged(selected ? null : date),
          child: SizedBox.expand(
            child: Center(
              child: ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$number',
                        style: AppTextStyle.subheadline
                            .of(c, emphasized: selected || isToday || count > 0)
                            .copyWith(
                              color: selected || isToday
                                  ? accent
                                  : colors.onSurface,
                            ),
                      ),
                      if (count > 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: 2,
                          children: [
                            GlyphIcon(widget.marker, size: 12, color: accent),
                            if (count > 1)
                              Text(
                                '$count',
                                style: AppTextStyle.caption2
                                    .of(c)
                                    .copyWith(color: accent),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PaperCurl extends CustomPainter {
  _PaperCurl(this.lift, this.image, this.paper, this.dark)
    : super(repaint: lift);

  final Animation<double> lift;
  final ui.Image image;
  final Color paper;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = lift.value;
    final bounds = Offset.zero & size;
    final imageWidth = image.width.toDouble(),
        imageHeight = image.height.toDouble();
    if (progress == 0) {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, imageWidth, imageHeight),
        bounds,
        Paint(),
      );
      return;
    }
    if (progress == 1) return;

    // Unroll the sheet along a moving cylinder. Its front maps to the original
    // calendar; once it rolls past the crest, the back faces the viewer.
    final height = size.height;
    final radius = height * .12;
    final fold = height - progress * (height + 2 * radius);
    final crest = fold + radius;
    final center = size.width / 2;
    final flatEnd = fold.clamp(0.0, height);
    final frontEnd = (fold + radius * math.pi / 2).clamp(0.0, height);
    final curlEnd = (fold + radius * math.pi).clamp(0.0, height);
    final black = const Color(0xFF000000);
    final highlight = const Color(0xFFFFFFFF);

    (Offset, Offset, double) project(double y) {
      final angle = ((y - fold) / radius).clamp(0.0, math.pi);
      final depth = radius * (1 - math.cos(angle));
      final projectedY = y <= fold
          ? y
          : fold +
                radius * math.sin(angle) -
                math.max(0, y - fold - math.pi * radius);
      final taper = depth * .18;
      final corner = math.max(0.0, 20 - (height - y));
      final inset = taper + 20 - math.sqrt(400 - corner * corner);
      return (
        Offset(inset, projectedY),
        Offset(size.width - inset, projectedY),
        angle,
      );
    }

    canvas.save();
    canvas.clipRect(bounds);
    final shadow = Rect.fromLTRB(
      0,
      crest - 2,
      size.width,
      crest + radius * .85,
    );
    canvas.drawRect(
      shadow,
      Paint()
        ..shader = ui.Gradient.linear(
          Offset(center, shadow.top),
          Offset(center, shadow.bottom),
          [
            black.withValues(alpha: math.min(progress * 1.8, dark ? .54 : .31)),
            black.withValues(alpha: 0),
          ],
        ),
    );

    if (frontEnd > 0) {
      final positions = <Offset>[], texture = <Offset>[], shades = <Color>[];
      for (final y in [
        if (flatEnd > 0) 0.0,
        ..._paperRows(flatEnd, frontEnd),
      ]) {
        final (left, right, angle) = project(y);
        final shade = Color.lerp(
          highlight,
          const Color(0xFFBFC1C7),
          math.sin(angle),
        )!;
        positions.addAll([left, right]);
        texture.addAll([
          Offset(0, y / height * imageHeight),
          Offset(imageWidth, y / height * imageHeight),
        ]);
        shades.addAll([shade, shade]);
      }
      final shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
      );
      canvas.drawVertices(
        ui.Vertices(
          ui.VertexMode.triangleStrip,
          positions,
          textureCoordinates: texture,
          colors: shades,
        ),
        BlendMode.modulate,
        Paint()..shader = shader,
      );
      shader.dispose();
    }

    if (frontEnd < height) {
      final positions = <Offset>[], shades = <Color>[];
      final back = Color.lerp(
        paper,
        dark ? black : const Color(0xFFDDCDB5),
        .22,
      )!;
      for (final y in [
        ..._paperRows(frontEnd, curlEnd),
        if (curlEnd < height) height,
      ]) {
        final (left, right, angle) = project(y);
        final shade = Color.lerp(
          back,
          highlight,
          math.sin(angle) * (dark ? .16 : .62),
        )!;
        positions.addAll([left, right]);
        shades.addAll([shade, shade]);
      }
      canvas.drawVertices(
        ui.Vertices(ui.VertexMode.triangleStrip, positions, colors: shades),
        BlendMode.dst,
        Paint(),
      );
    }
    canvas.restore();
  }

  Iterable<double> _paperRows(double start, double end) sync* {
    const strips = 16;
    for (var i = 0; i <= strips; i++) {
      yield start + (end - start) * i / strips;
    }
  }

  @override
  bool shouldRepaint(_PaperCurl old) =>
      old.image != image || old.paper != paper || old.dark != dark;
}

class _CalendarRings extends CustomPainter {
  const _CalendarRings(this.dark);
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final count = (size.width / 34).round().clamp(5, 13);
    final hole = Paint()..color = Color(dark ? 0xFF14171D : 0xFFB6B0A8);
    final metal = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2;
    for (var i = 0; i < count; i++) {
      final x = size.width * (i + .5) / count;
      canvas.drawOval(
        Rect.fromCenter(center: Offset(x, 23), width: 10, height: 5),
        hole,
      );
      final ring = Rect.fromCenter(center: Offset(x, 12), width: 7, height: 20);
      metal.shader = ui.Gradient.linear(
        ring.centerLeft,
        ring.centerRight,
        const [Color(0xFF767A83), Color(0xFFF6F7F8), Color(0xFF8D9099)],
        const [0, .48, 1],
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(ring, const Radius.circular(5)),
        metal,
      );
    }
  }

  @override
  bool shouldRepaint(_CalendarRings oldDelegate) => dark != oldDelegate.dark;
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
