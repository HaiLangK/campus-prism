part of 'main.dart';

const flClashSeedColors = <int>[
  0xFF0574F9,
  0xFFF44847,
  0xFF007AFF,
  0xFFCB30E0,
  0xFFFF2D55,
  0xFFFF8D28,
  0xFFFFCC00,
  0xFF34C759,
  0xFF8E8E93,
];

String colorStyleLabel(ColorStyle style) => switch (style) {
  ColorStyle.vivid => '鲜明',
  ColorStyle.tinted => '轻染',
  ColorStyle.soft => '柔和',
  ColorStyle.monochrome => '单色',
};

ColorStyle parseColorStyle(String? raw) => switch (raw) {
  'tinted' => ColorStyle.tinted,
  'soft' => ColorStyle.soft,
  'monochrome' => ColorStyle.monochrome,
  _ => ColorStyle.vivid,
};

String themeModeLabel(ThemeMode mode) => switch (mode) {
  ThemeMode.system => '自动',
  ThemeMode.light => '浅色',
  ThemeMode.dark => '深色',
};

extension FlClashThemePage on _Home {
  /// FlClash 风格液态玻璃弹出选项行（`PopupAnchor` + `PopupMenu` + `PopupValueText`）
  Widget popupOptionRow<T>({
    required String label,
    required T value,
    required List<(T, String)> options,
    required ValueChanged<T> onChanged,
    Key? rowKey,
  }) {
    final currentText = options
        .firstWhere((e) => e.$1 == value, orElse: () => options.first)
        .$2;
    PopupOpen? openMenu;
    return tap(
      () => openMenu?.call(),
      Padding(
        key: rowKey,
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: txt(label, 15, weight: 6)),
            PopupAnchor(
              bare: true,
              targetBuilder: (open) {
                openMenu = open;
                return tap(
                  open,
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PopupValueText(
                          currentText,
                          alignment: AlignmentDirectional.centerEnd,
                        ),
                        const SizedBox(width: 4),
                        GlyphIcon(Glyphs.picker, size: 16, color: muted),
                      ],
                    ),
                  ),
                );
              },
              popupBuilder: (_) => PopupMenu(
                items: [
                  for (final opt in options)
                    PopupMenuItem(
                      label: opt.$2,
                      checked: opt.$1 == value,
                      onPressed: () => onChanged(opt.$1),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _themeSectionHeader(IconData icon, String title, {Widget? trailing}) =>
      Padding(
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

  Widget _miniScreenThumb({
    required Color bg,
    required Color card,
    required Color accent,
    bool splitLight = false,
    bool glassBar = true,
  }) {
    Widget half(Color b, Color c, Color a) => ColoredBox(
      color: b,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Column(
          children: [
            Container(
              height: 5,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 2),
            Container(
              height: 4,
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const Spacer(),
            Container(
              height: 4,
              decoration: BoxDecoration(
                color: glassBar ? a.withValues(alpha: .78) : c,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ),
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(7),
      child: Container(
        width: 44,
        height: 30,
        decoration: BoxDecoration(
          border: Border.all(color: hairline, width: 0.75),
          borderRadius: BorderRadius.circular(7),
        ),
        child: splitLight
            ? Row(
                children: [
                  Expanded(
                    child: half(const Color(0xfff3f4f8), Colors.white, accent),
                  ),
                  Expanded(
                    child: half(
                      const Color(0xff14161b),
                      const Color(0xff23262f),
                      accent,
                    ),
                  ),
                ],
              )
            : half(bg, card, accent),
      ),
    );
  }

  Widget _choiceCard<T>({
    required T value,
    required List<({T value, String label, Widget thumb})> items,
    required ValueChanged<T> onChanged,
  }) => tile(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) Container(height: 0.75, color: hairline),
          tap(
            () => onChanged(items[i].value),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(
                children: [
                  items[i].thumb,
                  const SizedBox(width: 12),
                  Expanded(child: txt(items[i].label, 15, weight: 6)),
                  if (items[i].value == value)
                    Icon(Icons.check_rounded, size: 19, color: blue),
                ],
              ),
            ),
          ),
        ],
      ],
    ),
  );

  Widget _themeLivePreviewCard(ColorScheme cs) {
    final scalePct = widget.textScaleCustom ? widget.textScalePct : 100;
    return tile(
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 92,
            height: 126,
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: base,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: hairline, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 24,
                      height: 6,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: .75),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: blue,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Container(
                  height: 24,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: paper,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: blue,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Container(
                          height: 5,
                          decoration: BoxDecoration(
                            color: muted.withValues(alpha: .45),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  height: 24,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: paper,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 42,
                      height: 5,
                      decoration: BoxDecoration(
                        color: muted.withValues(alpha: .35),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  height: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    color: widget.quality == 0
                        ? paper
                        : cs.surfaceContainerHigh.withValues(alpha: .88),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: hairline, width: 0.75),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      Container(
                        width: 14,
                        height: 6,
                        decoration: BoxDecoration(
                          color: blue,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: muted.withValues(alpha: .5),
                          shape: BoxShape.circle,
                        ),
                      ),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: muted.withValues(alpha: .5),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    txt('Aa', 28, weight: 8),
                    const SizedBox(width: 8),
                    txt(themeModeLabel(widget.themeMode), 13, color: muted),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: subtleFill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: Color(widget.seedColor),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          txt(
                            colorStyleLabel(widget.colorStyle),
                            12,
                            weight: 6,
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: subtleFill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: txt(
                        widget.tabAnim == 'fade' ? '淡入' : '滑动',
                        12,
                        weight: 6,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: subtleFill,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: txt('TT $scalePct%', 12, weight: 6),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// FlClash 同款「主题」二级页面正文（运行在 `CardPageRoute` 内）
  List<Widget> buildThemeSecondaryBody(BuildContext ctx) {
    final cs = Theme.of(ctx).colorScheme;
    final lightScheme = seededColorScheme(
      seedColor: Color(widget.seedColor),
      brightness: Brightness.light,
      style: widget.colorStyle,
    );
    final darkScheme = seededColorScheme(
      seedColor: Color(widget.seedColor),
      brightness: Brightness.dark,
      style: widget.colorStyle,
    );
    final blackScheme = darkScheme.toPureBlack(true);
    final isDefaultColor =
        widget.seedColor == flClashSeedColors.first &&
        widget.colorStyle == ColorStyle.vivid;
    final currentPct = widget.textScaleCustom ? widget.textScalePct : 100;

    return [
      _themeLivePreviewCard(cs),
      _themeSectionHeader(Icons.wallpaper_rounded, '首页背景'),
      popupOptionRow<String>(
        label: '背景样式',
        value: config['wall'] ?? 'none',
        options: [
          const ('none', '无背景'),
          const ('campus', '校园昼夜'),
          if ((config['wallPath'] ?? '') != '') const ('custom', '我的图片'),
        ],
        onChanged: (v) => run(() => sync('settings', {'wall': v})),
      ),
      if (hasWall)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: MediaQuery.sizeOf(ctx).width / 272,
              child: scene(),
            ),
          ),
        ),
      action('从相册选择背景', () => editCrop(true)),
      if ((config['wallPath'] ?? '') != '') ...[
        const SizedBox(height: 8),
        action('重新调整取景', () => editCrop(false)),
      ],
      _themeSectionHeader(Icons.wb_sunny_outlined, '主题模式'),
      _choiceCard<String>(
        value: themeModeKey,
        items: [
          (
            value: 'system',
            label: '自动',
            thumb: _miniScreenThumb(
              bg: lightScheme.surfaceContainer,
              card: lightScheme.surfaceBright,
              accent: cs.primary,
              splitLight: true,
            ),
          ),
          (
            value: 'light',
            label: '浅色',
            thumb: _miniScreenThumb(
              bg: lightScheme.surfaceContainer,
              card: lightScheme.surfaceBright,
              accent: lightScheme.primary,
            ),
          ),
          (
            value: 'dark',
            label: '深色',
            thumb: _miniScreenThumb(
              bg: darkScheme.surface,
              card: darkScheme.surfaceContainer,
              accent: darkScheme.primary,
            ),
          ),
        ],
        onChanged: changeThemeMode,
      ),
      _themeSectionHeader(Icons.contrast_rounded, '纯黑模式'),
      _choiceCard<bool>(
        value: widget.pureBlack,
        items: [
          (
            value: false,
            label: '标准',
            thumb: _miniScreenThumb(
              bg: darkScheme.surface,
              card: darkScheme.surfaceContainer,
              accent: darkScheme.primary,
            ),
          ),
          (
            value: true,
            label: '纯黑',
            thumb: _miniScreenThumb(
              bg: blackScheme.surface,
              card: blackScheme.surfaceContainer,
              accent: blackScheme.primary,
            ),
          ),
        ],
        onChanged: changePureBlack,
      ),
      _themeSectionHeader(
        Icons.palette_outlined,
        '主题色彩',
        trailing: isDefaultColor
            ? null
            : tap(
                () => run(
                  () => sync('settings', {
                    'seedColor': flClashSeedColors.first,
                    'colorStyle': 'vivid',
                  }),
                ),
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(Icons.refresh_rounded, size: 18, color: muted),
                ),
              ),
      ),
      tile(
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final cVal in flClashSeedColors)
              tap(
                () => changeSeedColor(cVal),
                SizedBox.square(
                  dimension: 40,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedOpacity(
                        opacity: widget.seedColor == cVal ? 1 : 0,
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
                        scale: widget.seedColor == cVal ? 1 : 0,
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
      tile(
        popupOptionRow<ColorStyle>(
          rowKey: const ValueKey('theme_color_style_row'),
          label: '配色风格',
          value: widget.colorStyle,
          options: const [
            (ColorStyle.vivid, '鲜明'),
            (ColorStyle.tinted, '轻染'),
            (ColorStyle.soft, '柔和'),
            (ColorStyle.monochrome, '单色'),
          ],
          onChanged: changeColorStyle,
        ),
      ),
      _themeSectionHeader(Icons.touch_app_outlined, '动效与触感'),
      _settingsSwitchRow(
        rowKey: const ValueKey('reduce_motion'),
        label: '减少动画',
        value: config['reduceMotion'] == true,
        onChanged: (v) => run(() => sync('settings', {'reduceMotion': v})),
      ),
      _settingsSwitchRow(
        rowKey: const ValueKey('haptics'),
        feedback: false,
        label: '触觉反馈',
        value: config['haptics'] != false,
        onChanged: (v) => run(() => sync('settings', {'haptics': v})),
      ),
      txt('减少页面切换和按压动效。系统关闭动画时自动跟随。触感强度由系统控制。', 12, color: muted),
      _themeSectionHeader(Icons.swap_horiz_rounded, '选项卡动画'),
      _choiceCard<String>(
        value: widget.tabAnim,
        items: [
          (
            value: 'slide',
            label: '滑动',
            thumb: _miniScreenThumb(bg: base, card: paper, accent: blue),
          ),
          (
            value: 'fade',
            label: '淡入',
            thumb: _miniScreenThumb(
              bg: base,
              card: paper,
              accent: blue,
              glassBar: false,
            ),
          ),
        ],
        onChanged: changeTabAnim,
      ),
      _themeSectionHeader(Icons.water_drop_outlined, '液态玻璃'),
      _choiceCard<int>(
        value: widget.quality,
        items: [
          (
            value: 0,
            label: '无',
            thumb: _miniScreenThumb(
              bg: base,
              card: paper,
              accent: blue,
              glassBar: false,
            ),
          ),
          (
            value: 1,
            label: '标准',
            thumb: _miniScreenThumb(bg: base, card: paper, accent: blue),
          ),
          (
            value: 2,
            label: '极致',
            thumb: _miniScreenThumb(bg: base, card: paper, accent: blue),
          ),
        ],
        onChanged: changeQuality,
      ),
      _themeSectionHeader(Icons.text_fields_rounded, '文本缩放'),
      SegmentedControl<bool>(
        segments: const [(false, '跟随系统'), (true, '自定义')],
        value: widget.textScaleCustom,
        onChanged: (v) => changeTextScale(custom: v, pct: widget.textScalePct),
      ),
      const SizedBox(height: 10),
      tile(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt('Aa', 20 * (currentPct / 100.0), weight: 7),
                      const SizedBox(height: 2),
                      txt(
                        '应用内的文字将以这个大小显示',
                        13 * (currentPct / 100.0),
                        color: muted,
                      ),
                    ],
                  ),
                ),
                badge('$currentPct%', blue),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                txt('A', 12, color: muted, weight: 6),
                Expanded(
                  child: Slider(
                    min: 85,
                    max: 125,
                    divisions: 8,
                    value: widget.textScalePct.clamp(85, 125).toDouble(),
                    onChanged: widget.textScaleCustom
                        ? (v) => changeTextScale(
                            custom: true,
                            pct: (v / 5).round() * 5,
                          )
                        : null,
                  ),
                ),
                txt('A', 19, color: muted, weight: 6),
              ],
            ),
          ],
        ),
      ),
    ];
  }
}
