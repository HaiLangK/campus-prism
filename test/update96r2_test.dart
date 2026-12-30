import 'dart:convert';

import 'package:campus_prism/main.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_ui/prism_ui.dart' show NavigationDock;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(bridge, null));

  test('只比对同版分享包，摘要不符时阻止安装', () {
    final digest = 'a' * 64;
    final info = ReleaseInfo.parse({
      'tag_name': 'v0.9.7',
      'assets': [
        {'name': 'CampusPrism-0.9.7-share.apk', 'digest': 'sha256:$digest'},
      ],
    });
    final local = {'version': '0.9.7', 'shareable': true, 'digest': digest};
    expect(info.matches(local), isTrue);
    expect(info.matches({...local, 'digest': 'b' * 64}), isFalse);
    expect(info.matches({...local, 'version': '1.0.1'}), isNull);
    expect(info.matches({...local, 'shareable': false}), isNull);
    expect(ReleaseInfo.parse({'tag_name': 'v0.9.6-R2'}).digest, isNull);
    expect(() => ReleaseInfo.parse({'tag_name': 'bad'}), throwsFormatException);
  });
  test('时段开始、结束和逾期边界', () {
    final begin = DateTime(2026, 12, 31, 23, 30), end = DateTime(2027, 1, 1, 1);
    final data = {
      'id': 'range',
      'at': begin.millisecondsSinceEpoch,
      'endAt': end.millisecondsSinceEpoch,
      'timed': true,
      'active': true,
      'timeKind': 'event',
    };
    final task = Task(data);
    expect(
      task.inProgressAt(begin.subtract(const Duration(minutes: 1))),
      isFalse,
    );
    expect(task.inProgressAt(begin), isTrue);
    expect(task.inProgressAt(end), isTrue);
    expect(task.isOverdueAt(end), isFalse);
    expect(task.isOverdueAt(end.add(const Duration(seconds: 1))), isTrue);
    expect(Task({...data, 'done': true}).inProgressAt(begin), isFalse);
    expect(
      Task({...data, 'timeKind': 'deadline'}).inProgressAt(begin),
      isFalse,
    );
  });
  testWidgets('跨天仍在进行的活动在次日出现一次，排除已完成和过期项', (t) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day - 1, 18);
    final base = {
      'at': start.millisecondsSinceEpoch,
      'endAt': now.add(const Duration(hours: 3)).millisecondsSinceEpoch,
      'active': true,
      'timed': true,
      'timeKind': 'event',
    };
    messenger.setMockMethodCallHandler(
      bridge,
      (_) async => jsonEncode({
        'quality': 0,
        'items': [
          {...base, 'id': 'one', 'name': '通宵观测'},
          {...base, 'id': 'two', 'name': '已完成的活动', 'done': true},
          {
            ...base,
            'id': 'three',
            'name': '旧活动',
            'endAt': start
                .add(const Duration(minutes: 30))
                .millisecondsSinceEpoch,
          },
        ],
      }),
    );
    await t.pumpWidget(const Preview());
    await t.pumpAndSettle();
    expect(find.text('通宵观测'), findsOneWidget);
    expect(find.text('跨天进行中 · 1 项'), findsOneWidget);
    expect(find.text('这一天还没有待办'), findsNothing);
    expect(find.text('旧活动'), findsNothing);
    expect(find.text('已完成的活动'), findsNothing);
  });

  for (final install in [true, false]) {
    testWidgets('本地更新预览必须明确确认或取消 $install', (t) async {
      t.view.physicalSize = const Size(320, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });
      final calls = <String>[];
      messenger.setMockMethodCallHandler(bridge, (call) async {
        calls.add(call.method);
        if (call.method == 'exportBackup') {
          return jsonEncode({'ok': true, 'count': 3});
        }
        if (call.method == 'pickUpdate')
          return jsonEncode({
            'token': 'test-apk',
            'version': '1.0.1',
            'size': 66000000,
            'digest': 'a' * 64,
            'shareable': true,
          });
        if (call.method == 'installUpdate' || call.method == 'discardUpdate')
          expect(call.arguments, 'test-apk');
        return jsonEncode({'quality': 0, 'items': [], 'canShareApk': false});
      });
      Future<void> click(String label) async {
        final f = find.text(label);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await t.pumpWidget(const Preview());
      await t.pumpAndSettle();
      t.widget<NavigationDock>(find.byType(NavigationDock)).onSelected(2);
      await t.pumpAndSettle();
      await click('更新与分享');
      expect(find.text('校园待办 Prism · $currentRelease'), findsOneWidget);
      await click('查看最新版本');
      expect(calls, contains('openLatest'));
      await click('选择安装包');
      expect(calls, isNot(contains('installUpdate')));
      expect(find.textContaining('将切换到分享版'), findsOneWidget);
      expect(find.textContaining('→ 1.0.1 ·'), findsOneWidget);
      await click('更新前导出备份');
      expect(
        find.byKey(const ValueKey('backup_export_privacy_warning')),
        findsOneWidget,
      );
      expect(calls, isNot(contains('exportBackup')));
      await click(install ? '继续导出' : '取消');
      expect(
        calls.where((c) => c == 'exportBackup'),
        hasLength(install ? 1 : 0),
      );
      expect(find.text('确认更新'), findsOneWidget);
      expect(calls, isNot(contains('installUpdate')));
      expect(calls, isNot(contains('discardUpdate')));
      await click(install ? '继续系统安装' : '取消更新');
      expect(calls, contains(install ? 'installUpdate' : 'discardUpdate'));
      expect(
        calls,
        isNot(contains(install ? 'discardUpdate' : 'installUpdate')),
      );
      expect(find.text('选择安装包'), findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}
