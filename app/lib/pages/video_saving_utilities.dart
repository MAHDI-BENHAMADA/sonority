import 'dart:async';
import 'dart:io';
import 'dart:ui'; // Required for ImageFilter (Blur)

import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' show join;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/session.dart';

// Type definition
typedef VoidCallback = void Function();

class VideoSavingUtilities {
  static AndroidDeviceInfo? _androidInfo;
  static String? _cachedStoragePath;

  static bool _isVideoPermissionGranted(PermissionStatus status) {
    return status.isGranted || status.isLimited;
  }

  static Future<bool> _canUseSharedStorage() async {
    if (!Platform.isAndroid) return true;

    _androidInfo ??= await DeviceInfoPlugin().androidInfo;
    final sdkInt = _androidInfo!.version.sdkInt;

    if (sdkInt >= 33) {
      final status = await Permission.videos.status;
      if (_isVideoPermissionGranted(status)) return true;

      final result = await Permission.videos.request();
      return _isVideoPermissionGranted(result);
    }

    final status = await Permission.storage.status;
    if (status.isGranted) return true;

    final result = await Permission.storage.request();
    return result.isGranted;
  }

  static Future<bool> _canWriteToDirectory(Directory directory) async {
    final probe = File(
      join(directory.path,
          '.write_probe_${DateTime.now().millisecondsSinceEpoch}.tmp'),
    );

    try {
      await probe.writeAsString('ok', flush: true);
      return await probe.exists();
    } catch (_) {
      return false;
    } finally {
      if (await probe.exists()) {
        await probe.delete();
      }
    }
  }

  /// Retrieves the application-specific storage path.
  static Future<String> getStoragePath() async {
    if (_cachedStoragePath != null) return _cachedStoragePath!;

    Future<String> resolveFallbackPath() async {
      final fallbackRoot = await getApplicationDocumentsDirectory();
      final fallbackDir = Directory(join(fallbackRoot.path, 'sonority'));

      if (!await fallbackDir.exists()) {
        await fallbackDir.create(recursive: true);
      }

      _cachedStoragePath = fallbackDir.path;
      return fallbackDir.path;
    }

    try {
      if (Platform.isAndroid && await _canUseSharedStorage()) {
        final sharedDir = Directory('/storage/emulated/0/sonority');
        if (!await sharedDir.exists()) {
          await sharedDir.create(recursive: true);
        }

        if (await _canWriteToDirectory(sharedDir)) {
          _cachedStoragePath = sharedDir.path;
          return sharedDir.path;
        }
      }

      return await resolveFallbackPath();
    } catch (_) {
      return await resolveFallbackPath();
    }
  }

  // ==============================================================================
  // 1. SHOW NAMING DIALOG (The New "White Popup" Design)
  // ==============================================================================

