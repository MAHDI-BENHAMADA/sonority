// ignore_for_file: use_build_context_synchronously

import 'dart:async';
import 'dart:math';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class CameraPage extends StatefulWidget {
  final String prompt;
  final CameraController controller;

  const CameraPage.preInitialized({
    super.key,
    required this.prompt,
    required this.controller,
  });

  @override
  State<CameraPage> createState() => _CameraPageState();
}

class _CameraPageState extends State<CameraPage> with TickerProviderStateMixin {
  late CameraController _controller;
  late List<CameraDescription> _cameras = [];

  // === 1. THE GUARD FLAG ===
  bool _isCameraReady = false;

  bool _isRecording = false;
  bool _isLoading = false;

  DateTime? _bgRecordingStartTime;
  DateTime? _clipStartTime;

  // --- ANIMATION CONTROLLERS ---
  late AnimationController _waveController;
  late Animation<double> _waveAnimation;

  // Breathing Animation (For Record Button)
  late AnimationController _breatheController;
  late Animation<double> _breatheAnimation;

  // Timer Slide Animation
  late AnimationController _timerSlideController;
  late Animation<Offset> _timerSlideAnimation;
  late Animation<double> _timerFadeAnimation;

  // --- TIMER STATE ---
  Timer? _recordingTimer;
  Timer? _bgRecordingTimeout;
  Duration _recordDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller;

    if (_controller.value.isInitialized) {
      _isCameraReady = true;
    }

    _startBackgroundRecording();
    _initializePermissions();

    // 1. Wave Animation (Prompt)
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();

    _waveAnimation = Tween<double>(begin: 0, end: 1).animate(
      CurvedAnimation(
        parent: _waveController,
        curve: Curves.easeInOut,
      ),
    );

