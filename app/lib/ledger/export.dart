/// خروجی فایل و خواندن فایل طرف حساب.
///
/// خروجی: CSV با BOM (اکسل فارسی را درست باز می‌کند)، تاریخ شمسی.
/// ورودی: صورتحساب طرف حساب به CSV (خروجی اکسل یا هر نرم‌افزار حسابداری).
/// ستون‌ها از روی سرتیتر پیدا می‌شوند (تاریخ، بدهکار، بستانکار، شرح، ...)،
/// پس ترتیب ستون‌ها مهم نیست. فایل‌های نامرتب (عکس، PDF) را دستیار هوشمند
/// روی سرور به همین فهرست [CounterpartEntry] تبدیل می‌کند؛ مقایسه همیشه با
/// موتور قطعی [LedgerReports.reconcileParty] است.
library;

import '../core/digits.dart';
import '../core/jalali.dart';
import '../core/money.dart';
import 'drafts.dart';
import 'ledger.dart';

const _bom = '﻿';

/// صورتحساب ریز طرف حساب از [from] تا [to]، با مانده اول دوره.
String partyStatementCsv(
  Ledger l,
  String partyId, {
  DateTime? from,
  DateTime? to,
}) {
  final name =
      l.db.select('SELECT name FROM parties WHERE id = ?', [
            partyId,
          ]).first['name']
          as String;
  final opening = from == null ? Money.zero : l.partyBalance(partyId, to: from);
  final rows = <List<String>>[
    ['صورتحساب', name],
    [
      'از',
      from == null ? 'ابتدا' : formatJalaliShort(from.toLocal()),
      'تا',
      to == null ? 'امروز' : formatJalaliShort(to.toLocal()),
    ],
    [],
    [
      'تاریخ',
      'شرح',
      'شماره',
      'بدهکار (ریال)',
      'بستانکار (ریال)',
      'مانده (ریال)',
      'تشخیص',
    ],
    ['', 'مانده از قبل', '', '', '', _n(opening), _side(opening)],
    for (final e in l.partyStatement(partyId, from: from, to: to))
      [
        formatJalaliShort(e.date.toLocal()),
        [_kind(e.kind), if (e.note != null) e.note!].join(' — '),
        e.seq?.toString() ?? '',
        _n(e.debit),
        _n(e.credit),
        _n(e.balance),
        _side(e.balance),
      ],
  ];
  return _csv(rows);
}

/// نتیجه مغایرت‌گیری به‌صورت فایل.
String reconciliationCsv(Ledger l, String partyId, PartyReconciliation r) {
  final name =
      l.db.select('SELECT name FROM parties WHERE id = ?', [
            partyId,
          ]).first['name']
          as String;
  String d(DateTime x) => formatJalaliShort(x.toLocal());
  final rows = <List<String>>[
    ['مغایرت‌گیری با', name],
    ['مانده در دفتر ما (ریال)', _n(r.ourBalance)],
    ['مانده در صورتحساب طرف (ریال)', _n(r.theirBalance)],
    ['اختلاف (ریال)', _n(r.difference)],
    [],
    [
      'وضعیت',
      'تاریخ ما',
      'شرح ما',
      'مبلغ ما (ریال)',
      'تاریخ طرف',
      'شرح طرف',
      'مبلغ طرف (ریال)',
    ],
    for (final (o, t) in r.amountMismatch)
      [
        'مبلغ فرق دارد',
        d(o.date),
        _kind(o.kind),
        _n(o.debit - o.credit),
        d(t.date),
        t.ref ?? '',
        _n(t.amount),
      ],
    for (final o in r.onlyOurs)
      [
        'فقط در دفتر ما',
        d(o.date),
        _kind(o.kind),
        _n(o.debit - o.credit),
        '',
        '',
        '',
      ],
    for (final t in r.onlyTheirs)
      ['فقط در صورتحساب طرف', '', '', '', d(t.date), t.ref ?? '', _n(t.amount)],
    for (final (o, t) in r.matched)
      [
        'یکسان',
        d(o.date),
        _kind(o.kind),
        _n(o.debit - o.credit),
        d(t.date),
        t.ref ?? '',
        _n(t.amount),
      ],
  ];
  return _csv(rows);
}

