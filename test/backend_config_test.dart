import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:reading_practice/main.dart';

void main() {
  test('normal builds use the configured live Firebase project', () {
    final config =
        jsonDecode(File('config/reading-1eb24.json').readAsStringSync())
            as Map<String, dynamic>;

    expect(demoMode, isFalse);
    expect(firebaseOptions.projectId, config['FIREBASE_PROJECT_ID']);
    expect(firebaseOptions.appId, config['FIREBASE_APP_ID']);
    expect(firebaseOptions.apiKey, config['FIREBASE_API_KEY']);
    expect(firebaseOptions.messagingSenderId, config['FIREBASE_SENDER_ID']);
  });
}
