import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:grigoras/screens/start_screen.dart';

import 'theme/grigoras_theme.dart';

import 'package:window_manager/window_manager.dart';

void main(List<String> arguments) async {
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

  runApp(MyApp(alarmWake: arguments.contains('--alarm-wakeup')));
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, this.alarmWake = false});
  final bool alarmWake;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      locale: const Locale('ro'),
      supportedLocales: const [Locale('ro')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      title: 'Grigoraș',
      theme: GrigorasTheme.dark,
      home: StartScreen(alarmWake: alarmWake),
    );
  }
}
