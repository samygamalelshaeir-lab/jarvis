import 'package:flutter/material.dart';
import 'core/assistant.dart';
import 'ui/hud.dart';
import 'ui/settings.dart';

void main() => runApp(const JarvisApp());

class JarvisApp extends StatelessWidget {
  const JarvisApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'جارفيس',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF03070E),
          colorScheme: const ColorScheme.dark(primary: kCyan),
          useMaterial3: true,
        ),
        home: const Root(),
      );
}

class Root extends StatefulWidget {
  const Root({super.key});
  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  final Assistant _a = Assistant();
  @override
  void initState() {
    super.initState();
    _a.init();
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HudScreen(
        a: _a,
        onOpenSettings: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => SettingsScreen(a: _a))),
        onOpenEnroll: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => EnrollScreen(a: _a))),
      );
}
