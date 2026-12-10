/// خروجی فایل و خواندن فایل طرف حساب.
///
/// خروجی: CSV با BOM (اکسل فارسی را درست باز می‌کند)، تاریخ شمسی.
/// ورودی: صورتحساب طرف حساب به CSV (خروجی اکسل یا هر نرم‌افزار حسابداری).
/// ستون‌ها از روی سرتیتر پیدا می‌شوند (تاریخ، بدهکار، بستانکار، شرح، ...)،
/// پس ترتیب ستون‌ها مهم نیست. فایل‌های نامرتب (عکس، PDF) را دستیار هوشمند
/// روی سرور به همین فهرست [CounterpartEntry] تبدیل می‌کند؛ مقایسه همیشه با
/// موتور قطعی [LedgerReports.reconcileParty] است.
library;

import 'dart:convert';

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

/// تراز آزمایشی (گردش بدهکار/بستانکار و مانده هر حساب) برای حسابدار. مبالغ به ریال.
String trialBalanceCsv(Ledger l, {DateTime? from, DateTime? to}) {
  final tb = l.trialBalance(from: from, to: to);
  return _csv([
    ['کد', 'حساب', 'گردش بدهکار', 'گردش بستانکار', 'مانده', 'ماهیت مانده'],
    for (final r in tb.rows)
      if (!r.debit.isZero || !r.credit.isZero)
        [
          r.code,
          r.name,
          _n(r.debit),
          _n(r.credit),
          _n(
            (r.debit - r.credit).isNegative
                ? r.credit - r.debit
                : r.debit - r.credit,
          ),
          _side(r.debit - r.credit),
        ],
    ['', 'جمع', _n(tb.totalDebit), _n(tb.totalCredit), '', ''],
  ]);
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

// ───────────── رمزگشایی فایل ─────────────

/// بایت‌های فایل را به متن تبدیل می‌کند: UTF-8 (با یا بدون BOM)، UTF-16
/// («Unicode Text» اکسل) یا Windows-1256 (CSV اکسل روی ویندوز فارسی/عربی).
String decodeStatementBytes(List<int> bytes) {
  if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
    return _utf16(bytes, 2, little: true);
  }
  if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
    return _utf16(bytes, 2, little: false);
  }
  try {
    return utf8.decode(bytes);
  } on FormatException {
    return String.fromCharCodes([
      for (final b in bytes) b < 0x80 ? b : (_cp1256[b] ?? b),
    ]);
  }
}

String _utf16(List<int> b, int start, {required bool little}) =>
    String.fromCharCodes([
      for (var i = start; i + 1 < b.length; i += 2)
        little ? b[i] | (b[i + 1] << 8) : (b[i] << 8) | b[i + 1],
    ]);

/// نیمه بالای Windows-1256؛ هرچه این‌جا نیست همان کد Latin-1 است.
const _cp1256 = <int, int>{
  0x80: 0x20AC,
  0x81: 0x067E,
  0x82: 0x201A,
  0x83: 0x0192,
  0x84: 0x201E,
  0x85: 0x2026,
  0x86: 0x2020,
  0x87: 0x2021,
  0x88: 0x02C6,
  0x89: 0x2030,
  0x8A: 0x0679,
  0x8B: 0x2039,
  0x8C: 0x0152,
  0x8D: 0x0686,
  0x8E: 0x0698,
  0x8F: 0x0688,
  0x90: 0x06AF,
  0x91: 0x2018,
  0x92: 0x2019,
  0x93: 0x201C,
  0x94: 0x201D,
  0x95: 0x2022,
  0x96: 0x2013,
  0x97: 0x2014,
  0x98: 0x06A9,
  0x99: 0x2122,
  0x9A: 0x0691,
  0x9B: 0x203A,
  0x9C: 0x0153,
  0x9D: 0x200C,
  0x9E: 0x200D,
  0x9F: 0x06BA,
  0xA1: 0x060C,
  0xAA: 0x06BE,
  0xBA: 0x061B,
  0xBF: 0x061F,
  0xC0: 0x06C1,
  0xC1: 0x0621,
  0xC2: 0x0622,
  0xC3: 0x0623,
  0xC4: 0x0624,
  0xC5: 0x0625,
  0xC6: 0x0626,
  0xC7: 0x0627,
  0xC8: 0x0628,
  0xC9: 0x0629,
  0xCA: 0x062A,
  0xCB: 0x062B,
  0xCC: 0x062C,
  0xCD: 0x062D,
  0xCE: 0x062E,
  0xCF: 0x062F,
  0xD0: 0x0630,
  0xD1: 0x0631,
  0xD2: 0x0632,
  0xD3: 0x0633,
  0xD4: 0x0634,
  0xD5: 0x0635,
  0xD6: 0x0636,
  0xD8: 0x0637,
  0xD9: 0x0638,
  0xDA: 0x0639,
  0xDB: 0x063A,
  0xDC: 0x0640,
  0xDD: 0x0641,
  0xDE: 0x0642,
  0xDF: 0x0643,
  0xE1: 0x0644,
  0xE3: 0x0645,
  0xE4: 0x0646,
  0xE5: 0x0647,
  0xE6: 0x0648,
  0xEC: 0x0649,
  0xED: 0x064A,
  0xF0: 0x064B,
  0xF1: 0x064C,
  0xF2: 0x064D,
  0xF3: 0x064E,
  0xF5: 0x064F,
  0xF6: 0x0650,
  0xF8: 0x0651,
  0xFA: 0x0652,
  0xFD: 0x200E,
  0xFE: 0x200F,
  0xFF: 0x06D2,
};
