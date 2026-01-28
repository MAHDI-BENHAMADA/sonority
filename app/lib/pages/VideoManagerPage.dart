import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'VideoPlayerScreen.dart';

class VideoManagerPage extends StatefulWidget {
  final VoidCallback onReviewCompleted;

  const VideoManagerPage({
    super.key,
    required this.onReviewCompleted,
  });

  @override
  State<VideoManagerPage> createState() => _VideoManagerPageState();
}

class _VideoManagerPageState extends State<VideoManagerPage> {
  List<FileSystemEntity> _videos = [];
  final Map<String, String?> _thumbnailCache = {};
  final Map<String, DateTime> _fileDates = {};
  final Map<String, int> _fileSizes = {};
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  // ... [Keep _getStoragePath, _loadVideos, _getOrGenerateThumbnail, _deleteVideo as is] ...
  Future<String> _getStoragePath() async {
    // ... [Original Code] ...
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
    // ... [Original Code] ...
    if (!mounted) return;
    setState(() => _isLoading = true);

    try {
      final videoDir = Directory(await _getStoragePath());
      if (!await videoDir.exists()) {
        if (mounted) {
          setState(() {
            _videos = [];
            _isLoading = false;
          });
        }
        return;
      }

      final files = await videoDir.list().toList();
      final videos =
          files.where((f) => f.path.toLowerCase().endsWith('.mp4')).toList();

      _fileDates.clear();
      _fileSizes.clear();

      for (var video in videos) {
        if (await video.exists()) {
          final stat = await video.stat();
          _fileDates[video.path] = stat.modified;
          _fileSizes[video.path] = stat.size;
        }
      }

      if (mounted) {
        setState(() {
          _videos = videos
            ..sort((a, b) {
              final aDate = _fileDates[a.path] ?? DateTime(0);
              final bDate = _fileDates[b.path] ?? DateTime(0);
              return bDate.compareTo(aDate); // Newest first
            });
          _isLoading = false;
        });
      }
    } catch (e) {
      print('Error loading videos: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load videos: $e')),
        );
        setState(() => _isLoading = false);
      }
    }
  }

  Future<String?> _getOrGenerateThumbnail(String videoPath) async {
    // ... [Original Code] ...
    if (_thumbnailCache.containsKey(videoPath)) {
      return _thumbnailCache[videoPath];
    }

    try {
      final thumbPath = await VideoThumbnail.thumbnailFile(
        video: videoPath,
        thumbnailPath: (await getTemporaryDirectory()).path,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 150,
        quality: 75,
      );
      _thumbnailCache[videoPath] = thumbPath; // Save to cache
      return thumbPath;
    } catch (e) {
      print('Error generating thumbnail: $e');
      return null;
    }
  }

  Future<void> _deleteVideo(FileSystemEntity file) async {
    // ... [Original Code] ...
    try {
      if (await file.exists()) {
        await file.delete();

        // CLEANUP SHARED PREFS
        final prefs = await SharedPreferences.getInstance();
        await prefs.remove('note_${file.path}'); // Remove Notes
        await prefs.remove('transcript_${file.path}'); // Remove Transcript

        if (mounted) {
          setState(() {
            _videos.removeWhere((f) => f.path == file.path);
            _thumbnailCache.remove(file.path); // Remove from cache
            _fileDates.remove(file.path);
            _fileSizes.remove(file.path);
          });
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
                content: Text('Video deleted'), duration: Duration(seconds: 1)),
          );
        }
      }
    } catch (e) {
      print('Error deleting video: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to delete video: $e')),
        );
      }
      await _loadVideos();
    }
  }

  // --- NEW METHOD FOR SELECTION DIALOG ---
  void _showReviewModeSelector(BuildContext context, FileSystemEntity file) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "Choose Review Mode",
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),

            // OPTION 1: QUICK REVIEW
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.blue.shade50, shape: BoxShape.circle),
                child: const Icon(Icons.play_circle_filled, color: Colors.blue),
              ),
              title: const Text("Quick Review"),
              subtitle: const Text("Watch normally. Good for habit building."),
              onTap: () async {
                Navigator.pop(ctx);
                if (await file.exists()) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => VideoPlayerGuidedScreen(
                        file: File(file.path),
                        onReviewComplete: widget.onReviewCompleted,
                        isQuickReview: true, // <--- ENABLE QUICK MODE
                      ),
                    ),
                  );
                }
              },
            ),
            const Divider(),

            // OPTION 2: ISOLATION METHOD
            ListTile(
              leading: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                    color: Colors.pink.shade50, shape: BoxShape.circle),
                child: const Icon(Icons.layers, color: Colors.pink),
              ),
              title: const Text("Isolation Method"),
              subtitle: const Text(
                  "Deep dive: Visual → Vocal → Script. Best for improvement."),
              onTap: () async {
                Navigator.pop(ctx);
                if (await file.exists()) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => VideoPlayerGuidedScreen(
                        file: File(file.path),
                        onReviewComplete: widget.onReviewCompleted,
                        isQuickReview: false, // <--- DISABLE QUICK MODE
                      ),
                    ),
                  );
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // ... [Keep build method as is] ...
    return Scaffold(
      backgroundColor: const Color(0xFFF0F0F7),
      body: Stack(
        children: [
          _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.black54))
              : _videos.isEmpty
                  ? const Center(
                      child: Text(
                        'No videos yet',
                        style: TextStyle(color: Colors.black54, fontSize: 18),
                      ),
                    )
                  : RefreshIndicator(
                      onRefresh: _loadVideos,
                      child: ListView.builder(
                        padding: EdgeInsets.fromLTRB(
                          16,
                          kToolbarHeight +
                              MediaQuery.of(context).padding.top +
                              8,
                          16,
                          90,
                        ),
                        itemCount: _videos.length,
                        itemBuilder: (_, index) {
                          final file = _videos[index];
                          return _buildVideoCard(file);
                        },
                      ),
                    ),
          _buildBlurredAppBar(context),
        ],
      ),
    );
  }

  Widget _buildBlurredAppBar(BuildContext context) {
    // ... [Original Code] ...
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8.0, sigmaY: 8.0),
        child: Container(
          padding: EdgeInsets.only(top: MediaQuery.of(context).padding.top),
          height: kToolbarHeight + MediaQuery.of(context).padding.top,
          color: const Color(0xFFF0F0F7).withOpacity(0.75),
          child: Center(
            child: Text(
              'SONO LOG',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black87.withOpacity(0.8),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVideoCard(FileSystemEntity file) {
    final fileName = file.path.split('/').last;
    final fileDate = _fileDates[file.path];
    final fileSizeInBytes = _fileSizes[file.path] ?? 0;
    final fileSizeInMB = (fileSizeInBytes / (1024 * 1024)).toStringAsFixed(1);

    return GestureDetector(
      onTap: () => _showReviewModeSelector(context, file), // <--- CHANGED HERE
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.08),
              blurRadius: 20,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: 90,
                height: 90,
                child: FutureBuilder<String?>(
                  future: _getOrGenerateThumbnail(file.path),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.done &&
                        snapshot.data != null) {
                      return Image.file(
                        File(snapshot.data!),
                        fit: BoxFit.cover,
                      );
                    }
                    return Container(
                      color: Colors.grey.shade200,
                      child: const Icon(Icons.videocam, color: Colors.grey),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    fileName,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.black87,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  if (fileDate != null)
                    Text(
                      '${fileDate.day}/${fileDate.month}/${fileDate.year} ${fileDate.hour}:${fileDate.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    '$fileSizeInMB MB',
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
            Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon:
                      const Icon(Icons.edit_outlined, color: Colors.blueAccent),
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                          content: Text('Rename feature coming soon!')),
                    );
                  },
                ),
                IconButton(
                  icon: Icon(Icons.delete_forever_rounded,
                      color: Colors.red.shade300),
                  onPressed: () => _deleteVideo(file),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
