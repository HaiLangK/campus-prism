import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/icons/icons.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  Map<String, dynamic> buildState({
    required bool dark,
    String target = '计算机学院通知群\n教务通知群',
    bool auto = false,
    bool remindEnabled = true,
    int remindMinutes = 30,
    int remindAllDayHour = 8,
    int remindAllDayMinute = 30,
    bool notificationsEnabled = true,
    Map<String, dynamic>? autoAi,
  }) => {
    'items': <Map<String, dynamic>>[],
    'dark': dark,
    'themeMode': dark ? 'dark' : 'light',
    'quality': 0,
    'target': target,
    'auto': auto,
    'connected': true,
    'remindEnabled': remindEnabled,
    'remindMinutes': remindMinutes,
    'remindAllDayHour': remindAllDayHour,
    'remindAllDayMinute': remindAllDayMinute,
    'preset': true,
    'shared': true,
    'widgetStyle': 'glass',
    'widgetTheme': 'system',
    'widgetOpacity': 88,
    'widgetAccent': 0xFF397BFF,
    'widgetPhoto': '',
    if (autoAi != null) 'autoAi': autoAi,
    'diagnostics': {
      'permissionGranted': true,
      'connected': true,
      'statusCode': 'CONNECTED',
      'statusLabel': '监听运行中',
      'notificationsEnabled': notificationsEnabled,
      'ignoringBattery': true,
      'isHyperOs': false,
      'pendingQueueCount': 0,
    },
  };

  for (final dark in [false, true]) {
    testWidgets('设置页简约无冗余小字、放大类别字体、加粗分割线、对齐与 $currentRelease 版本 (dark=$dark)', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 900);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      final state = buildState(dark: dark);
      messenger.setMockMethodCallHandler(
        bridge,
        (_) async => jsonEncode(state),
      );

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // All 3 semantic groups have enlarged bold primary-ink headers.
      const groupHeaders = ['通知与提炼', '待办提醒', '外观与数据'];
      final optionLabelStyle = t.widget<Text>(find.text('主题')).style!;
      for (final h in groupHeaders) {
        final headerFinder = find.text(h);
        expect(headerFinder, findsOneWidget);
        final headerText = t.widget<Text>(headerFinder);
        final cs = Theme.of(t.element(headerFinder)).colorScheme;
        expect(
          headerText.style?.fontSize,
          greaterThanOrEqualTo(17),
          reason: 'category header too small: $h',
        );
        expect(
          headerText.style!.fontSize!,
          greaterThan(optionLabelStyle.fontSize!),
          reason: 'category header should be larger than option label: $h',
        );
        expect(headerText.style?.fontWeight, FontWeight.w700);
        expect(headerText.style?.color, cs.onSurface);
        final sem = t.widget<Semantics>(
          find
              .ancestor(of: headerFinder, matching: find.byType(Semantics))
              .first,
        );
        expect(sem.properties.header, isTrue);
      }
      expect(find.byKey(const ValueKey('open_widgets_page')), findsOneWidget);
      expect(find.byKey(const ValueKey('open_theme_page')), findsOneWidget);

      // Redundant gray explanatory subtitles are removed.
      const removedSubtitles = [
        '尚未配置监听群名关键词',
        '计算机学院通知群 等 2 个关键词',
        '解析到明确日期时间后自动加入待办清单',
        '在任务截止或活动开始前发送本机通知',
        '首页壁纸、深浅外观与文字缩放',
        '配置桌面小组件样式、明暗与强调色',
        '导入旧版 JSON 或数据库备份文件',
        '共享 · 智谱 glm-4.7-flash · 仅手动提炼时发送正文',
      ];
      for (final text in removedSubtitles) {
        expect(find.text(text), findsNothing, reason: 'stale subtitle: $text');
      }

      // The current version appears only once, in the footer.
      expect(
        find.text('数据与附图仅存本机 · 校园待办 Prism $currentRelease'),
        findsOneWidget,
      );
      expect(find.textContaining('$currentRelease'), findsOneWidget);
      expect(find.textContaining('0.9.1'), findsNothing);
      expect(find.text('Prism $currentRelease'), findsNothing);

      final headerLeft = t.getTopLeft(find.text(groupHeaders.first)).dx;
      for (final heading in groupHeaders) {
        expect(t.getTopLeft(find.text(heading)).dx, closeTo(headerLeft, .5));
      }
      expect(find.text('状态与排查'), findsNothing);
      expect(find.text('系统通知权限'), findsNothing);
      expect(find.text('运行中'), findsOneWidget);
      expect(find.text('2 个'), findsOneWidget);
      expect(
        t.getTopLeft(find.text('AI 提炼')).dy,
        lessThan(t.getTopLeft(find.text('待办提醒')).dy),
      );
      // Aligned nav labels, switches and pickers.
      final baseLeft = t.getTopLeft(find.text('QQ 通知监听')).dx;
      const leftAlignedLabels = [
        '群名关键词',
        'QQ 通知监听',
        '自动加入待办',
        '启用提醒',
        '默认提前',
        '全天提醒时刻',
        '主题',
        '桌面小组件',
        'AI 提炼',
        '备份与恢复',
      ];
      for (final label in leftAlignedLabels) {
        final dx = t.getTopLeft(find.text(label)).dx;
        expect(
          dx,
          closeTo(baseLeft, 0.5),
          reason: 'left margin mismatch: $label',
        );
      }

      // Consistent right baseline across chevrons, picker icons, and Prism switches.
      final trailingFinders = <String, Finder>{
        'qq_chevron': find.descendant(
          of: find.byKey(const ValueKey('settings_qq_listener_row')),
          matching: find.byType(GlyphIcon),
        ),
        'auto_switch': find.descendant(
          of: find.byKey(const ValueKey('settings_auto_add_row')),
          matching: find.byType(Switch),
        ),
        'remind_switch': find.descendant(
          of: find.byKey(const ValueKey('settings_remind_enabled_row')),
          matching: find.byType(Switch),
        ),
        'lead_picker': find.descendant(
          of: find.byKey(const ValueKey('remind_lead_picker')),
          matching: find.byType(GlyphIcon),
        ),
        'allday_picker': find.descendant(
          of: find.byKey(const ValueKey('remind_allday_picker')),
          matching: find.byType(GlyphIcon),
        ),
        'theme_chevron': find.descendant(
          of: find.byKey(const ValueKey('open_theme_page')),
          matching: find.byType(GlyphIcon),
        ),
        'widgets_chevron': find.descendant(
          of: find.byKey(const ValueKey('open_widgets_page')),
          matching: find.byType(GlyphIcon),
        ),
        'ai_chevron': find.descendant(
          of: find.byKey(const ValueKey('settings_ai_row')),
          matching: find.byType(GlyphIcon),
        ),
        'import_chevron': find.descendant(
          of: find.byKey(const ValueKey('settings_import_row')),
          matching: find.byType(GlyphIcon),
        ),
      };
      final baseRight = t.getBottomRight(trailingFinders['qq_chevron']!).dx;
      for (final entry in trailingFinders.entries) {
        expect(entry.value, findsOneWidget, reason: 'missing ${entry.key}');
        final rx = t.getBottomRight(entry.value).dx;
        expect(
          rx,
          closeTo(baseRight, 0.5),
          reason: 'right baseline mismatch: ${entry.key}',
        );
      }

      // Option dividers are noticeably thickened and inset in dark/light mode.
      const optionDividerKeys = [
        ValueKey('settings_divider_通知与提炼_1'),
        ValueKey('settings_divider_待办提醒_1'),
        ValueKey('settings_divider_待办提醒_2'),
        ValueKey('settings_divider_外观与数据_1'),
        ValueKey('settings_divider_外观与数据_2'),
      ];
      for (final key in optionDividerKeys) {
        final dividerFinder = find.byKey(key);
        expect(dividerFinder, findsOneWidget, reason: 'missing divider: $key');
        expect(
          t.getSize(dividerFinder).height,
          closeTo(2.0, 0.1),
          reason: 'divider should be thickened: $key',
        );
        final container = t.widget<Container>(dividerFinder);
        expect(container.color, isNotNull, reason: 'missing color: $key');
        expect(container.color!.a, greaterThanOrEqualTo(0.45));
      }

      // Group breaks remain much larger than thickened sibling option dividers.
      final groupBreak =
          t.getTopLeft(find.text('待办提醒')).dy -
          t
              .getBottomLeft(
                find.byKey(const ValueKey('settings_group_listener')),
              )
              .dy;
      final siblingGap =
          t.getTopLeft(find.byKey(const ValueKey('open_widgets_page'))).dy -
          t.getBottomLeft(find.byKey(const ValueKey('open_theme_page'))).dy;
      expect(groupBreak, greaterThanOrEqualTo(24));
      expect(siblingGap, closeTo(2.0, 0.1));
      expect(groupBreak, greaterThan(siblingGap * 10));

      // Every settings row meets accessible tap target height (>= 52dp).
      const rowKeys = [
        ValueKey('settings_qq_listener_row'),
        ValueKey('settings_keywords_row'),
        ValueKey('settings_auto_add_row'),
        ValueKey('settings_remind_enabled_row'),
        ValueKey('remind_lead_picker'),
        ValueKey('remind_allday_picker'),
        ValueKey('open_theme_page'),
        ValueKey('open_widgets_page'),
        ValueKey('settings_ai_row'),
        ValueKey('settings_import_row'),
      ];
      for (final key in rowKeys) {
        final rect = t.getRect(find.byKey(key));
        expect(
          rect.height,
          greaterThanOrEqualTo(52),
          reason: 'row too short: $key',
        );
      }
    });

    testWidgets('320dp 与 140% 大字体无溢出、保留关键状态与交互正常 (dark=$dark)', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final patches = <Map<String, dynamic>>[];
      final state = buildState(
        dark: dark,
        notificationsEnabled: false,
        autoAi: {
          'mode': 'assist',
          'consent': true,
          'dailyLimit': 20,
          'usedToday': 4,
        },
      );
      (state['diagnostics'] as Map)['statusCode'] = 'DISCONNECTED';
      (state['diagnostics'] as Map)['statusLabel'] = '已授权但服务待重连';

      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'settings') {
          final patch = Map<String, dynamic>.from(
            jsonDecode(call.arguments as String) as Map,
          );
          patches.add(patch);
          state.addAll(patch);
        }
        return jsonEncode(state);
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Scroll through the entire settings view to verify zero overflow.
      final scrollable = find.byType(CustomScrollView).last;
      await t.drag(scrollable, const Offset(0, -450));
      await t.pumpAndSettle();
      await t.drag(scrollable, const Offset(0, -450));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Important dynamic states and version footer remain intact.
      expect(find.text('通知已关闭'), findsOneWidget);
      expect(find.text('自动 AI：智能辅助 · 今日 4/20 次'), findsOneWidget);
      expect(
        find.text('数据与附图仅存本机 · 校园待办 Prism $currentRelease'),
        findsOneWidget,
      );

      // Verify all rows remain strictly within 320dp viewport width.
      const rowKeys = [
        ValueKey('settings_qq_listener_row'),
        ValueKey('settings_keywords_row'),
        ValueKey('settings_auto_add_row'),
        ValueKey('settings_remind_enabled_row'),
        ValueKey('remind_lead_picker'),
        ValueKey('remind_allday_picker'),
        ValueKey('open_theme_page'),
        ValueKey('open_widgets_page'),
        ValueKey('settings_ai_row'),
        ValueKey('settings_import_row'),
      ];
      for (final key in rowKeys) {
        final rect = t.getRect(find.byKey(key));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320.0));
        expect(rect.height, greaterThanOrEqualTo(52.0));
      }

      // Scroll back up and verify Prism switch, reminder pickers, theme & widgets entries.
      final autoSwitch = find.descendant(
        of: find.byKey(const ValueKey('settings_auto_add_row')),
        matching: find.byType(Switch),
      );
      await t.ensureVisible(autoSwitch);
      await t.pumpAndSettle();
      await t.tap(autoSwitch);
      await t.pumpAndSettle();
      expect(patches.last['auto'], isTrue);

      final leadPicker = find.byKey(const ValueKey('remind_lead_picker'));
      await t.ensureVisible(leadPicker);
      await t.pumpAndSettle();
      await t.tap(find.descendant(of: leadPicker, matching: find.text('默认提前')));
      await t.pumpAndSettle();
      await t.tap(find.text('1 小时').last);
      await t.pumpAndSettle();
      expect(patches.last['remindMinutes'], 60);
      for (final (choice, minutes) in [('准时', 0), ('10 分钟', 10)]) {
        await t.tap(
          find.descendant(of: leadPicker, matching: find.text('默认提前')),
        );
        await t.pumpAndSettle();
        await t.tap(find.text(choice).last);
        await t.pumpAndSettle();
        expect(patches.last['remindMinutes'], minutes);
      }

      final widgetsEntry = find.byKey(const ValueKey('open_widgets_page'));
      await t.ensureVisible(widgetsEntry);
      await t.pumpAndSettle();
      await t.tap(widgetsEntry);
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('widget_theme_selector')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);

      await t.tap(find.byKey(const ValueKey('secondary_back')).last);
      await t.pumpAndSettle();

      final themeEntry = find.byKey(const ValueKey('open_theme_page'));
      await t.ensureVisible(themeEntry);
      await t.pumpAndSettle();
      await t.tap(themeEntry);
      await t.pumpAndSettle();
      expect(find.text('主题模式'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('首次使用分别提示授权和添加群名，关闭提醒后隐藏依赖项', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 900);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final state = buildState(
      dark: false,
      target: '',
      notificationsEnabled: false,
    );
    (state['diagnostics'] as Map).addAll(<String, Object>{
      'permissionGranted': false,
      'statusCode': 'NO_TARGET',
      'statusLabel': '未设置监听群',
    });
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'settings')
        state.addAll(
          Map<String, dynamic>.from(jsonDecode(call.arguments as String)),
        );
      return jsonEncode(state);
    });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    expect(find.text('未授权'), findsOneWidget);
    expect(find.text('去添加'), findsOneWidget);
    expect(find.text('通知已关闭'), findsOneWidget);
    await t.tap(find.text('启用提醒'));
    await t.pumpAndSettle();
    expect(state['remindEnabled'], false);
    for (final label in ['默认提前', '全天提醒时刻', '提醒自检']) {
      expect(find.text(label), findsNothing);
    }
    await t.tap(find.text('QQ 通知监听'));
    await t.pumpAndSettle();
    expect(find.text('监听总体状态'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('提醒自检保持打开时同步系统深浅色', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearPlatformBrightnessTestValue();
    });
    final state = buildState(dark: false)..['themeMode'] = 'system';
    messenger.setMockMethodCallHandler(bridge, (_) async => jsonEncode(state));
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('提醒自检'));
    await t.tap(find.text('提醒自检'));
    await t.pumpAndSettle();
    double luminance() =>
        t.widget<Text>(find.text('普通提醒').last).style!.color!.computeLuminance();
    expect(luminance(), lessThan(.4));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.pumpAndSettle();
    expect(luminance(), greaterThan(.5));
    t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await t.pumpAndSettle();
    expect(luminance(), lessThan(.4));
    expect(t.takeException(), isNull);
  });

  for (final blocked in [true, false]) {
    testWidgets('提醒自检入口、精确授权、测试和重排 blocked=$blocked', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final state = buildState(dark: blocked);
      final diag = state['diagnostics'] as Map;
      diag.addAll(<String, Object>{
        'exactConfigurable': true,
        'exactAlarmAllowed': false,
        'reminderChannel': !blocked,
        'reminderSilent': !blocked,
        'nextReminder': DateTime.now().millisecondsSinceEpoch + 120000,
        'xiaomiDevice': blocked,
        'recoveredAt': DateTime.now().millisecondsSinceEpoch,
        'recoveredCount': blocked ? 2 : 0,
        'probeMode': 'exact',
        'probeDue': DateTime.now().millisecondsSinceEpoch - 3000,
      });
      diag['probeResult'] = (diag['probeDue'] as int) + 63;
      final called = <String>[];
      messenger.setMockMethodCallHandler(bridge, (call) async {
        called.add(call.method);
        if (call.method == 'testReminder') {
          diag.remove('probeResult');
          diag['probeDue'] = DateTime.now().millisecondsSinceEpoch + 10000;
        }
        return jsonEncode(state);
      });
      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      Future<void> press(String text) async {
        final f = find.text(text).last;
        await Scrollable.ensureVisible(t.element(f), alignment: .4);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await press('提醒自检');
      expect(find.byKey(const ValueKey('page_reminders')), findsOneWidget);
      expect(
        find.textContaining('下次提醒'),
        blocked ? findsNothing : findsOneWidget,
      );
      expect(
        find.textContaining('最近补发'),
        blocked ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('后台自启动'),
        blocked ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('延迟 63 毫秒'), findsOneWidget);
      expect(find.textContaining('精确测试'), findsOneWidget);
      if (!blocked) expect(find.text('已静默'), findsOneWidget);
      await press('闹钟和提醒');
      expect(called, contains('openExactSettings'));
      await press('待办提醒渠道');
      expect(called, contains('openReminderChannel'));
      await press('10 秒后测试提醒');
      expect(called.contains('testReminder'), !blocked);
      if (!blocked) expect(find.text('等待测试提醒'), findsOneWidget);
      await press('重新安排提醒');
      expect(called, contains('repairReminders'));
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('保留重要授权撤销提示、单关键词状态文案与各设置入口动作', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 900);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final state = buildState(
      dark: false,
      target: '计算机学院通知群',
      autoAi: {
        'mode': 'off',
        'consent': false,
        'revoked': true,
        'revokedReason': 'AI 服务配置已变更，自动提炼已暂停，请重新确认授权',
        'dailyLimit': 20,
        'usedToday': 0,
      },
    );
    messenger.setMockMethodCallHandler(bridge, (_) async => jsonEncode(state));

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();

    // Long single keyword uses consistent concise button label without redundant subtitle.
    expect(find.text('1 个'), findsOneWidget);
    expect(find.text('计算机学院通知群'), findsNothing);

    // Critical auto-AI consent revocation notice stays visible on Settings page.
    expect(find.text('自动 AI 已因配置变更暂停，点击重新确认'), findsOneWidget);

    // AI access now lives in the first group.
    await t.ensureVisible(find.byKey(const ValueKey('settings_ai_row')));
    await t.pumpAndSettle();

    // AI settings sheet retains revocation banner and personal settings section header.
    await t.tap(find.text('AI 提炼').last);
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('auto_ai_revoked_banner')),
      findsOneWidget,
    );
    expect(find.text('个人接口与密钥'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sheet_close')).last);
    await t.pumpAndSettle();

    // Legacy import entry remains reachable.
    await t.drag(find.byType(CustomScrollView).last, const Offset(0, -340));
    await t.pumpAndSettle();
    await t.tap(find.text('备份与恢复').last);
    await t.pumpAndSettle();
    expect(find.text('备份与恢复'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
