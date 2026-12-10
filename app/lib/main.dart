import 'package:flutter/widgets.dart';

import 'app.dart';
import 'app_state.dart';
import 'data/profile_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await PrefsProfileStore.open();
  final controller = await AppController.load(store);
  runApp(ZenaApp(controller: controller));
}
