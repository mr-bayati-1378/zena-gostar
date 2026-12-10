import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'app_state.dart';
import 'data/database.dart';
import 'data/profile_store.dart';
import 'ledger/ledger.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await PrefsProfileStore.open();

  // دیتابیس روی خود دستگاه، در پوشه داده‌های برنامه
  final dir = await getApplicationSupportDirectory();
  final db = openLedgerDb(p.join(dir.path, 'zena.db'));
  final ledger = Ledger.open(db, deviceId: await store.deviceId());

  final controller = await AppController.load(store, ledger: ledger);
  runApp(ZenaApp(controller: controller));
}
