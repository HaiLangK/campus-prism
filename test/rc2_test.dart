import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' show NavigationDock;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));
  testWidgets('首次读取失败可以原地重试，成功前不开放编辑操作', (t) async {
    var calls = 0;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (++calls == 1) return null;
      return jsonEncode({'quality': 0, 'items': []});
    });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    expect(find.text('暂时无法读取日程'), findsOneWidget);
    expect(find.byType(NavigationDock), findsNothing);
    await t.tap(find.text('重新读取'));
    await t.pumpAndSettle();
    expect(calls, 2);
    expect(find.byType(NavigationDock), findsOneWidget);
    expect(find.text('重新读取'), findsNothing);
  });
  testWidgets('窄屏放大字号下切换周月、切到通知箱时关闭原搜索', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 800);
    t.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    messenger.setMockMethodCallHandler(
      bridge,
      (_) async => jsonEncode({'quality': 0, 'items': []}),
    );
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    for (final key in [
      'week_next_btn',
      'calendar_expand_btn',
      'calendar_expand_btn',
      'week_prev_btn',
    ]) {
      final control = find.byKey(ValueKey(key));
      expect(t.getSize(control).height, greaterThanOrEqualTo(40));
      await t.tap(control);
      await t.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('cal_day_0')), findsOneWidget);
    await t.tap(find.bySemanticsLabel('搜索'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('search_input')), '期末');
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_input')), findsNothing);
    expect(find.text('暂无通知'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('搜索后新增早于2007年的日程，保存后清除旧筛选并定位选择周', (t) async {
    Map? saved;
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'save') saved = jsonDecode(call.arguments as String);
      return jsonEncode({
        'quality': 0,
        'items': [?saved],
      });
    });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    await t.tap(find.bySemanticsLabel('搜索'));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('search_input')), '期末');
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('home_add_button')));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('name')), '2001年5月1日 参观记录');
    await t.pumpAndSettle();
    await t.tap(find.text('应用识别结果'));
    await t.pumpAndSettle();
    await t.tap(find.text('保存待办'));
    await t.pumpAndSettle();
    expect(saved!['name'], '参观记录');
    expect(find.byKey(const ValueKey('search_input')), findsNothing);
    final d = difference(DateTime(2001, 5, 1), DateTime.now());
    expect(find.byKey(ValueKey('cal_day_$d')), findsOneWidget);
    expect(find.text('2001年5月'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
