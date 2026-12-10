import 'package:flutter_test/flutter_test.dart';
import 'package:zena_gostar/core/jalali.dart';

void main() {
  // ۱۰ دسامبر ۲۰۲۶ = ۱۹ آذر ۱۴۰۵، پنجشنبه
  final d = DateTime(2026, 12, 10);

  test('تاریخ کامل', () => expect(formatJalali(d), '۱۹ آذر ۱۴۰۵'));
  test(
    'با روز هفته',
    () => expect(formatJalaliWithWeekday(d), 'پنجشنبه ۱۹ آذر'),
  );
  test('کوتاه', () => expect(formatJalaliShort(d), '۱۴۰۵/۰۹/۱۹'));

  test('نوروز', () {
    expect(formatJalali(DateTime(2026, 3, 21)), '۱ فروردین ۱۴۰۵');
  });

  test('رفت و برگشت شمسی ↔ میلادی', () {
    expect(jalaliToDate(1405, 9, 19), DateTime(2026, 12, 10));
  });
}
