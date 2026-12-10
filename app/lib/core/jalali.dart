/// نمایش تاریخ شمسی. ذخیره همیشه به DateTime میلادی است؛ این فایل فقط برای نمایش است.
library;

import 'package:shamsi_date/shamsi_date.dart';

import 'digits.dart';

const _months = [
  'فروردین', 'اردیبهشت', 'خرداد', 'تیر', 'مرداد', 'شهریور', //
  'مهر', 'آبان', 'آذر', 'دی', 'بهمن', 'اسفند',
];

/// به ترتیب Jalali.weekDay: ۱ = شنبه ... ۷ = جمعه
const _weekDays = [
  'شنبه', 'یکشنبه', 'دوشنبه', 'سه‌شنبه', 'چهارشنبه', 'پنجشنبه', 'جمعه', //
];

String jalaliMonthName(int month) => _months[month - 1];

/// "۲۰ آذر ۱۴۰۵"
String formatJalali(DateTime date) {
  final j = Jalali.fromDateTime(date);
  return toFaDigits('${j.day} ${_months[j.month - 1]} ${j.year}');
}

/// "پنجشنبه ۲۰ آذر"  — برای عنوان صفحه امروز
String formatJalaliWithWeekday(DateTime date) {
  final j = Jalali.fromDateTime(date);
  return toFaDigits(
    '${_weekDays[j.weekDay - 1]} ${j.day} ${_months[j.month - 1]}',
  );
}

/// "۱۴۰۵/۰۹/۲۰" — برای جدول‌ها و فاکتور
String formatJalaliShort(DateTime date) {
  final j = Jalali.fromDateTime(date);
  String two(int n) => n.toString().padLeft(2, '0');
  return toFaDigits('${j.year}/${two(j.month)}/${two(j.day)}');
}

/// تاریخ شمسی واردشده را به DateTime میلادی تبدیل می‌کند.
DateTime jalaliToDate(int year, int month, int day) =>
    Jalali(year, month, day).toDateTime();
