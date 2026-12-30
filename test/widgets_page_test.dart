import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  Map<String, dynamic> buildState({
    bool dark = false,
    bool isHyperOs = false,
    String widgetStyle = widgetDefaultStyle,
    int widgetOpacity = widgetDefaultOpacity,
    String widgetTheme = widgetDefaultTheme,
    int widgetAccent = widgetDefaultAccent,
    String widgetPhoto = widgetDefaultPhoto,
    String? widgetAction,
    String? openTaskId,
    List<Map<String, dynamic>>? items,
  }) => {
    'items': items ?? <Map<String, dynamic>>[],
    'dark': dark,
    'themeMode': dark ? 'dark' : 'light',
    'quality': 0,
    'target': '计算机学院通知群',
    'auto': false,
    'connected': true,
    'widgetStyle': widgetStyle,
    'widgetOpacity': widgetOpacity,
    'widgetTheme': widgetTheme,
    'widgetAccent': widgetAccent,
    'widgetPhoto': widgetPhoto,
    'diagnostics': {
      'permissionGranted': true,
      'connected': true,
      'statusCode': 'CONNECTED',
      'statusLabel': '监听运行中',
      'notificationsEnabled': true,
      'ignoringBattery': true,
      'isHyperOs': isHyperOs,
      'pendingQueueCount': 0,
    },
    if (widgetAction != null) 'widgetAction': widgetAction,
    if (openTaskId != null) 'openTaskId': openTaskId,
  };

  Future<void> tapFinder(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  Future<void> triggerNativeChanged(WidgetTester t) async {
    final encoded = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('changed'),
    );
    await messenger.handlePlatformMessage(bridge.name, encoded, (_) {});
    await t.pumpAndSettle();
  }

  group('桌面小组件设置归一化工具', () {
    test('样式、明暗、不透明度与强调色（含 Kotlin 有符号 32 位 ARGB）归一化准确', () {
      expect(normalizeWidgetStyle(null), 'glass');
      expect(normalizeWidgetStyle('unknown'), 'glass');
      expect(normalizeWidgetStyle('solid'), 'solid');
      expect(normalizeWidgetStyle('clear'), 'clear');
      expect(normalizeWidgetStyle('photo'), 'photo');

      expect(widgetStyleLabel('glass'), '玻璃');
      expect(widgetStyleLabel('solid'), '纯色');
      expect(widgetStyleLabel('clear'), '透明');
      expect(widgetStyleLabel('photo'), '图片');

      expect(normalizeWidgetTheme(null), 'system');
      expect(normalizeWidgetTheme('light'), 'light');
      expect(normalizeWidgetTheme('dark'), 'dark');
      expect(widgetThemeLabel('system'), '跟随系统');
      expect(widgetThemeLabel('light'), '浅色');
      expect(widgetThemeLabel('dark'), '深色');

      expect(normalizeWidgetOpacity(null), 88);
      expect(normalizeWidgetOpacity(-20), 0);
      expect(normalizeWidgetOpacity(150), 100);
      expect(normalizeWidgetOpacity(64.4), 64);

      // 0xFF397BFF as signed 32-bit Kotlin Int is -13009921
      expect(normalizeWidgetAccent(-13009921), 0xFF397BFF);
      expect(normalizeWidgetAccent(0xFF008869), 0xFF008869);
      expect(normalizeWidgetAccent(0), widgetDefaultAccent);
      expect(normalizeWidgetAccent(null), widgetDefaultAccent);
    });
  });

  testWidgets('设置入口、$currentRelease 版本标识、动态尺寸与外观编辑、选图及恢复默认', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final state = buildState();
    final settingsPatches = <Map<String, dynamic>>[];
    int stateCalls = 0;
    int pickPhotoCalls = 0;

    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'state') {
        stateCalls++;
        return jsonEncode(state);
      }
      if (call.method == 'settings') {
        final patch = Map<String, dynamic>.from(
          jsonDecode(call.arguments as String) as Map,
        );
        settingsPatches.add(patch);
        state.addAll(patch);
        return jsonEncode(state);
      }
      if (call.method == 'pickWidgetPhoto') {
        pickPhotoCalls++;
        state['widgetPhoto'] =
            '/data/user/0/com.campus.campus_prism/files/widget_bg.jpg';
        return jsonEncode({'picked': true});
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // 切到设置页，校验可见版本与「桌面小组件」入口
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    expect(find.text('Prism $currentRelease'), findsNothing);
    expect(find.text('数据与附图仅存本机 · 校园待办 Prism $currentRelease'), findsOneWidget);
    expect(find.text('桌面小组件'), findsOneWidget);
    expect(find.text('玻璃'), findsOneWidget);

    // 进入二级页「桌面小组件」
    await tapFinder(t, find.text('桌面小组件').first);
    expect(find.byKey(const ValueKey('page_widgets')), findsOneWidget);
    expect(find.byKey(const ValueKey('widget_preview_small')), findsOneWidget);
    expect(find.text('2×2 今日概览'), findsOneWidget);
    expect(find.text('软件工程实验答辩'), findsOneWidget);
    expect(find.text('添加 2×2 今日概览 到桌面'), findsOneWidget);

    // 切换尺寸预览：4×2 近期待办
    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_size_selector')),
        matching: find.text('4×2 待办'),
      ),
    );
    expect(find.byKey(const ValueKey('widget_preview_wide')), findsOneWidget);
    expect(find.text('4×2 近期待办'), findsOneWidget);
    expect(find.text('提交国家奖学金材料'), findsOneWidget);
    expect(find.text('添加 4×2 近期待办 到桌面'), findsOneWidget);

    // 切换尺寸预览：4×4 校园日程
    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_size_selector')),
        matching: find.text('4×4 日程'),
      ),
    );
    expect(find.byKey(const ValueKey('widget_preview_large')), findsOneWidget);
    expect(find.text('4×4 校园日程'), findsOneWidget);
    expect(find.text('概率论随堂测验 · 教一 201'), findsOneWidget);
    expect(find.text('添加 4×4 校园日程 到桌面'), findsOneWidget);

    // 切换样式：纯色 -> 透明
    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_style_selector')),
        matching: find.text('纯色'),
      ),
    );
    expect(settingsPatches.last, {'widgetStyle': 'solid'});

    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_style_selector')),
        matching: find.text('透明'),
      ),
    );
    expect(settingsPatches.last, {'widgetStyle': 'clear'});

    // 调整不透明度（点击滑块中点 -> 50%）
    final opacitySlider = find.byKey(const ValueKey('widget_opacity_slider'));
    await tapFinder(t, opacitySlider);
    expect(settingsPatches.last, {'widgetOpacity': 50});
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('widget_opacity_value')),
        matching: find.text('50%'),
      ),
      findsOneWidget,
    );

    // 切换小组件明暗：深色
    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_theme_selector')),
        matching: find.text('深色'),
      ),
    );
    expect(settingsPatches.last, {'widgetTheme': 'dark'});

    // 切换强调色
    await tapFinder(t, find.byKey(const ValueKey('widget_accent_ff008869')));
    expect(settingsPatches.last, {'widgetAccent': 0xFF008869});

    // 选择图片：触发 pickWidgetPhoto -> reload() -> 自动保存为 photo 样式
    final stateCallsBeforePick = stateCalls;
    await tapFinder(t, find.byKey(const ValueKey('widget_pick_photo_btn')));
    expect(pickPhotoCalls, 1);
    expect(stateCalls, greaterThan(stateCallsBeforePick));
    expect(settingsPatches.last, {'widgetStyle': 'photo'});
    expect(find.text('更换图片'), findsOneWidget);
    expect(find.text('移除图片'), findsOneWidget);

    // 恢复默认外观：一次性重置全部 5 个扁平键
    await tapFinder(
      t,
      find.byKey(const ValueKey('widget_restore_defaults_btn')),
    );
    expect(settingsPatches.last, {
      'widgetStyle': 'glass',
      'widgetOpacity': 88,
      'widgetTheme': 'system',
      'widgetAccent': 0xFF397BFF,
      'widgetPhoto': '',
    });
    expect(find.text('已恢复桌面小组件默认外观'), findsOneWidget);

    // 返回设置页
    await t.tap(find.byKey(const ValueKey('secondary_back')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('page_widgets')), findsNothing);
    expect(find.text('Prism $currentRelease'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('添加至桌面成功与不支持时的 HyperOS 安卓小部件降级指引', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final state = buildState(isHyperOs: true);
    final pinArgs = <String>[];
    bool pinSupported = true;

    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'pinWidget') {
        pinArgs.add(call.arguments as String);
        return jsonEncode({'requested': pinSupported});
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await tapFinder(t, find.text('桌面小组件').first);

    // 确认常驻 HyperOS 指引可见
    expect(find.text('小米 / HyperOS 手动添加指引'), findsOneWidget);
    expect(find.textContaining('安卓小部件'), findsOneWidget);

    // 切换到 wide 并成功请求固定
    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_size_selector')),
        matching: find.text('4×2 待办'),
      ),
    );
    await tapFinder(t, find.byKey(const ValueKey('widget_pin_button')));
    expect(pinArgs, ['wide']);
    expect(
      find.byKey(const ValueKey('widget_pin_fallback_banner')),
      findsNothing,
    );
    expect(find.textContaining('已向桌面请求添加「4×2 近期待办」'), findsOneWidget);

    // 切换到 large 并模拟 HyperOS 桌面不支持一键固定
    pinSupported = false;
    await tapFinder(
      t,
      find.descendant(
        of: find.byKey(const ValueKey('widget_size_selector')),
        matching: find.text('4×4 日程'),
      ),
    );
    await tapFinder(t, find.byKey(const ValueKey('widget_pin_button')));
    expect(pinArgs, ['wide', 'large']);
    expect(
      find.byKey(const ValueKey('widget_pin_fallback_banner')),
      findsOneWidget,
    );
    expect(find.text('系统桌面未响应一键添加'), findsOneWidget);
    expect(find.textContaining('安卓小部件'), findsAtLeastNWidgets(2));
    expect(t.takeException(), isNull);
  });

  group('widgetAction 冷启动与热启动动作集成（保持 openTaskId 不变）', () {
    testWidgets('冷启动 widgetAction=add 打开新建待办表单', (t) async {
      bool consumed = false;
      messenger.setMockMethodCallHandler(bridge, (call) async {
        final action = consumed ? null : 'add';
        consumed = true;
        return jsonEncode(buildState(widgetAction: action));
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('sheet_new')), findsOneWidget);
      expect(find.text('保存待办'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('冷启动 widgetAction=settings 直接进入桌面小组件页且返回至设置', (t) async {
      bool consumed = false;
      messenger.setMockMethodCallHandler(bridge, (call) async {
        final action = consumed ? null : 'settings';
        consumed = true;
        return jsonEncode(buildState(widgetAction: action));
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      expect(find.byKey(const ValueKey('page_widgets')), findsOneWidget);
      expect(find.text('桌面小组件'), findsOneWidget);

      await t.tap(find.byKey(const ValueKey('secondary_back')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('page_widgets')), findsNothing);
      expect(
        t.widget<NavigationDock>(find.byType(NavigationDock)).selectedIndex,
        2,
      );
      expect(t.takeException(), isNull);
    });

    testWidgets('热启动顺序响应 home / settings / add 且保留 openTaskId 原有行为', (t) async {
      final now = DateTime.now().millisecondsSinceEpoch;
      final taskItem = <String, dynamic>{
        'id': 'task-42',
        'name': '热启动直达任务',
        'at': now,
        'timed': false,
        'active': true,
        'done': false,
        'tag': '事务通知',
      };
      String? pendingAction;
      String? pendingOpenId;

      messenger.setMockMethodCallHandler(bridge, (call) async {
        final action = pendingAction;
        final openId = pendingOpenId;
        pendingAction = null;
        pendingOpenId = null;
        return jsonEncode(
          buildState(
            items: [taskItem],
            widgetAction: action,
            openTaskId: openId,
          ),
        );
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      // 先切到通知箱（tab 1）
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
      await t.pumpAndSettle();
      expect(
        t.widget<NavigationDock>(find.byType(NavigationDock)).selectedIndex,
        1,
      );

      // 热启动 home -> 回到首页（tab 0）
      pendingAction = 'home';
      await triggerNativeChanged(t);
      expect(
        t.widget<NavigationDock>(find.byType(NavigationDock)).selectedIndex,
        0,
      );

      // 热启动 settings -> 打开桌面小组件页
      pendingAction = 'settings';
      await triggerNativeChanged(t);
      expect(find.byKey(const ValueKey('page_widgets')), findsOneWidget);

      // 热启动 add（从二级页触发）-> 收起小组件页并弹出新建待办
      pendingAction = 'add';
      await triggerNativeChanged(t);
      expect(find.byKey(const ValueKey('page_widgets')), findsNothing);
      expect(find.byKey(const ValueKey('sheet_new')), findsOneWidget);
      expect(find.text('保存待办'), findsOneWidget);

      // 关闭新建表单后验证 openTaskId 仍直达任务详情
      await t.tap(find.byKey(const ValueKey('sheet_close')).last);
      await t.pumpAndSettle();
      pendingOpenId = 'task-42';
      await triggerNativeChanged(t);
      expect(find.byKey(const ValueKey('page_detail')), findsOneWidget);
      expect(find.text('热启动直达任务'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  });

  for (final dark in [false, true]) {
    testWidgets('320dp 小屏 + 1.4x 大字号在浅/深色模式下无溢出 (dark=$dark)', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final state = buildState(dark: dark, widgetStyle: 'photo');
      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'settings') {
          state.addAll(
            Map<String, dynamic>.from(
              jsonDecode(call.arguments as String) as Map,
            ),
          );
        }
        return jsonEncode(state);
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      await tapFinder(t, find.text('桌面小组件').first);

      for (final sizeLabel in const ['2×2 概览', '4×2 待办', '4×4 日程']) {
        await tapFinder(
          t,
          find.descendant(
            of: find.byKey(const ValueKey('widget_size_selector')),
            matching: find.text(sizeLabel),
          ),
        );
        expect(t.takeException(), isNull);
      }

      await t.drag(
        find.byKey(const ValueKey('page_widgets')),
        const Offset(0, -400),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
