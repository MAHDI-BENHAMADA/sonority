import 'dart:io'; // Add this import for File class
import 'package:flutter/services.dart'; // For MethodChannel

class NativeAudioService {
  static const MethodChannel _channel =
      MethodChannel('com.example/audio_service');

  static Future<String> extractAudio(String videoPath) async {
    try {
      // Verify file exists before making the platform call
      final file = File(videoPath);
      if (!await file.exists()) {
        throw Exception('Video file does not exist at path: $videoPath');
      }

      final result = await _channel.invokeMethod('extractAudio', {
        // Fixed typo in method name
        'videoPath': videoPath,
      });

      // Verify the result is a valid path
      if (result == null || result.isEmpty) {
        throw Exception('Received empty audio path from native code');
      }

      // Verify the output file exists
      final audioFile = File(result);
      if (!await audioFile.exists()) {
        throw Exception(
            'Extracted audio file was not created at path: $result');
      }

      return result;
    } on PlatformException catch (e) {
      throw Exception(
          'Audio extraction failed: ${e.message}\nDetails: ${e.details}');
    } catch (e) {
      throw Exception('Audio extraction error: $e');
    }
  }
}
