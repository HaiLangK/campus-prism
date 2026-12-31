import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('教学周跨年、开学前、首尾周、单双周和周内排序', () {
    Data lesson(int d, int p, String at) => {
      'weekday': d,
      'from': at,
      'first': 1,
      'last': 3,
      'parity': p,
    };
    final t = <String, dynamic>{
      'start': '2026-12-28',
      'weeks': 3,
      'courses': [
        lesson(7, 0, '09:00'),
        lesson(1, 1, '11:00'),
        lesson(1, 2, '08:30'),
        lesson(1, 0, '08:00'),
      ],
    };
    expect(teachingWeek(t, DateTime(2026, 12, 27)), 0);
    expect(teachingWeek(t, DateTime(2027, 1, 3)), 1);
    expect(teachingWeek(t, DateTime(2027, 1, 4)), 2);
    expect(lessonsFor(t, 0), isEmpty);
    expect(lessonsFor(t, 1).map((c) => c['from']), ['08:00', '11:00', '09:00']);
    expect(lessonsFor(t, 2, 1).map((c) => c['from']), ['08:00', '08:30']);
    expect(lessonsFor(t, 3, 7), hasLength(1));
    expect(lessonsFor(t, 4), isEmpty);
  });
  test('考试倒计时过滤历史、已完成和未确认项，保留进行中及全天考试', () {
    final now = DateTime(2027, 1, 5, 8, 30);
    Task exam(
      int h, {
      bool done = false,
      bool active = true,
      bool timed = true,
      int? end,
    }) => Task({
      'tag': '课程考试',
      'at': DateTime(2027, 1, 5, h).millisecondsSinceEpoch,
      'timed': timed,
      'done': done,
      'active': active,
      if (end != null)
        'endAt': DateTime(2027, 1, 5, end).millisecondsSinceEpoch,
    });
    final list = upcomingExams([
      exam(10, done: true),
      exam(7),
      exam(9, active: false),
      exam(33),
      exam(8, end: 10),
      exam(9),
      exam(0, timed: false),
    ], now);
    expect(list.map((t) => examDistance(t, now)), [
      '今天',
      '进行中',
      '还有 30 分钟',
      '还有 1 天',
    ]);
  });
  testWidgets('窄屏学期和课程增删、切周和添加考试入口', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(330, 720);
    t.platformDispatcher.textScaleFactorTestValue = 1.2;
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() {
      m.setMockMethodCallHandler(bridge, null);
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    final state = <String, dynamic>{
      'items': [],
      'terms': [],
      'quality': 0,
      'guideSeen': true,
    };
    m.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'study')
        state['terms'] = jsonDecode(call.arguments as String)['terms'];
      return jsonEncode(state);
    });
    Future<void> tap(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    await tap('课表');
    await tap('新建学期');
    await t.enterText(find.byKey(const ValueKey('name')), '春季学期');
    await tap('保存学期');
    expect(state['terms'], hasLength(1));
    await tap('添加课程');
    await t.enterText(find.byKey(const ValueKey('name')), '理论力学');
    await tap('单周');
    await tap('保存课程');
    expect(find.text('理论力学'), findsOneWidget);
    await tap('下周');
    expect(find.text('理论力学'), findsNothing);
    await tap('全部课程（1）');
    await tap('理论力学');
    await tap('删除课程');
    await tap('确认删除课程');
    expect(state['terms'][0]['courses'], isEmpty);
    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();
    await tap('添加考试');
    expect(find.text('课程考试'), findsWidgets);
  });
}
