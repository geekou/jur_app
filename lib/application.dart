import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart'
    show
        Clipboard,
        ClipboardData,
        MethodChannel,
        MissingPluginException,
        TextInputAction;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' as zip;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:markdown/markdown.dart' as md;
import 'package:flutter/gestures.dart'
    show DragStartBehavior, TapGestureRecognizer;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:media_kit/media_kit.dart' as media;
import 'package:media_kit_video/media_kit_video.dart' as media_video;
import 'package:material_ui/material_ui.dart' as material;
import 'package:pdfrx/pdfrx.dart' as pdf;
import 'package:xml/xml.dart' as xml;

import 'models/conversations.dart';
import 'core/api.dart';
import 'models/mail.dart';
export 'core/api.dart';
part 'l10n/strings.dart';
part 'ui/glyphs.dart';
part 'widgets/common.dart';
part 'widgets/editor.dart';
part 'pages/auth.dart';
part 'pages/shell.dart';
part 'views/home.dart';
part 'features/cases.dart';
part 'features/case_intake.dart';
part 'features/navigation.dart';
part 'features/legal.dart';
part 'widgets/file_preview.dart';
part 'views/office.dart';
part 'pages/profile.dart';
part 'pages/admin_settings.dart';
part 'features/mail.dart';
part 'features/ai.dart';
part 'features/ai_mobile.dart';
part 'features/ai_attachments.dart';
part 'widgets/chat_markdown.dart';
part 'features/history.dart';
part 'views/calculation.dart';
part 'widgets/month.dart';
part 'features/assistance.dart';

class JurionaApp extends StatefulWidget {
  const JurionaApp({super.key, required this.api, this.mobile});
  final JurionaApi api;
  final bool? mobile;
  @override
  State<JurionaApp> createState() => _AppState();
}

class _AppState extends State<JurionaApp> {
  Json? user;
  bool loading = true;
  String? warning;
  int session = 0;
  ThemeMode themeMode = ThemeMode.system;
  @override
  void initState() {
    super.initState();
    widget.api.onExpired = () {
      if (mounted) {
        setState(() {
          session++;
          user = null;
          warning = null;
        });
      }
    };
    restore();
  }

  Future<void> restore() async {
    try {
      user = await widget.api.restore();
    } catch (e) {
      warning = explain(e);
    }
    if (mounted) {
      setState(() => loading = false);
    }
  }

  void update(Json next) {
    if (mounted && user?['id'] == next['id']) {
      setState(() => user = next);
    }
  }

  @override
  void dispose() {
    widget.api.onExpired = null;
    super.dispose();
  }

  ThemeData palette(Brightness brightness) => ThemeData(
    colorScheme: ColorScheme.fromSeed(
      seedColor: const Color(0xFF007AFF),
      brightness: brightness,
      style: ColorStyle.vivid,
    ),
  );
  @override
  Widget build(BuildContext context) => PrismApp(
    key: ValueKey(session),
    debugShowCheckedModeBanner: false,
    title: '智律通',
    theme: palette(Brightness.light),
    darkTheme: palette(Brightness.dark),
    themeMode: themeMode,
    locale: const Locale('zh', 'CN'),
    localizationsDelegates: const [
      Strings.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    supportedLocales: const [Locale('zh', 'CN')],
    builder: (c, child) => ViewScope(
      size: MediaQuery.sizeOf(c),
      isMobile: widget.mobile ?? (Platform.isAndroid || Platform.isIOS),
      child: child!,
    ),
    home: loading
        ? Builder(
            builder: (c) => screen(
              c,
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BrandMark(96),
                    gap,
                    Text('智律通', style: AppTextStyle.title1.of(c)),
                    gap,
                    const ActivityIndicator(),
                  ],
                ),
              ),
            ),
          )
        : user == null
        ? AuthPage(
            widget.api,
            (x) => setState(() => user = x),
            warning: warning,
          )
        : AppShell(
            widget.api,
            user!,
            onThemeModeChanged: (mode) => setState(() => themeMode = mode),
          ),
  );
}