  /// Opens the "Session Complete" popup with Blur and Scale Animation.
  /// Calls [onSave] when the user clicks "Save" or "Skip".
  static Future<void> showNamingDialog({
    required BuildContext context,
    required int currentStreak,
    required Function(String? name) onSave,
  }) {
    return showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: "Dismiss",
      barrierColor: Colors.black.withOpacity(0.4), // Background dim
      transitionDuration: const Duration(milliseconds: 400),
      pageBuilder: (ctx, anim1, anim2) {
        return _NamingPopupWidget(
          currentStreak: currentStreak,
          onFinish: (name) {
            Navigator.of(ctx).pop(); // Close dialog
            onSave(name); // Pass name back to Home
          },
        );
      },
      transitionBuilder: (ctx, anim1, anim2, child) {
        // Scale and Fade Animation
        return ScaleTransition(
          scale: CurvedAnimation(
            parent: anim1,
            curve: Curves.elasticOut,
            reverseCurve: Curves.easeInCubic,
          ),
          child: FadeTransition(
            opacity: anim1,
            child: child,
          ),
        );
      },
    );
  }

  // ==============================================================================
  // 2. SAVING LOGIC (FFmpeg)
  // ==============================================================================

  /// Processes the video file and saves it to storage.
  static void handleClipSaving({
    required BuildContext context,
    required XFile file,
    required DateTime clipEndTime,
    required DateTime? clipStartTime,
    required DateTime? bgStartTime,
    required String? customName,
    required VoidCallback onSuccess,
  }) {
    if (clipStartTime != null && bgStartTime != null) {
      final offset =
          clipStartTime.difference(bgStartTime).inMilliseconds / 1000.0;
      final duration =
          clipEndTime.difference(clipStartTime).inMilliseconds / 1000.0;

      if (offset < 0 || duration <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Error: Invalid clip timing.')),
        );
        return;
      }

      _extractClipWithFastTrim(
        context,
        file.path,
        offset,
        duration,
        customName,
        onSuccess,
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('Error: Clip timing information missing.')),
      );
    }
  }

  static Future<void> _extractClipWithFastTrim(
      BuildContext context,
      String inputPath,
      double offset,
      double duration,
      String? customName,
      VoidCallback onSuccess) async {
    final storage = await getStoragePath();

    // --- Name Sanitization ---
    String baseName;
    if (customName != null && customName.trim().isNotEmpty) {
      String sanitized = customName.replaceAll(RegExp(r'[^\w\s-]'), '').trim();
      sanitized = sanitized.replaceAll(RegExp(r'\s+'), '_');
      baseName = sanitized.isEmpty
          ? 'video_${DateTime.now().millisecondsSinceEpoch}'
          : sanitized;
    } else {
      baseName = 'video_${DateTime.now().millisecondsSinceEpoch}';
    }

    final outputPath = join(storage, '$baseName.mp4');

    // --- Path Quoting ---
    final safeInputPath = inputPath.replaceAll("'", "'\\''");
    final safeOutputPath = outputPath.replaceAll("'", "'\\''");

    final command =
        "-y -ss ${offset.toStringAsFixed(3)} -i '$safeInputPath' -t ${duration.toStringAsFixed(3)} -c copy '$safeOutputPath'";

    await FFmpegKit.executeAsync(command, (Session session) async {
      final rc = await session.getReturnCode();

      // Cleanup temp file
      final tempFile = File(inputPath);
      if (await tempFile.exists()) {
        await tempFile.delete();
      }

      if (ReturnCode.isSuccess(rc)) {
        onSuccess();
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Saved: ${baseName.replaceAll('_', ' ')}'),
              backgroundColor: Colors.green,
            ),
          );
        }
      } else {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to save video.'),
              backgroundColor: Colors.red,
            ),
          );
        }
      }
    });
  }
}

// ==============================================================================
// 3. THE POPUP WIDGET (The Design you liked from Home Page)
// ==============================================================================

class _NamingPopupWidget extends StatefulWidget {
  final int currentStreak;
  final Function(String?) onFinish;

  const _NamingPopupWidget({
    required this.currentStreak,
    required this.onFinish,
  });

  @override
  State<_NamingPopupWidget> createState() => _NamingPopupWidgetState();
}

class _NamingPopupWidgetState extends State<_NamingPopupWidget> {
  final TextEditingController _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // This Stack ensures the blur fills the screen behind the dialog
    return Stack(
      children: [
        // 1. The Blur Effect
        GestureDetector(
          onTap: () => FocusScope.of(context).unfocus(),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 10.0, sigmaY: 10.0),
            child: Container(
              color: Colors.transparent,
            ),
          ),
        ),

        // 2. The Dialog Content
        Center(
          child: SingleChildScrollView(
            child: Material(
              color: Colors.transparent,
              child: Padding(
                padding: MediaQuery.of(context).viewInsets +
                    const EdgeInsets.all(24),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black26,
                          blurRadius: 20,
                          offset: Offset(0, 10))
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Icon
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: const BoxDecoration(
                          color: Color(0xFFE0F7FA),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.check,
                            color: Colors.cyan, size: 32),
                      ),
                      const SizedBox(height: 16),

                      const Text(
                        'Session Complete!',
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${widget.currentStreak} Day Streak 🔥',
                        style: const TextStyle(
                            fontSize: 16,
                            color: Colors.orange,
                            fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 24),

                      // Name Input
                      TextField(
                        controller: _nameController,
                        style: const TextStyle(color: Colors.black87),
                        decoration: InputDecoration(
                          labelText: 'Name your clip',
                          filled: true,
                          fillColor: Colors.grey.shade100,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Action Buttons
                      Row(
                        children: [
                          Expanded(
                            child: TextButton(
                              onPressed: () => widget.onFinish(null), // Skip
                              child: const Text("Skip",
                                  style: TextStyle(color: Colors.grey)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              onPressed: () =>
                                  widget.onFinish(_nameController.text),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.black87,
                                foregroundColor: Colors.white,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text("Save to Log",
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold)),
                            ),
                          ),
                        ],
                      )
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