/// صورتحساب طرف حساب (CSV) را می‌خواند. ستون‌های بدهکار/بستانکار از دید
/// دفتر خود اوست (حساب ما در دفتر او). اگر فقط ستون «مبلغ» باشد، مثبت یعنی
/// در دفتر او بستانکار شده‌ایم (از ما خریده).
List<CounterpartEntry> parseCounterpartCsv(String text) {
  final lines = _parseCsv(text.replaceFirst(_bom, ''));
  int? hDate, hDebit, hCredit, hAmount, hRef;
  var start = -1;
  for (var i = 0; i < lines.length && start < 0; i++) {
    final cells = lines[i].map(_normHeader).toList();
    int? find(List<String> keys) {
      for (var c = 0; c < cells.length; c++) {
        if (keys.any(cells[c].contains)) return c;
      }
      return null;
    }

    final date = find(['تاریخ', 'date']);
    final debit = find(['بدهکار', 'debit', 'بدهی']);
    final credit = find(['بستانکار', 'credit']);
    final amount = find(['مبلغ', 'amount']);
    if (date != null && ((debit != null && credit != null) || amount != null)) {
      hDate = date;
      hDebit = debit;
      hCredit = credit;
      hAmount = (debit == null || credit == null) ? amount : null;
      hRef = find(['شرح', 'توضیح', 'description', 'شماره', 'سند']);
      start = i + 1;
    }
  }
  if (start < 0) {
    throw const FormatException(
      'ستون «تاریخ» و «بدهکار/بستانکار» (یا «مبلغ») در فایل پیدا نشد.',
    );
  }

  final out = <CounterpartEntry>[];
  for (var i = start; i < lines.length; i++) {
    final row = lines[i];
    String cell(int? c) => c == null || c >= row.length ? '' : row[c].trim();
    final date = _parseDate(cell(hDate));
    if (date == null) continue; // سطر جمع، مانده از قبل، یا خالی
    final ref = cell(hRef).isEmpty ? null : cell(hRef);
    if (hAmount != null) {
      final a = _money(cell(hAmount));
      if (a == null || a.isZero) continue;
      out.add(CounterpartEntry(date: date, amount: a, ref: ref));
    } else {
      final dr = _money(cell(hDebit)) ?? Money.zero,
          cr = _money(cell(hCredit)) ?? Money.zero;
      if (dr.isZero && cr.isZero) continue;
      out.add(
        CounterpartEntry.theirs(
          date: date,
          theirDebit: dr,
          theirCredit: cr,
          ref: ref,
        ),
      );
    }
  }
  if (out.isEmpty) {
    throw const FormatException('هیچ سطر تاریخ‌دار با مبلغ در فایل پیدا نشد.');
  }
  return out;
}

// ───────────── کمکی ─────────────

String _n(Money m) => m.rial.toString();
String _side(Money m) => m.isZero ? '—' : (m.isNegative ? 'بس' : 'بد');

String _kind(LedgerKind k) => switch (k) {
  LedgerKind.sale => 'فروش',
  LedgerKind.purchase => 'خرید',
  LedgerKind.receive => 'دریافت',
  LedgerKind.pay => 'پرداخت',
  LedgerKind.saleReturn => 'برگشت از فروش',
  LedgerKind.purchaseReturn => 'برگشت از خرید',
  LedgerKind.chequeBounce => 'برگشت چک',
  _ => k.label,
};

String _normHeader(String s) =>
    toEnDigits(s)
        .trim()
        .toLowerCase()
        .replaceAll('ي', 'ی')
        .replaceAll('ك', 'ک');

/// تاریخ شمسی (۱۴۰۵/۰۹/۱۹، 1405-9-19) یا میلادی (2026-12-10).
DateTime? _parseDate(String s) {
  final m = RegExp(r'^(\d{4})[/\-.](\d{1,2})[/\-.](\d{1,2})')
      .firstMatch(toEnDigits(s.trim()));
  if (m == null) return null;
  final y = int.parse(m[1]!), mo = int.parse(m[2]!), d = int.parse(m[3]!);
  if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
  return y < 1700 ? jalaliToDate(y, mo, d) : DateTime(y, mo, d);
}

/// مبلغ به ریال؛ جداکننده‌ها و رقم فارسی را می‌پذیرد. منفی با «-» یا پرانتز.
Money? _money(String s) {
  var t = toEnDigits(s.trim())
      .replaceAll(RegExp(r'[\s,،٬]'), '')
      .replaceAll('ریال', '');
  if (t.isEmpty || t == '-') return null;
  var neg = false;
  if (t.startsWith('(') && t.endsWith(')')) {
    neg = true;
    t = t.substring(1, t.length - 1);
  }
  if (t.startsWith('-') || t.startsWith('−')) {
    neg = true;
    t = t.substring(1);
  }
  final v = int.tryParse(t);
  if (v == null) return null;
  return Money.fromRial(neg ? -v : v);
}

String _csv(List<List<String>> rows) =>
    '$_bom${rows.map((r) => r.map((c) => RegExp(r'[",\n]').hasMatch(c) ? '"${c.replaceAll('"', '""')}"' : c).join(',')).join('\r\n')}\r\n';

/// CSV ساده با پشتیبانی از "..." و جداکننده , یا ; یا تب.
List<List<String>> _parseCsv(String text) {
  // جداکننده‌ای که در چند خط اول بیشتر از همه آمده (خط عنوان ممکن است جداکننده نداشته باشد)
  final head = text
      .split('\n')
      .where((l) => l.trim().isNotEmpty)
      .take(6)
      .join('\n');
  final sep = [';', '\t', ','].reduce(
    (a, b) => a.allMatches(head).length >= b.allMatches(head).length ? a : b,
  );
  final rows = <List<String>>[];
  var row = <String>[], cell = StringBuffer(), quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"') {
      quoted = true;
    } else if (ch == sep) {
      row.add(cell.toString());
      cell = StringBuffer();
    } else if (ch == '\n') {
      row.add(cell.toString().replaceAll('\r', ''));
      rows.add(row);
      row = [];
      cell = StringBuffer();
    } else {
      cell.write(ch);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) rows.add([...row, cell.toString()]);
  return rows;
}
