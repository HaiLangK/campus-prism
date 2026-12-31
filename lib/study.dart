part of 'main.dart';

const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];
const _patterns = ['每周', '单周', '双周'];
DateTime _shift(DateTime d, int days) =>
    DateTime(d.year, d.month, d.day + days);
DateTime _monday(DateTime d) => _shift(d, 1 - d.weekday);

int teachingWeek(Data term, DateTime day) =>
    (difference(day, DateTime.parse(term['start'])) / 7).floor() + 1;

List<Data> lessonsFor(Data term, int week, [int? weekday]) {
  if (week < 1 || week > term['weeks']) return [];
  final rows = (term['courses'] as List)
      .whereType<Data>()
      .where(
        (c) =>
            (weekday == null || c['weekday'] == weekday) &&
            week >= c['first'] &&
            week <= c['last'] &&
            (c['parity'] == 0 || week % 2 == c['parity'] % 2),
      )
      .toList();
  rows.sort((a, b) {
    final day = (a['weekday'] as int).compareTo(b['weekday']);
    return day != 0 ? day : (a['from'] as String).compareTo(b['from']);
  });
  return rows;
}

List<Task> upcomingExams(List<Task> tasks, DateTime ref) =>
    tasks
        .where(
          (t) =>
              t.active &&
              !t.done &&
              t.data['tag'] == '课程考试' &&
              (t.timed
                  ? !(t.rangeEnd ?? t.at).isBefore(ref)
                  : difference(t.at, ref) >= 0),
        )
        .toList()
      ..sort((a, b) => a.at.compareTo(b.at));

String examDistance(Task t, DateTime ref) {
  final days = difference(t.at, ref);
  if (days > 0) return '还有 $days 天';
  if (!t.timed) return '今天';
  if (!t.at.isAfter(ref)) return '进行中';
  final minutes = (t.at.difference(ref).inMilliseconds / 60000).ceil();
  return minutes >= 60
      ? '还有 ${minutes ~/ 60} 小时 ${minutes % 60} 分'
      : '还有 $minutes 分钟';
}

extension StudyPage on _Home {
  void openStudy() {
    final t = terms.firstOrNull;
    studyWeek = t == null
        ? 1
        : teachingWeek(t, date(day)).clamp(1, t['weeks'] as int);
    pushSecondary('study');
  }

