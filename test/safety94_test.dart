import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart';

void main() {
  test('回收站期限以删除时间计算', () {
    final now = DateTime(2027, 2, 1, 12);
    String label(int hours) => trashExpiryLabel(
      now.subtract(Duration(hours: hours)).millisecondsSinceEpoch,
      now: now,
    );
    expect(label(0), contains('30 天'));
    expect(label(719), contains('不足 1 天'));
    expect(label(720), contains('到期'));
  });
  for (final dark in [false, true]) {
    for (final backup in [false, true]) {
      testWidgets('R3 小屏大字 备份 $backup 深色 $dark', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 680);
        t.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(() {
          t.view.resetDevicePixelRatio();
          t.view.resetPhysicalSize();
          t.platformDispatcher.clearTextScaleFactorTestValue();
        });
        final items = [
          for (int i = 1; i <= 3; i++)
            {
              'id': 'r$i',
              'name': '测试待办$i',
              'active': true,
              'at': DateTime.now().millisecondsSinceEpoch,
              'deletedAt': DateTime.now().millisecondsSinceEpoch,
            },
        ];
        final ops = <String>[];
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(bridge, (call) async {
              if (call.method.startsWith('trash')) {
                ops.add(call.method);
                if (call.method == 'trashClear') {
                  items.clear();
                } else {
                  items.removeWhere((v) => v['id'] == call.arguments);
                }
              }
              if (call.method == 'exportBackup') {
                ops.add(call.method);
                return jsonEncode({'ok': dark, 'count': 2});
              }
              return jsonEncode({
                'items': [],
                'trash': items,
                'dark': dark,
                'quality': 2,
              });
            });
        await t.pumpWidget(const Preview());
        await t.pumpAndSettle();
        t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
        await t.pumpAndSettle();
        Future<void> hit(String key) async {
          final f = find.byKey(ValueKey(key)).last;
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        if (backup) {
          await hit('settings_import_row');
          await hit('backup_export_btn');
          expect(
            find.byKey(const ValueKey('backup_export_privacy_warning')),
            findsOneWidget,
          );
          expect(ops, isEmpty);
          await hit('backup_export_confirm_btn');
          expect(ops, ['exportBackup']);
          expect(
            find.textContaining('备份导出完成'),
            dark ? findsOneWidget : findsNothing,
          );
        } else {
          await hit('settings_trash_row');
          await hit('trash_purge_r1');
          expect(ops, isEmpty);
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(ops, isEmpty);
          await hit('trash_restore_r1');
          await hit('trash_purge_r2');
          await hit('trash_purge_confirm_btn');
          await hit('trash_clear_btn');
          expect(ops, ['trashRestore', 'trashPurge']);
          await hit('trash_clear_confirm_btn');
          expect(ops.last, 'trashClear');
          expect(find.text('回收站为空'), findsOneWidget);
        }
        expect(t.takeException(), isNull);
      });
    }
  }
}
