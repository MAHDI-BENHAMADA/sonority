import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:video_thumbnail/video_thumbnail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'VideoPlayerScreen.dart';

// Debounce helper for search
class _Debouncer {
  final Duration delay;
  Timer? _timer;

  _Debouncer({this.delay = const Duration(milliseconds: 300)});

  void run(VoidCallback action) {
    _timer?.cancel();
    _timer = Timer(delay, action);
  }

  void dispose() {
    _timer?.cancel();
  }
}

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
  List<FileSystemEntity> _videos = <FileSystemEntity>[];
  List<FileSystemEntity> _filteredVideos = <FileSystemEntity>[];
  final Map<String, String?> _thumbnailCache = {};
  final Map<String, DateTime> _fileDates = {};
  final Map<String, int> _fileSizes = {};
  String? _thumbnailDirPath;
  bool _isLoading = true;
  bool _needsStoragePermission = false;
  final _searchController = TextEditingController();
  late final _searchDebouncer = _Debouncer();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _loadVideos();
  }

  @override
  void dispose() {
    _searchDebouncer.dispose();
    _searchController.dispose();
    super.dispose();
  }

  /// Perform search with debounce
  void _performSearch(String query) {
    _searchDebouncer.run(() {
      setState(() {
        _searchQuery = query.toLowerCase();
        _filteredVideos = _videos
            .where((video) => video.path.toLowerCase().contains(_searchQuery))
            .toList();
      });
    });
  }

  bool _isVideoPermissionGranted(PermissionStatus status) {
    return status.isGranted || status.isLimited;
  }

  Future<bool> _ensureStorageAccess({bool requestPermission = true}) async {
    if (!Platform.isAndroid) return true;

    try {
      final androidInfo = await DeviceInfoPlugin().androidInfo;
      if (androidInfo.version.sdkInt >= 33) {
        final status = await Permission.videos.status;
        if (_isVideoPermissionGranted(status)) return true;
        if (!requestPermission) return false;
        final result = await Permission.videos.request();
        return _isVideoPermissionGranted(result);
      }

      final status = await Permission.storage.status;
      if (status.isGranted) return true;
      if (!requestPermission) return false;
      final result = await Permission.storage.request();
      return result.isGranted;
    } catch (e) {
      print('Permission check failed: $e');
      return false;
    }
  }

  Future<String?> _getFallbackStoragePath() async {
    try {
      final fallbackDir = await getApplicationDocumentsDirectory();
      final fallbackPath = '${fallbackDir.path}/sonority';
      final fallback = Directory(fallbackPath);
      if (!await fallback.exists()) {
        await fallback.create(recursive: true);
      }

      return fallback.path;
    } catch (e) {
      print('Fallback storage failed: $e');
      return null;
    }
  }

  Future<String> _getThumbnailDirectory() async {
    if (_thumbnailDirPath != null) return _thumbnailDirPath!;
    final baseDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(baseDir.path, 'sonority_thumbs'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    _thumbnailDirPath = dir.path;
    return _thumbnailDirPath!;
  }

  Future<String> _buildThumbnailPath(String videoPath) async {
    final cachedDate = _fileDates[videoPath];
    final statDate = cachedDate ?? (await File(videoPath).stat()).modified;
    _fileDates[videoPath] = statDate;
    final baseName = p.basenameWithoutExtension(videoPath);
    final fileName = '${baseName}_${statDate.millisecondsSinceEpoch}.jpg';
    return p.join(await _getThumbnailDirectory(), fileName);
  }

  Future<List<String>> _getStoragePaths() async {
    final paths = <String>{};

    final fallbackPath = await _getFallbackStoragePath();
    if (fallbackPath != null) {
      paths.add(fallbackPath);
    }

    if (!Platform.isAndroid) {
      return paths.toList(growable: false);
    }

    final hasSharedStorageAccess =
        await _ensureStorageAccess(requestPermission: false);
    if (hasSharedStorageAccess) {
      paths.add('/storage/emulated/0/sonority');
    }

    return paths.toList(growable: false);
  }

  // ... [Keep _loadVideos, _getOrGenerateThumbnail, _deleteVideo as is] ...
  Future<void> _loadVideos() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _needsStoragePermission = false;
    });

    try {
      final storagePaths = await _getStoragePaths();
      if (storagePaths.isEmpty) {
        if (mounted) {
          setState(() {
            _videos = <FileSystemEntity>[];
            _filteredVideos = <FileSystemEntity>[];
            _isLoading = false;
            _needsStoragePermission = true;
          });
        }
        return;
      }

      final videos = <FileSystemEntity>[];
      for (final storagePath in storagePaths) {
        final videoDir = Directory(storagePath);
        if (!await videoDir.exists()) {
          continue;
        }

        try {
          final files = await videoDir.list().toList();
          videos.addAll(
              files.where((f) => f.path.toLowerCase().endsWith('.mp4')));
        } on FileSystemException catch (e) {
          print('Skipping inaccessible directory $storagePath: $e');
        }
      }

      _fileDates.clear();
      _fileSizes.clear();

      for (var video in videos) {
        if (await video.exists()) {
          final stat = await video.stat();
          _fileDates[video.path] = stat.modified;
          _fileSizes[video.path] = stat.size;
        }
      }

      final hasSharedStorageAccess = !Platform.isAndroid ||
          await _ensureStorageAccess(requestPermission: false);

      final sortedVideos = (videos
            ..sort((a, b) {
              final aDate = _fileDates[a.path] ?? DateTime(0);
              final bDate = _fileDates[b.path] ?? DateTime(0);
              return bDate.compareTo(aDate); // Newest first
            }))
          .toList(growable: false);

      if (mounted) {
        setState(() {
          _videos = sortedVideos;
          _filteredVideos =
              _searchQuery.isEmpty ? _videos : _performSearchSync();
          _isLoading = false;
          _needsStoragePermission = Platform.isAndroid &&
              !hasSharedStorageAccess &&
              sortedVideos.isEmpty;
        });
      }
    } catch (e) {
      print('Error loading videos: $e');
      if (mounted) {
        final isStorageIssue = e.toString().contains('Permission denied') ||
            e is FileSystemException;
        setState(() {
          _isLoading = false;
          _needsStoragePermission = isStorageIssue;
        });
        if (!isStorageIssue) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to load videos: $e')),
          );
        }
      }
    }
  }

  /// Synchronous search to apply immediately after loading
  List<FileSystemEntity> _performSearchSync() {
    if (_searchQuery.isEmpty) return _videos;
    return _videos
        .where((video) => video.path.toLowerCase().contains(_searchQuery))
        .toList(growable: false);
  }

  Future<String?> _getOrGenerateThumbnail(String videoPath) async {
    // ... [Original Code] ...
    if (_thumbnailCache.containsKey(videoPath)) {
      return _thumbnailCache[videoPath];
    }

    try {
      final thumbPath = await _buildThumbnailPath(videoPath);
      if (await File(thumbPath).exists()) {
        _thumbnailCache[videoPath] = thumbPath; // Save to cache
        return thumbPath;
      }

      final Uint8List? bytes = await VideoThumbnail.thumbnailData(
        video: videoPath,
        imageFormat: ImageFormat.JPEG,
        maxWidth: 96,
        quality: 45,
      );
      if (bytes == null) return null;

      await File(thumbPath).writeAsBytes(bytes, flush: true);
      _thumbnailCache[videoPath] = thumbPath; // Save to cache
      return thumbPath;
    } catch (e) {
      print('Error generating thumbnail: $e');
      return null;
    }
  }

  Future<void> _deleteThumbnailFor(String videoPath) async {
    try {
      final thumbPath = await _buildThumbnailPath(videoPath);
      final thumbFile = File(thumbPath);
      if (await thumbFile.exists()) {
        await thumbFile.delete();
      }
    } catch (e) {
      print('Error deleting thumbnail: $e');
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
            _videos = List.from(_videos)
              ..removeWhere((f) => f.path == file.path);
            _filteredVideos = List.from(_filteredVideos)
              ..removeWhere((f) => f.path == file.path);
            _thumbnailCache.remove(file.path); // Remove from cache
            _fileDates.remove(file.path);
            _fileSizes.remove(file.path);
          });
          await _deleteThumbnailFor(file.path);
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
    final displayList = _filteredVideos.isEmpty && _searchQuery.isEmpty
        ? _videos
        : _filteredVideos;

    return Scaffold(
      backgroundColor: const Color(0xFFF0F0F7),
      body: Stack(
        children: [
          _isLoading
              ? const Center(
                  child: CircularProgressIndicator(color: Colors.black54))
              : _needsStoragePermission
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.folder_open,
                                size: 48, color: Colors.black54),
                            const SizedBox(height: 16),
                            const Text(
                              'Storage access is needed to load your videos.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.black87,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Your videos are still on the device, but Android is blocking app access to that folder.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.black54,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: () async {
                                final granted = await _ensureStorageAccess();
                                if (!mounted) return;
                                if (granted) {
                                  await _loadVideos();
                                } else {
                                  final opened = await openAppSettings();
                                  if (!opened && mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Could not open settings automatically. Please open app settings manually.',
                                        ),
                                      ),
                                    );
                                  }
                                }
                              },
                              child: const Text('Grant storage access'),
                            ),
                          ],
                        ),
                      ),
                    )
                  : displayList.isEmpty
                      ? const Center(
                          child: Text(
                            'No videos yet',
                            style:
                                TextStyle(color: Colors.black54, fontSize: 18),
                          ),
                        )
                      : RefreshIndicator(
                          onRefresh: _loadVideos,
                          child: CustomScrollView(
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: ClampingScrollPhysics(),
                            ),
                            slivers: [
                              // Search Bar (Sliver)
                              SliverPadding(
                                padding: EdgeInsets.fromLTRB(
                                  16,
                                  kToolbarHeight +
                                      MediaQuery.of(context).padding.top +
                                      16,
                                  16,
                                  12,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: TextField(
                                    controller: _searchController,
                                    onChanged: _performSearch,
                                    decoration: InputDecoration(
                                      hintText: 'Search videos...',
                                      prefixIcon: const Icon(Icons.search,
                                          color: Colors.grey),
                                      suffixIcon: _searchQuery.isNotEmpty
                                          ? GestureDetector(
                                              onTap: () {
                                                _searchController.clear();
                                                _performSearch('');
                                              },
                                              child: const Icon(Icons.clear,
                                                  color: Colors.grey),
                                            )
                                          : null,
                                      border: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                            color: Colors.black12),
                                      ),
                                      enabledBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                            color: Colors.black12),
                                      ),
                                      focusedBorder: OutlineInputBorder(
                                        borderRadius: BorderRadius.circular(12),
                                        borderSide: const BorderSide(
                                            color: Colors.pinkAccent, width: 2),
                                      ),
                                      filled: true,
                                      fillColor: Colors.white,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                              horizontal: 12),
                                    ),
                                  ),
                                ),
                              ),
                              // Video List (SliverList with optimizations)
                              SliverPadding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 0, 16, 90),
                                sliver: SliverList(
                                  delegate: SliverChildBuilderDelegate(
                                    (context, index) {
                                      final file = displayList[index];
                                      return RepaintBoundary(
                                        key: ValueKey<String>(file.path),
                                        child: _buildVideoCard(file),
                                      );
                                    },
                                    childCount: displayList.length,
                                    addAutomaticKeepAlives: false,
                                    addRepaintBoundaries: true,
                                  ),
                                ),
                              ),
                            ],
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
                        cacheWidth: 96,
                        filterQuality: FilterQuality.low,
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
