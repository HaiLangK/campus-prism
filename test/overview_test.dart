import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(bridge, null);
  });

  group('首页概览纯逻辑与时间轴分桶', () {
    test('按时段生成中文问候与动态待办摘要', () {
      expect(greetingForHour(0), '夜深了');
      expect(greetingForHour(4), '夜深了');
      expect(greetingForHour(5), '早上好');
      expect(greetingForHour(8), '早上好');
      expect(greetingForHour(9), '上午好');
      expect(greetingForHour(11), '上午好');
      expect(greetingForHour(12), '中午好');
      expect(greetingForHour(13), '中午好');
      expect(greetingForHour(14), '下午好');
      expect(greetingForHour(17), '下午好');
      expect(greetingForHour(18), '晚上好');
      expect(greetingForHour(23), '晚上好');

      expect(
        todaySummaryLine(todayDue: 3, todayDone: 1, soonDue: 4, overdue: 0),
        '今日 3 项待办 · 已完成 1 项',
      );
      expect(
        todaySummaryLine(todayDue: 2, todayDone: 1, soonDue: 3, overdue: 2),
        '今日 2 项待办 · 2 项逾期',
      );
      expect(
        todaySummaryLine(todayDue: 0, todayDone: 2, soonDue: 0, overdue: 0),
        '今日 2 项已全部完成',
      );
      expect(
        todaySummaryLine(todayDue: 0, todayDone: 2, soonDue: 0, overdue: 1),
        '今日 2 项已完成 · 1 项逾期',
      );
      expect(
        todaySummaryLine(todayDue: 0, todayDone: 0, soonDue: 0, overdue: 2),
        '今日暂无新安排 · 2 项逾期待处理',
      );
      expect(
        todaySummaryLine(todayDue: 0, todayDone: 0, soonDue: 3, overdue: 0),
        '今日暂无待办 · 7 天内有 3 项',
      );
      expect(
        todaySummaryLine(todayDue: 0, todayDone: 0, soonDue: 0, overdue: 0),
        '今日暂无安排，轻松一下',
      );
    });

    test('日历密度等级与周一对齐周索引计算准确', () {
      expect(const DayDensity().level, 0);
      expect(const DayDensity(done: 3).level, 1);
      expect(const DayDensity(pending: 1).level, 1);
      expect(const DayDensity(pending: 2).level, 2);
      expect(const DayDensity(pending: 3).level, 2);
      expect(const DayDensity(pending: 4).level, 3);
      expect(const DayDensity(pending: 12, overdue: 1).level, 3);

      // 覆盖周一至周日任意参考日
      for (int wd = 0; wd < 7; wd++) {
        final ref = DateTime(2026, 12, 21 + wd); // 2026-12-21 is Monday
        for (int offset = -21; offset <= 21; offset++) {
          final wIdx = weekIndexForDay(offset, ref);
          final startOffset = weekStartDayOffset(wIdx, ref);
          final mondayDate = DateTime(
            ref.year,
            ref.month,
            ref.day + startOffset,
          );
          expect(mondayDate.weekday, DateTime.monday);
          expect(offset, inInclusiveRange(startOffset, startOffset + 6));
        }
      }
    });

    test('上午/下午/晚上/全天时间轴分桶与首尾标记', () {
      final baseDay = DateTime(2026, 12, 27);
      final tMorning1 = Task({
        'id': 'm1',
        'name': '早间打卡',
        'at': DateTime(
          baseDay.year,
          baseDay.month,
          baseDay.day,
          8,
          30,
        ).millisecondsSinceEpoch,
        'timed': true,
        'active': true,
      });
      final tMorning2 = Task({
        'id': 'm2',
        'name': '上午实验',
        'at': DateTime(
          baseDay.year,
          baseDay.month,
          baseDay.day,
          11,
          59,
        ).millisecondsSinceEpoch,
        'timed': true,
        'active': true,
        'done': true,
      });
      final tAfternoon = Task({
        'id': 'a1',
        'name': '下午报告',
        'at': DateTime(
          baseDay.year,
          baseDay.month,
          baseDay.day,
          14,
          0,
        ).millisecondsSinceEpoch,
        'timed': true,
        'active': true,
      });
      final tEvening = Task({
        'id': 'e1',
        'name': '晚间组会',
        'at': DateTime(
          baseDay.year,
          baseDay.month,
          baseDay.day,
          19,
          30,
        ).millisecondsSinceEpoch,
        'timed': true,
        'active': true,
      });
      final tAllDay = Task({
        'id': 'd1',
        'name': '全天材料',
        'at': baseDay.millisecondsSinceEpoch,
        'timed': false,
        'active': true,
      });

      final entries = buildTimelineEntries([
        tMorning1,
        tMorning2,
        tAfternoon,
        tEvening,
        tAllDay,
      ]);
      expect(entries.length, 9);

      final h0 = entries[0] as TimelineHeader;
      expect(h0.bucket, TimeBucket.morning);
      expect(h0.count, 2);
      expect(h0.pendingCount, 1);

      final item1 = entries[1] as TimelineTask;
      final item2 = entries[2] as TimelineTask;
      expect(item1.isFirstInBucket, isTrue);
      expect(item1.isLastInBucket, isFalse);
      expect(item2.isFirstInBucket, isFalse);
      expect(item2.isLastInBucket, isTrue);

      final hAfternoon = entries[3] as TimelineHeader;
      expect(hAfternoon.bucket, TimeBucket.afternoon);
      final itemAfternoon = entries[4] as TimelineTask;
      expect(itemAfternoon.isFirstInBucket, isTrue);
      expect(itemAfternoon.isLastInBucket, isTrue);

      final hEvening = entries[5] as TimelineHeader;
      expect(hEvening.bucket, TimeBucket.evening);
      final hAllDay = entries[7] as TimelineHeader;
      expect(hAllDay.bucket, TimeBucket.allDay);

      // 空分段不生成标题
      final onlyEvening = buildTimelineEntries([tEvening]);
      expect(onlyEvening.length, 2);
      expect((onlyEvening.first as TimelineHeader).bucket, TimeBucket.evening);
    });
  });

  testWidgets('首页问候、三项概览计数联动切换与 $currentRelease 版本标识', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final state = <String, dynamic>{
      'items': [
        {
          'id': 't1',
          'name': '今日提交实验报告',
          'at': today.millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '课程考试',
        },
        {
          'id': 't2',
          'name': '今日核对学分',
          'at': today.millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '事务通知',
        },
        {
          'id': 't3',
          'name': '今日已完成签到',
          'at': today.millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': true,
          'tag': '事务通知',
        },
        {
          'id': 'soon1',
          'name': '后天志愿面试',
          'at': DateTime(
            now.year,
            now.month,
            now.day + 2,
            15,
            0,
          ).millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': false,
          'tag': '活动竞赛',
        },
        {
          'id': 'done_old',
          'name': '十天后已提前完成任务',
          'at': DateTime(
            now.year,
            now.month,
            now.day + 10,
          ).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': true,
          'tag': '评奖评优',
        },
        {
          'id': 'over1',
          'name': '昨日逾期问卷',
          'at': DateTime(
            now.year,
            now.month,
            now.day - 1,
            18,
            0,
          ).millisecondsSinceEpoch,
          'timed': true,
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

    expect(find.text(greetingForHour(DateTime.now().hour)), findsOneWidget);
    expect(find.text('今日 2 项待办 · 1 项逾期'), findsOneWidget);

    // 概览三卡：今日待办 2、近期7天 3（含今日2项+后天1项）、已完成 2
    final todayCard = find.byKey(const ValueKey('overview_metric_today'));
    final soonCard = find.byKey(const ValueKey('overview_metric_soon'));
    final doneCard = find.byKey(const ValueKey('overview_metric_done'));
    expect(
      find.descendant(of: todayCard, matching: find.text('2')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: soonCard, matching: find.text('3')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: doneCard, matching: find.text('2')),
      findsOneWidget,
    );

    // 点击「近期7天」切入未来 7 天视图
    await t.tap(soonCard);
    await t.pumpAndSettle();
    expect(find.text('未来 7 天'), findsOneWidget);
    expect(find.text('后天志愿面试'), findsOneWidget);

    // 点击「已完成」切入全部视图并展示已完成项
    await t.tap(doneCard);
    await t.pumpAndSettle();
    expect(find.text('全部待办'), findsOneWidget);
    expect(find.text('十天后已提前完成任务'), findsOneWidget);

    // 点击「今日待办」回到今日视图
    await t.tap(todayCard);
    await t.pumpAndSettle();
    expect(find.text('今日提交实验报告'), findsOneWidget);

    // 切到设置页验证可见版本与当前发布版本一致
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    expect(find.text('Prism $currentRelease'), findsNothing);
    expect(find.text('数据与附图仅存本机 · 校园待办 Prism $currentRelease'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('上午/下午/晚上/全天时间轴分段、隐藏已完成与搜索过滤', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'm1',
          'name': '早晨物理实验',
          'at': DateTime(
            now.year,
            now.month,
            now.day,
            9,
            0,
          ).millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': false,
          'tag': '课程考试',
        },
        {
          'id': 'm2',
          'name': '已完成早读',
          'at': DateTime(
            now.year,
            now.month,
            now.day,
            8,
            0,
          ).millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': true,
          'tag': '事务通知',
        },
        {
          'id': 'a1',
          'name': '下午创新答辩',
          'at': DateTime(
            now.year,
            now.month,
            now.day,
            14,
            30,
          ).millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': false,
          'tag': '活动竞赛',
        },
        {
          'id': 'e1',
          'name': '晚间年级班会',
          'at': DateTime(
            now.year,
            now.month,
            now.day,
            19,
            30,
          ).millisecondsSinceEpoch,
          'timed': true,
          'active': true,
          'done': false,
          'tag': '事务通知',
        },
        {
          'id': 'd1',
          'name': '全天奖学金材料',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '评奖评优',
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

    // 校验上午、下午、晚上、全天分段按顺序出现
    final morningHeader = find.byKey(const ValueKey('timeline_header_morning'));
    final afternoonHeader = find.byKey(
      const ValueKey('timeline_header_afternoon'),
    );
    expect(morningHeader, findsOneWidget);
    expect(afternoonHeader, findsOneWidget);
    expect(
      t.getTopLeft(morningHeader).dy,
      lessThan(t.getTopLeft(afternoonHeader).dy),
    );
    expect(find.text('早晨物理实验'), findsOneWidget);
    expect(find.text('已完成早读'), findsOneWidget);

    // 滚动到底部校验晚上与全天分段
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, -320));
    await t.pumpAndSettle();
    final eveningHeader = find.byKey(const ValueKey('timeline_header_evening'));
    final allDayHeader = find.byKey(const ValueKey('timeline_header_allDay'));
    expect(eveningHeader, findsOneWidget);
    expect(allDayHeader, findsOneWidget);
    expect(
      t.getTopLeft(eveningHeader).dy,
      lessThan(t.getTopLeft(allDayHeader).dy),
    );

    // 回到顶部测试隐藏已完成
    await t.drag(find.byType(CustomScrollView).first, const Offset(0, 360));
    await t.pumpAndSettle();
    final hideBtn = find.text('隐藏已完成');
    await t.ensureVisible(hideBtn);
    await t.pumpAndSettle();
    await t.tap(hideBtn);
    await t.pumpAndSettle();
    expect(find.text('已完成早读'), findsNothing);
    expect(find.text('早晨物理实验'), findsOneWidget);

    // 搜索仅保留命中时段，空分段自动隐藏
    await t.ensureVisible(find.byIcon(Icons.search_rounded));
    await t.pumpAndSettle();
    await t.tap(find.byIcon(Icons.search_rounded));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('search_input')), '班会');
    await t.pumpAndSettle();
    expect(find.text('晚间年级班会'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('timeline_header_evening')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('timeline_header_morning')), findsNothing);
    expect(find.byKey(const ValueKey('timeline_header_allDay')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('周历平滑左右滑动切周、密度点选日期与一键回今天', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'today-item',
          'name': '今日核心日程',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '事务通知',
        },
        for (int i = 1; i <= 4; i++)
          {
            'id': 'next-w-$i',
            'name': '下周高密度日程$i',
            'at': DateTime(
              now.year,
              now.month,
              now.day + 7,
            ).millisecondsSinceEpoch,
            'timed': false,
            'active': true,
            'done': false,
            'tag': '学院讲座',
          },
        {
          'id': 'prev-w-1',
          'name': '上周回顾任务',
          'at': DateTime(
            now.year,
            now.month,
            now.day - 7,
          ).millisecondsSinceEpoch,
          'timed': false,
          'active': true,
          'done': false,
          'tag': '课程考试',
        },
        {
          'id': 'same-week-other',
          'name': '同周其他日任务',
          'at': DateTime(
            now.year,
            now.month,
            now.day + (now.weekday == DateTime.monday ? 1 : -1),
          ).millisecondsSinceEpoch,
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

    expect(find.text('今日核心日程'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);

    // 点选本周另一天
    final otherOffset = now.weekday == DateTime.monday ? 1 : -1;
    await t.tap(find.byKey(ValueKey('cal_day_$otherOffset')));
    await t.pumpAndSettle();
    expect(find.text('同周其他日任务'), findsOneWidget);
    expect(find.text('回今天'), findsOneWidget);

    // 点「回今天」返回今天
    await t.tap(find.byKey(const ValueKey('jump_today_btn')));
    await t.pumpAndSettle();
    expect(find.text('今日核心日程'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);

    // 向左滑动周历切到下周
    final weekPager = find.byKey(const ValueKey('week_calendar_pager'));
    await t.drag(weekPager, const Offset(-260, 0));
    await t.pumpAndSettle();
    expect(find.text('下周高密度日程1'), findsOneWidget);
    expect(find.text('回今天'), findsOneWidget);

    // 点「回今天」平滑回到本周今天
    await t.tap(find.byKey(const ValueKey('jump_today_btn')));
    await t.pumpAndSettle();
    expect(find.text('今日核心日程'), findsOneWidget);

    // 向右滑动周历切到上周
    await t.drag(weekPager, const Offset(260, 0));
    await t.pumpAndSettle();
    expect(find.text('上周回顾任务'), findsOneWidget);
    expect(find.text('回今天'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('长按添加按钮打开快捷操作（粘贴通知提炼、新建待办、回到今天）', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    final now = DateTime.now();
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'inbox-pending',
          'name': '待确认通知',
          'inbox': true,
          'active': false,
          'created': now.millisecondsSinceEpoch,
          'at': now.millisecondsSinceEpoch,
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

    final addBtn = find.byKey(const ValueKey('home_add_button'));
    expect(addBtn, findsOneWidget);

    // 短按仍直接打开「新建待办」表单弹窗
    await t.tap(addBtn);
    await t.pumpAndSettle();
    expect(find.text('保存待办'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sheet_close')).last);
    await t.pumpAndSettle();

    // 长按打开快捷操作底部弹窗，并支持粘贴通知提炼
    await t.longPress(addBtn);
    await t.pumpAndSettle();
    expect(find.text('快捷操作'), findsOneWidget);
    expect(find.byKey(const ValueKey('quick_action_create')), findsOneWidget);
    expect(find.byKey(const ValueKey('quick_action_paste')), findsOneWidget);
    expect(find.text('当前有 1 条通知待确认'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('quick_action_paste')));
    await t.pumpAndSettle();
    expect(find.text('粘贴通知'), findsOneWidget);
    expect(find.text('本地提炼'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('sheet_close')).last);
    await t.pumpAndSettle();

    // 切到下周后长按添加，验证「回到今天」快捷入口
    await t.tap(find.byKey(const ValueKey('week_next_btn')));
    await t.pumpAndSettle();
    expect(find.text('回今天'), findsOneWidget);

    await t.longPress(addBtn);
    await t.pumpAndSettle();
    final quickToday = find.byKey(const ValueKey('quick_action_today'));
    expect(quickToday, findsOneWidget);
    await t.ensureVisible(quickToday);
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: quickToday, matching: find.text('回到今天')));
    await t.pumpAndSettle();
    expect(find.text('今天'), findsOneWidget);

    // 长按选择「新建待办」进入表单
    await t.longPress(addBtn);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('quick_action_create')));
    await t.pumpAndSettle();
    expect(find.text('保存待办'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final cfg in [
    (dark: false, wall: 'campus'),
    (dark: true, wall: 'none'),
  ]) {
    testWidgets(
      '320dp 大字号 + 懒加载时间轴 + 长按多选（dark=${cfg.dark}, wall=${cfg.wall}）',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 640);
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(() {
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });

        final now = DateTime.now();
        final state = <String, dynamic>{
          'items': [
            {
              'id': 'ov',
              'name': '逾期作业',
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
              'tag': '课程考试',
            },
            for (int i = 0; i < 80; i++)
              {
                'id': 'lazy_$i',
                'name': '大字号测试事项 $i',
                'at': i < 20
                    ? DateTime(
                        now.year,
                        now.month,
                        now.day,
                        9,
                        i,
                      ).millisecondsSinceEpoch
                    : DateTime(
                        now.year,
                        now.month,
                        now.day,
                      ).millisecondsSinceEpoch,
                'timed': i < 20,
                'active': true,
                'done': false,
                'tag': tags[i % tags.length],
              },
          ],
          'dark': cfg.dark,
          'wall': cfg.wall,
          'quality': 2,
          'target': '学院群',
          'auto': true,
          'connected': true,
        };
        messenger.setMockMethodCallHandler(
          bridge,
          (_) async => jsonEncode(state),
        );

        await t.pumpWidget(const Preview());
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);

        // 校验懒加载不会一次性实例化全部 80 条
        expect(
          find.textContaining('大字号测试事项').evaluate().length,
          inInclusiveRange(1, 14),
        );

        // 向上滚动少许后长按时间轴中的任务进入多选模式
        await t.drag(
          find.byType(CustomScrollView).first,
          const Offset(0, -180),
        );
        await t.pumpAndSettle();
        // The exam preview may repeat a task title above the actual timeline.
        final taskTitle = find.textContaining(RegExp(r'^大字号测试事项 [0-9]+$')).first;
        await t.ensureVisible(taskTitle);
        await t.pumpAndSettle();
        await t.longPress(taskTitle);
        await t.pumpAndSettle();
        expect(find.text('已选 1 项'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