  Widget studyStrip(DateTime selected) {
    final t = terms.firstOrNull;
    final w = t == null ? 0 : teachingWeek(t, selected);
    final rows = t == null ? <Data>[] : lessonsFor(t, w, selected.weekday);
    final exam = upcomingExams(tasks, now).firstOrNull;
    if (t == null && exam == null) return const SizedBox.shrink();
    final current = ymd(selected) == ymd(now);
    final next = rows
        .where((r) => !current || (r['to'] as String).compareTo(hm(now)) > 0)
        .firstOrNull;
    return tap(
      openStudy,
      Container(
        margin: const EdgeInsets.symmetric(vertical: 7),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: blue.withValues(alpha: .075),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Icon(Icons.school_rounded, color: blue, size: 21),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  txt(
                    t == null
                        ? '课表与考试'
                        : w < 1 || w > t['weeks']
                        ? '${t['name']} · 学期外'
                        : '第 $w 周 · ${rows.length} 节课',
                    14,
                    weight: 7,
                  ),
                  if (next != null)
                    txt(
                      '${next['from']}–${next['to']}  ${next['name']}  ${next['place']}',
                      13,
                    ),
                  if (exam != null)
                    txt(
                      '${exam.name} · ${examDistance(exam, now)}',
                      13,
                      color: blue,
                    ),
                ],
              ),
            ),
            txt('查看', 13, color: blue),
            Icon(Icons.chevron_right_rounded, color: blue, size: 18),
          ],
        ),
      ),
    );
  }

  void editStudy(bool term, [Data? row]) {
    final current = terms.firstOrNull;
    studyDelete = false;
    studyDraft = {'weekday': date(day).weekday, 'parity': 0, ...?row};
    showForm(term ? 'term' : 'course', {
      'name': row?['name'] ?? '',
      'place': row?['place'] ?? '',
      'date': row?['start'] ?? ymd(_monday(now)),
      'weeks': row?['weeks'] ?? 18,
      'firstWeek': row?['first'] ?? 1,
      'lastWeek': row?['last'] ?? current?['weeks'] ?? 18,
      'time': row?['from'] ?? '08:00',
      'endTime': row?['to'] ?? '09:35',
    });
  }

  Future<void> saveTerms(List<Data> rows, {bool reset = false}) async {
    await sync('study', {'terms': rows});
    if (!mounted) return;
    final t = terms.firstOrNull;
    refresh(
      () => studyWeek = t == null
          ? 1
          : (reset ? teachingWeek(t, now) : studyWeek).clamp(
              1,
              t['weeks'] as int,
            ),
    );
  }

  void persistStudy(bool term, {bool remove = false}) => run(() async {
    final all = terms;
    final id = studyDraft['id'] ?? now.microsecondsSinceEpoch.toString();
    final name = value('name');
    if (!remove &&
        (name.isEmpty || name.length > 100 || value('place').length > 100))
      throw const FormatException('请填写名称，名称和地点各限 100 字符');
    if (term) {
      all.removeWhere((t) => t['id'] == id);
      if (!remove) {
        final weeks = int.tryParse(value('weeks')) ?? 0;
        if (weeks < 1 || weeks > 52)
          throw const FormatException('学期长度应为 1 至 52 周');
        final courses = studyDraft['courses'] as List? ?? [];
        if (courses.any((c) => c['last'] > weeks))
          throw const FormatException('已有课程超出新学期长度，请先调整课程周次');
        all.insert(0, {
          'id': id,
          'name': name,
          'start': value('date'),
          'weeks': weeks,
          'courses': courses,
        });
      }
    } else {
      final t = all.first;
      final list = List<Data>.from(t['courses'])
        ..removeWhere((c) => c['id'] == id);
      if (!remove) {
        final first = int.tryParse(value('firstWeek')) ?? 0,
            last = int.tryParse(value('lastWeek')) ?? 0;
        final parity = studyDraft['parity'];
        if (first < 1 ||
            last < first ||
            last > t['weeks'] ||
            first == last && parity != 0 && first % 2 != parity % 2)
          throw FormatException('请选择第 1 至 ${t['weeks']} 周内有效的上课周次');
        if (value('time').compareTo(value('endTime')) >= 0)
          throw const FormatException('下课时间需要晚于上课时间');
        list.add({
          'id': id,
          'name': name,
          'place': value('place'),
          'from': value('time'),
          'to': value('endTime'),
          'weekday': studyDraft['weekday'],
          'first': first,
          'last': last,
          'parity': parity,
        });
      }
      all[0] = {...t, 'courses': list};
    }
    await saveTerms(all, reset: term);
    if (mounted && _topRouteKind == (term ? 'term' : 'course'))
      Navigator.of(context).pop();
  });

  List<Widget> studyPage() {
    final all = terms, t = all.firstOrNull;
    final ref = now;
    final exams = upcomingExams(tasks, ref);
    final week = t == null ? 1 : studyWeek.clamp(1, t['weeks'] as int);
    final monday = t == null
        ? _monday(ref)
        : _shift(DateTime.parse(t['start']), 7 * (week - 1));
    final rows = t == null ? <Data>[] : lessonsFor(t, week);
    final current = t == null ? 0 : teachingWeek(t, ref);
    return [
      if (t == null)
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              txt('从第一周开始', 19, weight: 7),
              const SizedBox(height: 6),
              txt('选好开学日期和教学周数，再按每周、单周或双周安排课程。', 14, color: muted),
              const SizedBox(height: 12),
              action('新建学期', () => editStudy(true), primary: true),
            ],
          ),
        )
      else ...[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final term in all)
              tap(
                () => run(
                  () => saveTerms([
                    term,
                    ...all.where((e) => e != term),
                  ], reset: true),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 13,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: term == t ? blue : subtleFill,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: txt(
                    term['name'],
                    14,
                    color: term == t ? scheme.onPrimary : ink,
                    weight: 6,
                  ),
                ),
              ),
            actionInline('＋ 学期', () => editStudy(true)),
          ],
        ),
        const SizedBox(height: 10),
        tile(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: txt(
                      '第 $week 周 · ${week.isOdd ? '单' : '双'}周',
                      21,
                      weight: 7,
                    ),
                  ),
                  actionInline('编辑学期', () => editStudy(true, t)),
                ],
              ),
              txt(
                '${ymd(monday)} 至 ${ymd(_shift(monday, 6))}  ·  共 ${t['weeks']} 周',
                13,
                color: muted,
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: action(
                      '上周',
                      () => refresh(() => studyWeek = week - 1),
                      enabled: week > 1,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: action(
                      '本周',
                      () => refresh(() => studyWeek = current),
                      enabled: current >= 1 && current <= t['weeks'],
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: action(
                      '下周',
                      () => refresh(() => studyWeek = week + 1),
                      enabled: week < t['weeks'],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SegmentedControl<bool>(
                segments: const [(false, '课程列表'), (true, '网格课表')],
                value: gridView,
                onChanged: (v) => refresh(() => gridView = v),
              ),
              if (gridView && rows.isNotEmpty) weekGrid(rows, monday),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: txt('这一周没有安排课程', 14, color: muted),
                ),
              if (!gridView)
                for (var i = 0; i < rows.length; i++) ...[
                  if (i == 0 || rows[i]['weekday'] != rows[i - 1]['weekday'])
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: txt(
                        '周${_weekdays[rows[i]['weekday'] - 1]}  ·  ${ymd(_shift(monday, rows[i]['weekday'] - 1)).substring(5)}',
                        13,
                        color: blue,
                        weight: 7,
                      ),
                    ),
                  courseRow(
                    rows[i],
                    conflict: rows.any(
                      (other) =>
                          other != rows[i] &&
                          other['weekday'] == rows[i]['weekday'] &&
                          (other['from'] as String).compareTo(rows[i]['to']) <
                              0 &&
                          (other['to'] as String).compareTo(rows[i]['from']) >
                              0,
                    ),
                  ),
                ],
              const SizedBox(height: 8),
              action('添加课程', () => editStudy(false), primary: true),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(child: action('截图导入', openScan, enabled: !busy)),
            const SizedBox(width: 8),
            Expanded(
              child: action('提醒与桌面', () => pushSecondary('classAlerts')),
            ),
          ],
        ),
        if ((t['courses'] as List).isNotEmpty) ...[
          const SizedBox(height: 10),
          action(
            '全部课程（${t['courses'].length}）',
            () => pushSecondary('courses'),
          ),
        ],
      ],
      const SizedBox(height: 16),
      tile(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            txt('考试倒计时', 18, weight: 7),
            const SizedBox(height: 5),
            txt('显示所有学期中尚未结束、未完成的「课程考试」待办。', 13, color: muted),
            for (final e in exams)
              tap(
                () => openDetail(e),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      txt(examDistance(e, ref), 14, color: blue, weight: 7),
                      txt(e.name, 16, weight: 6),
                      txt(
                        '${ymd(e.at)}  ${e.time}  ${e.place}',
                        13,
                        color: muted,
                      ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            action(
              '添加考试',
              () => edit({
                'tag': '课程考试',
                'source': '手动添加',
                'timeKind': 'event',
                'at': date(day == 0 && now.hour >= 9 ? 1 : day)
                    .millisecondsSinceEpoch,
                'time': '09:00',
              }),
            ),
          ],
        ),
      ),
    ];
  }

  Widget actionInline(String label, VoidCallback onTap) => tap(
    onTap,
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
      child: txt(label, 14, color: blue, weight: 6),
    ),
  );

  Widget courseRow(Data c, {bool conflict = false, bool all = false}) => tap(
    () => editStudy(false, c),
    Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: hairline)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                txt(c['name'], 16, weight: 7),
                txt(
                  '${all ? '周${_weekdays[c['weekday'] - 1]}  ' : ''}${c['from']}–${c['to']}  ${c['place']}',
                  14,
                ),
                txt(
                  '第 ${c['first']}–${c['last']} 周 · ${_patterns[c['parity']]}${conflict ? ' · 时间冲突' : ''}',
                  12,
                  color: conflict ? coral : muted,
                ),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: muted, size: 20),
        ],
      ),
    ),
  );

  Future<void> studyPick(String key) async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (key == 'date') {
      final d = await showFormSheet<DateTime>(
        context: context,
        props: SheetProps(detents: const [.8, .94]),
        builder: (ctx) => _ScheduleDateSheet(
          sheetContext: ctx,
          initialDate: DateTime.parse(value(key)),
          today: date(0),
        ),
      );
      if (mounted && d != null)
        refresh(() => fields[key]!.text = ymd(_monday(d)));
    } else {
      final time = parseScheduleTime(value(key))!;
      final v = await showFormSheet<ScheduleTimeSelection>(
        context: context,
        props: SheetProps(detents: const [.8, .94]),
        builder: (ctx) => _ScheduleTimeSheet(
          sheetContext: ctx,
          initialAllDay: false,
          initialHour: time.hour,
          initialMinute: time.minute,
        ),
      );
      if (mounted && v != null) {
        if (v.formatted.isEmpty) {
          refresh(() => _bindFeedback(nextError: '课程需要具体时间'));
          return;
        }
        refresh(() {
          fields[key]!.text = v.formatted;
          error = '';
        });
      }
    }
  }

  List<Widget> studyEditor(bool term) {
    final title = term ? '学期' : '课程';
    return [
      tile(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(
              'name',
              '${title}名称',
              hint: term ? '例如 2027 春季学期' : '例如 高等数学',
            ),
            if (term) ...[
              txt('选择开学第一周的任意一天，按周一开始计周。', 13, color: muted),
              const SizedBox(height: 8),
              action('第一周周一  ${value('date')}', () => studyPick('date')),
              const SizedBox(height: 12),
              field('weeks', '教学周数（1–52）'),
            ] else ...[
              field('place', '上课地点', hint: '教学楼与教室'),
              txt('上课日', 13, color: muted),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (int i = 1; i <= 7; i++)
                    SizedBox(
                      width: 58,
                      child: action(
                        _weekdays[i - 1],
                        () => refresh(() => studyDraft['weekday'] = i),
                        primary: studyDraft['weekday'] == i,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: action(
                      '上课 ${value('time')}',
                      () => studyPick('time'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: action(
                      '下课 ${value('endTime')}',
                      () => studyPick('endTime'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(child: field('firstWeek', '起始周')),
                  const SizedBox(width: 12),
                  Expanded(child: field('lastWeek', '结束周')),
                ],
              ),
              SegmentedControl<int>(
                segments: const [(0, '每周'), (1, '单周'), (2, '双周')],
                value: studyDraft['parity'],
                onChanged: (v) => refresh(() => studyDraft['parity'] = v),
              ),
              const SizedBox(height: 12),
            ],
            action(
              '保存$title',
              () => persistStudy(term),
              primary: true,
              enabled: !busy,
            ),
            if (studyDraft['id'] != null) ...[
              const SizedBox(height: 12),
              if (studyDelete)
                txt(
                  term ? '将同时删除该学期的所有课程，考试待办保留。此操作无法撤销。' : '将移除所有周次的这门课，无法撤销。',
                  13,
                  color: coral,
                ),
              action(
                studyDelete ? '确认删除$title' : '删除$title',
                () => studyDelete
                    ? persistStudy(term, remove: true)
                    : refresh(() => studyDelete = true),
                danger: true,
                enabled: !busy,
              ),
              if (studyDelete)
                action('取消删除', () => refresh(() => studyDelete = false)),
            ],
          ],
        ),
      ),
    ];
  }
}
