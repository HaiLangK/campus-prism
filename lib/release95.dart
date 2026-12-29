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

const releasesUrl = 'https://github.com/HaiLangK/campus-prism/releases';
int compareRelease(String tag) {
  final match = RegExp(r'^[vV]?(\d+)\.(\d+)\.(\d+)(?:-R(\d+))?$')
      .firstMatch(tag);
  if (match == null) throw const FormatException('无法识别发布版本，请查看发布页');
  for (var i = 0; i < 4; i++) {
    final diff = int.parse(match[i + 1] ?? '0') - [0, 9, 6, 0][i];
    if (diff != 0) return diff;
  }
  return 0;
}

extension Release95 on _Home {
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
    info95('从第一条待办开始', '点首页的加号，填写标题。选「起止时间」可以记录一整段活动，选「截止时间」可以跟踪作业期限。', [
      action('新建待办', () {
        popToRoot();
        add();
      }, primary: true),
    ]),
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

  void checkRelease() => run(() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final tag = await (() async {
        final req = await client.getUrl(
          Uri.parse(
            'https://api.github.com/repos/HaiLangK/campus-prism/releases/latest',
          ),
        );
        final res = await req.close();
        if (res.statusCode != 200)
          throw const FormatException('暂时无法读取公开版本，可选择本地 APK 更新');
        final json = jsonDecode(await res.transform(utf8.decoder).join());
        return json['tag_name'].toString();
      })().timeout(const Duration(seconds: 15));
      final message = compareRelease(tag) > 0
          ? '发现新版 $tag，请打开发布页下载安装包'
          : '当前版本已是最新';
      refresh(() => _bindFeedback(nextNotice: message));
    } finally {
      client.close(force: true);
    }
  });
  List<Widget> releaseBody() => [
    info95(
      '校园待办 Prism · 0.9.6',
      '优化首页、通知箱与设置，新增减少动画和触觉反馈开关。仅在点击检查时连接 GitHub，不上传待办。',
      [
        action('检查更新', checkRelease, primary: true, enabled: !busy),
        action(
          '打开发布页',
          () => run(() async {
            await native('openReleases');
          }),
        ),
      ],
    ),
    info95('本地更新', '选择同签名的新版 APK，核对后由系统确认安装。更新前建议导出备份。自用版与分享版会相互覆盖。', [
      action(
        '选择安装包',
        () => run(() async {
          await native('pickUpdate');
        }),
        enabled: !busy,
      ),
    ]),
    info95('分享给同学', '可在待办详情分享标题、时间和地点。发送前请核对内容。自用版含共享凭据，请勿转发。', [
      action(
        '分享应用介绍',
        () => shareText(
          '校园待办 Prism · 记录课程活动和作业期限，支持本地通知提炼、重复待办和多次提醒。\n$releasesUrl',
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
