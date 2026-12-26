import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:firebase_auth/firebase_auth.dart';

import 'domain.dart';
import 'practice.dart';

class QuizRateLimit implements Exception {}

class QuizGenerator {
  static const endpoint = String.fromEnvironment('QUIZ_API_URL');
  static const maxBytes = 5 * 1024 * 1024;

  Future<Map<String, dynamic>> _post(
    String route,
    List<int> body,
    ContentType type,
  ) async {
    final uri = Uri.tryParse(endpoint);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      throw const FormatException('Configure the HTTPS quiz server first.');
    }
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (user == null || token == null) {
      throw const FormatException('Sign in with a teacher account.');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.postUrl(uri.resolve(route));
      request.followRedirects = false;
      request.headers.contentType = type;
      request.headers.set('Authorization', 'Bearer $token');
      request.headers.set('X-Firebase-Uid', user.uid);
      request.add(body);
      final response = await request.close().timeout(
        const Duration(seconds: 60),
      );
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 429 && route == '/generate') {
        throw QuizRateLimit();
      }
      final data = jsonDecode(text) as Map<String, dynamic>;
      if (response.statusCode != 200) {
        throw FormatException(data['detail'] as String);
      }
      return data;
    } finally {
      client.close(force: true);
    }
  }

  Future<String?> importPdf() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    if (result == null) return null;
    final file = result.files.single;
    if (file.size > maxBytes || file.path == null) {
      throw const FormatException('Select a readable PDF up to 5 MB.');
    }
    final bytes = await File(file.path!).readAsBytes();
    final data = await _post(
      '/extract',
      bytes,
      ContentType('application', 'pdf'),
    );
    final passage = (data['passage'] as String).trim();
    if (passage.isEmpty || passage.length > 20000) {
      throw const FormatException('Choose a shorter PDF with selectable text.');
    }
    return passage;
  }

  Future<List<Map<String, dynamic>>> generate(
    String passage,
    int grade,
    String difficulty, {
    required int count,
    required List<String> previous,
  }) async {
    final body = jsonEncode({
      'passage': passage,
      'grade': grade,
      'difficulty': difficulty,
      'count': count,
      'previous': previous,
    });
    final data = await _post('/generate', utf8.encode(body), ContentType.json);
    return parseQuestions(data, count: count);
  }

  static List<Map<String, dynamic>> parseQuestions(
    Map<String, dynamic> data, {
    int count = 5,
  }) {
    const invalid = FormatException('Invalid quiz. Please generate again.');
    final items = data['questions'];
    if (count < 1 ||
        count > maxQuizQuestions ||
        items is! List ||
        items.length != count) {
      throw invalid;
    }
    final prompts = <String>{};
    final result = <Map<String, dynamic>>[];
    for (final item in items) {
      if (item is! Map<String, dynamic>) throw invalid;
      final options = item['options'];
      final key = item['key'];
      final prompt = item['prompt'];
      final explanation = item['explanation'];
      if (prompt is! String ||
          prompt.trim().isEmpty ||
          prompt.length > 1000 ||
          !prompts.add(prompt.trim().toLowerCase()) ||
          explanation is! String ||
          explanation.trim().isEmpty ||
          explanation.length > 2000 ||
          !readingSkills.contains(item['skill']) ||
          key is! int ||
          key < 0 ||
          key > 2 ||
          options is! List ||
          options.length != 3 ||
          options.any(
            (v) => v is! String || v.trim().isEmpty || v.length > 500,
          )) {
        throw invalid;
      }
      final choices = options.cast<String>().map((v) => v.trim().toLowerCase());
      if (choices.toSet().length != 3) throw invalid;
      result.add(item);
    }
    return result;
  }
}
