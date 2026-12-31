part of 'main.dart';

const widgetDefaultStyle = 'glass';
const widgetDefaultOpacity = 88;
const widgetDefaultTheme = 'system';
const widgetDefaultAccent = 0xFF397BFF;
const widgetDefaultPhoto = '';

const widgetAccentColors = <int>[
  0xFF397BFF,
  0xFF008869,
  0xFF5754CC,
  0xFFD8503C,
  0xFFB06A0C,
  0xFFA14CAC,
  0xFF2E7D32,
  0xFF475569,
];

class WidgetSizeSpec {
  final String key;
  final String grid;
  final String title;
  final String shortLabel;
  final String subtitle;

  const WidgetSizeSpec({
    required this.key,
    required this.grid,
    required this.title,
    required this.shortLabel,
    required this.subtitle,
  });

  String get fullLabel => '$grid $title';
}

const widgetSizeSpecs = <WidgetSizeSpec>[
  WidgetSizeSpec(
    key: 'small',
    grid: '2×2',
    title: '今日概览',
    shortLabel: '2×2 概览',
    subtitle: '紧凑方卡，快速掌握今日待办数量与下一项安排',
  ),
  WidgetSizeSpec(
    key: 'wide',
    grid: '4×2',
    title: '近期待办',
    shortLabel: '4×2 待办',
    subtitle: '横向卡片，展示近期关键事项并支持一键新建待办',
  ),
  WidgetSizeSpec(
    key: 'large',
    grid: '4×4',
    title: '校园日程',
    shortLabel: '4×4 日程',
    subtitle: '大尺寸日程卡片，集中呈现今日与未来数日校园安排',
  ),
];

String normalizeWidgetStyle(Object? raw) => switch (raw?.toString()) {
  'solid' => 'solid',
  'clear' => 'clear',
  'photo' => 'photo',
  _ => widgetDefaultStyle,
};

String widgetStyleLabel(String style) => switch (style) {
  'solid' => '纯色',
  'clear' => '透明',
  'photo' => '图片',
  _ => '玻璃',
};

String normalizeWidgetTheme(Object? raw) => switch (raw?.toString()) {
  'light' => 'light',
  'dark' => 'dark',
  _ => widgetDefaultTheme,
};

String widgetThemeLabel(String theme) => switch (theme) {
  'light' => '浅色',
  'dark' => '深色',
  _ => '跟随系统',
};

int normalizeWidgetOpacity(Object? raw) =>
    raw is num ? raw.round().clamp(0, 100) : widgetDefaultOpacity;

int normalizeWidgetAccent(Object? raw) =>
    raw is int && raw != 0 ? (raw & 0xFFFFFFFF) : widgetDefaultAccent;

extension WidgetsSettingsPage on _Home {
  String get widgetStyle => normalizeWidgetStyle(config['widgetStyle']);

  int get widgetOpacity => normalizeWidgetOpacity(config['widgetOpacity']);

  int get effectiveWidgetOpacity =>
      (_widgetOpacityDraft ?? widgetOpacity).clamp(0, 100);

  String get widgetTheme => normalizeWidgetTheme(config['widgetTheme']);

  int get widgetAccent => normalizeWidgetAccent(config['widgetAccent']);

  String get widgetPhoto => (config['widgetPhoto'] ?? '').toString().trim();

  bool get isDefaultWidgetAppearance =>
      widgetStyle == widgetDefaultStyle &&
      widgetOpacity == widgetDefaultOpacity &&
      widgetTheme == widgetDefaultTheme &&
      widgetAccent == widgetDefaultAccent &&
      widgetPhoto.isEmpty;

  bool get isHyperOsDevice => diag['isHyperOs'] == true;

  WidgetSizeSpec get selectedWidgetSpec => widgetSizeSpecs.firstWhere(
    (s) => s.key == selectedWidgetSize,
    orElse: () => widgetSizeSpecs.first,
  );

  void selectWidgetSize(String sizeKey) {
    if (selectedWidgetSize == sizeKey) return;
    refresh(() {
      selectedWidgetSize = sizeKey;
      _widgetPinFallbackHint = false;
    });
  }

  void changeWidgetSetting(Data patch) => run(() => sync('settings', patch));

