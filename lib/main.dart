import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:grigoras/screens/start_screen.dart';

import 'theme/grigoras_theme.dart';

import 'package:window_manager/window_manager.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await windowManager.ensureInitialized();

  const windowOptions = WindowOptions(
    size: Size(500, 500),
    center: true,
    title: 'Grigoraș',
  );

  await windowManager.waitUntilReadyToShow(windowOptions, () async {
    await windowManager.show();
    await windowManager.focus();
  });

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ro'),
      supportedLocales: const [Locale('ro')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      title: 'Grigoraș',
      theme: GrigorasTheme.dark,
      home: const StartScreen(),
    );
  }
}
