import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(bridge, null);
  });

  DateTime safeImminentToday(DateTime now, {int minutes = 20}) {
    final candidate = now.add(Duration(minutes: minutes));
    if (difference(candidate, now) == 0) return candidate;
    return DateTime(now.year, now.month, now.day, 23, 59, 59);
  }

  group('v0.9.3 首页逻辑：月历、即将开始、下一项摘要、当前时间线、任务元数据', () {
    test('月历索引与周一对齐网格覆盖 4/5/6 行及跨年闰月', () {
      final ref = DateTime(2026, 12, 28); // Monday
      expect(monthIndexForDate(DateTime(2026, 12, 1), ref), 0);
      expect(monthIndexForDate(DateTime(2027, 1, 15), ref), 1);
      expect(monthIndexForDate(DateTime(2026, 11, 20), ref), -1);
      expect(monthStartForIndex(1, ref), DateTime(2027, 1, 1));
      expect(monthStartForIndex(-1, ref), DateTime(2026, 11, 1));

      // 2026-12: starts Tue -> 35 cells (5 rows), 31 in-month days
      final dec2026 = buildMonthGrid(0, ref);
      expect(dec2026.length, 35);
      expect(dec2026.first.date.weekday, DateTime.monday);
      expect(dec2026.last.date.weekday, DateTime.sunday);
      expect(dec2026.where((c) => c.inMonth).length, 31);

      // 2027-02: starts Mon, non-leap -> 28 cells (4 rows), 28 in-month days
      final feb2027 = buildMonthGrid(2, ref);
      expect(feb2027.length, 28);
      expect(feb2027.every((c) => c.inMonth), isTrue);

      // 2027-05: starts Sat -> 42 cells (6 rows), 31 in-month days
      final may2027 = buildMonthGrid(5, ref);
      expect(may2027.length, 42);
      expect(may2027.first.date.weekday, DateTime.monday);
      expect(may2027.last.date.weekday, DateTime.sunday);
      expect(may2027.where((c) => c.inMonth).length, 31);

      // Contiguous offsets
      for (var i = 1; i < may2027.length; i++) {
        expect(may2027[i].dayOffset, may2027[i - 1].dayOffset + 1);
      }

      // Leap year Feb 2028 -> 29 in-month days
      final feb2028 = buildMonthGrid(14, ref);
      expect(feb2028.where((c) => c.inMonth).length, 29);
    });

    test('即将开始判定与今日下一项摘要准确', () {
      final now = DateTime(2026, 12, 28, 10, 0);
      Task mk(
        String id,
        String name,
        DateTime at, {
        bool timed = true,
        bool done = false,
        bool active = true,
      }) => Task({
        'id': id,
        'name': name,
        'at': at.millisecondsSinceEpoch,
        'timed': timed,
        'done': done,
        'active': active,
      });

      final past = mk('p1', '已过点名', DateTime(2026, 12, 28, 9, 30));
      final imm0 = mk('i0', '准点开始', DateTime(2026, 12, 28, 10, 0));
      final imm25 = mk('i1', '电路实验', DateTime(2026, 12, 28, 10, 25));
      final imm60 = mk('i2', '整点答疑', DateTime(2026, 12, 28, 11, 0));
      final later = mk('l1', '下午班会', DateTime(2026, 12, 28, 14, 30));
      final doneImm = mk(
        'd1',
        '已完成打卡',
        DateTime(2026, 12, 28, 10, 15),
        done: true,
      );
      final allDay = mk('a1', '全天提交材料', DateTime(2026, 12, 28), timed: false);
      final tomorrow = mk('t1', '明日讲座', DateTime(2026, 12, 29, 10, 10));

      expect(isImminentTask(past, now), isFalse);
      expect(isImminentTask(imm0, now), isTrue);
      expect(isImminentTask(imm25, now), isTrue);
      expect(isImminentTask(imm60, now), isTrue);
      expect(isImminentTask(later, now), isFalse);
      expect(isImminentTask(doneImm, now), isFalse);
      expect(isImminentTask(allDay, now), isFalse);
      expect(isImminentTask(tomorrow, now), isFalse);

      // Prefers earliest timed upcoming over later timed & all-day
      final next = nextUpcomingTodayTask([
        past,
        later,
        doneImm,
        allDay,
        imm25,
        tomorrow,
      ], now);
      expect(next?.id, 'i1');
      expect(nextUpcomingTodaySummary(next!, now), '即将 · 10:25 电路实验 · 25分钟后');

      // Later timed task (non-imminent)
      final nextLater = nextUpcomingTodayTask([past, later, allDay], now);
      expect(nextLater?.id, 'l1');
      expect(
        nextUpcomingTodaySummary(nextLater!, now),
        '下一项 · 14:30 下午班会 · 4小时30分后',
      );

      // Falls back to all-day when no timed upcoming remains
      final nextAllDay = nextUpcomingTodayTask([past, doneImm, allDay], now);
      expect(nextAllDay?.id, 'a1');
      expect(nextUpcomingTodaySummary(nextAllDay!, now), '下一项 · 全天 全天提交材料');

      // Returns null if none upcoming today
      expect(nextUpcomingTodayTask([past, doneImm, tomorrow], now), isNull);

      expect(formatRelativeCountdown(now, now), '现在');
      expect(
        formatRelativeCountdown(now.add(const Duration(seconds: 40)), now),
        '1分钟后',
      );
      expect(
        formatRelativeCountdown(now.add(const Duration(minutes: 60)), now),
        '1小时后',
      );
      expect(
        formatRelativeCountdown(now.add(const Duration(minutes: 95)), now),
        '1小时35分后',
      );
    });

    test('当前时间线锚点覆盖桶内、跨空桶、全天与空列表', () {
      Task mk(String id, DateTime at, {bool timed = true, bool done = false}) =>
          Task({
            'id': id,
            'name': id,
            'at': at.millisecondsSinceEpoch,
            'timed': timed,
            'done': done,
            'active': true,
          });

      final nowMorning = DateTime(2026, 12, 28, 10, 0);
      expect(resolveCurrentTimePlacement([], nowMorning), isNull);

      // Between past and upcoming inside morning
      final mPast = mk('m_past', DateTime(2026, 12, 28, 9, 0));
      final mNext = mk('m_next', DateTime(2026, 12, 28, 11, 0));
      final p1 = resolveCurrentTimePlacement([mPast, mNext], nowMorning);
      expect(p1?.kind, CurrentTimeAnchorKind.beforeTask);
      expect(p1?.taskId, 'm_next');

      // Only past unfinished in morning -> afterTask
      final p2 = resolveCurrentTimePlacement([mPast], nowMorning);
      expect(p2?.kind, CurrentTimeAnchorKind.afterTask);
      expect(p2?.taskId, 'm_past');

      // Afternoon empty, evening exists -> beforeHeader(evening)
      final nowAfternoon = DateTime(2026, 12, 28, 14, 0);
      final e1 = mk('e1', DateTime(2026, 12, 28, 19, 30));
      final p3 = resolveCurrentTimePlacement([mPast, e1], nowAfternoon);
      expect(p3?.kind, CurrentTimeAnchorKind.beforeHeader);
      expect(p3?.bucket, TimeBucket.evening);

      // Afternoon empty, only allDay exists -> beforeHeader(allDay)
      final d1 = mk('d1', DateTime(2026, 12, 28), timed: false);
      final p4 = resolveCurrentTimePlacement([mPast, d1], nowAfternoon);
      expect(p4?.kind, CurrentTimeAnchorKind.beforeHeader);
      expect(p4?.bucket, TimeBucket.allDay);

      // Only earlier timed task -> afterTask
      final p5 = resolveCurrentTimePlacement([mPast], nowAfternoon);
      expect(p5?.kind, CurrentTimeAnchorKind.afterTask);
      expect(p5?.taskId, 'm_past');

      // Only allDay -> beforeHeader(allDay)
      final p6 = resolveCurrentTimePlacement([d1], nowAfternoon);
      expect(p6?.kind, CurrentTimeAnchorKind.beforeHeader);
      expect(p6?.bucket, TimeBucket.allDay);
    });

    test('可选元数据 repeat / subtasks / tagColor / tagIcon 容错解析', () {
      expect(repeatRuleLabel('daily'), '每天');
      expect(repeatRuleLabel('WEEKLY'), '每周');
      expect(repeatRuleLabel(' monthly '), '每月');
      expect(repeatRuleLabel('custom'), '自定义重复');
      expect(repeatRuleLabel('yearly'), isNull);
      expect(repeatRuleLabel(null), isNull);
      expect(repeatRuleLabel(123), isNull);

      final rich = Task({
        'id': 'r1',
        'name': '带元数据任务',
        'at': DateTime(2026, 12, 28, 10, 0).millisecondsSinceEpoch,
        'active': true,
        'repeat': 'weekly',
        'subtasks': [
          {'title': '整理提纲', 'done': true},
          {'title': '提交终稿', 'done': false},
          {'title': '   ', 'done': false},
          'bad-entry',
        ],
        'tagColor': 0xFFE91E63,
        'tagIcon': ' 🧪 ',
      });
      final meta = parseTaskRowMeta(rich);
      expect(meta.hasMetadata, isTrue);
      expect(meta.repeat, 'weekly');
      expect(meta.repeatLabel, '每周');
      expect(meta.subtasksTotal, 2);
      expect(meta.subtasksDone, 1);
      expect(meta.nextPendingSubtask?.title, '提交终稿');
      expect(meta.tagColor, 0xFFE91E63);
      expect(meta.tagIcon, '🧪');

      final plain = Task({
        'id': 'p1',
        'name': '普通任务',
        'at': DateTime(2026, 12, 28, 10, 0).millisecondsSinceEpoch,
        'active': true,
        'repeat': '',
        'subtasks': 'not-a-list',
        'tagColor': 'not-an-int',
        'tagIcon': '   ',
      });
      final plainMeta = parseTaskRowMeta(plain);
      expect(plainMeta.hasMetadata, isFalse);
      expect(plainMeta.repeatLabel, isNull);
      expect(plainMeta.subtasks, isEmpty);
      expect(plainMeta.tagColor, isNull);
      expect(plainMeta.tagIcon, isNull);
    });
  });

  testWidgets('真实动画进度环与今日下一项摘要展示及点击跳转详情', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final immAt = safeImminentToday(now, minutes: 20);
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'done1',
          'name': '已完成晨检',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': true,
          'tag': '事务通知',
        },
        {
          'id': 'imm1',
          'name': '软件工程小测',
          'at': immAt.millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': false,
          'place': '教三-201',
          'tag': '课程考试',
        },
        {
          'id': 'all1',
          'name': '提交实验周报',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '事务通知',
        },
      ],
      'dark': false,
      'quality': 0,
      'target': '测试学院',
      'auto': false,
      'connected': true,
    };
    messenger.setMockMethodCallHandler(bridge, (_) async => jsonEncode(state));

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // 真实进度环（CustomPaint + 33%）
    final ring = find.byKey(const ValueKey('home_progress_ring'));
    expect(ring, findsOneWidget);
    expect(
      find.descendant(of: ring, matching: find.byType(CustomPaint)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: ring, matching: find.text('33%')),
      findsOneWidget,
    );

    // 下一项摘要且不破坏列表精确匹配
    final upcoming = find.byKey(const ValueKey('home_next_upcoming'));
    expect(upcoming, findsOneWidget);
    expect(
      find.descendant(of: upcoming, matching: find.textContaining('软件工程小测')),
      findsOneWidget,
    );
    expect(find.text('软件工程小测'), findsOneWidget);

    // 点击摘要直接打开该待办详情
    await t.tap(upcoming);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('home_progress_ring')), findsNothing);
    expect(find.textContaining(' ·  教三-201'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('周历展开月历（按钮与下拉）、月历翻页、选日密度与一键回今天', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final nextMonthDate = DateTime(now.year, now.month + 1, 15);
    final nextMonthOffset = difference(nextMonthDate, now);
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'today1',
          'name': '今日固定日程',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '事务通知',
        },
        for (int i = 1; i <= 3; i++)
          {
            'id': 'nm_$i',
            'name': '下月十五日程$i',
            'at': nextMonthDate.millisecondsSinceEpoch,
            'timed': false,
            'active': true,
            'done': false,
            'tag': '活动竞赛',
          },
      ],
      'dark': false,
      'quality': 0,
      'target': '',
      'auto': false,
      'connected': false,
    };
    messenger.setMockMethodCallHandler(bridge, (_) async => jsonEncode(state));

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('week_calendar_pager')), findsOneWidget);
    expect(find.byKey(const ValueKey('month_calendar_pager')), findsNothing);

    // 点击展开按钮展开月历
    await t.tap(find.byKey(const ValueKey('calendar_expand_btn')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('month_calendar_pager')), findsOneWidget);
    expect(find.byKey(const ValueKey('week_calendar_pager')), findsNothing);

    // 左滑月历翻到下个月，校验月份标题变化并点选 15 日
    await t.drag(
      find.byKey(const ValueKey('month_calendar_pager')),
      const Offset(-280, 0),
    );
    await t.pumpAndSettle();
    final expectedMonthText = nextMonthDate.year == now.year
        ? '${nextMonthDate.month}月'
        : '${nextMonthDate.year}年${nextMonthDate.month}月';
    expect(find.text(expectedMonthText), findsOneWidget);

    await t.tap(find.byKey(ValueKey('cal_day_$nextMonthOffset')));
    await t.pumpAndSettle();
    expect(find.text('下月十五日程1'), findsOneWidget);
    expect(find.text('回今天'), findsOneWidget);

    // 点击「回今天」返回今天与当月
    await t.tap(find.byKey(const ValueKey('jump_today_btn')));
    await t.pumpAndSettle();
    expect(find.text('今日固定日程'), findsOneWidget);

    // 点击展开按钮收起月历
    await t.tap(find.byKey(const ValueKey('calendar_expand_btn')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('week_calendar_pager')), findsOneWidget);

    // 下拉周历展开月历
    await t.drag(
      find.byKey(const ValueKey('week_calendar_pager')),
      const Offset(0, 72),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('month_calendar_pager')), findsOneWidget);

    // 上滑手柄收起月历
    await t.drag(
      find.byKey(const ValueKey('calendar_drag_handle')),
      const Offset(0, -64),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('week_calendar_pager')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('当前时间线、即将开始视觉强调、折叠已完成与可选元数据渲染', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final immAt = safeImminentToday(now, minutes: 18);
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'imm1',
          'name': '即将开始的答辩',
          'at': immAt.millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': false,
          'tag': '课程考试',
          'repeat': 'daily',
          'tagColor': 0xFFE91E63,
          'tagIcon': '🔥',
          'subtasks': [
            {'title': '导出PPT', 'done': true},
            {'title': '检查讲稿', 'done': false},
          ],
        },
        {
          'id': 'meta_week',
          'name': '每周例会材料',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '事务通知',
          'repeat': 'weekly',
          'subtasks': [
            {'title': '汇总数据', 'done': true},
          ],
        },
        {
          'id': 'plain1',
          'name': '普通无元数据待办',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '学院讲座',
        },
        {
          'id': 'done1',
          'name': '已完成归档检查',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': true,
          'tag': '事务通知',
          'repeat': 'monthly',
        },
      ],
      'dark': false,
      'quality': 0,
      'target': '',
      'auto': false,
      'connected': false,
    };
    messenger.setMockMethodCallHandler(bridge, (_) async => jsonEncode(state));

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // 当前时间线出现在今日视图
    expect(find.byKey(const ValueKey('timeline_now_marker')), findsOneWidget);
    expect(find.textContaining('现在 '), findsOneWidget);

    // 即将开始强调卡片 + 徽章 + 元数据（repeat / subtasks / tagColor / tagIcon）
    expect(find.byKey(const ValueKey('imminent_task_imm1')), findsOneWidget);
    expect(find.byKey(const ValueKey('imminent_badge_imm1')), findsOneWidget);
    expect(find.byKey(const ValueKey('task_meta_tag_imm1')), findsOneWidget);
    expect(find.text('🔥'), findsOneWidget);
    expect(find.text('每天'), findsOneWidget);
    expect(find.text('1/2'), findsOneWidget);
    expect(find.text('子任务：检查讲稿'), findsOneWidget);

    // 滚动校验全天段里的每周元数据、全部子任务完成以及无元数据项保持轻量
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -260));
    await t.pumpAndSettle();
    expect(find.text('每周'), findsOneWidget);
    expect(find.text('1/1'), findsOneWidget);
    expect(find.text('子任务已全部完成'), findsOneWidget);
    expect(find.byKey(const ValueKey('task_meta_strip_plain1')), findsNothing);

    // 回到顶部使用现有「隐藏已完成」开关折叠已完成项
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, 320));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('toggle_hide_completed')));
    await t.pumpAndSettle();
    expect(find.text('已完成归档检查'), findsNothing);
    final collapsedBanner = find.byKey(
      const ValueKey('collapsed_completed_banner'),
    );
    expect(collapsedBanner, findsOneWidget);
    expect(find.text('已折叠 1 项已完成'), findsOneWidget);

    // 点击折叠条展开已完成项
    await t.tap(collapsedBanner);
    await t.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('collapsed_completed_banner')),
      findsNothing,
    );

    // 切换到非今天日期，当前时间线自动隐藏
    final otherOffset = now.weekday == DateTime.monday ? 1 : -1;
    await t.tap(find.byKey(ValueKey('cal_day_$otherOffset')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('timeline_now_marker')), findsNothing);
    expect(t.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('320dp 1.4x 响应式深浅色：进度环、月历展开翻页与元数据无溢出（dark=$dark）', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final now = DateTime.now();
      final immAt = safeImminentToday(now, minutes: 25);
      final state = <String, dynamic>{
        'items': [
          {
            'id': 'ov1',
            'name': '昨日逾期任务',
            'at': DateTime(
              now.year,
              now.month,
              now.day - 1,
              12,
              0,
            ).millisecondsSinceEpoch,
            'timed': true,
            'active': true,
            'done': false,
            'tag': '事务通知',
          },
          {
            'id': 'imm_narrow',
            'name': '超长标题即将开始高等数学期中复习交流会',
            'at': immAt.millisecondsSinceEpoch,
            'timed': true,
            'active': true,
            'done': false,
            'place': '九龙湖教一-101',
            'tag': '课程考试',
            'repeat': 'custom',
            'tagColor': 0xFF009688,
            'tagIcon': '📐',
            'subtasks': [
              {'title': '复习前四章重难点例题', 'done': false},
              {'title': '打印公式表', 'done': true},
            ],
          },
          {
            'id': 'done_narrow',
            'name': '已完成打卡',
            'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
            'timed': false,
            'active': true,
            'done': true,
            'tag': '事务通知',
          },
        ],
        'dark': dark,
        'wall': dark ? 'none' : 'campus',
        'quality': 2,
        'target': '学院群',
        'auto': false,
        'connected': true,
      };
      messenger.setMockMethodCallHandler(
        bridge,
        (_) async => jsonEncode(state),
      );

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('home_progress_ring')), findsOneWidget);
      expect(find.byKey(const ValueKey('home_next_upcoming')), findsOneWidget);

      // 展开月历并翻页
      await t.tap(find.byKey(const ValueKey('calendar_expand_btn')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('month_calendar_pager')),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);

      await t.tap(find.byKey(const ValueKey('week_next_btn')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // 收起月历并折叠已完成
      await t.tap(find.byKey(const ValueKey('calendar_expand_btn')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('toggle_hide_completed')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('collapsed_completed_banner')),
        findsOneWidget,
      );

      // 滚动查看即将开始任务与元数据
      await t.drag(find.byType(CustomScrollView).first, const Offset(0, -240));
      await t.pumpAndSettle();
      expect(find.text('自定义重复'), findsOneWidget);
      expect(find.text('📐'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('首页滚动后反复展开收起不应把滚动距离当作日历页码', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 780);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });
    messenger.setMockMethodCallHandler(
      bridge,
      (_) async => jsonEncode({'items': [], 'quality': 0}),
    );
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('calendar_expand_btn'));
    final outer = Scrollable.of(t.element(toggle)).position;
    for (final mode in ['month', 'week', 'month', 'week']) {
      outer.jumpTo(40);
      await t.pumpAndSettle();
      outer.jumpTo(0);
      await t.pumpAndSettle();
      await t.tap(toggle);
      await t.pumpAndSettle();
      final pager = t.widget<PageView>(
        find.byKey(ValueKey('${mode}_calendar_pager')),
      );
      expect(pager.controller!.page, 10000, reason: mode);
      expect(find.byKey(const ValueKey('cal_day_0')), findsOneWidget);
    }

    await t.tap(find.byKey(const ValueKey('week_next_btn')));
    await t.pumpAndSettle();
    for (final mode in ['month', 'week']) {
      outer.jumpTo(25);
      await t.pumpAndSettle();
      await t.tap(toggle);
      await t.pumpAndSettle();
      final pager = t.widget<PageView>(
        find.byKey(ValueKey('${mode}_calendar_pager')),
      );
      final now = DateTime.now();
      final target = DateTime(now.year, now.month, now.day + 7);
      expect(
        pager.controller!.page,
        mode == 'week' ? 10001 : 10000 + monthIndexForDate(target, now),
      );
      expect(find.byKey(const ValueKey('cal_day_7')), findsOneWidget);
    }
  });
}
