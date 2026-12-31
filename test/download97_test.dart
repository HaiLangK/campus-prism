import 'dart:io';

import 'package:campus_prism/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('正式更新不接收草稿、预发布和误标为正式的候选版', () {
    for (final data in [
      {'tag_name': 'v1.1.2', 'draft': true},
      {'tag_name': 'v1.1.2', 'prerelease': true},
      {'tag_name': 'v1.1.0-RC1', 'prerelease': false},
    ]) {
      expect(() => ReleaseInfo.stable(data), throwsFormatException);
    }
    for (final tag in ['v1.0.0', 'v1.0.0-R1', 'v1.1.2']) {
      expect(
        ReleaseInfo.stable({
          'tag_name': tag,
          'prerelease': false,
          'draft': false,
        }).tag,
        tag,
      );
    }
  });

  test('Flutter、更新页面和 APK 打包工程使用一致的版本', () {
    final version = File('pubspec.yaml')
        .readAsLinesSync()
        .singleWhere((s) => s.startsWith('version:'))
        .split(':')
        .last
        .trim()
        .split('+');
    expect(version.first, currentRelease);
    final gradle = File('pack/build.gradle.kts').readAsStringSync();
    expect(
      RegExp(r'versionName\s*=\s*"([^"]+)"').firstMatch(gradle)?.group(1),
      currentRelease,
    );
    expect(
      RegExp(r'versionCode\s*=\s*(\d+)').firstMatch(gradle)?.group(1),
      version[1],
    );
  });

  test('仅允许下载新版、同名、大小合理且带摘要的分享包', () {
    ReleaseInfo release({
      String tag = 'v1.1.2',
      String suffix = 'share',
      int size = 42,
      String? digest,
    }) => ReleaseInfo.parse({
      'tag_name': tag,
      'body': '## 新增功能',
      'assets': [
        {
          'name': 'CampusPrism-${tag.substring(1)}-$suffix.apk',
          'size': size,
          'digest': digest ?? 'sha256:${'a' * 64}',
          'browser_download_url': 'https://example.org/wrong',
        },
      ],
    });
    expect(release().downloadable, isTrue);
    expect(release().notes, '新增功能');
    expect(
      release().downloadUri.toString(),
      'https://github.com/HaiLangK/campus-prism/releases/download/v1.1.2/CampusPrism-1.1.2-share.apk',
    );
    expect(release(tag: 'v0.9.9').downloadable, isFalse);
    expect(release(tag: 'v1.0.0-RC2').downloadable, isFalse);
    expect(release(tag: 'v1.0.0').downloadable, isFalse);
    expect(release(suffix: 'private').downloadable, isFalse);
    expect(release(size: 0).downloadable, isFalse);
    expect(release(size: 268435457).downloadable, isFalse);
    expect(release(digest: 'sha256:bad').downloadable, isFalse);
  });
  test('流式写入报告进度并拒绝截断、超长和中断', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/test.part');
    final progress = <int>[];
    Future<void> save(int n) => saveReleaseStream(
      Stream.fromIterable([
        [1],
        [2, 3, 4],
      ]),
      file,
      n,
      progress.add,
    );
    await save(4);
    expect(progress, [25, 100]);
    expect(await file.readAsBytes(), [1, 2, 3, 4]);
    for (final n in [0, 3, 5]) {
      await expectLater(save(n), throwsFormatException);
    }
    await expectLater(
      saveReleaseStream(
        Stream.error(const SocketException('cancel')),
        file,
        4,
        progress.add,
      ),
      throwsA(isA<SocketException>()),
    );
  });
}