  void commitWidgetOpacity(int nextOpacity) {
    final clamped = nextOpacity.clamp(0, 100);
    refresh(() => _widgetOpacityDraft = clamped);
    run(() async {
      try {
        await sync('settings', {'widgetOpacity': clamped});
      } finally {
        if (mounted) refresh(() => _widgetOpacityDraft = null);
      }
    });
  }

  void pinSelectedWidget() => run(() async {
    final spec = selectedWidgetSpec;
    final res = await native('pinWidget', spec.key);
    if (!mounted) return;
    if (res['requested'] == true) {
      refresh(() {
        _widgetPinFallbackHint = false;
        _bindFeedback(nextNotice: '已向桌面请求添加「${spec.fullLabel}」，请在系统弹窗中确认');
      });
    } else {
      refresh(() {
        _widgetPinFallbackHint = true;
        _bindFeedback(nextNotice: '当前桌面暂不支持直接添加，请按下方指引前往「安卓小部件」手动添加');
      });
    }
  });

  void pickWidgetPhoto() => run(() async {
    final res = await native('pickWidgetPhoto');
    if (!mounted) return;
    if (res['picked'] == true) {
      await reload();
      if (!mounted || error.isNotEmpty) return;
      if (widgetStyle != 'photo') {
        await sync('settings', {'widgetStyle': 'photo'});
      }
      if (!mounted) return;
      refresh(() => _bindFeedback(nextNotice: '已更新小组件背景图片并同步保存'));
    }
  });

  void clearWidgetPhoto() => run(() async {
    await sync('settings', {
      'widgetPhoto': widgetDefaultPhoto,
      if (widgetStyle == 'photo') 'widgetStyle': widgetDefaultStyle,
    });
    if (!mounted) return;
    refresh(() => _bindFeedback(nextNotice: '已移除小组件背景图片'));
  });

  void restoreWidgetDefaults() => run(() async {
    refresh(() {
      _widgetOpacityDraft = null;
      _widgetPinFallbackHint = false;
    });
    await sync('settings', {
      'widgetStyle': widgetDefaultStyle,
      'widgetOpacity': widgetDefaultOpacity,
      'widgetTheme': widgetDefaultTheme,
      'widgetAccent': widgetDefaultAccent,
      'widgetPhoto': widgetDefaultPhoto,
    });
    if (!mounted) return;
    refresh(() => _bindFeedback(nextNotice: '已恢复桌面小组件默认外观'));
  });

