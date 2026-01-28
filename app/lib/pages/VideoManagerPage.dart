import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'VideoPlayerScreen.dart';

class VideoManagerPage extends StatefulWidget {
  const VideoManagerPage({super.key});

  @override
  State<VideoManagerPage> createState() => _VideoManagerPageState();
}

class _VideoManagerPageState extends State<VideoManagerPage> {
  List<FileSystemEntity> _videos = [];
  final Map<String, String?> _thumbnails = {};

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  Future<String> _getStoragePath() async {
    try {
      if (Platform.isAndroid) {
        final androidInfo = await DeviceInfoPlugin().androidInfo;
        if (androidInfo.version.sdkInt >= 30) {
          if (!await Permission.manageExternalStorage.isGranted) {
            await Permission.manageExternalStorage.request();
          }
        } else {
          if (!await Permission.storage.isGranted) {
            await Permission.storage.request();
          }
        }
      }

      final primaryDir = Directory('/storage/emulated/0/sonority');
      if (!await primaryDir.exists()) {
        await primaryDir.create(recursive: true);
      }
      return primaryDir.path;
    } catch (e) {
      print('Primary storage failed: $e');
      final fallbackDir = await getApplicationDocumentsDirectory();
      return fallbackDir.path;
    }
  }

  Future<void> _loadVideos() async {
    try {
      final videoDir = Directory(await _getStoragePath());
      final videos = await videoDir
          .list()
          .where((file) => file.path.toLowerCase().endsWith('.mp4'))
          .toList();

      // Load thumbnails
      for (var video in videos) {
        if (!_thumbnails.containsKey(video.path)) {
          final thumbnail = await _generateThumbnail(video.path);
          if (thumbnail != null) {
            _thumbnails[video.path] = thumbnail;
          }
        }
      }

      setState(() {
        _videos = videos..sort((a, b) => b.path.compareTo(a.path));
      });
    } catch (e) {
      print('Error loading videos: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load videos: $e')),
        );
      }
      setState(() {
        _videos = [];
      });
    }
  }

  Future<String?> _generateThumbnail(String videoPath) async {
    try {
      final thumbnailPath = await VideoThumbnail.thumbnailFile(
        video: videoPath,
        thumbnailPath: (await getTemporaryDirectory()).path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 128,
        quality: 50,
      );
      return thumbnailPath;
    } catch (e) {
      print('Error generating thumbnail: $e');
      return null;
    }
  }

  void _deleteVideo(FileSystemEntity file) async {
    try {
      await file.delete();
      _thumbnails.remove(file.path); // Remove cached thumbnail
      await _loadVideos();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Video deleted')),
        );
      }
    } catch (e) {
      print('Error deleting video: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete video: $e')),
        );
      }
    }
  }

  /*void _openVideo(File file) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => VideoPlayerScreen(file: file)),
    );
  }*/

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Video Manager'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadVideos,
          ),
        ],
      ),
      body: _videos.isEmpty
          ? const Center(child: Text('No videos found'))
          : ListView.builder(
              itemCount: _videos.length,
              itemBuilder: (_, index) {
                final file = _videos[index];
                final fileName = file.path.split('/').last;
                final fileDate = File(file.path).lastModifiedSync();
                final thumbnailPath = _thumbnails[file.path];

                return ListTile(
                  leading: thumbnailPath != null
                      ? Image.file(
                          File(thumbnailPath),
                          width: 64,
                          height: 64,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => 
                              const Icon(Icons.video_library),
                        )
                      : const Icon(Icons.video_library),
                  title: Text(fileName),
                  subtitle: Text(
                    '${fileDate.day}/${fileDate.month}/${fileDate.year} ${fileDate.hour}:${fileDate.minute}',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete, color: Colors.red),
                    onPressed: () => _deleteVideo(file),
                  ),
                  onTap: () => Navigator.push(
                   context,
                      MaterialPageRoute(
                   builder: (_) => VideoPlayerScreen(file: File(file.path)),
                 ),
                  ),
                );
              },
            ),
    );
  }
}