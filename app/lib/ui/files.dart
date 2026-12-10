/// ذخیره/ارسال فایل خروجی و انتخاب فایل ورودی، روی دسکتاپ و گوشی.
library;

import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../ledger/export.dart';

const _csv = XTypeGroup(label: 'CSV', extensions: ['csv', 'txt', 'tsv']);

/// فایل متنی را ذخیره می‌کند. دسکتاپ: پنجره «ذخیره به‌عنوان»؛ گوشی: برگه
/// «ارسال» (ذخیره در فایل‌ها، واتساپ، ایمیل ...). برمی‌گرداند: مسیر یا null اگر لغو شد.
Future<String?> saveTextFile(String fileName, String content) async {
  final bytes = utf8.encode(content);
  if (Platform.isAndroid || Platform.isIOS) {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path, mimeType: 'text/csv')]),
    );
    return file.path;
  }
  final where = await getSaveLocation(
    suggestedName: fileName,
    acceptedTypeGroups: const [_csv],
  );
  if (where == null) return null;
  await File(where.path).writeAsBytes(bytes);
  return where.path;
}

/// کاربر یک فایل CSV انتخاب می‌کند؛ متنش برمی‌گردد (null اگر لغو شد).
Future<String?> pickTextFile() async {
  final file = await openFile(acceptedTypeGroups: const [_csv]);
  if (file == null) return null;
  return decodeStatementBytes(await file.readAsBytes());
}

const _statementFiles = XTypeGroup(
  label: 'صورتحساب',
  extensions: ['jpg', 'jpeg', 'png', 'webp', 'pdf'],
);

/// عکس یا PDF صورتحساب؛ (اسم فایل، بایت‌ها) یا null اگر لغو شد.
Future<(String, List<int>)?> pickStatementScan() async {
  final file = await openFile(acceptedTypeGroups: const [_statementFiles]);
  if (file == null) return null;
  return (file.name, await file.readAsBytes());
}
