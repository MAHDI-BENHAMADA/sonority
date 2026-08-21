import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'native_audio_service.dart';
import '../config/app_config.dart';

class AssemblyAIService {
  AssemblyAIService();

  Uri _endpoint(String path) {
    final base = AppConfig.backendBaseUrl.trim();
    return Uri.parse('$base$path');
  }

  Future<File> _extractAudio(File videoFile) async {
    final audioPath = await NativeAudioService.extractAudio(videoFile.path);
    return File(audioPath);
  }

  Future<String> _uploadFileDirect(File file) async {
    debugPrint("--- AssemblyAI DEBUG: Using direct API (no backend) ---");

    if (!AppConfig.hasAssemblyaiKey) {
      throw Exception(
          'AssemblyAI key not configured. Use: --dart-define=ASSEMBLYAI_API_KEY=your_key');
    }

    final uploadUri = Uri.parse('https://api.assemblyai.com/v2/upload');
    final bytes = await file.readAsBytes();
    final request = http.Request('POST', uploadUri);
    request.headers['authorization'] = AppConfig.assemblyaiApiKey;
    request.headers['content-type'] = 'audio/wav';
    request.bodyBytes = bytes;

    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['upload_url'];
    } else {
      throw Exception('Direct upload failed: ${response.statusCode}');
    }
  }

  Future<String> uploadFile(File file) async {
    if (AppConfig.hasBackendUrl) {
      final request = http.MultipartRequest(
        'POST',
        _endpoint('/transcription/upload'),
      );
      request.files.add(
        await http.MultipartFile.fromPath('file', file.path),
      );

      final streamedResponse = await request.send();
      final response = await http.Response.fromStream(streamedResponse);

      if (response.statusCode == 200) {
        return jsonDecode(response.body)['upload_url'];
      } else {
        throw Exception('Upload failed: ${response.statusCode}');
      }
    } else {
      return _uploadFileDirect(file);
    }
  }

  Future<String> _createTranscriptDirect(String audioUrl) async {
    if (!AppConfig.hasAssemblyaiKey) {
      throw Exception(
          'AssemblyAI key not configured. Use: --dart-define=ASSEMBLYAI_API_KEY=your_key');
    }

    final response = await http.post(
      Uri.parse('https://api.assemblyai.com/v2/transcript'),
      headers: {
        'authorization': AppConfig.assemblyaiApiKey,
        'content-type': 'application/json',
      },
      body: jsonEncode({
        'audio_url': audioUrl,
        'disfluencies': true,
        'speaker_labels': true,
      }),
    );

    final data = jsonDecode(response.body);
    if (response.statusCode == 200) {
      return data['id'];
    } else {
      throw Exception('Direct transcript creation failed: ${response.statusCode}');
    }
  }

  Future<String> createTranscript(String audioUrl) async {
    if (AppConfig.hasBackendUrl) {
      final response = await http.post(
        _endpoint('/transcription/create'),
        headers: {'content-type': 'application/json'},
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
    } else {
      return _createTranscriptDirect(audioUrl);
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
          _endpoint('/transcription/$transcriptId'),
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

  Future<String> _getTranscriptDirect(String transcriptId) async {
    if (!AppConfig.hasAssemblyaiKey) {
      throw Exception(
          'AssemblyAI key not configured. Use: --dart-define=ASSEMBLYAI_API_KEY=your_key');
    }

    final response = await http.get(
      Uri.parse('https://api.assemblyai.com/v2/transcript/$transcriptId'),
      headers: {'authorization': AppConfig.assemblyaiApiKey},
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      switch (data['status']) {
        case 'completed':
          return data['text'] ?? 'No transcript available';
        case 'error':
          throw Exception(data['error']);
        default:
          return "processing";
      }
    } else {
      throw Exception('Failed to get transcript: ${response.statusCode}');
    }
  }

  Future<String> getTranscript(String transcriptId) async {
    if (AppConfig.hasBackendUrl) {
      final response = await http.get(
        _endpoint('/transcription/$transcriptId'),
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
    } else {
      return _getTranscriptDirect(transcriptId);
    }
  }
}
