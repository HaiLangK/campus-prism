import 'dart:isolate';
import 'dart:async';
import 'dart:io';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter/gestures.dart'
    show
        HorizontalDragGestureRecognizer,
        DeviceGestureSettings,
        ScaleGestureRecognizer,
        GestureDisposition,
        PointerMoveEvent,
        PointerEvent,
        PointerDownEvent;
import 'package:flutter/services.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:prism_ui/prism_ui.dart';
import 'package:prism_ui/icons/icons.dart';

import 'package:prism_ui/feedback.dart';

import 'zh.dart';
part 'data.dart';
part 'manual_usage.dart';
part 'timeline.dart';
part 'study.dart';
part 'study_tools.dart';
part 'plans.dart';
part 'crop.dart';
part 'manage.dart';
part 'panel.dart';
part 'theme_page.dart';
part 'overview.dart';
part 'widgets_page.dart';
part 'schedule_picker.dart';
part 'task_options.dart';
part 'schedule_tools.dart';
part 'trash_backup.dart';
part 'release95.dart';
part 'polish.dart';
part 'quick_entry.dart';

void main() => runApp(const Preview());

class Preview extends StatefulWidget {
  const Preview({super.key, this.aiCaller, this.scheduleCaller});
  final AiCaller? aiCaller;
  final ScheduleCaller? scheduleCaller;
  @override
  State<Preview> createState() => _Preview();
}

class _Preview extends State<Preview> {
  ThemeMode themeMode = ThemeMode.system;
  bool pureBlack = false;
  int seedColor = flClashSeedColors.first;
  ColorStyle colorStyle = ColorStyle.vivid;
  String tabAnim = 'slide';
  int quality = 2;
  bool reduceMotion = false;
  bool textScaleCustom = false;
  int textScalePct = 100;

  ThemeData _theme(Brightness b) {
    final cs = seededColorScheme(
      seedColor: Color(seedColor),
      brightness: b,
      style: colorStyle,
    ).toPureBlack(pureBlack);
    return ThemeData(colorScheme: cs);
  }

  @override
  Widget build(BuildContext context) => PrismApp(
    debugShowCheckedModeBanner: false,
    title: '校园待办',
    localizationsDelegates: const [Chinese()],
    theme: _theme(Brightness.light),
    darkTheme: _theme(Brightness.dark),
    themeMode: themeMode,
    textScale: textScaleCustom ? (textScalePct.clamp(85, 125) / 100.0) : null,
    liquidGlass: [
      null,
      LiquidGlassQuality.standard,
      LiquidGlassQuality.ultra,
    ][quality],
    builder: (ctx, child) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(
        disableAnimations: reduceMotion || MediaQuery.disableAnimationsOf(ctx),
      ),
      child: ViewScope(
        size: MediaQuery.sizeOf(ctx),
        isMobile: true,
        child: child!,
      ),
    ),
    home: Home(
      themeMode: themeMode,
      pureBlack: pureBlack,
      seedColor: seedColor,
      colorStyle: colorStyle,
      tabAnim: tabAnim,
      quality: quality,
      reduceMotion: reduceMotion,
      textScaleCustom: textScaleCustom,
      textScalePct: textScalePct,
      aiCaller: widget.aiCaller,
      scheduleCaller: widget.scheduleCaller,
      onAppearance:
          ({
            ThemeMode? themeMode,
            bool? pureBlack,
            int? seedColor,
            ColorStyle? colorStyle,
            String? tabAnim,
            int? quality,
            bool? reduceMotion,
            bool? textScaleCustom,
            int? textScalePct,
          }) => setState(() {
            if (themeMode != null) this.themeMode = themeMode;
            if (pureBlack != null) this.pureBlack = pureBlack;
            if (seedColor != null) this.seedColor = seedColor;
            if (colorStyle != null) this.colorStyle = colorStyle;
            if (tabAnim != null) this.tabAnim = tabAnim;
            if (quality != null) this.quality = quality;
            if (reduceMotion != null) this.reduceMotion = reduceMotion;
            if (textScaleCustom != null) this.textScaleCustom = textScaleCustom;
            if (textScalePct != null) this.textScalePct = textScalePct;
          }),
    ),
  );
}

const tags = ['事务通知', '学院讲座', '课程考试', '活动竞赛', '评奖评优'];
const colors = [0xff008869, 0xff5754cc, 0xffd8503c, 0xffb06a0c, 0xffa14cac];
const week = '一二三四五六日';
const tabs = [
  NavigationDockDestination(
    glyph: Glyph([
      GlyphCircle(12, 12, 9),
      GlyphPath('M7.5 12L10.5 15L16.6 8.9', role: GlyphRole.detail),
    ]),
    label: '待办',
  ),
  NavigationDockDestination(
    glyph: Glyph([
      GlyphBox(4, 3, 20, 21, 3),
      GlyphPath('M8 9H16M8 13H14', role: GlyphRole.detail),
    ]),
    label: '通知箱',
  ),
  NavigationDockDestination(
    glyph: Glyph([
      GlyphPath('M3 7H21M3 17H21', role: GlyphRole.line),
      GlyphCircle(8, 7, 3),
      GlyphCircle(16, 17, 3),
    ]),
    label: '设置',
  ),
];

typedef AppearanceCallback = void Function({
  ThemeMode? themeMode,
  bool? pureBlack,
  int? seedColor,
  ColorStyle? colorStyle,
  String? tabAnim,
  int? quality,
  bool? reduceMotion,
  bool? textScaleCustom,
  int? textScalePct,
});

