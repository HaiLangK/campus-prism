part of 'main.dart';

int checkedRangeEnd(DateTime start, String clock, String date, String time) {
  if (clock.isEmpty || time.isEmpty)
    throw const FormatException('请为开始和结束都选择具体时间');
  final end = _tryParseDateTimeMillis(date, time);
  if (end <= 0 || date.length != 10) throw const FormatException('请检查结束日期和时间');
  if (end <= start.millisecondsSinceEpoch)
    throw const FormatException('结束时间必须晚于开始时间，跨夜请调整结束日期');
  return end;
}

String publicTaskText(Task t) => [
  t.name,
  '${ymd(t.at)} ${t.time}${t.timeKind == "deadline" ? " 截止" : ""}',
  if (t.place != '未指定地点') t.place,
].join('\n');

const currentRelease = '1.0.0';
final _versionPattern = RegExp(
  r'^[vV]?(\d{1,5})\.(\d{1,5})\.(\d{1,5})(?:-(RC|R)([1-9]\d{0,4}))?$',
);

List<int> _versionParts(String tag) {
  final match = _versionPattern.firstMatch(tag);
  if (match == null) throw const FormatException('无法识别发布版本，请查看发布页');
  return [
    for (var i = 1; i <= 3; i++) int.parse(match[i]!),
    switch (match[4]) {
      'RC' => -1,
      'R' => 1,
      _ => 0,
    },
    int.parse(match[5] ?? '0'),
  ];
}

final _currentParts = _versionParts(currentRelease);
int compareRelease(String tag) {
  final other = _versionParts(tag);
  for (var i = 0; i < other.length; i++) {
    final diff = other[i] - _currentParts[i];
    if (diff != 0) return diff;
  }
  return 0;
}

class ReleaseInfo {
  const ReleaseInfo(this.tag, this.digest, {this.size = 0, this.notes = ''});
  final int size;
  final String notes;
  bool get downloadable =>
      digest != null &&
      size > 0 &&
      size <= 256 * 1024 * 1024 &&
      compareRelease(tag) > 0;
  Uri get downloadUri => Uri.https(
    'github.com',
    '/HaiLangK/campus-prism/releases/download/$tag/CampusPrism-${tag.substring(1)}-share.apk',
  );
  final String tag;
  final String? digest;
  factory ReleaseInfo.stable(Data json) {
    final release = ReleaseInfo.parse(json);
    if (json['draft'] == true ||
        json['prerelease'] == true ||
        release.tag.contains('-RC')) {
      throw const FormatException('此版本尚未正式发布，请查看历史版本');
    }
    return release;
  }

  factory ReleaseInfo.parse(Data json) {
    final tag = json['tag_name'];
    if (tag is! String ||
        !tag.startsWith('v') ||
        !_versionPattern.hasMatch(tag))
      throw const FormatException('无法识别发布版本，请查看发布页');
    String? digest;
    int size = 0;
    final assets = json['assets'];
    if (assets is List) {
      final expected = 'CampusPrism-${tag.substring(1)}-share.apk';
      for (final asset in assets.whereType<Map>()) {
        if (asset['name'] != expected) continue;
        if (asset['size'] is int) size = asset['size'];
        final value = asset['digest'];
        if (value is String && RegExp(r'^sha256:[a-f0-9]{64}$').hasMatch(value))
          digest = value.substring(7);
      }
    }
    final body = (json['body'] ?? '')
        .toString()
        .replaceAll(RegExp(r'^#+ *', multiLine: true), '')
        .trim();
    return ReleaseInfo(tag, digest, size: size, notes: body);
  }
  bool? matches(Data? candidate) {
    if (candidate == null ||
        candidate['shareable'] != true ||
        digest == null ||
        tag != 'v${candidate['version']}')
      return null;
    return candidate['digest'] == digest;
  }
}

