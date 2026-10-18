import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'demo_repository.dart';
import 'firebase_repository.dart';
import 'domain.dart';
import 'login_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const demo = bool.fromEnvironment('DEMO_MODE', defaultValue: true);
  ReadingRepository repository;
  if (demo) {
    repository = DemoRepository();
  } else {
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: String.fromEnvironment('FIREBASE_API_KEY'),
          appId: String.fromEnvironment('FIREBASE_APP_ID'),
          messagingSenderId: String.fromEnvironment('FIREBASE_SENDER_ID'),
          projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
        ),
      );
      repository = FirebaseReadingRepository();
    } catch (_) {
      runApp(
        const MaterialApp(
          home: Scaffold(
            body: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Firebase is not configured. Follow docs/FIREBASE.md, or run in demo mode.',
                ),
              ),
            ),
          ),
        ),
      );
      return;
    }
  }
  runApp(ReadingApp(repository: repository));
}

class ReadingApp extends StatelessWidget {
  const ReadingApp({super.key, required this.repository});
  final ReadingRepository repository;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Reading Circle',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF205B52)),
      scaffoldBackgroundColor: const Color(0xFFF7F8F4),
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
      ),
    ),
    home: LoginScreen(repository: repository),
  );
}
