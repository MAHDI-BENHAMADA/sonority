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

  Future<String> _generateFeedbackDirect(String transcript, String userNotes) async {
    debugPrint("--- GEMINI DEBUG: Using direct API (no backend) ---");

    if (!AppConfig.hasGeminiKey) {
      return "Gemini key not configured. Use: --dart-define=GEMINI_API_KEY=your_key|Keep practicing!";
    }

    final shortTranscript =
        transcript.length > 500 ? transcript.substring(0, 500) : transcript;

    try {
      final prompt =
          'You are a speech coach.\nBased on this transcript: "$shortTranscript"\nAnd these user notes: "$userNotes"\nProvide exactly 3 short, actionable bullet points (max 10 words each) for the user to improve in their NEXT session.\nAlso, provide 1 short motivational quote at the end.\nStrictly follow this format with the pipe separator:\n- Advice 1\n- Advice 2\n- Advice 3\n|\n"Quote" - Author';

      final response = await http.post(
        Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent?key=${AppConfig.geminiApiKey}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {'parts': [{'text': prompt}]}
          ],
          'generationConfig': {
            'temperature': 0.7,
            'maxOutputTokens': 200,
          },
        }),
      );

      debugPrint("--- GEMINI DEBUG: Direct Status Code: ${response.statusCode} ---");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final text =
            data['candidates']?[0]?['content']?['parts']?[0]?['text'] ?? '';
        debugPrint("--- GEMINI DEBUG: Success! ---");
        return text.isNotEmpty ? text : "Failed to generate feedback.|Keep going!";
      } else {
        debugPrint("--- GEMINI DEBUG: ERROR RESPONSE ---");
        debugPrint(response.body);

        if (response.statusCode == 429) {
          return "Coach is busy (Quota). Try again in a minute.|Keep it up!";
        }
        return "Failed: ${response.statusCode}|${response.reasonPhrase}";
      }
    } catch (e) {
      debugPrint("--- GEMINI DEBUG: EXCEPTION ---");
      debugPrint(e.toString());
      return "Error: Check connection.|You got this!";
    }
  }

  Future<String> generateFeedback(String transcript, String userNotes) async {
    if (transcript.isEmpty && userNotes.isEmpty) {
      return "- Speak clearly and comfortably.\n- Maintain eye contact.\n- Pace yourself.| \"The only way to do great work is to love what you do.\" - Steve Jobs";
    }

    // Use backend if available, otherwise use direct API
    if (AppConfig.hasBackendUrl) {
      debugPrint("--- GEMINI DEBUG: Using backend ---");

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
    } else {
      return _generateFeedbackDirect(transcript, userNotes);
    }
  }

  Future<String?> _generatePromptDirectFromInterests(String topic) async {
    debugPrint("--- GEMINI DEBUG (Prompt): Using direct API (no backend) ---");

    if (!AppConfig.hasGeminiKey) {
      return "Gemini key not configured. Use: --dart-define=GEMINI_API_KEY=your_key";
    }

    try {
      final prompt =
          'You are a creative assistant for a speaking practice app.\nGenerate one complete sentence (12-20 words) as an open-ended speaking prompt about the topic: "$topic".\nMake it unique, reflective, and non-repetitive. Avoid generic advice.\nReturn only the sentence.';

      final response = await http.post(
        Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent?key=${AppConfig.geminiApiKey}'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'contents': [
            {'parts': [{'text': prompt}]}
          ],
          'generationConfig': {
            'temperature': 0.9,
            'topK': 20,
            'topP': 0.95,
            'maxOutputTokens': 60,
            'candidateCount': 1,
          },
        }),
      );

      debugPrint(
          "--- GEMINI DEBUG (Prompt): Direct Status ${response.statusCode} ---");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final text =
            data['candidates']?[0]?['content']?['parts']?[0]?['text'] ?? '';
        final normalized = text.trim();
        final wordCount =
            normalized.isEmpty ? 0 : normalized.split(RegExp(r'\s+')).length;
        if (wordCount < 5) {
          return 'Talk about $topic and why it matters to you.';
        }
        return normalized;
      } else {
        debugPrint("--- GEMINI DEBUG (Prompt): ERROR ${response.body} ---");
        return "Failed: ${response.statusCode} - ${response.reasonPhrase}";
      }
    } catch (e) {
      debugPrint("--- GEMINI DEBUG (Prompt): EXCEPTION $e ---");
      return "Error: $e";
    }
  }

  Future<String?> generatePromptFromInterests() async {
    final interests = await _loadUserInterests();
    if (interests.isEmpty) {
      return "No interests found. Add interests in the menu!";
    }

    final random = Random();
    final selected = interests[random.nextInt(interests.length)];

    // Use backend if available, otherwise use direct API
    if (AppConfig.hasBackendUrl) {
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
    } else {
      return _generatePromptDirectFromInterests(selected);
    }
  }
}
