import 'dart:convert';
import 'dart:io';

import 'package:campus_prism/main.dart';
import 'package:flutter/material.dart' show Icons;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  test('模型仅允许 HTTPS', () {
    expect(() => endpointUri('http://example.com'), throwsFormatException);
    expect(endpointUri('https://example.com/v1/').path, '/v1/chat/completions');
  });

  test('AI 请求体与日历载荷绝不包含本地附图，且兼容旧版无附图数据', () {
    final legacyTask = Task({
      'id': 'v1-1',
      'name': '旧版待办',
      'at': DateTime(2026, 12, 26, 14, 0).millisecondsSinceEpoch,
      'tag': '事务通知',
      'active': true,
    });
    expect(legacyTask.images, isEmpty);
    expect(legacyTask.endAt, 0);
    expect(legacyTask.timed, false);
    expect(legacyTask.timeKind, 'unknown');
    expect(legacyTask.needsConfirm, false);
    expect(legacyTask.registration, '');
    expect(legacyTask.remindMinutes, isNull);

    final withImages = Task({
      'id': 'v3-1',
      'name': '学院讲座',
      'note': '带图通知',
      'raw': '明天下午三点在九龙湖报告厅开讲座',
      'place': '九龙湖报告厅',
      'group': '测试学院群',
      'at': DateTime(2026, 12, 26, 15, 0).millisecondsSinceEpoch,
      'endAt': DateTime(2026, 12, 26, 16, 30).millisecondsSinceEpoch,
      'timed': true,
      'created': DateTime(2026, 12, 26, 9, 0).millisecondsSinceEpoch,
      'images': ['/data/local/notice_images/img_1.jpg'],
    });
    expect(withImages.images, ['/data/local/notice_images/img_1.jpg']);

    final aiBody = buildAiRequestBody(withImages.data, {
      'model': 'deepseek-chat',
    });
    final serializedAi = jsonEncode(aiBody);
    expect(serializedAi.contains('img_1.jpg'), false);
    expect(serializedAi.contains('notice_images'), false);
    expect(serializedAi.contains('九龙湖报告厅'), true);

    final cal = calendarPayload(withImages);
    expect(cal.containsKey('images'), false);
    expect(cal['name'], '学院讲座');
    expect(cal['place'], '九龙湖报告厅');
    expect(cal['timed'], true);
    expect(cal['endAt'], withImages.endAt);
  });

  test('智能 AI 响应解析：区分截止/活动时间、闲聊待确认，以及网络失败自动回退本地规则', () async {
    final draft = <String, dynamic>{
      'id': 'draft-1',
      'name': '本地规则标题',
      'note': '本地摘要',
      'raw': '【竞赛报名】请于12月27日18:00前扫码报名，宣讲会12月28日14:30在九龙湖报告厅举行',
      'created': DateTime(2026, 12, 26, 9, 0).millisecondsSinceEpoch,
      'at': DateTime(2026, 12, 27, 18, 0).millisecondsSinceEpoch,
      'timed': true,
      'timeKind': 'deadline',
      'source': '本地规则',
    };

    // 1. 完整结构化 AI 响应
    final parsed = parseAiResponseJson(
      draft,
      jsonEncode({
        'name': '学科竞赛报名与宣讲',
        'note': '扫码报名并参加宣讲',
        'place': '九龙湖报告厅',
        'date': '2026-12-27',
        'time': '18:00',
        'timeKind': 'deadline',
        'deadlineDate': '2026-12-27',
        'deadlineTime': '18:00',
        'eventDate': '2026-12-28',
        'eventTime': '14:30',
        'registration': '扫码填写报名表',
        'tag': '活动竞赛',
        'isChitchat': false,
        'confidence': 92,
        'needsConfirm': false,
        'confirmReason': '',
      }),
    );
    expect(parsed['name'], '学科竞赛报名与宣讲');
    expect(parsed['timeKind'], 'deadline');
    expect(parsed['registration'], '扫码填写报名表');
    expect(parsed['deadlineAt'], greaterThan(0));
    expect(parsed['eventAt'], greaterThan(parsed['deadlineAt']));
    expect(parsed['needsConfirm'], false);

    // 2. 时间不明确 / 闲聊不得凭空猜测，必须进入待确认
    final ambiguous = parseAiResponseJson(
      draft,
      jsonEncode({
        'name': '待定通知',
        'note': '时间另行通知',
        'place': '',
        'date': '',
        'time': '',
        'timeKind': 'unknown',
        'tag': '事务通知',
        'isChitchat': false,
        'confidence': 50,
        'needsConfirm': true,
        'confirmReason': '时间未明确',
      }),
    );
    expect(ambiguous['needsConfirm'], true);
    expect(ambiguous['timeKind'], 'unknown');
    expect(ambiguous['timed'], false);

    final chitchat = parseAiResponseJson(
      draft,
      jsonEncode({
        'name': '',
        'isChitchat': true,
        'confidence': 15,
        'needsConfirm': true,
        'confirmReason': '普通群聊回复',
      }),
    );
    expect(chitchat['isChitchat'], true);
    expect(chitchat['needsConfirm'], true);

    // 3. 网络失败时自动回退至本地规则并保留原通知
    final fallbackNet = await refineWithFallback(
      draft,
      {'endpoint': 'https://example.com/v1', 'model': 'mock'},
      'mock-key-only-for-test',
      aiCaller: (_, _, _) async => throw const SocketException('network down'),
    );
    expect(fallbackNet.fellBack, true);
    expect(fallbackNet.result['source'], '本地规则（AI 回退）');
    expect(fallbackNet.result['raw'], draft['raw']);
    expect(fallbackNet.result['name'], '本地规则标题');

    // 4. 未配置密钥时同样安全回退
    final fallbackNoKey = await refineWithFallback(draft, {
      'endpoint': 'https://example.com/v1',
      'model': 'mock',
    }, '');
    expect(fallbackNoKey.fellBack, true);
    expect(fallbackNoKey.result['raw'], draft['raw']);
  });

  test('待办智能排序、逾期/即将截止判定与关键词搜索', () {
    final now = DateTime(2026, 12, 26, 12, 0);
    final overdue = Task({
      'id': '1',
      'name': '昨日作业截止',
      'at': DateTime(2026, 12, 25, 23, 0).millisecondsSinceEpoch,
      'timed': true,
      'timeKind': 'deadline',
      'active': true,
      'done': false,
    });
    final todayTimed = Task({
      'id': '2',
      'name': '今天下午讲座',
      'place': '九龙湖报告厅',
      'registration': '扫码签到',
      'at': DateTime(2026, 12, 26, 15, 0).millisecondsSinceEpoch,
      'timed': true,
      'timeKind': 'event',
      'active': true,
      'done': false,
    });
    final todayAllDay = Task({
      'id': '3',
      'name': '今天全天材料',
      'at': DateTime(2026, 12, 26, 0, 0).millisecondsSinceEpoch,
      'timed': false,
      'timeKind': 'deadline',
      'active': true,
      'done': false,
    });
    final doneTask = Task({
      'id': '4',
      'name': '已完成事项',
      'at': DateTime(2026, 12, 25, 10, 0).millisecondsSinceEpoch,
      'timed': true,
      'active': true,
      'done': true,
    });

    expect(overdue.isOverdueAt(now), true);
    expect(todayTimed.isOverdueAt(now), false);
    expect(todayTimed.isUpcomingAt(now), true);
    expect(todayAllDay.isOverdueAt(now), false);
    expect(doneTask.isOverdueAt(now), false);

    final sorted = sortTasks([
      doneTask,
      todayAllDay,
      todayTimed,
      overdue,
    ], now: now);
    expect(sorted.map((e) => e.id).toList(), ['1', '2', '3', '4']);

    expect(todayTimed.matchesQuery('九龙湖'), true);
    expect(todayTimed.matchesQuery('扫码签到'), true);
    expect(todayTimed.matchesQuery('不存在关键词'), false);
  });

  testWidgets('新建、完成、设置和手动提炼', (t) async {
    final state = <String, dynamic>{
      'items': [],
      'dark': false,
      'quality': 2,
      'target': '',
      'auto': false,
      'connected': false,
      'remindEnabled': true,
      'remindMinutes': 30,
      'diagnostics': {
        'permissionGranted': false,
        'connected': false,
        'statusCode': 'NO_TARGET',
        'statusLabel': '未设置监听群',
        'notificationsEnabled': true,
        'ignoringBattery': false,
        'isHyperOs': false,
        'pendingQueueCount': 0,
      },
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'save') {
            state['items'] = [jsonDecode(call.arguments)];
          }
          if (call.method == 'settings') {
            state.addAll(jsonDecode(call.arguments));
          }
          if (call.method == 'parse') {
            return jsonEncode({
              'name': '期末考试',
              'raw': call.arguments,
              'id': 'abc',
              'created': 1,
              'at': DateTime.now().millisecondsSinceEpoch,
              'tag': '课程考试',
              'timeKind': 'event',
              'needsConfirm': false,
            });
          }
          return jsonEncode(state);
        });
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    await hit('新建待办');
    await t.enterText(find.byType(EditableText).first, '班级会议');
    await hit('保存待办');
    expect(find.text('班级会议'), findsOneWidget);
    await hit('班级会议');
    await hit('标为完成');
    expect(state['items'][0]['done'], true);
    void nav(int i) =>
        t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(i);
    nav(2);
    await t.pumpAndSettle();
    await hit('群名关键词');
    await t.enterText(find.byType(EditableText).first, '测试群');
    await hit('保存关键词');
    expect(state['target'], '测试群');
    nav(1);
    await t.pumpAndSettle();
    await hit('粘贴通知');
    await t.enterText(find.byType(EditableText).first, '明天下午期末考试');
    await hit('本地提炼');
    await hit('保存待办');
    expect(state['items'][0]['inbox'], true);
    expect(state['items'][0]['active'], true);
  });

  testWidgets('详情附图预览、移除清理、删除提示与系统日历插入', (t) async {
    final now = DateTime.now();
    final todayAt = DateTime(now.year, now.month, now.day, 15, 0);
    final endAt = todayAt.add(const Duration(minutes: 90));
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'mock-img-1',
          'name': '物理学院前沿讲座',
          'note': '请提前 10 分钟入场',
          'raw': '【学院讲座】今天下午 15:00 物理楼报告厅，见附图',
          'place': '物理楼报告厅',
          'group': '模拟学院通知群',
          'sender': '辅导员',
          'at': todayAt.millisecondsSinceEpoch,
          'endAt': endAt.millisecondsSinceEpoch,
          'timed': true,
          'timeKind': 'event',
          'created': todayAt.millisecondsSinceEpoch,
          'tag': '学院讲座',
          'source': '本地规则',
          'inbox': true,
          'active': true,
          'done': false,
          'images': [
            '/mock/notice_images/poster_1.jpg',
            '/mock/notice_images/poster_2.jpg',
          ],
        },
      ],
      'dark': false,
      'quality': 0,
      'target': '模拟学院',
      'auto': false,
      'connected': false,
    };
    Map<String, dynamic>? calendarArgs;
    String? deletedId;
    var failCalendar = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'calendar') {
            if (failCalendar) {
              throw PlatformException(
                code: 'calendar',
                message: '系统未找到可用的日历应用',
              );
            }
            calendarArgs = jsonDecode(call.arguments) as Map<String, dynamic>;
            return jsonEncode({'opened': true});
          }
          if (call.method == 'save') {
            final saved = jsonDecode(call.arguments) as Map<String, dynamic>;
            state['items'] = [saved];
            return jsonEncode(state);
          }
          if (call.method == 'delete') {
            deletedId = call.arguments as String;
            state['items'] = [];
            return jsonEncode(state);
          }
          return jsonEncode(state);
        });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    expect(find.text('物理学院前沿讲座'), findsOneWidget);
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);

    await hit('物理学院前沿讲座');
    expect(find.text('本地附图 (2)'), findsOneWidget);
    expect(find.text('仅本机保存 · 不上传'), findsOneWidget);

    await hit('添加到日历');
    expect(calendarArgs, isNotNull);
    expect(calendarArgs!['name'], '物理学院前沿讲座');
    expect(calendarArgs!['place'], '物理楼报告厅');
    expect(calendarArgs!['timed'], true);
    expect(calendarArgs!['endAt'], endAt.millisecondsSinceEpoch);
    expect(calendarArgs!.containsKey('images'), false);
    expect(find.text('已打开系统日历界面，请确认后保存'), findsOneWidget);

    failCalendar = true;
    await hit('添加到日历');
    expect(find.text('系统未找到可用的日历应用'), findsOneWidget);

    final thumb = find.byKey(const ValueKey('attachment_thumb_0'));
    await t.ensureVisible(thumb);
    await t.pumpAndSettle();
    await t.tap(thumb);
    await t.pumpAndSettle();

    expect(find.text('本地附图  1 / 2'), findsOneWidget);
    await hit('下一张');
    expect(find.text('本地附图  2 / 2'), findsOneWidget);
    await hit('移除此图');
    expect((state['items'][0]['images'] as List).length, 1);
    expect(find.text('本地附图  1 / 1'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('image_overlay_close')));
    await t.pumpAndSettle();
    expect(find.text('本地附图 (1)'), findsOneWidget);

    await hit('删除');
    expect(find.textContaining('含 1 张本地附图'), findsOneWidget);
    await hit('确认删除');
    expect(deletedId, 'mock-img-1');
    expect(state['items'], isEmpty);
  });

  testWidgets('设置页旧版数据兼容导入（粘贴预演确认与文件选择器）', (t) async {
    final now = DateTime.now();
    final state = <String, dynamic>{
      'items': [],
      'dark': false,
      'quality': 0,
      'target': '',
      'auto': false,
      'connected': false,
    };
    String? lastPreviewInput;
    String? lastCommitInput;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'importPreview') {
            lastPreviewInput = call.arguments as String;
            return jsonEncode({
              'format': '旧版待办 JSON',
              'total': 3,
              'imported': 2,
              'skipped': 1,
              'invalid': 0,
              'samples': [
                {'name': '模拟旧版奖学金申报', 'tag': '评奖评优'},
                {'name': '模拟旧版实验课调课', 'tag': '课程考试'},
              ],
            });
          }
          if (call.method == 'importCommit') {
            lastCommitInput = call.arguments as String;
            state['items'] = [
              {
                'id': 'legacy_01',
                'name': '模拟旧版奖学金申报',
                'at': now.millisecondsSinceEpoch,
                'timed': false,
                'created': now.millisecondsSinceEpoch,
                'tag': '评奖评优',
                'source': '旧版导入',
                'group': '模拟旧版群',
                'active': true,
                'inbox': false,
                'done': false,
              },
            ];
            return jsonEncode({
              ...state,
              'importReport': {
                'format': '旧版待办 JSON',
                'total': 3,
                'imported': 2,
                'skipped': 1,
                'invalid': 0,
              },
            });
          }
          if (call.method == 'pickImportFile') {
            return jsonEncode({
              'cancelled': false,
              'label': '旧版 SQLite 数据库',
              'payload': '{"todos":[{"title":"模拟库记录"}]}',
              'preview': {
                'format': '旧版 SQLite 数据库',
                'total': 1,
                'imported': 1,
                'skipped': 0,
                'invalid': 0,
                'samples': [
                  {'name': '模拟库记录', 'tag': '事务通知'},
                ],
              },
            });
          }
          return jsonEncode(state);
        });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await hit('备份与恢复');

    const mockLegacyJson =
        '{"todos":[{"title":"模拟旧版奖学金申报","category":"评奖评优"}]}';
    await t.enterText(find.byType(EditableText).first, mockLegacyJson);
    await hit('解析并预览');
    expect(lastPreviewInput, mockLegacyJson);
    expect(find.textContaining('将新增 2 条，跳过重复 1 条'), findsOneWidget);
    expect(find.text('• 模拟旧版奖学金申报  [评奖评优]'), findsOneWidget);

    await hit('导入备份 (2 条)');
    expect(lastCommitInput, isNull);
    await hit('确认导入');
    expect(lastCommitInput, mockLegacyJson);
    expect(find.textContaining('导入完成：新增 2 条，跳过重复 1 条'), findsOneWidget);

    await hit('选择备份文件 (.json / .db)');
    expect(find.textContaining('旧版 SQLite 数据库'), findsOneWidget);
    expect(find.text('导入备份 (1 条)'), findsOneWidget);
  });

  testWidgets('日常体验：逾期/即将截止视图、快速完成撤销与本地搜索', (t) async {
    final now = DateTime.now();
    final yesterday = DateTime(now.year, now.month, now.day - 1, 18, 0);
    final tomorrow = DateTime(now.year, now.month, now.day + 1, 10, 0);
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'over-1',
          'name': '逾期实验报告',
          'place': '教三-201',
          'at': yesterday.millisecondsSinceEpoch,
          'timed': true,
          'timeKind': 'deadline',
          'created': yesterday.millisecondsSinceEpoch,
          'tag': '课程考试',
          'active': true,
          'done': false,
        },
        {
          'id': 'today-1',
          'name': '今晚奖学金填报',
          'place': '线上系统',
          'registration': '登录学工系统提交',
          'at': DateTime(now.year, now.month, now.day).millisecondsSinceEpoch,
          'timed': false,
          'timeKind': 'deadline',
          'created': now.millisecondsSinceEpoch,
          'tag': '评奖评优',
          'active': true,
          'done': false,
        },
        {
          'id': 'up-1',
          'name': '明天志愿宣讲',
          'place': '大学生活动中心',
          'at': tomorrow.millisecondsSinceEpoch,
          'timed': true,
          'timeKind': 'event',
          'created': now.millisecondsSinceEpoch,
          'tag': '活动竞赛',
          'active': true,
          'done': false,
        },
      ],
      'dark': false,
      'quality': 0,
      'target': '测试学院',
      'auto': true,
      'connected': true,
      'remindEnabled': true,
      'remindMinutes': 30,
    };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'save') {
            final saved = jsonDecode(call.arguments) as Map<String, dynamic>;
            final items = (state['items'] as List)
                .map((e) => Map<String, dynamic>.from(e as Map))
                .toList();
            final idx = items.indexWhere((e) => e['id'] == saved['id']);
            if (idx >= 0) {
              items[idx] = saved;
            } else {
              items.add(saved);
            }
            state['items'] = items;
          }
          return jsonEncode(state);
        });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    // 今日视图出现逾期提醒横幅与今日待办
    expect(find.text('有 1 项逾期待办尚未完成'), findsOneWidget);
    expect(find.text('今晚奖学金填报'), findsOneWidget);

    // 切换至逾期视图
    await hit('逾期(1)');
    expect(find.text('逾期实验报告'), findsOneWidget);

    // 切换至即将截止视图
    await hit('即将截止');
    expect(find.text('今晚奖学金填报'), findsOneWidget);
    expect(find.text('明天志愿宣讲'), findsOneWidget);

    // 快速完成并点击撤销恢复
    await t.tap(find.byIcon(Icons.radio_button_unchecked_rounded).first);
    await t.pumpAndSettle();
    expect(find.text('撤销'), findsOneWidget);
    final completedOne = (state['items'] as List).firstWhere(
      (e) => e['id'] == 'today-1',
    );
    expect(completedOne['done'], true);

    await hit('撤销');
    final restoredOne = (state['items'] as List).firstWhere(
      (e) => e['id'] == 'today-1',
    );
    expect(restoredOne['done'], false);

    // 打开搜索栏按地点关键词筛选
    await t.tap(find.byIcon(Icons.search_rounded));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('search_input')), '活动中心');
    await t.pumpAndSettle();
    expect(find.text('明天志愿宣讲'), findsOneWidget);
    expect(find.text('今晚奖学金填报'), findsNothing);

    // Flush undo timer cleanly
    await t.pump(const Duration(seconds: 5));
  });

  testWidgets('后台状态诊断、HyperOS 排查重连、通知箱待确认筛选与提醒设置', (t) async {
    final now = DateTime.now();
    var rebindCalls = 0;
    Map<String, dynamic>? lastSettingsPatch;
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'inbox-pending-1',
          'name': '【学术报告】时间待定',
          'raw': '【学术报告】近期举办，时间另行通知',
          'group': '模拟学院群',
          'at': now.millisecondsSinceEpoch,
          'timed': false,
          'timeKind': 'unknown',
          'needsConfirm': true,
          'confirmReason': '时间表达不明确（待定/另行通知），请手动核对',
          'isChitchat': false,
          'created': now.millisecondsSinceEpoch,
          'tag': '学院讲座',
          'inbox': true,
          'active': false,
          'done': false,
        },
        {
          'id': 'inbox-chat-1',
          'name': '【学院通知】收到',
          'raw': '收到',
          'group': '模拟学院群',
          'at': now.millisecondsSinceEpoch,
          'timed': false,
          'timeKind': 'unknown',
          'needsConfirm': true,
          'confirmReason': '疑似普通闲聊，未自动加入待办',
          'isChitchat': true,
          'created': now.millisecondsSinceEpoch - 1000,
          'tag': '事务通知',
          'inbox': true,
          'active': false,
          'done': false,
        },
      ],
      'dark': false,
      'quality': 0,
      'target': '模拟学院',
      'auto': true,
      'connected': false,
      'remindEnabled': true,
      'remindMinutes': 30,
      'remindAllDayHour': 8,
      'remindAllDayMinute': 30,
      'diagnostics': {
        'permissionGranted': true,
        'connected': false,
        'statusCode': 'DISCONNECTED',
        'statusLabel': '已授权但服务待重连',
        'notificationsEnabled': true,
        'ignoringBattery': false,
        'isHyperOs': true,
        'pendingQueueCount': 2,
        'lastConnectedAt': now.millisecondsSinceEpoch - 300000,
        'lastNotificationAt': now.millisecondsSinceEpoch - 60000,
        'reconnectCount': 1,
      },
    };

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'rebindListener') {
            rebindCalls++;
            (state['diagnostics'] as Map)['pendingQueueCount'] = 0;
            return jsonEncode({
              ...state,
              'flushed': 2,
              'rebindRequested': true,
            });
          }
          if (call.method == 'settings') {
            lastSettingsPatch =
                jsonDecode(call.arguments) as Map<String, dynamic>;
            state.addAll(lastSettingsPatch!);
            return jsonEncode(state);
          }
          if (call.method == 'parse') {
            return jsonEncode({
              'id': 'parsed-fallback',
              'name': '本地解析标题',
              'raw': call.arguments,
              'at': now.millisecondsSinceEpoch,
              'timed': false,
              'timeKind': 'unknown',
              'needsConfirm': true,
              'confirmReason': '未明确具体日期或时间',
              'created': now.millisecondsSinceEpoch,
              'tag': '事务通知',
            });
          }
          return jsonEncode(state);
        });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    // 1. 通知箱：验证状态提示、待确认筛选与闲聊标签
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
    await t.pumpAndSettle();
    expect(find.text('待处理队列中有 2 条暂存通知'), findsOneWidget);
    await hit('待确认(2)');
    expect(find.textContaining('时间表达不明确'), findsOneWidget);
    expect(find.text('闲聊'), findsOneWidget);

    // 2. 粘贴通知（底部卡片弹窗）触发 AI 提炼但无密钥 -> 堆叠确认待办底部卡片并自动回退本地规则
    await hit('粘贴通知');
    await t.enterText(find.byType(EditableText).first, '近期开会，时间另行通知');
    await hit('AI 提炼（失败自动回退本地）');
    expect(find.text('未配置 AI 密钥，已自动回退本地规则并保留原文'), findsOneWidget);
    // 连续两层底部弹窗卡片（确认待办 -> 粘贴通知）关闭返回至通知箱
    await t.tap(find.byKey(const ValueKey('sheet_close')).last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('sheet_close')).last);
    await t.pumpAndSettle();

    // 3. 打开状态与排查（FlClash CardPageRoute 二级页面），验证 HyperOS 建议与重连动作
    await hit('状态与排查');
    expect(find.text('检测到小米 / HyperOS · 后台保活建议'), findsOneWidget);
    expect(find.text('2 条'), findsOneWidget);
    await hit('尝试重连服务并处理队列');
    expect(rebindCalls, 1);
    expect(find.textContaining('已请求系统重新连接监听服务，并恢复 2 条待处理通知'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();

    // 4. 设置页验证本地提醒使用 FlClash 液态玻璃弹出菜单（PopupMenu）选择时间
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await hit('30 分钟');
    await hit('1 小时');
    expect(lastSettingsPatch?['remindMinutes'], 60);
    await hit('08:30');
    await hit('09:00');
    expect(lastSettingsPatch?['remindAllDayHour'], 9);
    expect(lastSettingsPatch?['remindAllDayMinute'], 0);
  });

  testWidgets('二级页面双模式过渡：详情用 CardPageRoute 推入，表单用 SnapSheetRoute 底部弹出', (
    t,
  ) async {
    final now = DateTime.now();
    final state = <String, dynamic>{
      'items': [
        {
          'id': 'nav-1',
          'name': '过渡动画测试待办',
          'place': '九龙湖报告厅',
          'at': DateTime(
            now.year,
            now.month,
            now.day,
            16,
            0,
          ).millisecondsSinceEpoch,
          'timed': true,
          'timeKind': 'event',
          'created': now.millisecondsSinceEpoch,
          'tag': '学院讲座',
          'active': true,
          'done': false,
        },
      ],
      'dark': false,
      'quality': 2,
      'target': '测试群',
      'auto': false,
      'connected': true,
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async => jsonEncode(state));

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // 1. 打开待办详情 -> 校验当前路由为 CardPageRoute（卡片横向推入）
    await t.tap(find.text('过渡动画测试待办'));
    await t.pump(const Duration(milliseconds: 80));
    await t.pumpAndSettle();
    expect(find.text('待办详情'), findsOneWidget);
    final detailRoute = ModalRoute.of(t.element(find.text('待办详情')));
    expect(detailRoute, isA<CardPageRoute<dynamic>>());

    // 2. 从详情打开编辑 -> 校验当前路由为 SnapSheetRoute（从下方弹出卡片模式）
    await t.tap(find.text('编辑'));
    await t.pumpAndSettle();
    expect(find.text('确认待办'), findsOneWidget);
    final editRoute = ModalRoute.of(t.element(find.text('确认待办')));
    expect(editRoute, isA<SnapSheetRoute<dynamic>>());
    expect(find.byType(SheetDragHandle), findsOneWidget);

    // 3. 关闭底部编辑卡片回到详情页，再返回首页
    await t.tap(find.byKey(const ValueKey('sheet_close')).last);
    await t.pumpAndSettle();
    expect(find.text('待办详情'), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();
    expect(find.text('校园待办'), findsOneWidget);
  });

  testWidgets('搜索动画展开、三标签 PageView 滑动切换、API Key 长期持久化与外观跟随系统', (t) async {
    final state = <String, dynamic>{
      'items': [],
      'dark': false,
      'themeMode': 'system',
      'quality': 0,
      'target': '',
      'auto': false,
      'connected': false,
      'endpoint': 'https://example.com/v1',
      'model': 'mock-model',
      'apiKey': 'saved-mock-key',
    };
    Map<String, dynamic>? lastPatch;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(bridge, (call) async {
          if (call.method == 'settings') {
            lastPatch = jsonDecode(call.arguments) as Map<String, dynamic>;
            state.addAll(lastPatch!);
          }
          return jsonEncode(state);
        });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // 1. 搜索按钮点击后动画展开输入框
    expect(find.byKey(const ValueKey('search_input')), findsNothing);
    await t.tap(find.byIcon(Icons.search_rounded));
    await t.pump(const Duration(milliseconds: 100));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_input')), findsOneWidget);
    await t.tap(find.byIcon(Icons.search_off_rounded));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('search_input')), findsNothing);

    // 2. 三标签使用 PageView 滑动切换动画
    expect(find.byKey(const ValueKey('home_tabs_pager')), findsOneWidget);
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pump(const Duration(milliseconds: 120));
    await t.pumpAndSettle();

    Future<void> hit(String s) async {
      final f = find.text(s).last;
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
      await t.pumpAndSettle();
    }

    // 3. 验证长期保留的 API Key 读取、更新与清除
    expect(find.text('已配置'), findsOneWidget);
    await hit('已配置');
    await t.enterText(find.byKey(const ValueKey('key')), 'updated-mock-key');
    await hit('保存配置');
    expect(state['apiKey'], 'updated-mock-key');

    await hit('已配置');
    await hit('清除已保存密钥');
    expect(state['apiKey'], '');
    expect(find.text('去配置'), findsOneWidget);

    // 4. 进入 FlClash 风格「主题」二级页面，验证自动/深色、纯黑、配色风格弹出菜单与选项卡动画
    await hit('主题');
    final themeRoute = ModalRoute.of(t.element(find.text('主题模式')));
    expect(themeRoute, isA<CardPageRoute<dynamic>>());
    expect(find.text('自动'), findsWidgets);

    t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await t.pumpAndSettle();
    expect(
      t.widget<PrismApp>(find.byType(PrismApp)).themeMode,
      ThemeMode.system,
    );
    t.platformDispatcher.clearPlatformBrightnessTestValue();

    await hit('深色');
    expect(lastPatch?['themeMode'], 'dark');
    expect(t.widget<PrismApp>(find.byType(PrismApp)).themeMode, ThemeMode.dark);

    await hit('纯黑');
    expect(lastPatch?['pureBlack'], true);

    await hit('鲜明');
    await hit('单色');
    expect(lastPatch?['colorStyle'], 'monochrome');

    await hit('淡入');
    expect(lastPatch?['tabAnim'], 'fade');

    await hit('自动');
    expect(lastPatch?['themeMode'], 'system');

    await t.tap(find.byKey(const ValueKey('secondary_back')).last);
    await t.pumpAndSettle();

    // 5. 多群多关键词配置：添加多个关键词、去重、移除与保存
    expect(parseTargetKeywords('吴健雄学院\n计算机班群, 数学班；吴健雄学院'), [
      '吴健雄学院',
      '计算机班群',
      '数学班',
    ]);
    await hit('群名关键词');
    await t.enterText(find.byKey(const ValueKey('target')), '吴健雄学院，计算机班群');
    await hit('添加');
    expect(find.text('已添加关键词（2）'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('target')), '教务通知');
    await hit('保存关键词');
    expect(state['target'], '吴健雄学院\n计算机班群\n教务通知');
    expect(find.text('3 个'), findsOneWidget);
  });
}
