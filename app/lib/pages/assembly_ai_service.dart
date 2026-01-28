import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'native_audio_service.dart';

class AssemblyAIService {
  static const String _baseUrl = 'https://api.assemblyai.com/v2';
  final String apiKey;

  AssemblyAIService(this.apiKey);

  Future<File> _extractAudio(File videoFile) async {
    final audioPath = await NativeAudioService.extractAudio(videoFile.path);
    return File(audioPath);
  }

  Future<String> uploadFile(File file) async {
    final bytes = await file.readAsBytes();
    final response = await http.post(
      Uri.parse('$_baseUrl/upload'),
      headers: {
        'authorization': apiKey,
        'transfer-encoding': 'chunked',
        'content-type': 'audio/wav',
      },
      body: bytes,
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body)['upload_url'];
    } else {
      throw Exception('Upload failed: ${response.statusCode}');
    }
  }

  Future<String> createTranscript(String audioUrl) async {
    final response = await http.post(
      Uri.parse('$_baseUrl/transcript'),
      headers: {
        'authorization': apiKey,
        'content-type': 'application/json',
      },
      body: jsonEncode({
        'audio_url': audioUrl,
        'disfluencies': true,
        'speaker_labels': true,
      }),
    );

    if (response.statusCode == 200) {
      return jsonDecode(response.body)['id'];
    } else {
      throw Exception('Transcript creation failed: ${response.statusCode}');
    }
  }

  Future<String> transcribeVideo(File videoFile) async {
    File? audioFile;
    try {
      audioFile = await _extractAudio(videoFile);
      final uploadUrl = await uploadFile(audioFile);
      final transcriptId = await createTranscript(uploadUrl);

      while (true) {
        await Future.delayed(const Duration(seconds: 2));
        final transcript = await http.get(
          Uri.parse('$_baseUrl/transcript/$transcriptId'),
          headers: {'authorization': apiKey},
        );

        final data = jsonDecode(transcript.body);
        switch (data['status']) {
          case 'completed':
            return data['text'] ?? 'No transcript available';
          case 'error':
            throw Exception(data['error']);
          default:
            continue;
        }
      }
    } finally {
      await audioFile?.delete();
    }
  }

  Future<String> getTranscript(String transcriptId) async {
    final response = await http.get(
      Uri.parse('$_baseUrl/transcript/$transcriptId'),
      headers: {'authorization': apiKey},
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      switch (data['status']) {
        case 'completed':
          return data['text'] ?? 'No transcript available';
        case 'error':
          throw Exception(data['error']);
        default:
          return "processing"; // Still processing
      }
    } else {
      throw Exception('Failed to get transcript: ${response.statusCode}');
    }
  }
}
