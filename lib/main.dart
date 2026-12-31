import 'package:material_ui/material_ui.dart';

import 'android_reminders.dart';
import 'home.dart';
import 'strings.dart';

void main() => runApp(
  MaterialApp(
    title: S.app,
    theme: ThemeData(),
    darkTheme: ThemeData.dark(),
    home: const Home(),
  ),
);

/// Started by Reminders.kt, without a screen.
@pragma('vm:entry-point')
Future<void> checkReminders() {
  WidgetsFlutterBinding.ensureInitialized();
  return AndroidReminders.inBackground();
}