  Widget _widgetSectionHeader(
    IconData icon,
    String title, {
    Widget? trailing,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Row(
      children: [
        Icon(icon, size: 17, color: muted),
        const SizedBox(width: 7),
        Expanded(child: txt(title, 14, color: muted, weight: 6)),
        if (trailing != null) trailing,
      ],
    ),
  );

  bool get _previewDark => switch (widgetTheme) {
    'dark' => true,
    'light' => false,
    _ => dark,
  };

  Widget _widgetPreviewStage(BuildContext ctx) {
    final spec = selectedWidgetSpec;
    final previewDark = _previewDark;
    final accent = Color(widgetAccent);
    final style = widgetStyle;
    final opacityPct = effectiveWidgetOpacity;
    final alpha = opacityPct / 100.0;

    final stageTop = previewDark
        ? Color.lerp(const Color(0xFF0E1624), accent, 0.22)!
        : Color.lerp(const Color(0xFFDCE8FF), accent, 0.20)!;
    final stageBottom = previewDark
        ? Color.lerp(const Color(0xFF172235), accent, 0.10)!
        : Color.lerp(const Color(0xFFF3F6FC), accent, 0.08)!;

    return tile(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: txt(spec.fullLabel, 16, weight: 7)),
              badge('${widgetStyleLabel(style)} · $opacityPct%', blue),
            ],
          ),
          const SizedBox(height: 4),
          txt(spec.subtitle, 12.5, color: muted),
          const SizedBox(height: 12),
          AnimatedContainer(
            key: const ValueKey('widget_preview_stage'),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: hairline, width: 0.75),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [stageTop, stageBottom],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: (previewDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.32),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '模拟桌面 · ${widgetThemeLabel(widgetTheme)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: (previewDark ? Colors.white : Colors.black)
                              .withValues(alpha: 0.58),
                        ),
                      ),
                    ),
                    Text(
                      spec.grid,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: (previewDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.58),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  child: KeyedSubtree(
                    key: ValueKey('widget_preview_${spec.key}'),
                    child: Align(
                      alignment: Alignment.center,
                      child: spec.key == 'small'
                          ? ConstrainedBox(
                              constraints: const BoxConstraints(
                                minWidth: 168,
                                maxWidth: 214,
                              ),
                              child: _widgetPreviewSurface(
                                spec: spec,
                                previewDark: previewDark,
                                accent: accent,
                                style: style,
                                alpha: alpha,
                              ),
                            )
                          : _widgetPreviewSurface(
                              spec: spec,
                              previewDark: previewDark,
                              accent: accent,
                              style: style,
                              alpha: alpha,
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          KeyedSubtree(
            key: const ValueKey('widget_pin_button'),
            child: action(
              '添加 ${spec.fullLabel} 到桌面',
              pinSelectedWidget,
              primary: true,
              enabled: !busy,
            ),
          ),
          if (_widgetPinFallbackHint) ...[
            const SizedBox(height: 10),
            Container(
              key: const ValueKey('widget_pin_fallback_banner'),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: amber.withValues(alpha: dark ? .16 : .10),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: amber.withValues(alpha: .35),
                  width: 0.75,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  txt('系统桌面未响应一键添加', 13.5, color: amber, weight: 7),
                  const SizedBox(height: 4),
                  txt(
                    '部分定制桌面（如小米 HyperOS）限制应用直接放置组件。请返回桌面双指捏合 → 添加小部件 → 底部「安卓小部件」→ 选择「校园待办」的「${spec.fullLabel}」。',
                    12.5,
                    color: ink,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _widgetPreviewSurface({
    required WidgetSizeSpec spec,
    required bool previewDark,
    required Color accent,
    required String style,
    required double alpha,
  }) {
    final isPhoto = style == 'photo';
    final isClear = style == 'clear';
    final isGlass = style == 'glass';
    final onPhoto = isPhoto;
    final useLightInk = onPhoto || previewDark;

    final primaryInk = useLightInk
        ? const Color(0xFFF6F8FC)
        : const Color(0xFF141B29);
    final secondaryInk = useLightInk
        ? const Color(0xFFD0DCF0)
        : const Color(0xFF56637A);
    final chipBg = useLightInk
        ? Colors.white.withValues(alpha: isPhoto ? 0.16 : 0.12)
        : accent.withValues(alpha: 0.11);
    final accentText = useLightInk
        ? Color.lerp(accent, Colors.white, 0.36)!
        : accent;
    final rowBg = useLightInk
        ? Colors.white.withValues(alpha: isClear ? 0.08 : 0.10)
        : Colors.black.withValues(alpha: isClear ? 0.04 : 0.045);

    final Color bgColor;
    final Color borderColor;
    if (isGlass) {
      bgColor = (previewDark ? const Color(0xFF161E2E) : Colors.white)
          .withValues(alpha: (0.16 + 0.70 * alpha).clamp(0.14, 0.92));
      borderColor = (previewDark ? Colors.white : Colors.white).withValues(
        alpha: previewDark ? 0.22 : 0.72,
      );
    } else if (style == 'solid') {
      final baseTone = previewDark
          ? const Color(0xFF1A202C)
          : const Color(0xFFFFFFFF);
      bgColor = Color.lerp(
        baseTone,
        accent,
        previewDark ? 0.10 : 0.04,
      )!.withValues(alpha: (0.28 + 0.72 * alpha).clamp(0.28, 1.0));
      borderColor = (previewDark ? Colors.white : Colors.black).withValues(
        alpha: previewDark ? 0.10 : 0.08,
      );
    } else if (isClear) {
      bgColor = (previewDark ? Colors.black : Colors.white).withValues(
        alpha: (0.04 + 0.28 * alpha).clamp(0.04, 0.34),
      );
      borderColor = (previewDark ? Colors.white : Colors.black).withValues(
        alpha: previewDark ? 0.24 : 0.16,
      );
    } else {
      bgColor = Colors.transparent;
      borderColor = Colors.white.withValues(alpha: 0.28);
    }

    final content = Padding(
      padding: const EdgeInsets.all(13),
      child: switch (spec.key) {
        'wide' => _widePreviewContent(
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          accent: accent,
          accentText: accentText,
          chipBg: chipBg,
          rowBg: rowBg,
        ),
        'large' => _largePreviewContent(
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          accent: accent,
          accentText: accentText,
          chipBg: chipBg,
          rowBg: rowBg,
        ),
        _ => _smallPreviewContent(
          primaryInk: primaryInk,
          secondaryInk: secondaryInk,
          accent: accent,
          accentText: accentText,
          chipBg: chipBg,
          rowBg: rowBg,
        ),
      },
    );

    Widget body;
    if (isPhoto) {
      final photoFile = widgetPhoto.isNotEmpty ? File(widgetPhoto) : null;
      final hasLocalPhoto = photoFile != null && photoFile.existsSync();
      body = Stack(
        children: [
          Positioned.fill(
            child: hasLocalPhoto
                ? Image.file(
                    photoFile,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Image.asset(
                      previewDark ? 'assets/night.png' : 'assets/day.png',
                      fit: BoxFit.cover,
                    ),
                  )
                : Image.asset(
                    previewDark ? 'assets/night.png' : 'assets/day.png',
                    fit: BoxFit.cover,
                  ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: (previewDark ? Colors.black : const Color(0xFF0E1726))
                    .withValues(alpha: (0.18 + 0.62 * alpha).clamp(0.18, 0.84)),
              ),
            ),
          ),
          content,
        ],
      );
    } else if (isGlass) {
      body = DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: previewDark ? 0.10 : 0.34),
              Colors.transparent,
            ],
          ),
        ),
        child: content,
      );
    } else {
      body = content;
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: borderColor, width: 0.9),
        ),
        child: body,
      ),
    );
  }

  Widget _previewAddPill(Color accent) {
    final onAccent =
        ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : Colors.black;
    return Container(
      width: 22,
      height: 22,
      decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
      child: Icon(Icons.add_rounded, size: 14, color: onAccent),
    );
  }

  Widget _smallPreviewContent({
    required Color primaryInk,
    required Color secondaryInk,
    required Color accent,
    required Color accentText,
    required Color chipBg,
    required Color rowBg,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '今日概览',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: primaryInk,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '周日',
            style: TextStyle(
              color: secondaryInk,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            '3',
            style: TextStyle(
              color: accentText,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              height: 1.05,
            ),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              '项待办 · 已完成 2',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: secondaryInk,
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
        decoration: BoxDecoration(
          color: rowBg,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          children: [
            Container(
              width: 3,
              height: 24,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '软件工程实验答辩',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primaryInk,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '14:30 · 教二 304',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: accentText,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ],
  );

  Widget _previewTaskLine({
    required Color dotColor,
    required String title,
    required String timeText,
    required Color primaryInk,
    required Color secondaryInk,
    required Color rowBg,
  }) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: rowBg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Row(
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: primaryInk,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          timeText,
          maxLines: 1,
          style: TextStyle(
            color: secondaryInk,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );

  Widget _widePreviewContent({
    required Color primaryInk,
    required Color secondaryInk,
    required Color accent,
    required Color accentText,
    required Color chipBg,
    required Color rowBg,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    '近期待办',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: primaryInk,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: chipBg,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '3 项待办',
                    style: TextStyle(
                      color: accentText,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _previewAddPill(accent),
        ],
      ),
      const SizedBox(height: 9),
      _previewTaskLine(
        dotColor: accent,
        title: '软件工程实验答辩',
        timeText: '今天 14:30',
        primaryInk: primaryInk,
        secondaryInk: accentText,
        rowBg: rowBg,
      ),
      const SizedBox(height: 5),
      _previewTaskLine(
        dotColor: const Color(0xFFD8841C),
        title: '提交国家奖学金材料',
        timeText: '明天 18:00',
        primaryInk: primaryInk,
        secondaryInk: secondaryInk,
        rowBg: rowBg,
      ),
      const SizedBox(height: 5),
      _previewTaskLine(
        dotColor: const Color(0xFF1F9D76),
        title: 'AI 前沿学术讲座',
        timeText: '周二 19:00',
        primaryInk: primaryInk,
        secondaryInk: secondaryInk,
        rowBg: rowBg,
      ),
    ],
  );

  Widget _largePreviewContent({
    required Color primaryInk,
    required Color secondaryInk,
    required Color accent,
    required Color accentText,
    required Color chipBg,
    required Color rowBg,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '校园日程',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: primaryInk,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  '12月27日 周日 · 今日 3 项待办',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondaryInk,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          _previewAddPill(accent),
        ],
      ),
      const SizedBox(height: 9),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final stat in const ['今日 3', '近7天 5', '已完成 2'])
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: chipBg,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                stat,
                style: TextStyle(
                  color: stat == '今日 3' ? accentText : secondaryInk,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 9),
      Text(
        '今天',
        style: TextStyle(
          color: accentText,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 5),
      _previewTaskLine(
        dotColor: accent,
        title: '概率论随堂测验 · 教一 201',
        timeText: '09:30',
        primaryInk: primaryInk,
        secondaryInk: accentText,
        rowBg: rowBg,
      ),
      const SizedBox(height: 5),
      _previewTaskLine(
        dotColor: accent,
        title: '软件工程实验答辩 · 教二 304',
        timeText: '14:30',
        primaryInk: primaryInk,
        secondaryInk: accentText,
        rowBg: rowBg,
      ),
      const SizedBox(height: 8),
      Text(
        '近期安排',
        style: TextStyle(
          color: secondaryInk,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 5),
      _previewTaskLine(
        dotColor: const Color(0xFFD8841C),
        title: '提交国家奖学金材料',
        timeText: '明天 18:00',
        primaryInk: primaryInk,
        secondaryInk: secondaryInk,
        rowBg: rowBg,
      ),
      const SizedBox(height: 5),
      _previewTaskLine(
        dotColor: const Color(0xFF1F9D76),
        title: 'AI 前沿学术讲座 · 报告厅',
        timeText: '周二 19:00',
        primaryInk: primaryInk,
        secondaryInk: secondaryInk,
        rowBg: rowBg,
      ),
    ],
  );

  Widget _widgetPhotoTile() {
    final hasPath = widgetPhoto.isNotEmpty;
    final file = hasPath ? File(widgetPhoto) : null;
    final fileExists = file != null && file.existsSync();
    return tile(
      Column(
        key: const ValueKey('widget_photo_section'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox.square(
                  dimension: 44,
                  child: fileExists
                      ? Image.file(
                          file,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: subtleFill,
                            child: Icon(
                              Icons.image_outlined,
                              color: muted,
                              size: 20,
                            ),
                          ),
                        )
                      : ColoredBox(
                          color: hasPath
                              ? blue.withValues(alpha: .12)
                              : subtleFill,
                          child: Icon(
                            Icons.image_outlined,
                            color: hasPath ? blue : muted,
                            size: 20,
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: txt('自定义背景图片', 15, weight: 6)),
                        if (hasPath) badge('已选择', green),
                      ],
                    ),
                    const SizedBox(height: 2),
                    txt(
                      hasPath ? '已保存到本机私有目录，在「图片」样式下显示' : '用于「图片」样式，仅保存在本机私有目录',
                      12,
                      color: muted,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: KeyedSubtree(
                  key: const ValueKey('widget_pick_photo_btn'),
                  child: action(
                    hasPath ? '更换图片' : '选择图片',
                    pickWidgetPhoto,
                    primary: widgetStyle == 'photo' && !hasPath,
                    enabled: !busy,
                  ),
                ),
              ),
              if (hasPath) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: KeyedSubtree(
                    key: const ValueKey('widget_clear_photo_btn'),
                    child: action(
                      '移除图片',
                      clearWidgetPhoto,
                      danger: true,
                      enabled: !busy,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  List<Widget> buildWidgetsSecondaryBody(BuildContext ctx) {
    final currentOpacity = effectiveWidgetOpacity;
    return [
      txt('外观设置将同步应用到桌面上的全部校园待办小组件实例。', 13, color: muted),
      const SizedBox(height: 10),
      action('添加「今日课表」到桌面', pinStudyWidget, enabled: !busy),
      const SizedBox(height: 12),
      SegmentedControl<String>(
        key: const ValueKey('widget_size_selector'),
        segments: [
          for (final spec in widgetSizeSpecs) (spec.key, spec.shortLabel),
        ],
        value: selectedWidgetSize,
        onChanged: selectWidgetSize,
      ),
      const SizedBox(height: 6),
      _widgetPreviewStage(ctx),
      _widgetSectionHeader(Icons.layers_outlined, '背景样式'),
      SegmentedControl<String>(
        key: const ValueKey('widget_style_selector'),
        segments: const [
          ('glass', '玻璃'),
          ('solid', '纯色'),
          ('clear', '透明'),
          ('photo', '图片'),
        ],
        value: widgetStyle,
        onChanged: (v) {
          if (!busy && v != widgetStyle) {
            if (v == 'photo' && widgetPhoto.isEmpty) {
              pickWidgetPhoto();
            } else {
              changeWidgetSetting({'widgetStyle': v});
            }
          }
        },
      ),
      const SizedBox(height: 6),
      _widgetPhotoTile(),
      _widgetSectionHeader(
        Icons.tune_rounded,
        '背景不透明度',
        trailing: KeyedSubtree(
          key: const ValueKey('widget_opacity_value'),
          child: badge('$currentOpacity%', blue),
        ),
      ),
      tile(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                txt('0%', 12, color: muted, weight: 6),
                Expanded(
                  child: Slider(
                    key: const ValueKey('widget_opacity_slider'),
                    min: 0,
                    max: 100,
                    value: currentOpacity.toDouble(),
                    onChanged: busy
                        ? null
                        : (v) => refresh(
                            () => _widgetOpacityDraft = v.round().clamp(0, 100),
                          ),
                    onChangeEnd: busy
                        ? null
                        : (v) => commitWidgetOpacity(v.round()),
                  ),
                ),
                txt('100%', 12, color: muted, weight: 6),
              ],
            ),
            const SizedBox(height: 4),
            txt('数值越低越通透；使用「图片」样式时用于调节文字可读性遮罩浓度', 12, color: muted),
          ],
        ),
      ),
      _widgetSectionHeader(Icons.wb_sunny_outlined, '小组件明暗'),
      SegmentedControl<String>(
        key: const ValueKey('widget_theme_selector'),
        segments: const [('system', '跟随系统'), ('light', '浅色'), ('dark', '深色')],
        value: widgetTheme,
        onChanged: (v) {
          if (!busy && v != widgetTheme) {
            changeWidgetSetting({'widgetTheme': v});
          }
        },
      ),
      _widgetSectionHeader(Icons.palette_outlined, '强调色'),
      tile(
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final cVal in widgetAccentColors)
              tap(
                () {
                  if (!busy && widgetAccent != cVal) {
                    changeWidgetSetting({'widgetAccent': cVal});
                  }
                },
                SizedBox.square(
                  key: ValueKey('widget_accent_${cVal.toRadixString(16)}'),
                  dimension: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedOpacity(
                        opacity: widgetAccent == cVal ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: Color(cVal), width: 2.2),
                          ),
                        ),
                      ),
                      Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Color(cVal),
                          shape: BoxShape.circle,
                        ),
                      ),
                      AnimatedScale(
                        scale: widgetAccent == cVal ? 1 : 0,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutBack,
                        child: Icon(
                          Icons.check_rounded,
                          size: 16,
                          color:
                              ThemeData.estimateBrightnessForColor(
                                    Color(cVal),
                                  ) ==
                                  Brightness.dark
                              ? Colors.white
                              : Colors.black,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
      _widgetSectionHeader(
        Icons.info_outline,
        isHyperOsDevice ? '小米 / HyperOS 手动添加指引' : '手动添加指引（HyperOS / 兼容桌面）',
      ),
      tile(
        Column(
          key: const ValueKey('widget_fallback_guide'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            txt(
              '1. 返回系统桌面，双指捏合或长按空白处进入桌面编辑模式。\n'
              '2. 点击「添加小部件」，下滑至底部找到「安卓小部件」（小米 HyperOS 请点击「支持安卓小部件」或底部「安卓小部件」入口）。\n'
              '3. 在列表中找到「校园待办」，按需拖出「2×2 今日概览」「4×2 近期待办」或「4×4 校园日程」。',
              13,
              color: muted,
            ),
          ],
        ),
      ),
      tile(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            KeyedSubtree(
              key: const ValueKey('widget_restore_defaults_btn'),
              child: action(
                '恢复默认外观',
                restoreWidgetDefaults,
                enabled: !busy && !isDefaultWidgetAppearance,
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: txt(
                isDefaultWidgetAppearance
                    ? '当前已是默认外观（玻璃 · 88% · 跟随系统）'
                    : '将重置样式、不透明度、明暗、强调色并清除背景图片',
                12,
                color: muted,
              ),
            ),
          ],
        ),
      ),
    ];
  }
}
