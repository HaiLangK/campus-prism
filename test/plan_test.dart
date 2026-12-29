import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  test('只接受有原文依据和有效日期的 AI 多任务', () {
    final draft = {'raw': '先报名再提交', 'inbox': true, 'id': 'j'};
    Data obj = {
      'name': '计划',
      'steps': [
        {'name': '报名', 'date': '2027-01-01', 'evidence': '先报名'},
        {'name': '提交', 'date': '2027-01-03', 'evidence': '再提交'},
      ],
    };
    expect(
      parseAiResponseJson(draft, jsonEncode(obj))['aiSteps'],
      hasLength(2),
    );
    obj['steps'][1]['evidence'] = '模型虚构';
    expect(parseAiResponseJson(draft, jsonEncode(obj))['aiSteps'], isNull);
  });
  test('结果及已关联不进入待确认，部分加入保留', () {
    expect(Task({'quiet': true}).pendingReview, isFalse);
    expect(Task({'linked': true}).pendingReview, isFalse);
    expect(Task({'linked': true, 'partial': true}).pendingReview, isTrue);
  });
  for (final dark in [false, true]) {
    testWidgets('选择子任务和查看证据 $dark', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final state = {
        'items': [
          {
            'id': 'main',
            'inbox': true,
            'name': '测试拆分',
            'category': '需办理',
            'group': '学院',
            'steps': [
              for (int i = 1; i <= 3; i++)
                {
                  'name': '任务$i',
                  'raw': '原始通知$i',
                  'id': '$i',
                  'at': 1798341612345,
                  'confidence': 80,
                  'timeKind': 'deadline',
                },
            ],
          },
        ],
        'dark': dark,
        'quality': 2,
        'target': '学院',
        'connected': false,
      };
      Data? req;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridge, (call) async {
            if (call.method == 'plan') req = jsonDecode(call.arguments);
            return jsonEncode(state);
          });
      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
      await t.pumpAndSettle();
      Future<void> hit(String label) async {
        final f = find.text(label).last;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await hit('任务1 · 任务2 · 任务3');
      expect(find.textContaining('置信度 80%'), findsNWidgets(3));
      if (dark) await hit('任务2');
      await hit(dark ? '加入所选（1）' : '全部加入（3）');
      expect(req?['ids'], dark ? ['2'] : ['1', '2', '3']);
      expect(t.takeException(), isNull);
    });
  }
}
