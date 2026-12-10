import 'package:material_ui/material_ui.dart';

import 'app_state.dart';
import 'ui/home_screen.dart';
import 'ui/onboarding.dart';
import 'ui/theme.dart';

class ZenaApp extends StatelessWidget {
  const ZenaApp({super.key, required this.controller, this.now});

  final AppController controller;

  /// برای تست تاریخ ثابت.
  final DateTime? now;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      controller: controller,
      child: MaterialApp(
        title: 'Zena Gostar',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        // فارسی و راست‌به‌چپ در کل برنامه
        locale: const Locale('fa', 'IR'),
        supportedLocales: const [Locale('fa', 'IR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => controller.isSetUp
              ? HomeScreen(now: now)
              : const OnboardingFlow(),
        ),
      ),
    );
  }
}
