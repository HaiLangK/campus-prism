import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' show NavigationDock;
import 'package:prism_ui/feedback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(bridge, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    PrismFeedback.enabled = true;
  });

  test('一万条待办的日期索引和原始筛选结果、顺序相同', () {
    final ref = DateTime(2026, 12, 31, 10);
    final tasks = sortTasks(
      List.generate(10000, (i) {
        final start = DateTime(
          ref.year,
          ref.month,
          ref.day + i % 91 - 45,
          i % 24,
        );
        return Task({
          'id': '$i',
          'active': true,
          'timed': i.isEven,
          'at': start.millisecondsSinceEpoch,
          'done': i % 5 == 1,
          if (i % 7 == 0)
            'endAt': start
                .add(const Duration(hours: 36))
                .millisecondsSinceEpoch,
        });
      }),
      now: ref,
    );
    final index = TaskDayIndex();
    final build = Stopwatch()..start();
    for (final task in tasks) {
      index.add(task, difference(task.at, ref), task.isOverdueAt(ref));
    }
    build.stop();
    expect(index.upcoming, tasks.where((t) => t.isUpcomingAt(ref)));
    expect(index.overdue, tasks.where((t) => t.isOverdueAt(ref)));
    final direct = Stopwatch()..start();
    final expected = [
      for (int i = -45; i <= 45; i++)
        tasks.where((t) => difference(t.at, ref) == i).toList(),
    ];
    direct.stop();
    final indexed = Stopwatch()..start();
    final results = [for (int i = -45; i <= 45; i++) index.day(i)];
    indexed.stop();
    expect(results, expected);
    expect(index.day(100), isEmpty);
    debugPrint(
      '10000 items, 91 days, microseconds: build=${build.elapsedMicroseconds}, scan=${direct.elapsedMicroseconds}, lookup=${indexed.elapsedMicroseconds}',
    );
  });

  testWidgets('触感关闭后静默，选择反馈限频，确认反馈独立', (t) async {
    final calls = <Object?>[];
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') calls.add(call.arguments);
      return null;
    });
    PrismFeedback.enabled = false;
    PrismFeedback.selectionClick();
    PrismFeedback.mediumImpact();
    expect(calls, isEmpty);
    PrismFeedback.enabled = true;
    PrismFeedback.selectionClick();
    PrismFeedback.selectionClick();
    PrismFeedback.mediumImpact();
    expect(calls, [
      'HapticFeedbackType.selectionClick',
      'HapticFeedbackType.mediumImpact',
    ]);
  });

  testWidgets('主题页切换减少动画与触觉反馈，重新加载保留偏好', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(360, 780);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    final state = <String, dynamic>{'items': [], 'quality': 0};
    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'settings')
        state.addAll(
          jsonDecode(call.arguments as String) as Map<String, dynamic>,
        );
      return jsonEncode(state);
    });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    for (final key in ['open_theme_page', 'reduce_motion', 'haptics']) {
      final f = find.byKey(ValueKey(key));
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }
    expect(state['reduceMotion'], true);
    expect(state['haptics'], false);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    expect(PrismFeedback.enabled, false);
    expect(MediaQuery.disableAnimationsOf(t.element(find.byType(Home))), true);
    await t.tap(find.byKey(const ValueKey('calendar_expand_btn')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('month_calendar_pager')), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
