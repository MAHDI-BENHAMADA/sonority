import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import '../config/app_config.dart';

class PromptService {
  static Uri _endpoint(String path) {
    final base = AppConfig.backendBaseUrl.trim();
    return Uri.parse('$base$path');
  }

  Future<List<String>> _loadUserInterests() async {
    final prefs = await SharedPreferences.getInstance();
    final interestsJson = prefs.getString('user_interests');
    return interestsJson != null
        ? List<String>.from(jsonDecode(interestsJson))
        : [];
  }

  Future<String> generateFeedback(String transcript, String userNotes) async {
    if (transcript.isEmpty && userNotes.isEmpty) {
      return "- Speak clearly and comfortably.\n- Maintain eye contact.\n- Pace yourself.| \"The only way to do great work is to love what you do.\" - Steve Jobs";
    }

    if (!AppConfig.hasBackendUrl) {
      return "Backend not configured. Set APP_BACKEND_URL.|Keep practicing!";
    }

    debugPrint("--- GEMINI DEBUG: Preparing Request ---");

    final shortTranscript =
        transcript.length > 500 ? transcript.substring(0, 500) : transcript;

    try {
      final url = _endpoint('/ai/feedback');

      debugPrint("--- GEMINI DEBUG: Sending to $url ---");

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'transcript': shortTranscript,
          'userNotes': userNotes,
        }),
      );

      debugPrint("--- GEMINI DEBUG: Status Code: ${response.statusCode} ---");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final result = data['feedback'] ?? data['text'] ?? data['result'];
        debugPrint("--- GEMINI DEBUG: Success! ---");
        return result?.toString() ?? "Failed to generate feedback.|Keep going!";
      } else {
        debugPrint("--- GEMINI DEBUG: ERROR RESPONSE ---");
        debugPrint(response.body);

        // Handle Quota Error specifically
        if (response.statusCode == 429) {
          return "Coach is busy (Quota Limit). Try again in a minute.|Keep practicing!";
        }
        return "Could not generate feedback.|Practice makes perfect.";
      }
    } catch (e) {
      debugPrint("--- GEMINI DEBUG: EXCEPTION ---");
      debugPrint(e.toString());
      return "Check your internet connection.|You got this!";
    }
  }

  Future<String?> generatePromptFromInterests() async {
    final interests = await _loadUserInterests();
    if (interests.isEmpty) {
      return "No interests found. Add interests in the menu!";
    }

    if (!AppConfig.hasBackendUrl) {
      return "Backend not configured. Set APP_BACKEND_URL.";
    }

    final random = Random();
    final selected = interests[random.nextInt(interests.length)];
    try {
      final url = _endpoint('/ai/prompt');

      debugPrint("--- GEMINI DEBUG (Prompt): Sending Request ---");

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'topic': selected}),
      );

      debugPrint(
          "--- GEMINI DEBUG (Prompt): Status ${response.statusCode} ---");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final generated = data['prompt'] ?? data['text'] ?? data['result'];
        return generated?.toString().trim();
      } else {
        debugPrint("--- GEMINI DEBUG (Prompt): ERROR ${response.body} ---");
      }
      return "Failed to generate prompt. Try again!";
    } catch (e) {
      debugPrint("--- GEMINI DEBUG (Prompt): EXCEPTION $e ---");
      return "Failed to generate prompt. Try again!";
    }
  }
}
