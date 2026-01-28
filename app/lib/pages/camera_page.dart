import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' show join;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'VideoManagerPage.dart';
import 'package:flutter/services.dart';

class CameraPage extends StatefulWidget {
  const CameraPage({super.key});

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> {
  late CameraController _controller;
  late List<CameraDescription> _cameras;
  bool _isRecording = false;
  String? _pendingPath;
  bool _isCameraReady = false;
  bool _isInitializing = false;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    if (_isInitializing || _isCameraReady) return;
    _isInitializing = true;
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) throw Exception('No cameras available');
      _controller = CameraController(_cameras[0], ResolutionPreset.high);
      await _controller.initialize();
      if (mounted) {
        setState(() {
          _isCameraReady = true;
          _isInitializing = false;
        });
      }
    } catch (e) {
      print('Camera initialization error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to initialize camera: $e')),
        );
      }
      setState(() {
        _isInitializing = false;
      });
    }
  }

  Future<void> _requestPermission() async {
  try {
    // Request camera and microphone permissions
    final cameraStatus = await Permission.camera.request();
    final microphoneStatus = await Permission.microphone.request();
    
    // Request storage permissions based on Android version
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;
    
    PermissionStatus storageStatus;
    if (sdkInt >= 33) {
      storageStatus = await Permission.videos.request();
    } else if (sdkInt >= 29) {
      storageStatus = await Permission.manageExternalStorage.request();
    } else {
      storageStatus = await Permission.storage.request();
    }

    if (!cameraStatus.isGranted || !microphoneStatus.isGranted || !storageStatus.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('All permissions are required'),
            action: SnackBarAction(
              label: 'Open Settings',
              onPressed: openAppSettings,
            ),
          ),
        );
      }
      throw Exception('Permissions not granted');
    }
  } catch (e) {
    print('Permission error: $e');
    rethrow;
  }
}


  Future<String> _getStoragePath() async {
  try {
    // Check Android version
    final androidInfo = await DeviceInfoPlugin().androidInfo;
    final sdkInt = androidInfo.version.sdkInt;

    // For Android 10 (API 29) and above
    if (sdkInt >= 29) {
      if (!await Permission.manageExternalStorage.isGranted) {
        await Permission.manageExternalStorage.request();
      }
      if (!await Permission.manageExternalStorage.isGranted) {
        throw Exception('Storage permission denied');
      }
    } 
    // For Android < 10
    else {
      if (!await Permission.storage.isGranted) {
        await Permission.storage.request();
      }
      if (!await Permission.storage.isGranted) {
        throw Exception('Storage permission denied');
      }
    }

    // Create Sonority directory in internal storage
    final directory = Directory('/storage/emulated/0/sonority');
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }

    // Verify we can write to the directory
    final testFile = File('${directory.path}/test.txt');
    await testFile.writeAsString('test', flush: true);
    await testFile.delete();

    return directory.path;
  } catch (e) {
    print('Storage error: $e');
    // Fallback to app-specific directory if primary fails
    final fallbackDir = await getApplicationDocumentsDirectory();
    return fallbackDir.path;
  }
}

  Future<void> _startRecording() async {
    if (!_isCameraReady) return;
    try {
      await _requestPermission();
      
      // Verify permissions after request
      final cameraGranted = await Permission.camera.isGranted;
      final micGranted = await Permission.microphone.isGranted;
      final androidInfo = await DeviceInfoPlugin().androidInfo;
      final videoGranted = androidInfo.version.sdkInt < 33 || 
                          await Permission.videos.isGranted;

      if (!cameraGranted || !micGranted || !videoGranted) {
        throw Exception('Required permissions not granted');
      }

      final directoryPath = await _getStoragePath();
      final filePath = join(directoryPath, 'video_${DateTime.now().millisecondsSinceEpoch}.mp4');
      setState(() {
        _pendingPath = filePath;
      });
      await _controller.startVideoRecording();
      setState(() {
        _isRecording = true;
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to start recording: $e')),
        );
      }
      print('Start recording error: $e');
    }
  }

  Future<void> _stopRecording() async {
    if (!_isCameraReady) return;
    try {
      final file = await _controller.stopVideoRecording();
      if (_pendingPath != null) {
        await File(file.path).copy(_pendingPath!);
        await File(file.path).delete();
      }
      setState(() {
        _isRecording = false;
        _pendingPath = null;
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Video saved successfully')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to stop recording: $e')),
        );
      }
      print('Stop recording error: $e');
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

@override
Widget build(BuildContext context) {
  if (!_isCameraReady) {
    return const Scaffold(
      backgroundColor: Colors.black,
      body: Center(child: CircularProgressIndicator(color: Colors.white)),
    );
  }

  final screenSize = MediaQuery.of(context).size;
  final cameraRatio = _controller.value.aspectRatio; // This is the correct variable

  return Scaffold(
    backgroundColor: Colors.black,
    extendBodyBehindAppBar: true,
    appBar: AppBar(
      backgroundColor: Colors.transparent,
      elevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle.light,
      leading: IconButton(
        icon: const Icon(Icons.close, color: Colors.white, size: 30),
        onPressed: () => Navigator.pop(context),
      ),
    ),
    body: Stack(
      children: [
        // Fullscreen camera preview
        Positioned.fill(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: screenSize.width,
              height: screenSize.width * cameraRatio, // Use cameraRatio here
              child: CameraPreview(_controller),
            ),
          ),
        ),

        // Top controls
        Positioned(
          top: MediaQuery.of(context).padding.top + 60,
          right: 20,
          child: Column(
            children: [
              IconButton(
                icon: const Icon(Icons.flash_on, color: Colors.white, size: 30),
                onPressed: _toggleFlash,
              ),
              const SizedBox(height: 20),
              IconButton(
                icon: const Icon(Icons.flip_camera_ios, color: Colors.white, size: 30),
                onPressed: _switchCamera,
              ),
            ],
          ),
        ),

        // Bottom controls
        Positioned(
          bottom: 40,
          left: 0,
          right: 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              // Gallery button
              IconButton(
                icon: const Icon(Icons.photo_library, color: Colors.white, size: 30),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const VideoManagerPage()),
                  );
                },
              ),

              // Record button
              GestureDetector(
                onTap: _isRecording ? _stopRecording : _startRecording,
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: BoxDecoration(
                    color: Colors.transparent,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _isRecording ? Colors.red : Colors.white,
                      width: 3,
                    ),
                  ),
                  child: Center(
                    child: Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: _isRecording ? Colors.red : Colors.white.withOpacity(0.3),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                ),
              ),

              // Blank space for balance
              const SizedBox(width: 48),
            ],
          ),
        ),
      ],
    ),
  );
}

// Add these helper methods
Future<void> _toggleFlash() async {
  try {
    await _controller.setFlashMode(
      _controller.value.flashMode == FlashMode.torch 
          ? FlashMode.off 
          : FlashMode.torch,
    );
    setState(() {});
  } catch (e) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Flash not available: $e')),
    );
  }
}

Future<void> _switchCamera() async {
  if (_cameras.length < 2) return;
  
  setState(() => _isCameraReady = false);
  
  await _controller.dispose();
  
  final newCamera = _cameras.firstWhere(
    (camera) => camera.lensDirection != _controller.description.lensDirection,
  );

  _controller = CameraController(newCamera, ResolutionPreset.high);
  await _controller.initialize();

  setState(() => _isCameraReady = true);
}
}