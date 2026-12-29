part of 'main.dart';

/// Keep the primary time and dependent reminder/calendar fields consistent.
void updateSchedule(Data next, Data old, DateTime when, bool timed) {
  final at = when.millisecondsSinceEpoch;
  final previous = old['at'];
  next['at'] = at;
  next['timed'] = timed;
  if (previous != at || old['timed'] != timed) {
    next.remove('period');
    if (!timed ||
        previous is! int ||
        old['endAt'] is! int ||
        (old['endAt'] as int) <= previous) {
      next.remove('endAt');
    } else {
      next['endAt'] = at + (old['endAt'] as int) - previous;
    }
  }
  if (next['repeat'] != 'monthly' ||
      previous is! int ||
      ymd(when) != ymd(DateTime.fromMillisecondsSinceEpoch(previous))) {
    next.remove('repeatAnchor');
  }
  final kind = next['timeKind'];
  for (final key in ['eventAt', 'deadlineAt']) {
    if (key == '${kind}At') {
      next[key] = at;
    } else if (previous != null && old[key] == previous) {
      next.remove(key);
    }
  }
  if (kind != 'event' && old['timeKind'] == 'event') next.remove('endAt');
}

extension ScheduleTools on _Home {
  String taskReminderSummary(Task t) {
    final leads = t.data['remindLeads'];
    if (leads is! List || leads.isEmpty)
      return reminderLeadLabel(t.remindMinutes);
    final set = leads.whereType<int>().toSet();
    if (!t.timed)
      return [
        if (set.contains(1440)) '前一天 20:00',
        if (set.any((v) => v < 1440)) '当天',
      ].join('、');
    return (set.toList()..sort((a, b) => b.compareTo(a)))
        .map(
          (v) => v == 0
              ? '准时'
              : v == 1440
              ? '提前 1 天'
              : v % 60 == 0
              ? '提前 ${v ~/ 60} 小时'
              : '提前 $v 分钟',
        )
        .join('、');
  }

  void postpone(Task t) {
    if (busy || t.done) return;
    refresh(() => revealedId = null);
    final ref = now;
    final anchor = t.at.isAfter(ref) ? t.at : ref;
    final ten = DateTime(
      anchor.year,
      anchor.month,
      anchor.day,
      anchor.hour,
      anchor.minute + 10,
    );
    DateTime later(int days) => DateTime(
      anchor.year,
      anchor.month,
      anchor.day + days,
      t.at.hour,
      t.at.minute,
    );
    showFormSheet<void>(
      context: context,
      props: SheetProps(
        detents: [
          ((t.timed ? 340 : 282) / MediaQuery.sizeOf(context).height).clamp(
            .31,
            .85,
          ),
          .94,
        ],
      ),
      builder: (ctx) {
        Widget choice(String title, DateTime target, bool timed) => action(
          '$title · ${ymd(target)}${timed ? '  ${hm(target)}' : ''}',
          () {
            Navigator.of(ctx).pop();
            run(() async {
              final data = Data.from(t.data);
              updateSchedule(data, t.data, target, timed);
              await sync('save', data);
              _showUndo(t.data, '已延期「${t.name}」');
            });
          },
        );
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: SheetDragHandle()),
                const SizedBox(height: 12),
                txt('延期 · ${t.name}', 17, weight: 7),
                const SizedBox(height: 12),
                if (t.timed) ...[
                  choice('推迟 10 分钟', ten, true),
                  const SizedBox(height: 8),
                ],
                choice('推迟 1 天', later(1), t.timed),
                const SizedBox(height: 8),
                choice('推迟 1 周', later(7), t.timed),
                const SizedBox(height: 8),
                action('自选日期和时间', () {
                  Navigator.of(ctx).pop();
                  edit(t.data);
                }),
              ],
            ),
          ),
        );
      },
    );
  }
}
