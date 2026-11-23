import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'demo_repository.dart';
import 'firebase_repository.dart';
import 'domain.dart';
import 'login_screen.dart';
import 'design.dart';

// Public Android client configuration; build flags can target another project.
const demoMode = bool.fromEnvironment('DEMO_MODE', defaultValue: false);
const firebaseOptions = FirebaseOptions(
  apiKey: String.fromEnvironment(
    'FIREBASE_API_KEY',
    defaultValue: 'AIzaSyAljzJ4QGhYOyzZOJ1ds2xhJjEkBx5_c2c',
  ),
  appId: String.fromEnvironment(
    'FIREBASE_APP_ID',
    defaultValue: '1:969155961120:android:5f9e4721c77ecd10cf7745',
  ),
  messagingSenderId: String.fromEnvironment(
    'FIREBASE_SENDER_ID',
    defaultValue: '969155961120',
  ),
  projectId: String.fromEnvironment(
    'FIREBASE_PROJECT_ID',
    defaultValue: 'reading-1eb24',
  ),
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ReadingRepository repository;
  if (demoMode) {
    repository = DemoRepository();
  } else {
    try {
      await Firebase.initializeApp(options: firebaseOptions);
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
    title: 'LiteraC',
    debugShowCheckedModeBanner: false,
    theme: readingTheme(),
    home: LoginScreen(repository: repository),
  );
}