Future<void> saveReleaseStream(
  Stream<List<int>> stream,
  File file,
  int expected,
  void Function(int) progress,
) async {
  if (expected <= 0 || expected > 256 * 1024 * 1024)
    throw const FormatException('安装包大小异常');
  int received = 0;
  final sink = file.openWrite();
  try {
    await sink.addStream(
      stream.map((chunk) {
        received += chunk.length;
        if (received > expected)
          throw const FormatException('下载内容超过标注大小，请重新检查更新');
        progress(received * 100 ~/ expected);
        return chunk;
      }),
    );
    if (received != expected) throw const FormatException('下载不完整，请重试');
  } catch (_) {
    // addStream may already have closed the file on a stream error.
    try {
      await sink.close();
    } on FileSystemException {}
    rethrow;
  }
  await sink.close();
}

extension Release95 on _Home {
  void stopDownload() {
    final client = downloadClient;
    downloadClient = null;
    client?.close(force: true);
  }

  void downloadRelease(ReleaseInfo info) => run(() async {
    if (!info.downloadable || updatePreview != null) return;
    final route = _routeStack.last;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 12);
    downloadPercent.value = 0;
    refresh(() => downloadClient = client);
    bool active() =>
        mounted && downloadClient == client && _routeStack.lastOrNull == route;
    File? file;
    try {
      file = File((await native('downloadPath'))['path'] as String);
      if (!active()) return;
      final req = await client.getUrl(info.downloadUri);
      req.headers.set('User-Agent', 'CampusPrism-Android');
      final res = await req.close().timeout(const Duration(seconds: 25));
      if (res.statusCode != 200 ||
          res.redirects.any((r) => r.location.scheme == 'http'))
        throw const FormatException('下载失败，请打开发布页重试');
      await saveReleaseStream(
        res.timeout(const Duration(seconds: 25)),
        file,
        info.size,
        (v) {
          if (active()) downloadPercent.value = v;
        },
      );
      if (!active()) return;
      final candidate = await native('verifyDownload');
      if (!active() || info.matches(candidate) != true) {
        if (candidate['token'] != null)
          await native('discardUpdate', candidate['token']);
        if (active())
          throw const FormatException('版本、类型或 SHA-256 与 GitHub 不符，已丢弃安装包');
        return;
      }
      refresh(() => updatePreview = candidate);
    } catch (e) {
      if (!active()) return;
      if (e is FormatException || e is PlatformException) rethrow;
      throw const FormatException('下载中断，请检查网络和剩余空间，或打开发布页下载');
    } finally {
      client.close(force: true);
      if (file != null) {
        try {
          await file.delete();
        } on FileSystemException {}
      }
      if (downloadClient == client) downloadClient = null;
    }
  });

  void checkRelease() => run(() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    final route = _routeStack.last;
    try {
      final info = await (() async {
        final req = await client.getUrl(
          Uri.https(
            'api.github.com',
            '/repos/HaiLangK/campus-prism/releases/latest',
          ),
        );
        req.headers.set('User-Agent', 'CampusPrism-Android');
        final res = await req.close();
        if (res.statusCode != 200)
          throw const FormatException('暂时无法读取版本，请尝试打开发布页或选择本地安装包');
        return ReleaseInfo.stable(
          jsonDecode(await res.transform(utf8.decoder).join()) as Data,
        );
      })().timeout(const Duration(seconds: 15));
      if (mounted && _routeStack.lastOrNull == route)
        refresh(() => latestRelease = info);
    } on TimeoutException {
      throw const FormatException('检查超时，可打开发布页或选择本地安装包');
    } on SocketException {
      throw const FormatException('无法连接 GitHub，请检查网络或选择本地安装包');
    } finally {
      client.close(force: true);
    }
  });

  void suggestEnd() {
    if (!rangeMode || endEdited || value('time').isEmpty) return;
    final ms = _tryParseDateTimeMillis(value('date'), value('time'));
    if (ms <= 0) return;
    final end = DateTime.fromMillisecondsSinceEpoch(ms)
        .add(const Duration(hours: 1));
    fields['endDate']!.text = ymd(end);
    fields['endTime']!.text = hm(end);
  }

  List<Widget> timeControls() {
    final selected = rangeMode ? 'range' : draft['timeKind'] ?? 'event';
    return [
      txt('时间性质', 13, color: muted, weight: 6),
      const SizedBox(height: 6),
      for (final row in [
        [('event', '活动开始'), ('range', '起止时间')],
        [('deadline', '截止时间'), ('unknown', '未定')],
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              for (final (id, label) in row) ...[
                if (id == row.last.$1) const SizedBox(width: 8),
                Expanded(
                  child: action(
                    label,
                    () => refresh(() {
                      rangeMode = id == 'range';
                      draft['timeKind'] = rangeMode ? 'event' : id;
                      if (rangeMode) {
                        if (value('time').isEmpty)
                          fields['time']!.text = '09:00';
                        suggestEnd();
                      }
                    }),
                    primary: selected == id,
                  ),
                ),
              ],
            ],
          ),
        ),
      if (rangeMode) txt('开始时间 · 按此时间提醒', 13, color: blue, weight: 6),
      scheduleEditor(),
      if (rangeMode) ...[
        txt('结束时间', 13, color: blue, weight: 6),
        SchedulePickerSection(
          key: const ValueKey('endPicker'),
          dateController: fields['endDate']!,
          timeController: fields['endTime']!,
          referenceNow: now,
          onChanged: () => refresh(() => endEdited = true),
        ),
      ],
    ];
  }

  void shareText(String text) => run(() async {
    await native('shareText', text);
  });
  Widget info95(String title, String description, List<Widget> actions) => tile(
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        txt(title, 17, weight: 7),
        const SizedBox(height: 6),
        txt(description, 14, color: muted),
        for (final button in actions) ...[const SizedBox(height: 12), button],
      ],
    ),
  );
  List<Widget> guideBody() => [
    info95(
      '从第一条待办开始',
      '点首页的加号，在标题里试试「明天下午三点到五点 组会 @教一楼」。核对后点「应用识别结果」，也可以手动设置起止时间或截止时间。',
      [
        action('新建待办', () {
          popToRoot();
          add();
        }, primary: true),
      ],
    ),
    info95(
      '把群通知变成待办',
      '在通知箱粘贴消息即可离线提炼，核对后再加入待办。QQ 监听需要另行授权，在线 AI 会把正文发送给服务商。',
      [action('粘贴通知', () => showForm('paste', {}))],
    ),
    info95('让提醒按时到达', '到「设置 → 提醒自检」检查通知权限和后台限制。换机前，可在「备份与恢复」导出数据。', [
      action('提醒自检', () => pushSecondary('reminders')),
    ]),
    action('进入首页', () {
      popToRoot();
      switchPage(0);
    }),
  ];

  void pickPackage() => run(() async {
    final route = _routeStack.last;
    final result = await native('pickUpdate');
    if (result['token'] == null) return;
    if (!mounted || _routeStack.lastOrNull != route) {
      await native('discardUpdate', result['token']);
      return;
    }
    refresh(() => updatePreview = result);
  });

  void finishPackage(bool install) => run(() async {
    final candidate = updatePreview;
    if (candidate == null ||
        (install && latestRelease?.matches(candidate) == false))
      return;
    try {
      await native(
        install ? 'installUpdate' : 'discardUpdate',
        candidate['token'],
      );
    } finally {
      if (identical(candidate, updatePreview)) {
        refresh(() => updatePreview = null);
      }
    }
  });

  List<Widget> releaseBody() {
    final preview = updatePreview;
    final localShare = config['canShareApk'] == true;
    final latest = latestRelease;
    final matched = latest?.matches(preview);
    final edition = localShare ? '分享版' : '自用版';
    return [
      info95(
        '校园待办 Prism · $currentRelease',
        '当前为$edition。点「检查更新」查询 GitHub 正式版，不会上传待办或通知。',
        [
          if (latest != null)
            feedbackBanner(switch (compareRelease(latest.tag)) {
              > 0 => '发现新版 ${latest.tag}',
              0 => '已是最新正式版 · ${latest.tag}',
              _ => '当前版本高于 GitHub 正式版 ${latest.tag}',
            }, accent: blue),
          if (latest != null && compareRelease(latest.tag) > 0) ...[
            if (latest.notes.isNotEmpty)
              Text(
                latest.notes,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 13, height: 1.45),
              ),
            if (!localShare)
              feedbackBanner(
                'GitHub 仅提供分享版。安装后将不再内置共享 AI 凭据，保留自用版请使用本地安装包。',
                accent: amber,
              ),
            if (downloadClient != null)
              ValueListenableBuilder<int>(
                valueListenable: downloadPercent,
                builder: (_, percent, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    txt(
                      percent == 100 ? '正在校验安装包…' : '正在下载 · $percent%',
                      14,
                      color: blue,
                      weight: 6,
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: ColoredBox(
                        color: subtleFill,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: percent / 100,
                            child: Container(height: 6, color: blue),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    action('取消下载', stopDownload),
                  ],
                ),
              )
            else if (latest.downloadable && preview == null)
              action(
                '下载分享版 · ${(latest.size / 1048576).toStringAsFixed(1)} MiB',
                () => downloadRelease(latest),
                primary: true,
                enabled: !busy,
              )
            else if (!latest.downloadable)
              txt('未找到可校验的分享版，请查看发布页。', 13, color: muted),
          ],
          action(
            '检查更新',
            checkRelease,
            primary: latest?.downloadable != true,
            enabled: !busy,
          ),
          action(
            '查看最新版本',
            () => run(() async {
              await native('openLatest');
            }),
            enabled: !busy,
          ),
          action(
            '历史版本',
            () => run(() async {
              await native('openReleases');
            }),
            enabled: !busy,
          ),
        ],
      ),
      if (preview == null)
        info95('本地更新', '从发布页下载分享版 APK，或选择收到的新版安装包。核对版本与签名后再安装。建议先导出备份。', [
          action('选择安装包', pickPackage, enabled: !busy),
        ])
      else
        info95(
          '确认更新',
          '包名与签名已匹配 · ${((preview['size'] as int) / 1048576).toStringAsFixed(1)} MiB',
          [
            txt(
              '$currentRelease · $edition → ${preview['version']} · ${preview['shareable'] == true ? "分享版" : "自用版"}',
              15,
              weight: 6,
            ),
            if (localShare != (preview['shareable'] == true))
              feedbackBanner(
                localShare ? '将切换到自用版，含共享凭据，请勿转发。' : '将切换到分享版，更新后不再内置共享 AI 凭据。',
                accent: amber,
              ),
            txt('SHA-256  ${preview['digest']}', 12, color: muted),
            if (matched != null)
              feedbackBanner(
                matched ? '与 GitHub 发布的分享版摘要一致' : '与 GitHub 发布的分享版摘要不符，请重新下载',
                accent: matched ? green : coral,
              ),
            action('更新前导出备份', openExportBackupConfirmSheet, enabled: !busy),
            action(
              '继续系统安装',
              () => finishPackage(true),
              primary: true,
              enabled: !busy && matched != false,
            ),
            action('取消更新', () => finishPackage(false), enabled: !busy),
          ],
        ),
      info95('分享给同学', '可在待办详情分享标题、时间和地点。发送前请核对内容。自用版含共享凭据，请勿转发。', [
        action(
          '分享应用介绍',
          () => shareText(
            '校园待办 Prism · 记录课程活动和作业期限，支持本地通知提炼、重复待办和多次提醒。下载分享版 APK：\nhttps://github.com/HaiLangK/campus-prism/releases/latest',
          ),
        ),
        if (config['canShareApk'] == true)
          action(
            '分享无凭据安装包',
            () => run(() async {
              await native('shareApk');
            }),
          ),
      ]),
    ];
  }
}
