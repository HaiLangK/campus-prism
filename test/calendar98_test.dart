import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

Task event(String name, DateTime begin, DateTime end) => Task({
  'id': name,
  'name': name,
  'active': true,
  'timed': true,
  'timeKind': 'event',
  'at': begin.millisecondsSinceEpoch,
  'endAt': end.millisecondsSinceEpoch,
});

void main() {
  test('跨年重叠活动仅在后续日期计入，过滤查询、已完成和已逾期活动', () {
    final index = TaskDayIndex();
    final a = event('冬令营', DateTime(2026, 12, 31), DateTime(2027, 1, 3, 10));
    final b = event('Workshop', DateTime(2027, 1, 1), DateTime(2027, 1, 2, 16));
    index.add(b, 1, false);
    expect(index.continuationCount(1), 0);
    index.add(a, 0, false);
    index.add(Task({...b.data, 'done': true}), 1, false);
    index.add(b, 1, true);
    expect(
      [for (int i = 0; i < 5; i++) index.continuationCount(i)],
      [0, 1, 2, 1, 0],
    );
    expect(index.continuations(2, ' WORK '), [b]);
    expect(index.day(0), [a]);
    expect(index.continuations(3, ''), [a]);
  });

  test('超长活动按日期区间查询，不生成每日副本', () {
    final index = TaskDayIndex();
    final task = event('长期', DateTime(2026), DateTime(9000));
    index.add(task, -1, false);
    expect(index.continuationCount(-1), 0);
    expect(index.continuations(1000000, ''), [task]);
    expect(index.continuationCount(3000000), 0);
  });

  testWidgets('选中下周日期反复展开收起，活动不重复且始终保留选中日', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final now = DateTime.now();
    final task = event(
      '夏令营',
      DateTime(now.year, now.month, now.day + 6),
      DateTime(now.year, now.month, now.day + 8, 18),
    );
    messenger.setMockMethodCallHandler(
      bridge,
      (_) async => jsonEncode({
        'quality': 0,
        'items': [task.data],
      }),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(bridge, null));
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('week_next_btn')));
    await t.pumpAndSettle();
    for (int i = 0; i < 4; i++) {
      await t.tap(find.byKey(const ValueKey('calendar_expand_btn')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('cal_day_7')), findsOneWidget);
      expect(find.text('夏令营'), findsOneWidget);
      expect(find.text('跨天活动 · 1 项'), findsOneWidget);
      expect(find.text('这一天还没有待办'), findsNothing);
    }
  });
}
