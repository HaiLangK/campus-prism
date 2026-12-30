import 'dart:io';

import 'package:campus_prism/main.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('仅允许下载新版、同名、大小合理且带摘要的分享包', () {
    ReleaseInfo release({
      String tag = 'v0.10.0',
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
      'https://github.com/HaiLangK/campus-prism/releases/download/v0.10.0/CampusPrism-0.10.0-share.apk',
    );
    expect(release(tag: 'v0.9.9').downloadable, isFalse);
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
