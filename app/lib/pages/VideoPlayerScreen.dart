import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'assembly_ai_service.dart';
import 'floating_notes.dart';
import 'prompt_service.dart';

class VideoPlayerGuidedScreen extends StatefulWidget {
  final File file;
  final VoidCallback? onReviewComplete;
  final bool isQuickReview; // <--- NEW FLAG

  const VideoPlayerGuidedScreen({
    super.key,
    required this.file,
    this.onReviewComplete,
    this.isQuickReview = false, // Default to isolation method
  });

  @override
  State<VideoPlayerGuidedScreen> createState() =>
      _VideoPlayerGuidedScreenState();
}

class _VideoPlayerGuidedScreenState extends State<VideoPlayerGuidedScreen>
    with SingleTickerProviderStateMixin {
  late VideoPlayerController _videoController;
  late AssemblyAIService _assemblyAI;
  late SharedPreferences _prefs;

  bool _isControllerInitialized = false;

  // 0 = Visual, 1 = Vocal, 2 = Script
  int _currentStep = 0;

  bool _isPlaying = false;
  bool _isLoadingTranscript = false;
  bool _isTranscribing = false;
  double _transcriptionProgress = 0.0;
  String _transcript = '';
  String _transcriptionStatusLabel = '';

  String _userNotes = '';

  bool _showSummary = false;
  bool _isGeneratingFeedback = false;
  String _generatedAdvice = "";
  String _generatedQuote = "";

  int _bodyScore = 0;
  int _voiceScore = 0;
  int _scriptScore = 0;

  @override
  void initState() {
    super.initState();
    _assemblyAI = AssemblyAIService('REDACTED_ASSEMBLYAI_KEY');
    _initialize();
  }

  Future<void> _initialize() async {
    _prefs = await SharedPreferences.getInstance();

    final savedNotes = _prefs.getString('note_${widget.file.path}') ?? '';
    final savedTranscript =
        _prefs.getString('transcript_${widget.file.path}') ?? '';

    _videoController = VideoPlayerController.file(widget.file);
    await _videoController.initialize();

    if (mounted) {
      setState(() {
        _userNotes = savedNotes;
        _transcript = savedTranscript;
        _isControllerInitialized = true;

        // --- UPDATED LOGIC ---
        if (widget.isQuickReview) {
          // Quick Mode: Sound ON, Play immediately
          _videoController.setVolume(1.0);
        } else {
          // Isolation Mode: Sound OFF (Visual focus first)
          _videoController.setVolume(0.0);
        }
        _videoController.play();
      });

      if (_transcript.isEmpty) {
        _generateTranscript();
      }
    }

    _videoController.addListener(() {
      final isPlaying = _videoController.value.isPlaying;
      if (isPlaying != _isPlaying) {
        if (mounted) setState(() => _isPlaying = isPlaying);
      }
    });
  }

  @override
  void dispose() {
    _videoController.dispose();
    super.dispose();
  }

  // ... [Keep _goToStep, _nextStep, _generateTranscript as is] ...
  // (They are still used for Isolation mode, code shortened for brevity)
  void _goToStep(int step) {
    if (!mounted) return;
    setState(() => _currentStep = step);
    switch (step) {
      case 0:
        _videoController.setVolume(0.0);
        if (!_videoController.value.isPlaying) _videoController.play();
        break;
      case 1:
        _videoController.setVolume(1.0);
        if (!_videoController.value.isPlaying) _videoController.play();
        break;
      case 2:
        _videoController.pause();
        break;
    }
  }

  void _nextStep() {
    if (_currentStep < 2) {
      _goToStep(_currentStep + 1);
    } else {
      _computeSummaryAndShow();
    }
  }

  Future<void> _generateTranscript() async {
    // ... [Insert existing _generateTranscript code here] ...
    // (No logic changes needed here, just ensure it runs in background)
    if (_isTranscribing || _transcript.isNotEmpty) return;
    if (!mounted) return;

    setState(() {
      _isLoadingTranscript = true;
      _isTranscribing = true;
      _transcriptionProgress = 0.05;
      _transcriptionStatusLabel = 'Preparing...';
    });

    File? audioFile;
    try {
      final tempDir = await getTemporaryDirectory();
      final audioPath = '${tempDir.path}/sonority_extracted_audio.wav';
      audioFile = File(audioPath);
      if (await audioFile.exists()) await audioFile.delete();

      if (!mounted) return;
      setState(() {
        _transcriptionStatusLabel = 'Extracting Audio...';
        _transcriptionProgress = 0.15;
      });

      final command =
          '-y -i "${widget.file.path}" -vn -acodec pcm_s16le -ar 16000 -ac 1 "$audioPath"';
      await FFmpegKit.execute(command).then((session) async {
        final returnCode = await session.getReturnCode();
        if (!ReturnCode.isSuccess(returnCode)) {
          throw Exception('Audio extraction failed');
        }
      });

      if (!mounted) return;
      setState(() {
        _transcriptionStatusLabel = 'Uploading...';
        _transcriptionProgress = 0.40;
      });

      final uploadUrl = await _assemblyAI.uploadFile(audioFile);

      if (!mounted) return;
      setState(() {
        _transcriptionStatusLabel = 'Transcribing...';
        _transcriptionProgress = 0.65;
      });

      final transcriptId = await _assemblyAI.createTranscript(uploadUrl);

      String transcriptText = '';
      int pollCount = 0;
      while (true) {
        if (!mounted) return;
        await Future.delayed(const Duration(seconds: 2));
        pollCount++;
        transcriptText = await _assemblyAI.getTranscript(transcriptId);

        if (pollCount % 2 == 0 && _transcriptionProgress < 0.9) {
          if (mounted) setState(() => _transcriptionProgress += 0.05);
        }

        if (transcriptText.isNotEmpty &&
            !transcriptText.toLowerCase().contains('processing')) {
          break;
        }
        if (pollCount >= 45) throw Exception('Timeout');
      }

      if (mounted) {
        setState(() {
          _transcript = transcriptText;
          _transcriptionProgress = 1.0;
          _transcriptionStatusLabel = 'Done';
        });
      }

      if (!transcriptText.startsWith('Error')) {
        await _prefs.setString(
            'transcript_${widget.file.path}', transcriptText);
      }
    } catch (e) {
      if (mounted) setState(() => _transcript = 'Error: ${e.toString()}');
    } finally {
      if (audioFile != null && await audioFile.exists()) {
        try {
          await audioFile.delete();
        } catch (_) {}
      }
      if (mounted) {
        setState(() {
          _isLoadingTranscript = false;
          _isTranscribing = false;
        });
      }
    }
  }

  // ... [Keep _computeSummaryAndShow as is] ...
  Future<void> _computeSummaryAndShow() async {
    if (!mounted) return;
    setState(() {
      _isGeneratingFeedback = true;
      _showSummary = true;
    });

    widget.onReviewComplete?.call();

    // Placeholder scores
    _scriptScore = 85;
    _bodyScore = 70;
    _voiceScore = 65;

    final promptService = PromptService();
    final fullResponse =
        await promptService.generateFeedback(_transcript, _userNotes);

    final parts = fullResponse.split('|');
    String advice = parts[0].trim();
    String quote =
        parts.length > 1 ? parts[1].trim() : "\"Keep going!\" - Sonority";

    await _prefs.setString('last_session_advice', advice);

    if (mounted) {
      setState(() {
        _generatedAdvice = advice;
        _generatedQuote = quote;
        _isGeneratingFeedback = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    // --- UPDATED VISUAL LOGIC ---
    double blurAmount = 0;
    Color overlayColor = Colors.transparent;

    if (!widget.isQuickReview) {
      // ONLY APPLY BLUR LOGIC IF NOT QUICK REVIEW
      if (_currentStep == 1) {
        blurAmount = 20;
        overlayColor = Colors.black.withOpacity(0.4);
      } else if (_currentStep == 2) {
        blurAmount = 10;
        overlayColor = Colors.white.withOpacity(0.90);
      }
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: _isControllerInitialized
                ? AspectRatio(
                    aspectRatio: _videoController.value.aspectRatio,
                    child: VideoPlayer(_videoController),
                  )
                : const CircularProgressIndicator(color: Colors.white24),
          ),

          // Blur/Overlay (Disabled visually in Quick Mode via variables above)
          TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: blurAmount),
            duration: const Duration(milliseconds: 500),
            builder: (_, val, child) {
              return BackdropFilter(
                filter: ImageFilter.blur(sigmaX: val, sigmaY: val),
                child: Container(color: Colors.transparent),
              );
            },
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            color: overlayColor,
          ),

          // --- ISOLATION INTERFACES (Only show if NOT Quick Review) ---
          if (!widget.isQuickReview) ...[
            IgnorePointer(
              ignoring: _currentStep != 1,
              child: AnimatedOpacity(
                opacity: _currentStep == 1 ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 400),
                child: _buildVocalInterface(),
              ),
            ),
            IgnorePointer(
              ignoring: _currentStep != 2,
              child: AnimatedOpacity(
                opacity: _currentStep == 2 ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 400),
                child: _buildTranscriptInterface(),
              ),
            ),
          ],

          FloatingNotes(
            initialNote: _userNotes,
            onNoteChanged: (val) {
              _userNotes = val;
              _prefs.setString('note_${widget.file.path}', val);
            },
          ),

          // --- HIDE STEPPER BAR IN QUICK MODE ---
          if (!widget.isQuickReview)
            Positioned(top: 0, left: 0, right: 0, child: _buildTopBar())
          else
            Positioned(
              top: 50,
              left: 16,
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.3),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.arrow_back,
                      color: Colors.white, size: 20),
                ),
              ),
            ),

          Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: _isControllerInitialized
                  ? _buildBottomPanel()
                  : const SizedBox.shrink()),

          if (_showSummary) _buildSummaryOverlay(),
        ],
      ),
    );
  }

  // ... [Keep _buildTopBar, _stepDot, _stepConnector, _buildVocalInterface, _buildTranscriptInterface, _buildTranscriptText as is] ...

  // Helper for brevity in this response:
  Widget _buildTopBar() {
    // ... [Original code] ...
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            GestureDetector(
              onTap: () => Navigator.pop(context),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  shape: BoxShape.circle,
                ),
                child:
                    const Icon(Icons.arrow_back, color: Colors.white, size: 20),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.5),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _stepDot(0, "Visual"),
                  _stepConnector(0),
                  _stepDot(1, "Vocal"),
                  _stepConnector(1),
                  _stepDot(2, "Script"),
                ],
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }

  Widget _stepDot(int step, String label) {
    bool isActive = _currentStep == step;
    bool isPassed = _currentStep > step;
    return Row(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          width: isActive ? 12 : 8,
          height: isActive ? 12 : 8,
          decoration: BoxDecoration(
              color: isActive
                  ? Colors.pinkAccent
                  : (isPassed ? Colors.white : Colors.white38),
              shape: BoxShape.circle,
              boxShadow: isActive
                  ? [
                      BoxShadow(
                          color: Colors.pinkAccent.withOpacity(0.5),
                          blurRadius: 6)
                    ]
                  : null),
        ),
        if (isActive)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Text(
              label.toUpperCase(),
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.bold),
            ),
          )
      ],
    );
  }

  Widget _stepConnector(int step) {
    bool isPassed = _currentStep > step;
    return Container(
      width: 20,
      height: 2,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: isPassed ? Colors.white54 : Colors.white12,
    );
  }

  Widget _buildVocalInterface() {
    // ... [Original code] ...
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.mic_none_outlined, color: Colors.white, size: 64),
          const SizedBox(height: 16),
          const Text(
            "VOCAL ANALYSIS",
            style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.bold,
                letterSpacing: 2),
          ),
          const SizedBox(height: 8),
          const Text(
            "Listen to your tone, pace, and pauses.",
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 40),
          _AnimatedWaveform(),
        ],
      ),
    );
  }

  Widget _buildTranscriptInterface() {
    // ... [Original code] ...
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 80, 20, 160),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              "SCRIPT ANALYSIS",
              style: TextStyle(
                  color: Colors.black87,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1),
            ),
            const Divider(),
            Expanded(
              child: _isLoadingTranscript
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircularProgressIndicator(
                              value: _transcriptionProgress,
                              color: Colors.pinkAccent),
                          const SizedBox(height: 16),
                          Text(
                            _transcriptionStatusLabel,
                            style: const TextStyle(color: Colors.black54),
                          )
                        ],
                      ),
                    )
                  : SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: _buildTranscriptText(),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTranscriptText() {
    // ... [Original code] ...
    if (_transcript.isEmpty) return const Text("No transcript available.");
    if (_transcript.startsWith("Error"))
      return Text(_transcript, style: const TextStyle(color: Colors.red));

    final fillerWords = [
      'um',
      'uh',
      'like',
      'you know',
      'actually',
      'basically'
    ];
    final words = _transcript.split(' ');

    return RichText(
      text: TextSpan(
        style:
            const TextStyle(fontSize: 16, height: 1.6, color: Colors.black87),
        children: words.map((word) {
          final cleanWord =
              word.toLowerCase().replaceAll(RegExp(r'[^\w\s]'), '');
          final isFiller = fillerWords.contains(cleanWord);
          return TextSpan(
            text: '$word ',
            style: isFiller
                ? TextStyle(
                    color: Colors.red.shade400,
                    fontWeight: FontWeight.bold,
                    backgroundColor: Colors.red.shade50)
                : null,
          );
        }).toList(),
      ),
    );
  }

  Widget _buildBottomPanel() {
    // Logic to determine Bottom Bar text
    String statusText;
    if (widget.isQuickReview) {
      statusText = "Quick Review (Video & Audio)";
    } else {
      statusText = _currentStep == 0
          ? "Analyzing Body Language (Muted)"
          : _currentStep == 1
              ? "Analyzing Vocal Delivery"
              : "Reviewing Script";
    }

    return ClipRRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: EdgeInsets.fromLTRB(
              16, 16, 16, MediaQuery.of(context).padding.bottom + 16),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.8),
            border: const Border(top: BorderSide(color: Colors.white10)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: 20,
                child: VideoProgressIndicator(
                  _videoController,
                  allowScrubbing: true,
                  colors: const VideoProgressColors(
                    playedColor: Colors.pinkAccent,
                    bufferedColor: Colors.white24,
                    backgroundColor: Colors.white10,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: _togglePlay,
                    icon: Icon(
                        _isPlaying
                            ? Icons.pause_circle_filled
                            : Icons.play_circle_fill,
                        color: Colors.white,
                        size: 48),
                  ),
                  Expanded(
                    child: Text(
                      statusText,
                      textAlign: TextAlign.center,
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12),
                    ),
                  ),
                  ElevatedButton(
                    onPressed: widget.isQuickReview
                        ? _computeSummaryAndShow // Direct finish for Quick
                        : _nextStep, // Steps for Isolation
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.pinkAccent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(widget.isQuickReview
                            ? "GET FEEDBACK"
                            : (_currentStep == 2 ? "FINISH" : "NEXT")),
                        const SizedBox(width: 4),
                        const Icon(Icons.arrow_forward, size: 16),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ... [Keep _buildSummaryOverlay, _scoreBadge, _togglePlay, _AnimatedWaveform as is] ...
  Widget _buildSummaryOverlay() {
    // ... [Original code] ...
    return Container(
      color: Colors.black87,
      child: Center(
        child: Container(
          width: MediaQuery.of(context).size.width * 0.9,
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(24),
          ),
          child: _isGeneratingFeedback
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 20),
                    const CircularProgressIndicator(color: Colors.pinkAccent),
                    const SizedBox(height: 24),
                    const Text("AI Coach is analyzing...",
                        style: TextStyle(color: Colors.black54, fontSize: 16)),
                    const SizedBox(height: 20),
                  ],
                )
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text("Session Insights",
                        style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: Colors.black87)),
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _scoreBadge("Body", _bodyScore),
                        _scoreBadge("Voice", _voiceScore),
                        _scoreBadge("Script", _scriptScore),
                      ],
                    ),
                    const Divider(height: 30),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text("FOR NEXT TIME:",
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.grey)),
                    ),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.pink.shade50,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        _generatedAdvice,
                        style: const TextStyle(
                            color: Colors.black87, height: 1.5, fontSize: 14),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _generatedQuote,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontStyle: FontStyle.italic,
                          color: Colors.black54,
                          fontSize: 12),
                    ),
                    const SizedBox(height: 24),
                    ElevatedButton(
                      onPressed: () => Navigator.pop(context),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(double.infinity, 50),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        elevation: 0,
                      ),
                      child: const Text("Complete Session",
                          style: TextStyle(fontWeight: FontWeight.bold)),
                    )
                  ],
                ),
        ),
      ),
    );
  }

  Widget _scoreBadge(String label, int score) {
    // ... [Original code] ...
    Color color =
        score > 80 ? Colors.green : (score > 60 ? Colors.orange : Colors.red);
    return Column(
      children: [
        CircleAvatar(
          radius: 30,
          backgroundColor: color.withOpacity(0.1),
          child: Text("$score",
              style: TextStyle(
                  color: color, fontWeight: FontWeight.bold, fontSize: 18)),
        ),
        const SizedBox(height: 8),
        Text(label,
            style: const TextStyle(color: Colors.black54, fontSize: 12)),
      ],
    );
  }

  void _togglePlay() {
    _videoController.value.isPlaying
        ? _videoController.pause()
        : _videoController.play();
  }
}

class _AnimatedWaveform extends StatefulWidget {
  @override
  State<_AnimatedWaveform> createState() => _AnimatedWaveformState();
}

class _AnimatedWaveformState extends State<_AnimatedWaveform>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 1))
          ..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 60,
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: List.generate(10, (index) {
              double value = _ctrl.value;
              double height = 20 + (30 * (value + (index / 10)) % 1);
              return Container(
                width: 6,
                height: height,
                margin: const EdgeInsets.symmetric(horizontal: 3),
                decoration: BoxDecoration(
                  color: Colors.pinkAccent.withOpacity(0.8),
                  borderRadius: BorderRadius.circular(30),
                ),
              );
            }),
          );
        },
      ),
    );
  }
}