    // 2. Breathing Animation (Record Button)
    _breatheController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);

    _breatheAnimation = Tween<double>(begin: 1.0, end: 1.15).animate(
      CurvedAnimation(parent: _breatheController, curve: Curves.easeInOut),
    );

    // 3. Timer Slide Animation
    _timerSlideController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );

    // FIX 1: Increased negative offset to -2.0 to move timer WAY UP
    _timerSlideAnimation = Tween<Offset>(
      begin: const Offset(0, 0),
      end: const Offset(0, -2.0),
    ).animate(CurvedAnimation(
        parent: _timerSlideController, curve: Curves.easeOutBack));

    _timerFadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _timerSlideController, curve: Curves.easeIn));
  }

  @override
  void dispose() {
    _isCameraReady = false;
    _waveController.dispose();
    _breatheController.dispose();
    _timerSlideController.dispose();
    _recordingTimer?.cancel();
    _bgRecordingTimeout?.cancel();

    try {
      if (_controller.value.isRecordingVideo) {
        _controller.stopVideoRecording();
      }
    } catch (_) {}

    super.dispose();
  }

  Future<void> _initializePermissions() async {
    try {
      _cameras = await availableCameras();
    } catch (e) {
      debugPrint("Error fetching cameras: $e");
    }
  }

  Future<void> _startBackgroundRecording() async {
    if (!_isCameraReady ||
        !_controller.value.isInitialized ||
        _controller.value.isRecordingVideo) return;
    try {
      await _controller.startVideoRecording();
      _bgRecordingStartTime = DateTime.now();

      // Implement a rolling buffer: refresh the background recording every 2 mins
      // to avoid unconstrained background growth that consumes storage and battery.
      _bgRecordingTimeout?.cancel();
      _bgRecordingTimeout = Timer(const Duration(minutes: 2), () async {
        // Only restart if the user isn't actively recording a targeted clip
        if (mounted && !_isRecording) {
            try {
                await _controller.stopVideoRecording();
                _startBackgroundRecording(); // Instantly restart the buffer
            } catch (_) {}
        }
      });
    } catch (_) {}
  }

  // --- RECORDING LOGIC ---

  void _startRecording() {
    if (_isRecording || !_isCameraReady || _isLoading) return;
    setState(() {
      _isRecording = true;
      _clipStartTime = DateTime.now();
      _recordDuration = Duration.zero;
    });

    _timerSlideController.forward();
    _startTimer();
  }

  void _stopRecording() async {
    if (!_isRecording || _isLoading) return;

    final clipEnd = DateTime.now();
    final start = _clipStartTime;
    final bgStart = _bgRecordingStartTime;

    setState(() {
      _isRecording = false;
      _isLoading = true;
    });

    _timerSlideController.reverse();
    _stopTimer();

    XFile? file;
    try {
      file = await _controller.stopVideoRecording();
    } catch (e) {
      debugPrint("Error stopping: $e");
    }

    _safeExit(file != null
        ? {
            'file': file,
            'clipStartTime': start,
            'clipEndTime': clipEnd,
            'bgStartTime': bgStart,
          }
        : null);
  }

  void _startTimer() {
    _recordingTimer?.cancel();
    _recordingTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _recordDuration += const Duration(seconds: 1);
      });
    });
  }

  void _stopTimer() {
    _recordingTimer?.cancel();
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    return "$minutes:$seconds";
  }

  // --- EXIT & CAMERA SWITCH ---

  void _safeExit(Map<String, dynamic>? result) {
    if (!mounted) return;
    setState(() {
      _isCameraReady = false;
    });
    Future.microtask(() {
      if (mounted) {
        Navigator.pop(context, result);
      }
    });
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isRecording || _isLoading) return;

    await _controller.stopVideoRecording();
    setState(() => _isCameraReady = false);

    await _controller.dispose();

    final index = _cameras.indexOf(_controller.description);
    final next = (index + 1) % _cameras.length;

    _controller = CameraController(
      _cameras[next],
      ResolutionPreset.high,
      enableAudio: true,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    await _controller.initialize();
    await _controller.prepareForVideoRecording();

    if (mounted) {
      setState(() => _isCameraReady = true);
      _startBackgroundRecording();
    }
  }

  // --- UI WIDGETS ---

  Widget _buildPromptBar() {
    return AnimatedBuilder(
      animation: _waveAnimation,
      builder: (context, child) {
        final t = _waveAnimation.value;
        final glow = 0.5 + 0.3 * sin(t * 2 * pi);
        return Container(
          width: 300,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            gradient: LinearGradient(
              colors: [
                Colors.black.withOpacity(0.8),
                Colors.black.withOpacity(0.1)
              ],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            boxShadow: [
              BoxShadow(
                  color: Colors.cyan.withOpacity(0.5 * glow),
                  blurRadius: 8 + 2 * glow),
              BoxShadow(
                  color: Colors.pink.withOpacity(0.5 * glow),
                  blurRadius: 8 + 2 * glow),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text("PROMPT",
                  style: TextStyle(
                      fontFamily: 'Futura',
                      fontWeight: FontWeight.bold,
                      color: Colors.white70,
                      fontSize: 9,
                      letterSpacing: 1.1)),
              Flexible(
                  child: SingleChildScrollView(
                      child: Text(widget.prompt,
                          style: const TextStyle(
                              fontFamily: 'Futura',
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                              fontSize: 13)))),
            ],
          ),
        );
      },
    );
  }

  Widget _buildRecordButton() {
    return Stack(
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        // 1. Sliding Timer (Starts behind, slides UP)
        FadeTransition(
          opacity: _timerFadeAnimation,
          child: SlideTransition(
            position: _timerSlideAnimation,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color:
                    Colors.red.withOpacity(0.9), // More opaque for readability
                borderRadius: BorderRadius.circular(20),
              ),
              child: Text(
                _formatDuration(_recordDuration),
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                  letterSpacing: 1.0,
                ),
              ),
            ),
          ),
        ),

        // 2. The Button Itself
        GestureDetector(
          onTap: _isRecording ? _stopRecording : _startRecording,
          child: AnimatedBuilder(
            animation: _breatheAnimation,
            builder: (context, child) {
              // FIX 2: Apply Breathing Scale to the OUTER Container
              double scale = _isRecording ? _breatheAnimation.value : 1.0;

              return Transform.scale(
                scale: scale,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white,
                      width: 4,
                    ),
                  ),
                  // The content inside (red square) stays centered
                  child: Center(
                    child: _isLoading
                        ? const CircularProgressIndicator(
                            valueColor: AlwaysStoppedAnimation(Colors.white),
                            strokeWidth: 3,
                          )
                        : AnimatedContainer(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                            width: _isRecording ? 30 : 66, // Shrink to square
                            height: _isRecording ? 30 : 66,
                            decoration: BoxDecoration(
                              color: _isRecording
                                  ? Colors.red
                                  : Colors.white.withOpacity(0.9),
                              // Morph shape: Circle <-> Rounded Square
                              borderRadius:
                                  BorderRadius.circular(_isRecording ? 6 : 50),
                            ),
                          ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_isCameraReady || !_controller.value.isInitialized) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator(color: Colors.white)),
      );
    }

    final size = MediaQuery.of(context).size;
    final ratio = _controller.value.aspectRatio;
    final top = MediaQuery.of(context).padding.top;
    final overlayHeight = size.height * 0.25;

    return Scaffold(
      backgroundColor: Colors.black,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.white, size: 30),
          onPressed: () {
            if (_controller.value.isRecordingVideo) {
              _controller.stopVideoRecording();
            }
            _safeExit(null);
          },
        ),
      ),
      body: Stack(
        children: [
          // Camera Preview
          Positioned.fill(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: size.width,
                height: size.width * ratio,
                child: CameraPreview(_controller),
              ),
            ),
          ),
          // Prompt Bar
          Positioned(
            top: top + 50,
            left: (size.width - 300) / 2,
            child: _buildPromptBar(),
          ),
          // Controls
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            height: overlayHeight,
            child: FadingGradientOverlay(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    const SizedBox(width: 40, height: 40), // Spacer
                    _buildRecordButton(),
                    IconButton(
                      icon: const Icon(Icons.flip_camera_ios,
                          color: Colors.white, size: 30),
                      onPressed: _switchCamera,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class FadingGradientOverlay extends StatefulWidget {
  final Widget? child;
  const FadingGradientOverlay({super.key, this.child});

  @override
  State<FadingGradientOverlay> createState() => _FadingGradientOverlayState();
}

class _FadingGradientOverlayState extends State<FadingGradientOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(duration: const Duration(seconds: 4), vsync: this)
          ..repeat(reverse: true);
    _animation = Tween<double>(begin: 0.1, end: 0.6)
        .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      builder: (context, _) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              const Color.fromARGB(255, 82, 17, 94)
                  .withOpacity(_animation.value),
              Colors.transparent
            ],
          ),
        ),
        child: widget.child,
      ),
    );
  }
}
