/// کارهایی که کاربر در صفحه اصلی می‌بیند — از روی قابلیت‌های کسب‌وکار ساخته می‌شود.
/// هر کار بعداً یک «رویداد» می‌سازد که موجودی و حساب‌ها را خودکار به‌روز می‌کند.
library;

import 'business.dart';

enum EventKind {
  purchase('خریدم', 'جنس یا مواد اولیه وارد انبار شد'),
  sale('فروختم', 'جنس به مشتری رفت'),
  service('کار انجام دادم', 'برای خدمتی که دادی پول یا طلب ثبت کن'),
  produce('تولید کردم', 'مواد مصرف شد، محصول آماده شد'),
  receive('پول گرفتم', 'نقد، کارت یا واریز'),
  pay('پول دادم', 'به فروشنده یا هر کسی که طلب داشت'),
  expense('خرج کردم', 'اجاره، قبض، حقوق، کرایه');

  const EventKind(this.label, this.hint);
  final String label;
  final String hint;
}

/// کارهای اصلی صفحه امروز، به ترتیب پرکاربرد بودن.
List<EventKind> homeActions(BusinessProfile p) => [
  if (p.has(Capability.inventory)) EventKind.sale,
  if (p.has(Capability.services)) EventKind.service,
  if (p.has(Capability.inventory) || p.has(Capability.production))
    EventKind.purchase,
  if (p.has(Capability.production)) EventKind.produce,
  EventKind.receive,
  EventKind.pay,
  EventKind.expense,
];
