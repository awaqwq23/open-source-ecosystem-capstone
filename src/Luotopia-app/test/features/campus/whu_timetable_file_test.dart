import 'package:flutter_test/flutter_test.dart';
import 'package:luotopia/features/pages/campus/sub_apps/timetable/course_import/data/whu_course_import_service.dart';

void main() {
  final weekOne = DateTime(2026, 9, 7);
  final row = {
    'kcmc': '数据库',
    'xm': '李老师',
    'cdmc': 'A301',
    'bz': '带电脑',
    'xqj': 3,
    'zcd': '2,4',
    'jcs': '2-3',
    'jxb_id': 'test-id',
  };
  test('教务字段与本地文件双向转换保留跳周、时间和基本信息', () {
    final data = WhuCourseFile.decode({
      'kbList': [row],
    }, weekOneMonday: weekOne);
    expect(data.items.map((e) => e.timelineStartAt!.day), [16, 30]);
    final file = WhuCourseFile.encode(
      data.items,
      weekOneMonday: weekOne,
      name: '秋季',
    );
    final restored = WhuCourseFile.decode(file, weekOneMonday: weekOne);
    expect(
      restored.items.map((e) => e.timelineStartAt),
      data.items.map((e) => e.timelineStartAt),
    );
    for (final item in restored.items) {
      expect(item.title, '数据库');
      expect(item.courseDetails.instructor, '李老师');
      expect(item.location, 'A301');
      expect(item.notes, '带电脑');
      expect(item.courseDetails.sourceCourseId, 'test-id');
      expect(item.timelineEndAt!.hour, 10);
      expect(item.timelineEndAt!.minute, 35);
    }
  });
  test('无效周次和混入的坏行整份报错', () {
    for (final bad in [
      {'zcd': '1-99999999'},
      {'kcmc': ''},
      {'zcd': '1-2-999'},
      {'zcd': 'text1-2'},
      {'kssj': 'bad08:00', 'jssj': '08:45'},
    ]) {
      expect(
        () => WhuCourseFile.decode({
          'kbList': [
            row,
            {...row, ...bad},
          ],
        }, weekOneMonday: weekOne),
        throwsFormatException,
      );
    }
  });
  test('单双周与不连续节次分别展开，课外时段按精确时钟往返', () {
    final data = WhuCourseFile.decode({
      'kbList': [
        {...row, 'zcd': '1-5周(单)', 'jcs': '1,2,4'},
        {...row, 'zcd': '1', 'jcs': '', 'kssj': '21:30', 'jssj': '22:15'},
      ],
    }, weekOneMonday: weekOne);
    expect(data.items.length, 7);
    expect(data.items.any((item) => item.timelineStartAt!.hour == 9), isFalse);
    final firstDay = data.items
        .where((i) => i.timelineStartAt!.day == 9)
        .toList();
    expect(firstDay.map((i) => i.timelineStartAt!.hour), [8, 10, 21]);
    final saved = WhuCourseFile.encode(
      data.items,
      weekOneMonday: weekOne,
      name: '试验',
    );
    final reread = WhuCourseFile.decode(saved, weekOneMonday: weekOne);
    expect(
      reread.items.map((i) => i.timelineStartAt),
      data.items.map((i) => i.timelineStartAt),
    );
    expect(reread.items.last.timelineEndAt, DateTime(2026, 9, 9, 22, 15));
  });
  test('校方第六节仍从 14:05 开始，中午的本地课程用精确起止时间往返', () {
    final imported = WhuCourseFile.decode({
      'kbList': [
        {...row, 'zcd': '1周', 'jcs': '6'},
        {...row, 'zcd': '1周', 'jcs': '', 'kssj': '12:15', 'jssj': '14:05'},
      ],
    }, weekOneMonday: weekOne);
    final saved = WhuCourseFile.encode(
      imported.items,
      weekOneMonday: weekOne,
      name: '秋季',
    );
    final rows = saved['kbList'] as List;
    expect(rows.first['jcs'], '6-6');
    expect(rows.first['kssj'], '14:05');
    expect(rows.last.containsKey('jcs'), isFalse);
    final back = WhuCourseFile.decode(saved, weekOneMonday: weekOne);
    expect(back.items.last.timelineStartAt, DateTime(2026, 9, 9, 12, 15));
    expect(back.items.last.timelineEndAt, DateTime(2026, 9, 9, 14, 5));
  });
}
