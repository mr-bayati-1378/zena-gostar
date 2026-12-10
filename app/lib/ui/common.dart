/// چیزهای مشترک صفحه‌ها: برچسب و رنگ هر نوع رویداد به زبان روزمره،
/// خواندن مبلغ و تاریخ از متن کاربر.
library;

import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import '../ledger/drafts.dart';
import 'theme.dart';

/// اسم روزمره هر رویداد — همانی که کاربر در صفحه اصلی می‌بیند.
String kindLabel(LedgerKind k) => switch (k) {
  LedgerKind.sale => 'فروختم',
  LedgerKind.purchase => 'خریدم',
  LedgerKind.saleReturn => 'مشتری پس آورد',
  LedgerKind.purchaseReturn => 'به فروشنده پس دادم',
  LedgerKind.service => 'کار انجام دادم',
  LedgerKind.receive => 'پول گرفتم',
  LedgerKind.pay => 'پول دادم',
  LedgerKind.expense => 'خرج کردم',
  LedgerKind.transfer => 'جابه‌جایی بین انبارها',
  LedgerKind.consume => 'خراب شد / مصرف شد',
  LedgerKind.produce => 'تولید کردم',
  LedgerKind.stockCount => 'شمارش انبار',
  LedgerKind.openingStock => 'موجودی اول',
  LedgerKind.openingMoney => 'پول اول کار',
  LedgerKind.openingParty => 'حساب قبلی',
  LedgerKind.ownerIn => 'پول آوردم',
  LedgerKind.ownerOut => 'برداشت کردم',
  LedgerKind.chequeDeposit => 'چک را به بانک دادم',
  LedgerKind.chequeClear => 'چک پاس شد',
  LedgerKind.chequeBounce => 'چک برگشت خورد',
  LedgerKind.chequeReturn => 'چک را پس دادم',
  LedgerKind.journal => 'سند دستی',
};

IconData kindIcon(LedgerKind k) => switch (k) {
  LedgerKind.sale => LucideIcons.shoppingBasket,
  LedgerKind.purchase => LucideIcons.package,
  LedgerKind.saleReturn || LedgerKind.purchaseReturn => LucideIcons.undo2,
  LedgerKind.service => LucideIcons.wrench,
  LedgerKind.receive ||
  LedgerKind.ownerIn ||
  LedgerKind.openingMoney => LucideIcons.banknoteArrowDown,
  LedgerKind.pay || LedgerKind.ownerOut => LucideIcons.banknoteArrowUp,
  LedgerKind.expense => LucideIcons.receipt,
  LedgerKind.produce => LucideIcons.factory,
  LedgerKind.chequeDeposit ||
  LedgerKind.chequeClear ||
  LedgerKind.chequeBounce ||
  LedgerKind.chequeReturn => LucideIcons.scrollText,
  LedgerKind.journal => LucideIcons.bookOpen,
  _ => LucideIcons.boxes,
};

Color kindColor(LedgerKind k) => switch (k) {
  LedgerKind.sale => C.green,
  LedgerKind.purchase => C.orange,
  LedgerKind.receive || LedgerKind.ownerIn => C.blue,
  LedgerKind.pay || LedgerKind.ownerOut => C.indigo,
  LedgerKind.expense => C.pink,
  LedgerKind.service => C.teal,
  LedgerKind.produce => C.brown,
  _ => C.gray,
};

/// مبلغ از متن؛ خالی → null. نامعتبر، منفی یا با کسر ریال → [FormatException].
Money? readMoney(String text, MoneyUnit unit, String field) {
  if (text.trim().isEmpty) return null;
  final m = Money.tryParse(text, unit: unit);
  if (m == null || m.isNegative || !m.rial.isInteger) {
    throw FormatException('$field را درست بنویس؛ فقط عدد.');
  }
  return m;
}

/// تاریخ شمسی از متن: «۱۴۰۵/۱۰/۱۵» یا «1405-10-15». نامعتبر → null.
DateTime? readJalali(String text) {
  final m = RegExp(r'^(\d{4})[/\-. ](\d{1,2})[/\-. ](\d{1,2})$')
      .firstMatch(toEnDigits(text.trim()));
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (y < 1300 ||
      y > 1500 ||
      mo < 1 ||
      mo > 12 ||
      d < 1 ||
      d > (mo <= 6 ? 31 : 30)) {
    return null;
  }
  try {
    return jalaliToDate(y, mo, d);
  } catch (_) {
    return null;
  }
}

/// «بدهکار است» / «طلبکار است» با مبلغ مثبت.
String owesText(Money balance, MoneyUnit unit) {
  if (balance.isZero) return 'حسابی ندارد';
  final abs = balance.isNegative ? Money.zero - balance : balance;
  return balance.isNegative
      ? 'تو ${abs.format(unit: unit)} بدهکاری'
      : '${abs.format(unit: unit)} از او طلب داری';
}

/// وضعیت چک به زبان روزمره.
String chequeEveryday(String status) => switch (status) {
  'inHand' => 'پیش توست',
  'deposited' => 'در بانک، منتظر پاس شدن',
  'cleared' => 'پاس شد',
  'bounced' => 'برگشت خورد',
  'endorsed' => 'به کس دیگری دادی',
  'returned' => 'پس داده شد',
  'issued' => 'هنوز پاس نشده',
  'void' => 'باطل',
  _ => status,
};