class Home extends StatefulWidget {
  const Home({
    required this.themeMode,
    required this.pureBlack,
    required this.seedColor,
    required this.colorStyle,
    required this.tabAnim,
    required this.quality,
    this.reduceMotion = false,
    required this.textScaleCustom,
    required this.textScalePct,
    required this.onAppearance,
    this.aiCaller,
    this.scheduleCaller,
    super.key,
  });
  final ThemeMode themeMode;
  final bool pureBlack;
  final int seedColor;
  final ColorStyle colorStyle;
  final String tabAnim;
  final int quality;
  final bool reduceMotion;
  final bool textScaleCustom;
  final int textScalePct;
  final AppearanceCallback onAppearance;
  final AiCaller? aiCaller;
  final ScheduleCaller? scheduleCaller;
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> with WidgetsBindingObserver {
  DateTime get now => DateTime.now();
  final selectedIds = <String>{};
  Set<String> selectionScope = {};
  String? revealedId;
  bool showArchive = false;
  int page = 0, day = 0, todoView = 0, inboxFilter = 0;
  Data? updatePreview;
  ReleaseInfo? latestRelease;
  HttpClient? downloadClient;
  final downloadPercent = ValueNotifier<int>(0);
  int? previewIndex;
  bool hide = false,
      busy = false,
      aiBusy = false,
      ready = false,
      searchOpen = false;
  int _routeSeq = 0;
  final List<int> _routeStack = [];
  final Map<int, String> _routeKinds = {};
  int? _feedbackRouteId;
  String selectedWidgetSize = 'small';
  int? _widgetOpacityDraft;
  bool _widgetPinFallbackHint = false;
  String? get _topRouteKind =>
      _routeStack.isEmpty ? null : _routeKinds[_routeStack.last];
  String error = '',
      notice = '',
      apiKey = '',
      importPayload = '',
      importSourceLabel = '',
      searchQuery = '',
      undoLabel = '';
  List<Data> get terms => (config['terms'] as List? ?? []).whereType<Data>().toList();
  int studyWeek = 1;
  bool gridView = false;
  String scheduleImage = '';
  List<Data> scanRows = [];
  final scanSelected = <int>{};
  String scanSummary = '';
  int scanSession = 0;
  Data studyDraft = {};
  bool studyDelete = false;
  Data draft = {}, config = {};
  Data? importPreview, undoPrevious;
  List<BatchNoticeSource> pasteSources = const [];
  String pasteInitialRaw = '';
  String pasteSplitMode = 'auto';
  List<LocalPreviewItem> pastePreviewItems = const [];
  final Set<String> pasteSelectedIds = <String>{};
  bool pastePreviewStale = false;
  Timer? undoTimer;
  Timer? _minuteTick;
  void _armClock() {
    _minuteTick?.cancel();
    if (!_foreground || !mounted) return;
    final ms = now.millisecondsSinceEpoch;
    _minuteTick = Timer(Duration(milliseconds: 60020 - ms % 60000), () {
      if (!mounted || !_foreground) return;
      if (page == 0 && _routeStack.isEmpty) setState(() {});
      if (_topRouteKind == 'study' ||
          _topRouteKind == 'reminders' ||
          _topRouteKind == 'new' ||
          _topRouteKind == 'edit')
        uiRev.value++;
      _armClock();
    });
  }

  bool _foreground = true;
  Future<void> _syncTail = Future.value();
  Task? opened;
  List<Task> tasks = [];
  List<Task> trash = [];
  List<String> draftKeywords = [];
  final ValueNotifier<int> uiRev = ValueNotifier<int>(0);
  late final PageController pageController = PageController(initialPage: page);
  final FocusNode searchFocus = FocusNode();
  String get target => config['target'] ?? '';
  List<String> get targetKeywords => parseTargetKeywords(target);
  Data get diag => config['diagnostics'] is Map
      ? Map<String, dynamic>.from(config['diagnostics'] as Map)
      : const {};
  bool rangeMode = false, endEdited = false, guideShown = false;
  final fields = {
    for (final key in [
      'name',
      'firstWeek', 'lastWeek', 'weeks', 'visionModel', 'periods',
      'endDate',
      'endTime',
      'date',
      'time',
      'place',
      'note',
      'registration',
      'raw',
      'target',
      'model',
      'endpoint',
      'key',
      'importJson',
      'search',
    ])
      key: TextEditingController(),
  };
  String value(String k) => fields[k]!.text.trim();
  void refresh(VoidCallback cb) {
    if (!mounted) return;
    setState(cb);
    uiRev.value++;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _armClock();
    bridge.setMethodCallHandler((call) async {
      if (call.method == 'changed' && _foreground) await reload();
    });
    reload();
  }

  @override
  void dispose() {
    _minuteTick?.cancel();
    undoTimer?.cancel();
    pageController.dispose();
    searchFocus.dispose();
    stopDownload();
    downloadPercent.dispose();
    uiRev.dispose();
    WidgetsBinding.instance.removeObserver(this);
    bridge.setMethodCallHandler(null);
    for (final c in fields.values) c.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _armClock();
    if (_foreground) reload();
  }

  void switchPage(int targetPage, {bool animate = true}) {
    final clamped = targetPage.clamp(0, 2);
    refresh(() {
      selectedIds.clear();
      revealedId = null;
      if (page != clamped) _closeSearch();
      page = clamped;
    });
    if (widget.tabAnim != 'fade' &&
        !pageController.hasClients &&
        clamped != 0) {
      // A notification may choose the inbox before the first pager is mounted.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && pageController.hasClients && page == clamped) {
          pageController.jumpToPage(clamped);
        }
      });
    }
    if (widget.tabAnim != 'fade' && pageController.hasClients) {
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        pageController.animateToPage(
          clamped,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      } else {
        pageController.jumpToPage(clamped);
      }
    }
  }

  bool _initialReadFailed = false;

  Future<void> reload() async {
    if (_initialReadFailed) refresh(() => _initialReadFailed = false);
    try {
      await sync('state');
    } catch (_) {
      if (!mounted) return;
      if (!ready) {
        refresh(() => _initialReadFailed = true);
        return;
      }
      refresh(() => error = '无法读取数据，请重新打开应用。');
      if (mounted && !Navigator.of(context).canPop()) {
        openErrorSheet('无法读取数据，请重新打开应用。');
      }
    }
  }

  // A background JSON decode must not overwrite a newer task mutation.
  Future<void> sync(String method, [Object? arg]) {
    final job = _syncTail.then((_) => _applyState(method, arg));
    _syncTail = job.catchError((Object _) {});
    return job;
  }

  Future<void> _applyState(String method, [Object? arg]) async {
    final data = await native(method, arg);
    if (!mounted) return;
    // Native mutations return a delta. A full resume snapshot reconciles
    // background updates and remains compatible with the original bridge.
    final changed = data['changedItem'];
    final removed = data['removedId'];
    final nextTasks = data['items'] is List
        ? [for (final j in data['items']) Task(j)]
        : changed is Map || removed != null
        ? [
            if (changed is Data) Task(changed),
            for (final t in tasks)
              if (t.id != (removed ?? changed['id'])) t,
          ]
        : tasks;
    final nextTrash = data['trash'] is List
        ? _parseTrash(data['trash'] as List)
        : data['items'] is List
        ? const <Task>[]
        : trash;
    if (!identical(nextTasks, tasks)) reconcileForwards(nextTasks);
    Task? refreshedOpened = opened;
    final openId = (data['openTaskId'] ?? '').toString();
    final widgetAction = (data['widgetAction'] ?? '').toString().trim();
    Task? reminderTarget;
    if (openId.isNotEmpty) {
      for (final item in nextTasks) {
        if (item.id == openId) {
          reminderTarget = item;
          refreshedOpened = item;
          break;
        }
      }
    } else if (opened != null) {
      final openedId = opened!.data['id'];
      refreshedOpened = null;
      for (final item in nextTasks) {
        if (item.data['id'] == openedId) {
          refreshedOpened = item;
          break;
        }
      }
    }
    refresh(() {
      if (!data.containsKey('trash') && config.containsKey('trash')) {
        data['trash'] = config['trash'];
      }
      config = data;
      // Any intervening mutation invalidates a pending short-lived undo snapshot.
      if (!identical(tasks, nextTasks) && undoPrevious != null) {
        undoTimer?.cancel();
        undoPrevious = null;
        undoLabel = '';
      }
      tasks = nextTasks;
      trash = nextTrash;
      if (selectedIds.isNotEmpty) {
        final valid = nextTasks
            .where(
              (v) =>
                  page == 1 ? v.inbox && v.archived == showArchive : v.active,
            )
            .map((v) => v.id)
            .toSet();
        selectionScope.retainAll(valid);
        selectedIds.retainAll(valid);
      }
      opened = refreshedOpened;
      if (data.containsKey('apiKey')) {
        apiKey = (data['apiKey'] ?? '').toString();
      }
      if (opened == null || opened!.images.isEmpty) previewIndex = null;
      ready = true;
    });
    final rawMode = data['themeMode']?.toString();
    final nextMode = switch (rawMode) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      'system' => ThemeMode.system,
      _ => data['dark'] == true ? ThemeMode.dark : ThemeMode.light,
    };
    final nextPureBlack = data['pureBlack'] == true;
    final nextSeed = data['seedColor'] is int
        ? data['seedColor'] as int
        : widget.seedColor;
    final nextStyle = data.containsKey('colorStyle')
        ? parseColorStyle(data['colorStyle']?.toString())
        : widget.colorStyle;
    final nextTabAnim = (data['tabAnim'] == 'fade') ? 'fade' : 'slide';
    PrismFeedback.enabled = data['haptics'] != false;
    final reduced = data['reduceMotion'] == true;
    final nextQuality = data['quality'] is int
        ? (data['quality'] as int).clamp(0, 2)
        : widget.quality;
    final nextScaleCustom = data['textScaleCustom'] == true;
    final nextScalePct = data['textScalePct'] is int
        ? (data['textScalePct'] as int).clamp(85, 125)
        : widget.textScalePct;

    if (widget.themeMode != nextMode ||
        widget.pureBlack != nextPureBlack ||
        widget.seedColor != nextSeed ||
        widget.colorStyle != nextStyle ||
        widget.tabAnim != nextTabAnim ||
        widget.quality != nextQuality ||
        widget.reduceMotion != reduced ||
        widget.textScaleCustom != nextScaleCustom ||
        widget.textScalePct != nextScalePct) {
      widget.onAppearance(
        themeMode: nextMode,
        pureBlack: nextPureBlack,
        seedColor: nextSeed,
        colorStyle: nextStyle,
        tabAnim: nextTabAnim,
        quality: nextQuality,
        reduceMotion: reduced,
        textScaleCustom: nextScaleCustom,
        textScalePct: nextScalePct,
      );
      uiRev.value++;
    }
    if (reminderTarget != null && mounted) {
      final targetTask = reminderTarget;
      switchPage(targetTask.active ? 0 : 1, animate: false);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) openDetail(targetTask);
      });
    } else if (widgetAction.isNotEmpty && mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) handleWidgetAction(widgetAction);
      });
    } else if (!guideShown &&
        data['showGuide'] == true &&
        !Navigator.of(context).canPop()) {
      guideShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !Navigator.of(context).canPop()) {
          pushSecondary('guide');
          unawaited(native('guideSeen').catchError((_) => <String, dynamic>{}));
        }
      });
    }
  }

  void handleWidgetAction(String action) {
    switch (action) {
      case 'study':
        popToRoot();
        switchPage(0, animate: false);
        refresh(() => day = 0);
        openStudy();
        break;
      case 'home':
        if (Navigator.of(context).canPop()) {
          popToRoot();
        }
        switchPage(0, animate: false);
        break;
      case 'add':
        if (_topRouteKind == 'new') return;
        if (Navigator.of(context).canPop()) {
          popToRoot();
        }
        switchPage(0, animate: false);
        edit({
          'at': date(0).millisecondsSinceEpoch,
          'tag': tags.first,
          'source': '手动添加',
          'timeKind': 'event',
        }, internal: true);
        break;
      case 'settings':
        if (_topRouteKind == 'widgets') return;
        if (Navigator.of(context).canPop()) {
          popToRoot();
        }
        switchPage(2, animate: false);
        openWidgetsPage();
        break;
    }
  }

  void _bindFeedback({String? nextNotice, String? nextError}) {
    if (nextNotice != null) notice = nextNotice;
    if (nextError != null) error = nextError;
    _feedbackRouteId = _routeStack.isEmpty ? null : _routeStack.last;
  }

  void run(Future<void> Function() op, {bool isAi = false}) async {
    if (busy) return;
    refresh(() {
      busy = true;
      aiBusy = isAi;
      error = '';
      notice = '';
      _feedbackRouteId = null;
    });
    try {
      await op();
    } catch (e) {
      final msg =
          (e is FormatException && e.message.startsWith(RegExp('[一-龥]')))
          ? e.message
          : (e is PlatformException &&
                (e.message ?? '').startsWith(RegExp('[一-龥]')))
          ? e.message!
          : '操作失败，请检查输入或网络后重试。';
      refresh(() => _bindFeedback(nextError: msg));
      if (mounted && !Navigator.of(context).canPop()) {
        openErrorSheet(msg);
      }
    } finally {
      refresh(() {
        busy = false;
        aiBusy = false;
      });
    }
  }

  void _clearPasteReviewState() {
    pasteSources = const [];
    pasteInitialRaw = '';
    pasteSplitMode = 'auto';
    pastePreviewItems = const [];
    pasteSelectedIds.clear();
    pastePreviewStale = false;
  }

  void popToRoot() {
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
    refresh(() {
      error = '';
      notice = '';
      _feedbackRouteId = null;
      opened = null;
      previewIndex = null;
      importPreview = null;
      importPayload = '';
      importSourceLabel = '';
      _clearPasteReviewState();
      fields['key']!.clear();
      fields['importJson']!.clear();
    });
  }

  static const _sheetModals = {'new', 'edit', 'paste', 'group', 'ai'};

  void pushSecondary(String kind, {String banner = ''}) {
    if (!mounted) return;
    final id = ++_routeSeq;
    _routeStack.add(id);
    _routeKinds[id] = kind;
    if (banner.isNotEmpty) {
      refresh(() {
        error = '';
        notice = banner;
        _feedbackRouteId = id;
      });
    }
    final Future<void> routeFuture =
        !_sheetModals.contains(kind) && MediaQuery.disableAnimationsOf(context)
        ? Navigator.of(context).push<void>(
            PageRouteBuilder<void>(
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              pageBuilder: (_, _, _) => secondaryPage(kind),
            ),
          )
        : _sheetModals.contains(kind)
        ? showFormSheet<void>(
            context: context,
            props: kind == 'new' || kind == 'edit' || kind == 'paste'
                ? const SheetProps(detents: [.84, .96])
                : const SheetProps(),
            builder: (sheetCtx) => sheetPage(sheetCtx, kind),
          )
        : BaseNavigator.push<void>(context, secondaryPage(kind));
    routeFuture.then((_) {
      if (kind == 'scan') clearScan();
      if (kind == 'release') stopDownload();
      if (kind == 'release' && updatePreview != null) {
        final token = updatePreview!['token'];
        updatePreview = null;
        unawaited(
          native('discardUpdate', token).catchError((_) => <String, dynamic>{}),
        );
      }
      _routeStack.remove(id);
      _routeKinds.remove(id);
      if (!mounted) return;
      final atRoot = _routeStack.isEmpty && !Navigator.of(context).canPop();
      if (atRoot) {
        refresh(() {
          opened = null;
          error = '';
          notice = '';
          _feedbackRouteId = null;
          previewIndex = null;
          importPreview = null;
          importPayload = '';
          importSourceLabel = '';
          _clearPasteReviewState();
          fields['key']!.clear();
          fields['importJson']!.clear();
        });
      } else if (_feedbackRouteId == id) {
        refresh(() {
          error = '';
          notice = '';
          _feedbackRouteId = null;
        });
      }
    });
  }

  String? proposalTarget;
  final chosenSteps = <String>{};
  Data? selection;
  int candidateLimit = 15;
  void openDetail(Task t, {String banner = '', bool internal = false}) {
    if (!internal && busy) return;
    proposalTarget = null;
    chosenSteps.clear();
    selection = null;
    candidateLimit = 15;
    refresh(() {
      opened = t;
      error = '';
      notice = banner;
      previewIndex = null;
    });
    pushSecondary('detail', banner: banner);
  }

  void openGroupSheet() {
    draftKeywords = parseTargetKeywords(target);
    showForm('group', {'target': ''});
  }

  void addDraftKeywordsFromInput() {
    final input = value('target');
    if (input.isEmpty) return;
    final merged = parseTargetKeywords([...draftKeywords, input].join('\n'));
    fields['target']!.clear();
    refresh(() => draftKeywords = merged);
  }

  void removeDraftKeyword(String kw) {
    refresh(() => draftKeywords = draftKeywords.where((e) => e != kw).toList());
  }

  void saveGroupKeywords() => run(() async {
    final input = value('target');
    final merged = parseTargetKeywords(
      [...draftKeywords, if (input.isNotEmpty) input].join('\n'),
    );
    fields['target']!.clear();
    await sync('settings', {'target': merged.join('\n')});
    popToRoot();
  });

  void openThemePage() {
    refresh(() {
      error = '';
      notice = '';
    });
    pushSecondary('theme');
  }

  void openWidgetsPage() {
    refresh(() {
      error = '';
      notice = '';
      _widgetOpacityDraft = null;
      _widgetPinFallbackHint = false;
    });
    pushSecondary('widgets');
  }

  void openImagePreview(int index) {
    refresh(() => previewIndex = index);
    Navigator.of(context)
        .push<void>(FadePageRoute<void>(builder: (_) => imageOverlayPage()))
        .then((_) {
          if (mounted) refresh(() => previewIndex = null);
        });
  }

  void openDeleteSheet(Task t) {
    if (!mounted || busy) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => deleteSheet(sheetCtx, t),
    );
  }

  void openSwitchSharedConfirmSheet() {
    if (!mounted || busy) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => switchSharedSheet(sheetCtx),
    );
  }

  void openErrorSheet(String message) {
    if (!mounted) return;
    showFormSheet<void>(
      context: context,
      builder: (sheetCtx) => errorSheet(sheetCtx, message),
    );
  }

  void showForm(
    String next,
    Data values, {
    String banner = '',
    bool internal = false,
    bool preservePasteReview = false,
  }) {
    if (!internal && busy) return;
    if (next == 'paste' && !preservePasteReview) {
      _clearPasteReviewState();
    }
    for (final e in fields.entries) {
      if (e.key == 'search') continue;
      if (e.key == 'raw' &&
          (next == 'edit' || next == 'new') &&
          !values.containsKey('raw')) {
        continue;
      }
      e.value.text = values[e.key]?.toString() ?? '';
    }
    refresh(() {
      error = '';
      notice = banner;
      previewIndex = null;
    });
    pushSecondary(next, banner: banner);
  }

  void edit(Data j, {String banner = '', bool internal = false}) {
    if (!internal && busy) return;
    final atMs = j['at'] is int ? j['at'] as int : now.millisecondsSinceEpoch;
    final at = DateTime.fromMillisecondsSinceEpoch(atMs);
    final end = Task(j).rangeEnd;
    rangeMode = end != null;
    endEdited = rangeMode;
    draft = {
      ...j,
      if (j['subtasks'] is List)
        'subtasks': [
          for (final s in (j['subtasks'] as List).whereType<Map>())
            Map<String, dynamic>.from(s),
        ],
      for (final key in ['repeatDays', 'remindLeads'])
        if (j[key] is List)
          key: List<int>.from((j[key] as List).whereType<int>()),
    };
    showForm(
      j.containsKey('id') ? 'edit' : 'new',
      {
        ...j,
        if (end != null) ...{'endDate': ymd(end), 'endTime': hm(end)},
        'date': j['date'] ?? ymd(at),
        'time': j['time'] ?? (j['timed'] == true ? hm(at) : ''),
        'registration': j['registration'] ?? '',
      },
      banner: banner,
      internal: internal,
    );
  }

  void add() => edit({
    'at': date(day).millisecondsSinceEpoch,
    'tag': tags.first,
    'source': '手动添加',
    'timeKind': 'event',
  });

  void saveTask() => run(() async {
    final dateStr = value('date'), clock = value('time');
    final d = DateTime.tryParse('$dateStr ${clock.isEmpty ? "00:00" : clock}');
    if (value('name').isEmpty) throw const FormatException('请填写标题');
    if (d == null ||
        d.year < 1971 ||
        d.year > 9999 ||
        ymd(d) != dateStr ||
        clock.isNotEmpty && hm(d) != clock) {
      throw const FormatException('请按 YYYY-MM-DD 和 HH:mm 填写有效日期与时间');
    }
    final nextAt = d.millisecondsSinceEpoch;
    final j =
        {
            ...draft,
            'id': draft['id'] ?? now.microsecondsSinceEpoch.toString(),
            'name': value('name'),
            'place': value('place'),
            'note': value('note'),
            'registration': value('registration'),
            'at': nextAt,
            'timed': clock.isNotEmpty,
            'created': draft['created'] ?? now.millisecondsSinceEpoch,
            'active': true,
            'userConfirmed': true,
            'needsConfirm': false,
            'confirmReason': '',
            'isChitchat': false,
          }
          ..remove('date')
          ..remove('time');
    if (draft['repeat'] == 'custom' &&
        (draft['repeatDays'] is! List ||
            (draft['repeatDays'] as List).isEmpty)) {
      throw const FormatException('请至少选择一个重复日');
    }
    updateSchedule(j, draft, d, clock.isNotEmpty);
    j.remove('endAt');
    if (rangeMode) {
      j['endAt'] = checkedRangeEnd(
        d,
        clock,
        value('endDate'),
        value('endTime'),
      );
      j['timeKind'] = 'event';
      j['eventAt'] = nextAt;
      j.remove('period');
    }
    if (opened != null && opened!.data['id'] == j['id']) {
      j['images'] = opened!.images;
      if ((j['raw'] ?? '').toString().isEmpty) j['raw'] = opened!.raw;
    }
    await sync('save', j);
    PrismFeedback.mediumImpact();
    popToRoot();
    switchPage(0);
    refresh(() {
      todoView = 0;
      _closeSearch();
      day = difference(d, now);
      hide = false;
    });
  });

  void _showUndo(Data previous, String label) {
    undoTimer?.cancel();
    refresh(() {
      undoPrevious = previous;
      undoLabel = label;
    });
    undoTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) {
        refresh(() {
          undoPrevious = null;
          undoLabel = '';
        });
      }
    });
  }

  void undoLastToggle() {
    final prev = undoPrevious;
    if (prev == null) return;
    undoTimer?.cancel();
    refresh(() {
      undoPrevious = null;
      undoLabel = '';
    });
    run(() async {
      await sync('save', prev);
      PrismFeedback.selectionClick();
    });
  }

  void toggle(Task t) => run(() async {
    final previous = Data.from(t.data);
    final nextDone = !t.done;
    await sync('save', {
      ...t.data,
      'done': nextDone,
      if (!nextDone) 'cancelled': false,
    });
    if (mounted && Navigator.of(context).canPop()) {
      popToRoot();
    }
    if (nextDone) {
      PrismFeedback.mediumImpact();
    } else {
      PrismFeedback.selectionClick();
    }
    _showUndo(previous, nextDone ? '已完成「${t.name}」' : '已恢复「${t.name}」');
  });

  void _closeSearch() {
    if (!searchOpen) return;
    searchOpen = false;
    searchFocus.unfocus();
    fields['search']!.clear();
    searchQuery = '';
    revealedId = null;
  }

  void clearSearch() {
    PrismFeedback.selectionClick();
    refresh(() {
      fields['search']!.clear();
      searchQuery = '';
      revealedId = null;
    });
  }

  void toggleSearch() {
    PrismFeedback.selectionClick();
    final nextOpen = !searchOpen;
    refresh(() {
      if (nextOpen) {
        searchOpen = true;
      } else {
        _closeSearch();
      }
    });
    if (nextOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && searchOpen) searchFocus.requestFocus();
      });
    }
  }

  void addToCalendar(Task t) => run(() async {
    await native('calendar', calendarPayload(t));
    refresh(() => _bindFeedback(nextNotice: '已打开系统日历界面，请确认后保存'));
  });

  void removeAttachment(Task t, int index) => run(() async {
    final next = [...t.images];
    if (index < 0 || index >= next.length) return;
    next.removeAt(index);
    await sync('save', {...t.data, 'images': next});
    if (next.isEmpty) {
      refresh(() {
        previewIndex = null;
        _bindFeedback(nextNotice: '已移除本地附图并清理文件');
      });
      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } else {
      refresh(() {
        if (previewIndex != null && previewIndex! >= next.length) {
          previewIndex = next.length - 1;
        }
        _bindFeedback(nextNotice: '已移除本地附图并清理文件');
      });
    }
  });

  List<Task> _parseTrash(List raw) {
    final list = <Task>[
      for (final item in raw)
        if (item is Map) Task(Map<String, dynamic>.from(item)),
    ];
    list.sort((a, b) {
      final cmp = b.deletedAt.compareTo(a.deletedAt);
      if (cmp != 0) return cmp;
      return a.id.compareTo(b.id);
    });
    return list;
  }

  void openTrash() {
    refresh(() {
      error = '';
      notice = '';
    });
    pushSecondary('trash');
    reload();
  }

  void restoreTrashItem(Task t) => run(() async {
    await sync('trashRestore', t.id);
    final label = t.name.trim().isEmpty ? '未命名事项' : t.name.trim();
    refresh(() => _bindFeedback(nextNotice: '已恢复「$label」'));
  });

  void purgeTrashItem(Task t) => run(() async {
    await sync('trashPurge', t.id);
    final label = t.name.trim().isEmpty ? '未命名事项' : t.name.trim();
    refresh(() => _bindFeedback(nextNotice: '已永久删除「$label」'));
  });

  void clearTrash() => run(() async {
    final count = trash.length;
    await sync('trashClear');
    refresh(
      () => _bindFeedback(
        nextNotice: count > 0 ? '已清空回收站（永久删除 $count 项）' : '回收站已清空',
      ),
    );
  });

  void exportBackup() => run(() async {
    final res = await native('exportBackup');
    if (res['ok'] != true) {
      final err = (res['error'] ?? '').toString().trim();
      if (err.isNotEmpty) {
        refresh(() => _bindFeedback(nextError: err));
      }
      return;
    }
    final count = res['count'] is num ? (res['count'] as num).toInt() : 0;
    final label = (res['label'] ?? res['name'] ?? '').toString().trim();
    refresh(
      () => _bindFeedback(
        nextNotice: label.isNotEmpty
            ? '已导出 $count 条记录至「$label」（明文 JSON，不含附图、设置、密钥与回收站）'
            : '备份导出完成：共导出 $count 条记录（明文 JSON，不含附图、设置、密钥与回收站）',
      ),
    );
  });

  void openImport() {
    importPreview = null;
    importPayload = '';
    importSourceLabel = '';
    showForm('import', {});
  }

  void openDiagnostics() {
    refresh(() {
      error = '';
      notice = '';
    });
    pushSecondary('diag');
    reload();
  }

  void rebindListener() => run(() async {
    await sync('rebindListener');
    final flushed = config['flushed'] ?? 0;
    refresh(
      () => _bindFeedback(
        nextNotice:
            '已请求系统重新连接监听服务${(flushed is int && flushed > 0) ? "，并恢复 $flushed 条待处理通知" : ""}',
      ),
    );
  });

  void flushQueue() => run(() async {
    await sync('flushQueue');
    final flushed = config['flushed'] ?? 0;
    refresh(
      () => _bindFeedback(
        nextNotice: (flushed is int && flushed > 0)
            ? '已处理 $flushed 条待同步通知'
            : '待处理队列为空，无需补录',
      ),
    );
  });

  void openSystemSetting(String method) => run(() async {
    await native(method);
  });

  void previewPastedImport() => run(() async {
    final text = value('importJson');
    if (text.isEmpty) {
      throw const FormatException('请先粘贴备份 JSON 数据或选择备份文件');
    }
    final preview = await native('importPreview', text);
    refresh(() {
      importPreview = preview;
      importPayload = text;
      importSourceLabel = '粘贴的 JSON';
    });
  });

  void pickImportFile() => run(() async {
    final res = await native('pickImportFile');
    if (res['cancelled'] == true) return;
    refresh(() {
      importPayload = (res['payload'] ?? '').toString();
      importPreview = res['preview'] is Map
          ? Map<String, dynamic>.from(res['preview'] as Map)
          : null;
      importSourceLabel = (res['label'] ?? '备份文件').toString();
    });
  });

  void confirmImport() => run(() async {
    if (importPayload.isEmpty) {
      throw const FormatException('请先解析或选择要导入的备份数据');
    }
    await sync('importCommit', importPayload);
    final report = config['importReport'] is Map
        ? Map<String, dynamic>.from(config['importReport'] as Map)
        : <String, dynamic>{};
    final imported = report['imported'] ?? 0;
    final skipped = report['skipped'] ?? 0;
    final invalid = report['invalid'] ?? 0;
    fields['importJson']!.clear();
    refresh(() {
      importPreview = null;
      importPayload = '';
      importSourceLabel = '';
      _bindFeedback(
        nextNotice:
            '导入完成：新增 $imported 条，跳过重复 $skipped 条（未覆盖现有数据）${(invalid is int && invalid > 0) ? "，忽略无效 $invalid 条" : ""}',
      );
    });
  });

  void requestAccess() => run(() async {
    await bridge.invokeMethod('access');
  });

  Future<void> sendAi(Data j) async {
    final rawBackup = (j['raw'] ?? '').toString();
    final res = await refineConfigured(
      j,
      config,
      apiKey,
      aiCaller: widget.aiCaller,
    );
    final merged =
        rawBackup.isNotEmpty && (res.result['raw'] ?? '').toString().isEmpty
        ? <String, dynamic>{...res.result, 'raw': rawBackup}
        : res.result;
    if (!mounted) return;
    if (j['inbox'] == true &&
        j['active'] != true &&
        (merged['aiSteps'] != null ||
            j['steps'] != null ||
            j['proposal'] != null ||
            j['quiet'] == true)) {
      await sync('save', {...merged, 'active': false});
      popToRoot();
      switchPage(1);
      final target = tasks.firstWhere(
        (v) => v.id == j['id'],
        orElse: () => Task({...merged, 'active': false}),
      );
      openDetail(target, banner: res.message, internal: true);
      return;
    }
    edit(merged, banner: res.message, internal: true);
  }

  void ai(Data j) => run(() => sendAi(j), isAi: true);

  void parse(bool useAi) => run(() async {
    final raw = value('raw');
    if (raw.isEmpty || raw.length > 32000) {
      throw const FormatException('请输入 1 至 32000 字的通知');
    }
    final isBatchReview = pasteSources.isNotEmpty;
    if (useAi) {
      if (isBatchReview) {
        throw const FormatException('批量合并与拆分复核仅支持本机离线提炼，不会发送正文');
      }
      final j = await native('parse', raw);
      j.addAll({
        'inbox': true,
        'group': '手动导入',
        if ((j['raw'] ?? '').toString().trim().isEmpty) 'raw': raw,
      });
      await sendAi(j);
      return;
    }

    final segments = splitBatchEditableText(raw, mode: pasteSplitMode);
    if (segments.length > 100) throw const FormatException('请一次提炼不超过 100 段');
    if (segments.isEmpty) {
      throw const FormatException('请输入有效的通知正文（来源标记以外的内容不能为空）');
    }
    final provenanceSections = extractProvenanceSections(raw);

    if (!isBatchReview && pasteSplitMode == 'auto' && segments.length == 1) {
      final seg = segments.first;
      final j = await native('parse', seg.text);
      j.addAll({
        'inbox': true,
        'group': '手动导入',
        if ((j['raw'] ?? '').toString().trim().isEmpty) 'raw': raw,
      });
      if (j['proposal'] != null) {
        await sync('save', {...j, 'active': false});
        popToRoot();
        switchPage(1);
        openDetail(
          tasks.firstWhere((v) => v.id == j['id'], orElse: () => Task(j)),
          internal: true,
        );
        return;
      }
      final hasSteps =
          j['steps'] is List &&
          (j['steps'] as List).whereType<Map>().isNotEmpty;
      if (!hasSteps &&
          j['proposal'] == null &&
          j['quiet'] != true &&
          j['category'] != '自愿报名') {
        final hint = j['needsConfirm'] == true
            ? (j['confirmReason'] ?? '解析置信度较低，请核对时间与详情').toString()
            : '';
        edit(j, banner: hint, internal: true);
        return;
      }
      final items = expandParsedPreviewItems(
        j,
        segment: seg,
        provenanceSections: provenanceSections,
        batchSources: pasteSources,
        startIndex: 0,
        isBatchReview: false,
        fullEditableRaw: raw,
      );
      refresh(() {
        pastePreviewItems = items;
        pasteSelectedIds
          ..clear()
          ..addAll(
            items.where((e) => !e.quietOrChitchat).map((e) => e.previewId),
          );
        pastePreviewStale = false;
        _bindFeedback(nextNotice: '已本地提炼 ${items.length} 项预览（未保存，请确认后加入）');
      });
      return;
    }

    final items = <LocalPreviewItem>[];
    for (final seg in segments) {
      final parsed = await native('parse', seg.text);
      if (parsed['proposal'] != null) {
        throw const FormatException('含有改期或取消通知，请在原通知中单独确认变更');
      }
      items.addAll(
        expandParsedPreviewItems(
          parsed,
          segment: seg,
          provenanceSections: provenanceSections,
          batchSources: pasteSources,
          startIndex: items.length,
          isBatchReview: isBatchReview,
          fullEditableRaw: raw,
        ),
      );
    }
    refresh(() {
      pastePreviewItems = items;
      pasteSelectedIds
        ..clear()
        ..addAll(
          items.where((e) => !e.quietOrChitchat).map((e) => e.previewId),
        );
      pastePreviewStale = false;
      _bindFeedback(nextNotice: '已本地提炼 ${items.length} 项预览（仅本机预览，未保存也未外发）');
    });
  }, isAi: useAi);

  bool get aiUsingShared => config['shared'] == true;
  bool get aiHasPreset => config['preset'] == true;
  bool get aiHasCustomKey => apiKey.trim().isNotEmpty;
  bool get aiHasSavedCustom => config['hasSavedCustom'] == true;
  String get aiCurrentModel {
    final m = (config['model'] ?? sharedModel).toString().trim();
    return m.isEmpty ? sharedModel : m;
  }

  String get aiCurrentHost {
    final ep = (config['endpoint'] ?? sharedEndpoint).toString().trim();
    final host = Uri.tryParse(ep)?.host ?? '';
    return host.isEmpty ? ep : host;
  }

  String get aiStatusTag => aiUsingShared
      ? '共享可用'
      : aiHasCustomKey
      ? '已配置'
      : aiHasPreset
      ? '仅本地规则'
      : '去配置';

  String get aiStatusSummary => autoAiMode != 'off'
      ? (aiUsingShared ? '共享 · 智谱 $sharedModel' : '个人配置 · $aiCurrentModel')
      : aiUsingShared
      ? '共享 · 智谱 $sharedModel · 仅手动提炼时发送正文'
      : aiHasCustomKey
      ? '个人配置 · $aiCurrentModel · 仅手动提炼时发送正文'
      : aiHasPreset
      ? '已停用共享 · 当前仅本地离线解析'
      : '未配置密钥 · 当前仅本地离线解析';

  void changeThemeMode(String modeKey) => run(
    () => sync('settings', {'themeMode': modeKey, 'dark': modeKey == 'dark'}),
  );
  void changePureBlack(bool v) => run(() => sync('settings', {'pureBlack': v}));
  void changeSeedColor(int c) => run(() => sync('settings', {'seedColor': c}));
  void changeColorStyle(ColorStyle s) =>
      run(() => sync('settings', {'colorStyle': s.name}));
  void changeTabAnim(String v) => run(() => sync('settings', {'tabAnim': v}));
  void changeQuality(int v) => run(() => sync('settings', {'quality': v}));
  void changeTextScale({required bool custom, required int pct}) => run(
    () => sync('settings', {'textScaleCustom': custom, 'textScalePct': pct}),
  );
  void changeReminderSetting(Data patch) => run(() => sync('settings', patch));

  ColorScheme get scheme => Theme.of(context).colorScheme;
  bool get dark => scheme.brightness == Brightness.dark;
  String get themeModeKey => switch (widget.themeMode) {
    ThemeMode.dark => 'dark',
    ThemeMode.light => 'light',
    ThemeMode.system => 'system',
  };
  Color get ink => scheme.onSurface;
  Color get muted => scheme.onSurfaceVariant;
  Color get blue => scheme.primary;
  Color get amber => scheme.statusFills.warning;
  Color get coral => scheme.error;
  Color get green => scheme.statusFills.success;
  Color get base => SurfaceLevel.card.colorOf(scheme);
  Color get paper => SurfaceLevel.card.colorOf(scheme);
  Color get hairline =>
      scheme.outlineVariant.withValues(alpha: dark ? .42 : .55);
  Color get subtleFill => SurfaceLevel.block.colorOf(scheme);
  DateTime date(int offset) => DateTime(now.year, now.month, now.day + offset);
  String when(int i) => i == 0
      ? '今天'
      : i == 1
      ? '明天'
      : '${date(i).month}月${date(i).day}日';

  String get listenerStatusLabel {
    final fromDiag = (diag['statusLabel'] ?? '').toString();
    if (fromDiag.isNotEmpty) return fromDiag;
    if (targetKeywords.isEmpty) return '未设置监听群';
    return config['connected'] == true ? '监听运行中' : '通知使用权未连接';
  }

  Color get listenerStatusColor {
    final code = (diag['statusCode'] ?? '').toString();
    if (code == 'CONNECTED' || (code.isEmpty && config['connected'] == true)) {
      return green;
    }
    if (code == 'DISCONNECTED') return amber;
    if (code == 'NO_PERMISSION') return coral;
    return muted;
  }

  Widget txt(
    String s,
    double size, {
    Color? color,
    int weight = 5,
    bool strike = false,
  }) => Text(
    s,
    style: TextStyle(
      color: color ?? ink,
      fontSize: size,
      fontWeight: FontWeight.values[weight - 1],
      height: 1.35,
      decoration: strike ? TextDecoration.lineThrough : null,
    ),
  );
  Widget tap(VoidCallback fn, Widget child) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: fn,
    child: child,
  );
  Widget badge(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(6),
    ),
    child: txt(label, 11, color: color, weight: 6),
  );
  Widget pane(Widget child, {double radius = 22}) => widget.quality == 0
      ? DecoratedBox(
          decoration: BoxDecoration(
            color: paper,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: child,
        )
      : LiquidGlass(
          style: LiquidGlassStyle.regular(scheme),
          borderRadius: BorderRadius.circular(radius),
          child: child,
        );
  // Secondary screens share a continuous surface with section separators.
  Widget tile(Widget child) => Container(
    padding: const EdgeInsets.symmetric(vertical: 17, horizontal: 2),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: hairline, width: 0.5)),
    ),
    child: child,
  );
  bool get hasWall =>
      config['wall'] == 'campus' ||
      (config['wall'] == 'custom' && (config['wallPath'] ?? '') != '');
  Widget scene({
    bool inbox = false,
    String? previewPath,
    CropView? previewCrop,
  }) => SizedBox(
    height: 272,
    child: Stack(
      fit: StackFit.expand,
      children: [
        ShaderMask(
          shaderCallback: (r) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: const [Colors.white, Colors.white, Colors.transparent],
            stops: inbox ? const [0, .25, .68] : const [0, .55, 1],
          ).createShader(r),
          blendMode: BlendMode.dstIn,
          child: previewPath != null || config['wall'] == 'custom'
              ? (previewCrop ?? CropView.from(config)).picture(
                  previewPath ?? config['wallPath'],
                )
              : Image.asset(
                  dark ? 'assets/night.png' : 'assets/day.png',
                  fit: BoxFit.cover,
                  alignment: const Alignment(.54, 0),
                  gaplessPlayback: true,
                ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                base.withValues(alpha: .98),
                base.withValues(alpha: .89),
                base.withValues(alpha: dark && widget.pureBlack ? .50 : .10),
              ],
              stops: const [0, .42, .80],
            ),
          ),
        ),
      ],
    ),
  );
  Widget tag(Task t) {
    final rawColor = t.data['tagColor'];
    final shade = Color(rawColor is int ? rawColor : colors[t.kind]);
    final c = widget.colorStyle == ColorStyle.monochrome
        ? ink
        : dark
        ? Color.lerp(shade, Colors.white, .42)!
        : shade.computeLuminance() > .48
        ? Color.lerp(shade, Colors.black, .38)!
        : shade;
    final icon = (t.data['tagIcon'] ?? '').toString();
    final label = (t.data['tag'] ?? '').toString().trim();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon.isNotEmpty)
          txt(icon, 13)
        else
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label.isEmpty ? tags[t.kind] : label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              color: c,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget searchSummary(
    String scope,
    int count,
    String? expand,
    VoidCallback onExpand,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: blue.withValues(alpha: dark ? .12 : .055),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Semantics(
            liveRegion: true,
            child: txt('$scope · 匹配 $count 项', 13, color: ink, weight: 6),
          ),
          if (expand != null || count == 0)
            Semantics(
              button: true,
              child: tap(
                expand == null
                    ? clearSearch
                    : () {
                        PrismFeedback.selectionClick();
                        onExpand();
                      },
                Container(
                  constraints: const BoxConstraints(minHeight: 40),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        expand == null
                            ? Icons.close_rounded
                            : Icons.search_rounded,
                        color: blue,
                        size: 17,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: txt(
                          expand ?? '清空关键词',
                          13,
                          color: blue,
                          weight: 6,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget animatedSearchBar(int tabIndex) => _expandSurface(
    context,
    child: AnimatedSwitcher(
      duration: motionTime(context, 210),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0, -0.18),
            end: Offset.zero,
          ).animate(anim),
          child: child,
        ),
      ),
      child: searchOpen && page == tabIndex
          ? Padding(
              key: ValueKey('search_open_$tabIndex'),
              padding: const EdgeInsets.only(bottom: 12),
              child: pane(
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.search_rounded, color: blue, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('search_input'),
                          focusNode: searchFocus,
                          controller: fields['search'],
                          onChanged: (v) =>
                              refresh(() => searchQuery = v.trim()),
                          style: TextStyle(color: ink, fontSize: 15),
                          decoration: InputDecoration(
                            hintText: tabIndex == 0
                                ? '搜索待办、地点或要求…'
                                : '搜索通知内容或群名…',
                            border: const NoInputBorder(),
                          ),
                        ),
                      ),
                      if (searchQuery.isNotEmpty)
                        Semantics(
                          label: '清空搜索',
                          button: true,
                          child: tap(
                            clearSearch,
                            SizedBox.square(
                              dimension: 44,
                              child: Icon(
                                Icons.close_rounded,
                                color: muted,
                                size: 19,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                radius: 20,
              ),
            )
          : const SizedBox.shrink(key: ValueKey('search_closed')),
    ),
  );

  Widget row(Task t, {bool notice = false, bool showDate = false}) {
    final overdue = !notice && t.isOverdueAt(now);
    final remindOn =
        config['remindEnabled'] != false &&
        (t.data['remindLeads'] is List &&
                (t.data['remindLeads'] as List).isNotEmpty ||
            (t.remindMinutes ?? (config['remindMinutes'] as int? ?? 30)) >= 0);
    return tap(
      () => openDetail(t),
      Container(
        padding: const EdgeInsets.only(top: 13, bottom: 13),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: hairline, width: .5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!notice && selectedIds.isEmpty)
              tap(
                () => toggle(t),
                Semantics(
                  button: true,
                  checked: t.done,
                  label: t.done ? '恢复待办' : '标为完成',
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16, bottom: 20),
                    child: AnimatedSwitcher(
                      duration: motionTime(context, 170),
                      transitionBuilder: (child, a) => ScaleTransition(
                        scale: CurvedAnimation(
                          parent: a,
                          curve: Curves.easeOutCubic,
                        ),
                        child: child,
                      ),
                      child: Icon(
                        t.done
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        key: ValueKey(t.done),
                        color: t.done ? blue : (overdue ? coral : muted),
                        size: 24,
                      ),
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (notice)
                    ...noticeSummary(t)
                  else ...[
                    txt(
                      t.name,
                      17,
                      weight: 6,
                      strike: t.done,
                      color: t.done ? muted : ink,
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 9,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        txt(
                          [
                            if (showDate) '${t.at.month}月${t.at.day}日',
                            t.time,
                            if (overdue)
                              '已逾期'
                            else if (t.inProgressAt(now))
                              '进行中'
                            else if (t.timeKind == 'deadline')
                              '截止'
                            else if (t.timeKind == 'event')
                              '活动',
                          ].join(' '),
                          13,
                          color: t.done
                              ? muted
                              : overdue
                              ? coral
                              : blue,
                          weight: 6,
                        ),
                        if (t.place != '未指定地点')
                          Text(
                            t.place,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                      ],
                    ),
                    if (t.registration.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        t.registration,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        if (!(todoView == 0 &&
                            selectedIds.isEmpty &&
                            (t.data['tagColor'] is int ||
                                (t.data['tagIcon'] ?? '')
                                    .toString()
                                    .isNotEmpty))) ...[
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: MediaQuery.sizeOf(context).width * .32,
                            ),
                            child: tag(t),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            t.group,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: muted, fontSize: 12),
                          ),
                        ),
                        if (remindOn && !t.done) ...[
                          Icon(
                            Icons.notifications_active_outlined,
                            color: muted,
                            size: 14,
                          ),
                          const SizedBox(width: 6),
                        ],
                        if (t.images.isNotEmpty) ...[
                          Icon(Icons.image_outlined, color: blue, size: 14),
                          const SizedBox(width: 2),
                          txt('${t.images.length}', 12, color: blue, weight: 6),
                          const SizedBox(width: 6),
                        ],
                        if (selectedIds.isEmpty)
                          tap(
                            () => edit(t.data),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              child: Icon(
                                Icons.edit_outlined,
                                color: muted,
                                size: 16,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget setting(String s, Widget child) => Row(
    children: [
      Expanded(child: txt(s, 15, weight: 6)),
      child,
    ],
  );

  TaskDayIndex _byDay = TaskDayIndex();
  // Keep one snapshot per tab. The day index is replaced at each time boundary.
  _TaskResults? _results;
  (List<Task>, String, int, bool)? _inboxKey;
  List<Task> _filteredInbox = const [];
  int _archivedCount = 0;
  List<Task>? _source;
  DateTime? _indexedAt;
  late DateTime _indexUntil;
  List<Task> _active = [], _inbox = [];
  final _densities = <int, DayDensity>{};
  int _overdue = 0,
      _pending = 0,
      _todayDue = 0,
      _todayDone = 0,
      _soonDue = 0,
      _completedTotal = 0;
  void _index(DateTime at) {
    // The minute clock still updates countdowns, but the lists only change
    // at midnight, a task boundary, a clock change, or a new data snapshot.
    final previous = _indexedAt;
    if (identical(tasks, _source) &&
        previous != null &&
        at.timeZoneOffset == previous.timeZoneOffset &&
        !at.isBefore(previous) &&
        at.isBefore(_indexUntil))
      return;
    if (!identical(tasks, _source)) {
      _inbox = tasks.where((t) => t.inbox).toList()
        ..sort((a, b) => b.received.compareTo(a.received));
      _pending = 0;
      _archivedCount = 0;
      for (final task in _inbox) {
        if (task.archived) {
          _archivedCount++;
        } else if (task.pendingReview) {
          _pending++;
        }
      }
    }
    _results = null;
    _inboxKey = null;
    _filteredInbox = const [];
    _byDay = TaskDayIndex();
    _source = tasks;
    _indexedAt = at;
    _indexUntil = DateTime(at.year, at.month, at.day + 1);
    _active = sortTasks(tasks.where((t) => t.active), now: at);

    _densities.clear();
    _overdue = 0;
    _todayDue = 0;
    _todayDone = 0;
    _soonDue = 0;
    _completedTotal = 0;

    for (final t in _active) {
      final diff = difference(t.at, at);
      final over = t.isOverdueAt(at);
      _byDay.add(t, diff, over);
      if (!over && !t.done && t.timed) {
        final boundary = t.rangeEnd ?? t.at;
        if (boundary.isBefore(_indexUntil))
          _indexUntil = boundary.add(const Duration(microseconds: 1));
      }
      final prev = _densities[diff] ?? const DayDensity();
      if (t.done) {
        _completedTotal++;
        if (diff == 0) _todayDone++;
        _densities[diff] = DayDensity(
          pending: prev.pending,
          overdue: prev.overdue,
          done: prev.done + 1,
        );
        continue;
      }

      if (diff == 0) _todayDue++;
      _densities[diff] = DayDensity(
        pending: prev.pending + 1,
        overdue: prev.overdue + (over ? 1 : 0),
        done: prev.done,
      );
    }
    _overdue = _byDay.overdue.length;
    _soonDue = _byDay.upcoming.length;
  }

  Widget _tabScrollView(int tabIdx, double top) {
    final content = _tabContent(tabIdx, top);
    return tabIdx == 2
        ? ColoredBox(color: SurfaceLevel.page.colorOf(scheme), child: content)
        : content;
  }

  Widget _tabContent(int tabIdx, double top) {
    final ref = now;
    if (tabIdx != 2) _index(ref);
    final pendingInboxCount = _pending, allInbox = _inbox;
    final candidates = tabIdx != 0
        ? const <Task>[]
        : switch (todoView) {
            1 => _byDay.upcoming,
            2 => _byDay.overdue,
            3 => _active,
            _ => _byDay.day(day),
          };
    final query = searchQuery.trim().toLowerCase();
    if (tabIdx == 0 && _results?.key != (candidates, query, hide, todoView)) {
      _results = _TaskResults(candidates, query, hide, todoView);
    }
    final result = tabIdx == 0 ? _results : null;
    final entries = result?.entries ?? const <Task>[];
    final left = result?.pending ?? 0;
    final inboxKey = (allInbox, query, inboxFilter, showArchive);
    if (tabIdx == 1 && _inboxKey != inboxKey) {
      _filteredInbox = allInbox
          .where((t) {
            if (t.archived != showArchive) return false;
            if (inboxFilter == 1 && !t.pendingReview ||
                inboxFilter == 2 && !t.joined)
              return false;
            return query.isEmpty || t.matchesNormalized(query);
          })
          .toList(growable: false);
      _inboxKey = inboxKey;
    }
    final filteredInbox = _filteredInbox;
    final visible = tabIdx == 1
        ? filteredInbox
        : result?.visible ?? const <Task>[];
    final placement =
        tabIdx == 0 && todoView == 0 && day == 0 && selectedIds.isEmpty
        ? resolveCurrentTimePlacement(visible, ref)
        : null;
    final timelineItems = result?.timeline ?? const <TimelineEntry>[];
    final compact =
        MediaQuery.sizeOf(context).width /
            MediaQuery.textScalerOf(context).scale(1) <
        335;
    final inset = MediaQuery.sizeOf(context).width < 365 ? 14.0 : 20.0;
    List<Widget> header() {
      return [
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: txt(
                    ['校园待办', '通知箱', '设置'][tabIdx],
                    compact ? 22 : 27,
                    weight: 7,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            if (tabIdx == 0) ...[
              Semantics(
                label: '课表与考试',
                button: true,
                child: ElasticPress(
                  child: tap(
                    openStudy,
                    pane(
                      SizedBox.square(
                        dimension: 44,
                        child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: txt('课表', 14, color: blue, weight: 7))),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            if (tabIdx != 2) ...[
              Semantics(
                label: searchOpen && page == tabIdx ? '关闭搜索' : '搜索',
                button: true,
                child: ElasticPress(
                  child: tap(
                    toggleSearch,
                    pane(
                      SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          searchOpen && page == tabIdx
                              ? Icons.search_off_rounded
                              : Icons.search_rounded,
                          color: searchOpen && page == tabIdx ? blue : ink,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                label: tabIdx == 0 ? '新建待办，长按打开快捷操作' : '粘贴通知',
                button: true,
                child: ElasticPress(
                  child: GestureDetector(
                    key: tabIdx == 0 ? const ValueKey('home_add_button') : null,
                    behavior: HitTestBehavior.opaque,
                    onTap: tabIdx == 0 ? add : () => showForm('paste', {}),
                    onLongPress: tabIdx == 0 ? openQuickAddSheet : null,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: blue,
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox.square(
                        dimension: 44,
                        child: Icon(
                          tabIdx == 0
                              ? Icons.add_rounded
                              : Icons.content_paste_rounded,
                          color: scheme.onPrimary,
                          size: 24,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Semantics(
              label: '切换日夜',
              button: true,
              child: ElasticPress(
                child: tap(
                  () => changeThemeMode(dark ? 'light' : 'dark'),
                  pane(
                    SizedBox.square(
                      dimension: 44,
                      child: Icon(
                        widget.themeMode == ThemeMode.system
                            ? Icons.brightness_auto_rounded
                            : dark
                            ? Icons.light_mode_rounded
                            : Icons.dark_mode_rounded,
                        color: ink,
                        size: 21,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (tabIdx != 2) animatedSearchBar(tabIdx),
        if (tabIdx == 0)
          ...homeOverviewHeader(
            ref: ref,
            entries: entries,
            visibleToday: visible,
            left: left,
            compact: compact,
          )
        else if (tabIdx == 1) ...[
          Row(
            children: [
              Expanded(
                child: txt(
                  showArchive
                      ? '已归档 · ${_archivedCount} 条'
                      : '${allInbox.length - _archivedCount} 条通知  ·  待确认 $pendingInboxCount',
                  14,
                  color: muted,
                ),
              ),
              tap(
                () => refresh(() {
                  showArchive = !showArchive;
                  inboxFilter = 0;
                  revealedId = null;
                }),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 9,
                    horizontal: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        showArchive
                            ? Icons.inbox_outlined
                            : Icons.archive_outlined,
                        size: 17,
                        color: blue,
                      ),
                      const SizedBox(width: 4),
                      txt(
                        showArchive ? '返回' : '归档',
                        13,
                        color: blue,
                        weight: 6,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: hasWall ? 16 : 6),
          softPanel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        targetKeywordsSummary(target, emptyLabel: "QQ 群通知"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: badge(listenerStatusLabel, listenerStatusColor),
                    ),
                  ],
                ),
                if ((diag['pendingQueueCount'] as int? ?? 0) > 0) ...[
                  const SizedBox(height: 6),
                  txt(
                    '待处理队列中有 ${diag["pendingQueueCount"]} 条暂存通知',
                    13,
                    color: amber,
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: action('状态与排查', openDiagnostics)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: action(
                        '粘贴通知',
                        () => showForm('paste', {}),
                        primary: true,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          SegmentedControl<int>(
            segments: [
              const (0, '全部'),
              (
                1,
                !compact && pendingInboxCount > 0
                    ? '待确认($pendingInboxCount)'
                    : '待确认',
              ),
              const (2, '已加入'),
            ],
            value: inboxFilter,
            onChanged: (v) {
              PrismFeedback.selectionClick();
              refresh(() => inboxFilter = v);
            },
          ),
          const SizedBox(height: 12),
          if (query.isNotEmpty)
            searchSummary(
              showArchive ? '归档通知' : '通知箱',
              filteredInbox.length,
              inboxFilter == 0 ? null : '查看全部分类',
              () => refresh(() => inboxFilter = 0),
            ),
          if (filteredInbox.isEmpty && ready)
            Padding(
              padding: const EdgeInsets.only(top: 22, bottom: 16),
              child: Column(
                children: [
                  symbolPlate(
                    searchQuery.isNotEmpty
                        ? Icons.search_off_rounded
                        : Icons.inbox_outlined,
                    blue,
                    size: 50,
                  ),
                  const SizedBox(height: 12),
                  txt(
                    searchQuery.isNotEmpty ? '没有匹配的通知' : '暂无通知',
                    16,
                    weight: 6,
                  ),
                  if (searchQuery.isEmpty &&
                      inboxFilter == 0 &&
                      !showArchive) ...[
                    const SizedBox(height: 6),
                    txt('可粘贴群消息，核对后加入待办', 13, color: muted),
                  ],
                ],
              ),
            ),
        ] else ...[
          SizedBox(height: hasWall ? 114 : 4),
          ...controls(),
          const SizedBox(height: 6),
          Center(
            child: Text(
              '数据与附图仅存本机 · 校园待办 Prism $currentRelease',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: muted,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                height: 1.35,
              ),
            ),
          ),
        ],
      ];
    }

    return CustomScrollView(
      key: PageStorageKey<String>('tab_$tabIdx'),
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      slivers: [
        SliverToBoxAdapter(
          child: Stack(
            children: [
              if (hasWall)
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  child: RepaintBoundary(child: scene(inbox: tabIdx == 1)),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(inset, top + 10, inset, 0),
                child: AbsorbPointer(
                  absorbing: selectedIds.isNotEmpty,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: header(),
                  ),
                ),
              ),
            ],
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            inset,
            0,
            inset,
            NavigationDock.insetOf(context) + (selectedIds.isEmpty ? 24 : 110),
          ),
          sliver: tabIdx == 0 && todoView == 0
              ? SliverList.builder(
                  itemCount: timelineItems.length,
                  addAutomaticKeepAlives: false,
                  itemBuilder: (_, i) {
                    final item = timelineItems[i];
                    if (item is TimelineHeader) {
                      return timelineHeaderRow(
                        item,
                        placement: placement,
                        isFirst: i == 0,
                        compact: compact,
                      );
                    }
                    final taskItem = item as TimelineTask;
                    return KeyedSubtree(
                      key: ValueKey(taskItem.task.id),
                      child: timelineTaskRow(taskItem, visible, placement),
                    );
                  },
                )
              : SliverList.builder(
                  itemCount: visible.length,
                  addAutomaticKeepAlives: false,
                  itemBuilder: (_, i) => KeyedSubtree(
                    key: ValueKey(visible[i].id),
                    child: managedRow(visible[i], visible, tabIdx == 1),
                  ),
                ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) {
      return DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 16),
        child: ColoredBox(
          color: base,
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      symbolPlate(
                        _initialReadFailed
                            ? Icons.warning_amber_rounded
                            : Icons.today_rounded,
                        _initialReadFailed ? amber : blue,
                        size: 52,
                      ),
                      const SizedBox(height: 14),
                      txt(
                        _initialReadFailed ? '暂时无法读取日程' : '正在读取日程…',
                        16,
                        weight: 6,
                      ),
                      if (_initialReadFailed) ...[
                        const SizedBox(height: 8),
                        txt('请检查设备可用空间后重试。', 14, color: muted),
                        const SizedBox(height: 18),
                        SizedBox(
                          width: 200,
                          child: action('重新读取', reload, primary: true),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final top = MediaQuery.paddingOf(context).top;
    final barColor = page == 2 ? SurfaceLevel.page.colorOf(scheme) : base;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: DefaultTextStyle(
        style: TextStyle(color: ink, fontSize: 16),
        child: ColoredBox(
          color: base,
          child: PopScope(
            canPop:
                selectedIds.isEmpty &&
                revealedId == null &&
                !searchOpen &&
                page == 0,
            onPopInvokedWithResult: (did, result) {
              if (!did) {
                if (selectedIds.isNotEmpty || revealedId != null) {
                  refresh(() {
                    selectedIds.clear();
                    revealedId = null;
                  });
                } else if (searchOpen) {
                  toggleSearch();
                } else {
                  switchPage(0);
                }
              }
            },
            child: Stack(
              children: [
                Positioned.fill(
                  child: widget.tabAnim == 'fade'
                      ? AnimatedSwitcher(
                          duration: motionTime(context, 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: KeyedSubtree(
                            key: ValueKey('fade_tab_$page'),
                            child: _tabScrollView(page, top),
                          ),
                        )
                      : PageView.builder(
                          key: const ValueKey('home_tabs_pager'),
                          controller: pageController,
                          physics: selectedIds.isNotEmpty
                              ? const NeverScrollableScrollPhysics()
                              : const BouncingScrollPhysics(),
                          onPageChanged: (v) {
                            if (page != v) {
                              refresh(() {
                                selectedIds.clear();
                                revealedId = null;
                                _closeSearch();
                                page = v;
                              });
                            }
                          },
                          itemCount: 3,
                          itemBuilder: (_, i) => _tabScrollView(i, top),
                        ),
                ),
                if (top > 0)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Container(
                        height: top + 10,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              barColor,
                              barColor.withValues(alpha: .95),
                              barColor.withValues(alpha: 0),
                            ],
                            stops: [0, .68, 1],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (undoPrevious != null && selectedIds.isEmpty)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: NavigationDock.insetOf(context) + 8,
                    child: undoEntrance(
                      pane(
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_outline_rounded,
                                color: blue,
                                size: 20,
                              ),
                              const SizedBox(width: 9),
                              Expanded(
                                child: Text(
                                  undoLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: ink,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              tap(
                                undoLastToggle,
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: blue.withValues(alpha: .14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: txt('撤销', 14, color: blue, weight: 7),
                                ),
                              ),
                            ],
                          ),
                        ),
                        radius: 20,
                      ),
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: IgnorePointer(
                    child: Container(
                      height: NavigationDock.insetOf(context) + 4,
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            base.withValues(alpha: 0),
                            base.withValues(alpha: .34),
                            base,
                          ],
                          stops: [0, .53, 1],
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: selectedIds.isNotEmpty
                      ? managementBar()
                      : NavigationDock(
                          destinations: tabs,
                          selectedIndex: page,
                          onSelected: (v) {
                            if (v != page) PrismFeedback.selectionClick();
                            switchPage(v);
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
