import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  Map<String, dynamic> baseState({
    bool shared = true,
    bool preset = true,
    String apiKey = '',
    String endpoint = sharedEndpoint,
    String model = sharedModel,
    bool dark = false,
    List<Map<String, dynamic>>? items,
    Map<String, dynamic>? autoAi,
  }) => {
    'items': items ?? <Map<String, dynamic>>[],
    'dark': dark,
    'themeMode': dark ? 'dark' : 'light',
    'quality': 0,
    'target': '计算机学院通知群',
    'auto': false,
    'connected': true,
    'preset': preset,
    'shared': shared,
    'hasSavedCustom': false,
    'savedCustomModel': '',
    'endpoint': endpoint,
    'model': model,
    'apiKey': apiKey,
    if (autoAi != null) 'autoAi': autoAi,
  };

  Future<void> tapText(WidgetTester t, String text) async {
    final f = find.text(text).last;
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets('默认仅本地、知情同意开启智能辅助/全自动、配额配置与关闭流程', (t) async {
    final autoCalls = <Map<String, dynamic>>[];
    final state = baseState(
      autoAi: {
        'mode': 'off',
        'consent': false,
        'consentAt': 0,
        'consentProvider': '',
        'providerLabel': '共享 AI · glm-4.7-flash',
        'providerReady': true,
        'revoked': false,
        'revokedReason': '',
        'dailyLimit': 20,
        'usedToday': 3,
        'cacheHitsToday': 1,
        'failedToday': 0,
        'pendingCount': 2,
        'lastError': '',
      },
    );

    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'autoAi') {
        final patch = Map<String, dynamic>.from(
          jsonDecode(call.arguments as String) as Map,
        );
        autoCalls.add(patch);
        final auto = Map<String, dynamic>.from(state['autoAi'] as Map);
        if (patch.containsKey('dailyLimit')) {
          auto['dailyLimit'] = patch['dailyLimit'];
        }
        if (patch.containsKey('mode')) {
          final m = patch['mode'].toString();
          auto['mode'] = m;
          auto['consent'] = m != 'off' && patch['consent'] == true;
          auto['consentProvider'] = auto['consent'] == true
              ? auto['providerLabel']
              : '';
          auto['revoked'] = false;
          auto['revokedReason'] = '';
        }
        state['autoAi'] = auto;
      }
      return jsonEncode(state);
    });

    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();

    // Open Settings -> AI form
    t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
    await t.pumpAndSettle();
    await tapText(t, '共享可用');

    expect(find.byKey(const ValueKey('auto_ai_settings_card')), findsOneWidget);
    expect(find.text('新监听通知自动 AI'), findsOneWidget);
    expect(
      find.text('今日自动提炼：3 / 20 次 · 缓存命中 1 · 队列待处理 2（仅计自动提炼）'),
      findsOneWidget,
    );
    expect(autoCalls, isEmpty);

    // Tap 智能辅助 -> must show explicit informed consent sheet first
    final assistSegment = find.descendant(
      of: find.byKey(const ValueKey('auto_ai_mode_selector')),
      matching: find.text('智能辅助'),
    );
    await t.ensureVisible(assistSegment);
    await t.pumpAndSettle();
    await t.tap(assistSegment);
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('auto_ai_consent_sheet')), findsOneWidget);
    expect(find.text('确认开启自动 AI（智能辅助）'), findsOneWidget);
    expect(find.textContaining('不回溯历史'), findsOneWidget);
    expect(find.textContaining('绝不上传本地附图'), findsOneWidget);
    expect(find.textContaining('配置变更即撤销'), findsOneWidget);

    // Cancel keeps off and does not invoke autoAi bridge
    await tapText(t, '取消');
    expect(find.byKey(const ValueKey('auto_ai_consent_sheet')), findsNothing);
    expect(autoCalls, isEmpty);

    // Tap again and explicitly consent
    await t.ensureVisible(assistSegment);
    await t.pumpAndSettle();
    await t.tap(assistSegment);
    await t.pumpAndSettle();
    await tapText(t, '同意并开启');

    expect(autoCalls.length, 1);
    expect(autoCalls.last, {'mode': 'assist', 'consent': true});
    expect(find.textContaining('已授权服务：共享 AI · glm-4.7-flash'), findsOneWidget);

    // Broadening consent to all new matches needs confirmation
    final autoSegment = find.descendant(
      of: find.byKey(const ValueKey('auto_ai_mode_selector')),
      matching: find.text('全自动'),
    );
    await t.ensureVisible(autoSegment);
    await t.pumpAndSettle();
    await t.tap(autoSegment);
    await t.pumpAndSettle();
    expect(autoCalls.length, 1);
    expect(find.text('确认开启自动 AI（全自动）'), findsOneWidget);
    await tapText(t, '同意并开启');
    expect(autoCalls.length, 2);
    expect(autoCalls.last, {'mode': 'auto', 'consent': true});

    // Change daily limit via picker
    final limitPicker = find.byKey(const ValueKey('auto_ai_limit_picker'));
    await t.ensureVisible(limitPicker);
    await t.pumpAndSettle();
    await t.tap(limitPicker);
    await t.pumpAndSettle();
    await tapText(t, '50 次/日');
    expect(autoCalls.last, {'dailyLimit': 50});
    expect(
      find.text('今日自动提炼：3 / 50 次 · 缓存命中 1 · 队列待处理 2（仅计自动提炼）'),
      findsOneWidget,
    );

    // Turn back to 仅本地 -> revokes consent
    final offSegment = find.descendant(
      of: find.byKey(const ValueKey('auto_ai_mode_selector')),
      matching: find.text('仅本地'),
    );
    await t.ensureVisible(offSegment);
    await t.pumpAndSettle();
    await t.tap(offSegment);
    await t.pumpAndSettle();
    expect(autoCalls.last, {'mode': 'off', 'consent': false});
    expect(t.takeException(), isNull);
  });

  testWidgets('未配置可用 AI 服务时阻止开启自动 AI，配置变更撤销后展示警告横幅', (t) async {
    final autoCalls = <Map<String, dynamic>>[];
    final state = baseState(
      shared: false,
      preset: false,
      apiKey: '',
      autoAi: {
        'mode': 'off',
        'consent': false,
        'providerLabel': '',
        'providerReady': false,
        'revoked': true,
        'revokedReason': 'AI 服务配置已变更，自动提炼已暂停，请重新确认授权',
        'dailyLimit': 20,
        'usedToday': 0,
        'cacheHitsToday': 0,
        'pendingCount': 0,
        'lastError': '',
      },
    );

    messenger.setMockMethodCallHandler(bridge, (call) async {
      if (call.method == 'autoAi') {
        autoCalls.add(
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
    expect(find.text('自动 AI 已因配置变更暂停，点击重新确认'), findsOneWidget);

    await tapText(t, '去配置');
    expect(
      find.byKey(const ValueKey('auto_ai_revoked_banner')),
      findsOneWidget,
    );
    expect(find.text('AI 服务配置已变更，自动提炼已暂停，请重新确认授权'), findsOneWidget);

    final assistSegment = find.descendant(
      of: find.byKey(const ValueKey('auto_ai_mode_selector')),
      matching: find.text('智能辅助'),
    );
    await t.ensureVisible(assistSegment);
    await t.pumpAndSettle();
    await t.tap(assistSegment);
    await t.pumpAndSettle();

    expect(find.byKey(const ValueKey('auto_ai_consent_sheet')), findsNothing);
    expect(find.text('请先启用共享 AI 或保存个人 API Key，再开启自动提炼'), findsOneWidget);
    expect(autoCalls, isEmpty);
    expect(t.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('通知详情展示自动 AI 结果、多任务步骤与配额回退，并保留手动 AI (dark=$dark)', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 760);
      t.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });

      final now = DateTime.now().millisecondsSinceEpoch;
      Map<String, dynamic>? planReq;
      final items = <Map<String, dynamic>>[
        {
          'id': 'auto-multi',
          'inbox': true,
          'active': false,
          'group': '计算机学院通知群',
          'sender': '教务老师',
          'threadRev': 'rev-1',
          'name': '科研立项与答辩',
          'raw': '请于1月5日18:00前提交立项书，1月12日14:00在教一201现场答辩。',
          'note': '含立项书提交与答辩两项关键节点',
          'tag': '活动竞赛',
          'category': '需办理',
          'source': '自动 AI',
          'at': now + 86400000,
          'created': now,
          'updated': now,
          'confidence': 91,
          'needsConfirm': true,
          'steps': [
            {
              'id': 'step-submit',
              'name': '提交立项书',
              'raw': '1月5日18:00前提交立项书',
              'at': now + 86400000,
              'timed': true,
              'timeKind': 'deadline',
              'confidence': 92,
            },
            {
              'id': 'step-defense',
              'name': '现场答辩',
              'raw': '1月12日14:00在教一201现场答辩',
              'at': now + 86400000 * 7,
              'timed': true,
              'timeKind': 'event',
              'confidence': 90,
            },
          ],
          'autoAi': {
            'status': 'done',
            'relevance': 'high',
            'priority': 'high',
            'summary': '含立项书提交与答辩两项关键节点',
            'model': 'glm-4.7-flash',
            'cached': false,
            'updatedAt': now,
            'reason': '',
          },
        },
        {
          'id': 'auto-quota',
          'inbox': true,
          'active': false,
          'group': '计算机学院通知群',
          'sender': '辅导员',
          'threadRev': 'rev-2',
          'name': '【事务通知】本周提交安全承诺书',
          'raw': '请各位同学本周内提交安全承诺书至辅导员办公室。',
          'note': '请各位同学本周内提交安全承诺书至辅导员办公室。',
          'tag': '事务通知',
          'category': '需办理',
          'source': '本地规则',
          'timeKind': 'unknown',
          'at': now - 60000,
          'created': now - 60000,
          'updated': now - 60000,
          'confidence': 50,
          'needsConfirm': true,
          'confirmReason': '未明确具体日期或时间，请核对原文',
          'autoAi': {
            'status': 'quota',
            'reason': '今日自动 AI 额度已达上限（20/20），已保留本地解析',
            'updatedAt': now - 60000,
          },
        },
      ];

      final state = baseState(
        dark: dark,
        items: items,
        autoAi: {
          'mode': 'assist',
          'consent': true,
          'consentProvider': '共享 AI · glm-4.7-flash',
          'providerLabel': '共享 AI · glm-4.7-flash',
          'providerReady': true,
          'revoked': false,
          'dailyLimit': 20,
          'usedToday': 20,
          'cacheHitsToday': 2,
          'pendingCount': 0,
        },
      );

      messenger.setMockMethodCallHandler(bridge, (call) async {
        if (call.method == 'plan') {
          planReq = Map<String, dynamic>.from(
            jsonDecode(call.arguments as String) as Map,
          );
        }
        return jsonEncode(state);
      });

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();

      // Switch to Inbox tab
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
      await t.pumpAndSettle();

      // Open multi-task notice refined by auto AI
      await tapText(t, '提交立项书 · 现场答辩');
      expect(find.byKey(const ValueKey('auto_ai_detail_card')), findsOneWidget);
      expect(find.text('自动 AI'), findsOneWidget);
      expect(find.text('高优先'), findsOneWidget);
      expect(find.text('高相关'), findsOneWidget);
      expect(find.text('自动 AI 提炼结果'), findsOneWidget);
      expect(find.text('关联任务 · 2'), findsOneWidget);
      // Manual AI button stays available
      expect(find.text('发至智谱提炼'), findsOneWidget);

      // Compatible with existing NoticePlan multi-task action
      await tapText(t, '全部加入（2）');
      expect(planReq?['op'], 'add');
      expect(planReq?['ids'], ['step-submit', 'step-defense']);

      // Go back and open quota-fallback notice
      await t.tap(find.byKey(const ValueKey('secondary_back')));
      await t.pumpAndSettle();

      await tapText(t, '【事务通知】本周提交安全承诺书');
      expect(find.text('自动额度已满 · 本地'), findsOneWidget);
      expect(find.text('今日自动 AI 额度已达上限（20/20），已保留本地解析'), findsOneWidget);
      // Manual AI remains available even when auto quota is full
      expect(find.text('发至智谱提炼'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
