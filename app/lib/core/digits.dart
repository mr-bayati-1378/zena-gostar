/// تبدیل رقم‌های فارسی/عربی و انگلیسی به هم.
library;

const _fa = '۰۱۲۳۴۵۶۷۸۹';
const _ar = '٠١٢٣٤٥٦٧٨٩';

/// رقم‌های انگلیسی را فارسی می‌کند: "123" → "۱۲۳"
String toFaDigits(String input) {
  final b = StringBuffer();
  for (final ch in input.runes) {
    if (ch >= 0x30 && ch <= 0x39) {
      b.write(_fa[ch - 0x30]);
    } else {
      b.writeCharCode(ch);
    }
  }
  return b.toString();
}

/// رقم‌های فارسی و عربی را انگلیسی می‌کند: "۱۲۳" یا "١٢٣" → "123"
String toEnDigits(String input) {
  final b = StringBuffer();
  for (final ch in input.split('')) {
    final i = _fa.indexOf(ch);
    final j = i >= 0 ? i : _ar.indexOf(ch);
    b.write(j >= 0 ? '$j' : ch);
  }
  return b.toString();
}
