import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  for (final dark in [true, false])
    for (final submit in [true, false]) {
      testWidgets('通知本地复核 主题 $dark 提交 $submit', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 740);
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(() {
          t.view.resetPhysicalSize();
          t.view.resetDevicePixelRatio();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final items = [
          for (int i = 1; i <= 2; i++)
            {
              'id': 'n$i',
              'name': '通知$i',
              'raw': i == 1 ? '明天晚上开班会' : '地点在教三301',
              'created': i,
              'group': '测试学院',
              'sender': '班长',
              'inbox': true,
              'at': DateTime.now().millisecondsSinceEpoch,
            },
        ];
        final calls = <String>[];
        final parsed = <String>[];
        List? written;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bridge, (call) async {
              calls.add(call.method);
              if (call.method == 'parse') {
                parsed.add(call.arguments as String);
                return jsonEncode({
                  'name': '事项',
                  'at': DateTime.now().millisecondsSinceEpoch,
                  'raw': call.arguments,
                  'timed': true,
                });
              }
              if (call.method == 'savePreview')
                written = jsonDecode(call.arguments)['items'];
              return jsonEncode({'items': items, 'dark': dark, 'quality': 2});
            });
        await t.pumpWidget(const Preview());
        await t.pumpAndSettle();
        t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(1);
        await t.pumpAndSettle();
        await t.longPress(find.text('通知2').last);
        await t.pumpAndSettle();
        Future<void> tap(String label) async {
          final f = find.text(label).last;
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        await tap('全选');
        await tap('合并拆分提炼');
        expect(find.text('合并与拆分提炼'), findsOneWidget);
        expect(find.text('AI 提炼'), findsNothing);
        if (submit) {
          await tap('按换行拆分');
          await tap('本地提炼');
          expect(parsed, ['明天晚上开班会', '地点在教三301']);
          expect(find.text('本地提炼预览 · 2 项'), findsOneWidget);
          await tap('加入所选待办（2）');
          expect(written, hasLength(2));
          expect(written!.first['raw'], contains('班长'));
          expect(calls.where((v) => v == 'savePreview'), hasLength(1));
          expect(t.takeException(), isNull);
          return;
        }
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.text('合并与拆分提炼'), findsNothing);
        expect(
          calls.where(
            (v) => ['savePreview', 'save', 'bulk', 'parse', 'plan'].contains(v),
          ),
          isEmpty,
        );
        expect(t.takeException(), isNull);
      });
    }
}
