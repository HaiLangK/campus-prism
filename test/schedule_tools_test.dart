import 'package:flutter_test/flutter_test.dart';
import 'package:campus_prism/main.dart';

void main() {
  test('编辑日期联动活动起止、保留独立截止日期、切换全天', () {
    final at = DateTime(2032, 2, 29, 14, 20).millisecondsSinceEpoch;
    final Data old = {
      'at': at,
      'eventAt': at,
      'timeKind': 'event',
      'endAt': at + 3600000,
      'deadlineAt': at - 3600000,
      'timed': true,
      'repeat': 'monthly',
      'repeatAnchor': 31,
    };
    final next = Data.from(old);
    final d = DateTime(2032, 2, 29, 16, 12);
    updateSchedule(next, old, d, true);
    expect(next['endAt'], d.millisecondsSinceEpoch + 3600000);
    expect(next['eventAt'], d.millisecondsSinceEpoch);
    expect(next['deadlineAt'], at - 3600000);
    expect(next['repeatAnchor'], 31);
    final allDay = Data.from(next)..['timeKind'] = 'deadline';
    updateSchedule(allDay, next, DateTime(2032, 3, 9), false);
    expect(allDay.containsKey('endAt'), isFalse);
    expect(allDay.containsKey('eventAt'), isFalse);
    expect(allDay.containsKey('repeatAnchor'), isFalse);
    expect(allDay['deadlineAt'], allDay['at']);
    expect(allDay['timed'], false);
  });
  test('自定义分类与子任务参与搜索', () {
    final task = Task({
      'tag': '志愿服务',
      'subtasks': [
        {'title': '签到登记', 'done': true},
        {'title': '完成心得', 'done': false},
      ],
    });
    expect(task.matchesQuery('志愿'), isTrue);
    expect(task.matchesQuery('签到'), isTrue);
    expect(task.matchesQuery('心得'), isTrue);
    expect(task.matchesQuery('无关'), isFalse);
  });
}
