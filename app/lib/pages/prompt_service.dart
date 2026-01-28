import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class PromptService {
  static const apiKey = 'REDACTED_GEMINI_KEY';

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

    debugPrint("--- GEMINI DEBUG: Preparing Request ---");

    final promptText = '''
You are a speech coach. 
Based on this transcript: "${transcript.length > 500 ? transcript.substring(0, 500) : transcript}..."
And these user notes: "$userNotes"
Provide exactly 3 short, actionable bullet points (max 10 words each) for the user to improve in their NEXT session.
Also, provide 1 short motivational quote at the end.
Strictly follow this format with the pipe separator:
- Advice 1
- Advice 2
- Advice 3
|
"Quote" - Author
''';

    try {
      // FIX: Using 'gemini-flash-latest' which corresponds to 1.5 Flash (higher quota)
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent?key=$apiKey',
      );

      debugPrint("--- GEMINI DEBUG: Sending to $url ---");

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          "contents": [
            {
              "parts": [
                {"text": promptText}
              ]
            }
          ],
          "generationConfig": {
            "temperature": 0.7,
            "maxOutputTokens": 200,
          }
        }),
      );

      debugPrint("--- GEMINI DEBUG: Status Code: ${response.statusCode} ---");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final result =
            data['candidates']?[0]?['content']?['parts']?[0]?['text'];
        debugPrint("--- GEMINI DEBUG: Success! ---");
        return result ?? "Failed to generate feedback.|Keep going!";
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

    final random = Random();
    final selected = interests[random.nextInt(interests.length)];
    final promptText = '''
You are a creative assistant for a speaking practice app.
Generate a single, short, open-ended speaking prompt (max 20 words) about the topic: "$selected".
Make it unique, reflective, and non-repetitive. Avoid generic advice.
Return only the prompt.
''';

    try {
      final url = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-flash-latest:generateContent?key=$apiKey',
      );

      debugPrint("--- GEMINI DEBUG (Prompt): Sending Request ---");

      final response = await http.post(
        url,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          "contents": [
            {
              "parts": [
                {"text": promptText}
              ]
            }
          ],
          "generationConfig": {
            "temperature": 0.9,
            "topK": 20,
            "topP": 0.95,
            "maxOutputTokens": 60,
            "candidateCount": 1
          }
        }),
      );

      debugPrint(
          "--- GEMINI DEBUG (Prompt): Status ${response.statusCode} ---");

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final generated =
            data['candidates']?[0]?['content']?['parts']?[0]?['text'];
        return generated?.trim();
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
