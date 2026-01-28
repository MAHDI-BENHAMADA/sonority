import 'dart:convert';
import 'dart:io';
import 'package:ffmpeg_kit_flutter_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_full/return_code.dart'; // Add this import
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class AssemblyAIService {
  static const String _baseUrl = 'https://api.assemblyai.com/v2';
  final String apiKey;

  AssemblyAIService(this.apiKey);

  Future<File> _extractAudio(File videoFile) async {
    final tempDir = await getTemporaryDirectory();
    final audioPath = '${tempDir.path}/audio_${DateTime.now().millisecondsSinceEpoch}.wav';
    
    final command = '-i "${videoFile.path}" -vn -acodec pcm_s16le -ar 44100 -ac 2 "$audioPath"';
    
    try {
      print('Executing FFmpeg command: $command');
      final session = await FFmpegKit.execute(command); // Static method call
      
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode)) {
        throw Exception('FFmpeg failed with return code $returnCode');
      }

      final audioFile = File(audioPath);
      if (!await audioFile.exists()) {
        throw Exception('Output audio file was not created');
      }

      return audioFile;
    } catch (e) {
      print('Audio extraction error: $e');
      rethrow;
    }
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
}