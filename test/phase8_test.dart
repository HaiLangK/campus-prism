import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  test('取景在边缘、缩放及保存后保持覆盖', () {
    for (final image in [const Size(1600, 800), const Size(400, 1600)]) {
      const frame = Size(360, 272);
      const center = Offset(180, 136);
      const view = CropView();
      final larger = view.move(image, frame, center, center, 3);
      expect(larger.x, closeTo(.5, .0001));
      expect(larger.y, closeTo(.5, .0001));
      final moved = larger.move(
        image,
        frame,
        center,
        const Offset(-9000, 9000),
        1,
      );
      expect(moved.x, 1);
      expect(moved.y, 0);
      final saved = CropView.from({
        'wallX': moved.x,
        'wallY': moved.y,
        'wallZoom': moved.zoom,
      });
      expect(saved.zoom, 3);
      expect(saved.move(image, frame, center, center, 6).zoom, 6);
      expect(saved.move(image, frame, center, center, .02).zoom, 1);
    }
  });
  test('智谱关闭思考，不改自定义接口请求', () {
    Data state = {
      'model': 'glm-4.7-flash',
      'endpoint': 'https://open.bigmodel.cn/api/paas/v4',
    };
    expect(buildAiRequestBody({}, state)['thinking'], {'type': 'disabled'});
    state['endpoint'] = 'https://example.org';
    expect(buildAiRequestBody({}, state).containsKey('thinking'), false);
  });
  test('限流退避后成功，认证错误不重试', () async {
    int calls = 0;
    final delays = <int>[];
    final data = await retryAi(
      {},
      () async => (
        status: ++calls < 3 ? 429 : 200,
        text: jsonEncode({
          'choices': [
            {
              'message': {
                'content': jsonEncode({'name': '已恢复'}),
              },
            },
          ],
        }),
        waitSeconds: null,
      ),
      sleep: (d) async {
        delays.add(d.inSeconds);
      },
    );
    expect(data['name'], '已恢复');
    expect(delays, [4, 12]);
    calls = 0;
    await expectLater(
      retryAi({}, () async {
        calls++;
        return (status: 401, text: '', waitSeconds: null);
      }),
      throwsFormatException,
    );
    expect(calls, 1);
  });
  test('持续限流只重试两次并回退', () async {
    int calls = 0;
    final answer = await refineWithFallback(
      {'name': '原文'},
      {},
      'mock',
      aiCaller: (d, _, _) => retryAi(d, () async {
        calls++;
        return (status: 429, text: '', waitSeconds: 1);
      }, sleep: (_) async {}),
    );
    expect(calls, 3);
    expect(answer.fellBack, true);
  });
  for (final dark in [true, false]) {
    testWidgets('左滑、长按、全选、归档及移回 $dark', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 800);
      t.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final items = [
        for (int i = 1; i <= 3; i++)
          <String, dynamic>{
            'id': '$i',
            'name': '通知$i',
            'created': i,
            'active': true,
            'inbox': true,
            'at': DateTime.now().millisecondsSinceEpoch,
          },
      ];
      final ops = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(bridge, (call) async {
            if (call.method == 'bulk') {
              final j = jsonDecode(call.arguments);
              ops.add(j['op']);
              for (final v in items.where((i) => j['ids'].contains(i['id']))) {
                if (j['op'] == 'complete')
                  v['done'] = true;
                else
                  v['archived'] = j['op'] == 'archive';
              }
            }
            return jsonEncode({'items': items, 'dark': dark, 'quality': 2});
          });
      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      Future<void> tap(String text) async {
        final f = find.text(text).last;
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.drag(find.text('通知1').first, const Offset(-145, 0));
      await t.pumpAndSettle();
      await tap('完成');
      expect(ops, ['complete']);
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
      await t.pumpAndSettle();
      await t.longPress(find.text('通知3').last);
      await t.pumpAndSettle();
      await tap('全选');
      expect(find.text('已选 3 项'), findsOneWidget);
      await tap('归档所选');
      expect(items.every((i) => i['archived'] == true), true);
      await tap('归档');
      await t.longPress(find.text('通知3').last);
      await t.pumpAndSettle();
      await tap('移回通知箱');
      expect(ops, ['complete', 'archive', 'unarchive']);
      expect(t.takeException(), isNull);
    });
  }
}
