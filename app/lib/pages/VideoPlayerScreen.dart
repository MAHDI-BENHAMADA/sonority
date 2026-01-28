import 'dart:io';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:ffmpeg_kit_flutter_full/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_full/return_code.dart'; // Ensure this import is present
import 'package:path_provider/path_provider.dart';
import 'assembly_ai_service.dart';
class VideoPlayerScreen extends StatefulWidget {
  final File file;
  const VideoPlayerScreen({super.key, required this.file});

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late VideoPlayerController _videoController;
  final AudioPlayer _audioPlayer = AudioPlayer();
  late AssemblyAIService _assemblyAI;
  String _transcript = '';
  int _selectedMode = 0;
  bool _isLoadingTranscript = false;
  bool _isTranscribing = false;
  double _transcriptionProgress = 0;
  Duration? _audioDuration;
  bool _isGettingDuration = false;
  bool _isMuted = true;

  @override
  void initState() {
    super.initState();
    _assemblyAI = AssemblyAIService('REDACTED_ASSEMBLYAI_KEY'); 
    _initializeVideo();
  }

  Future<void> _initializeVideo() async {
    try {
      _videoController = VideoPlayerController.file(widget.file)
        ..initialize().then((_) {
          if (mounted) {
            setState(() {
              _audioDuration = _videoController.value.duration;
            });
            if (_selectedMode == 0) {
              _videoController.setVolume(0);
              _videoController.play();
            }
          }
        });
    } catch (e) {
      if (mounted) {
        setState(() {
          _transcript = "Failed to load video: ${e.toString()}";
        });
      }
    }
  }

  Future<void> _loadAudioOnly() async {
    try {
      await _videoController.pause();
      await _audioPlayer.stop();
      await _audioPlayer.play(DeviceFileSource(widget.file.path));
      
      if (_audioDuration == null) {
        setState(() => _isGettingDuration = true);
        final duration = await _audioPlayer.getDuration();
        if (mounted) {
          setState(() {
            _audioDuration = duration;
            _isGettingDuration = false;
          });
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _transcript = "Audio playback failed: ${e.toString()}";
        });
      }
    }
  }

  Future<void> _generateTranscript() async {
    setState(() {
      _isLoadingTranscript = true;
      _transcript = "Extracting audio...";
    });

    try {
      setState(() => _transcript = "Extracting audio from video...");
      
      // Get temporary directory
      final tempDir = await getTemporaryDirectory();
      final audioPath = '${tempDir.path}/audio_${DateTime.now().millisecondsSinceEpoch}.wav';
      
      // Execute FFmpeg command
      final command = '-i "${widget.file.path}" -vn -acodec pcm_s16le -ar 44100 -ac 2 "$audioPath"';
      final session = await FFmpegKit.execute(command); // Call statically on FFmpegKit
      
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode)) {
        throw Exception('Audio extraction failed with return code $returnCode');
      }
      
      // Continue with AssemblyAI transcription
      final audioFile = File(audioPath);
      final transcript = await _assemblyAI.transcribeVideo(audioFile);
      
      setState(() => _transcript = transcript);
    } catch (e) {
      setState(() => _transcript = "Error: ${e.toString()}");
    } finally {
      setState(() => _isLoadingTranscript = false);
    }
  }

  Future<void> _toggleMute() async {
    if (_selectedMode != 0) return;
    
    setState(() {
      _isMuted = !_isMuted;
    });
    await _videoController.setVolume(_isMuted ? 0 : 1);
  }

  @override
  void dispose() {
    _videoController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Review Video'),
        actions: [
          IconButton(
            icon: const Icon(Icons.check),
            onPressed: () => Navigator.pop(context, widget.file),
          ),
        ],
      ),
      body: Column(
        children: [
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(
                value: 0,
                icon: Icon(Icons.videocam_off),
                label: Text('Body Language'),
              ),
              ButtonSegment(
                value: 1,
                icon: Icon(Icons.audiotrack),
                label: Text('Audio Only'),
              ),
              ButtonSegment(
                value: 2,
                icon: Icon(Icons.transcribe),
                label: Text('Transcript'),
              ),
            ],
            selected: {_selectedMode},
            onSelectionChanged: (Set<int> newSelection) async {
              final mode = newSelection.first;
              setState(() => _selectedMode = mode);
              
              switch (mode) {
                case 0:
                  await _audioPlayer.stop();
                  await _videoController.setVolume(0);
                  _isMuted = true;
                  if (_videoController.value.isInitialized && !_videoController.value.isPlaying) {
                    await _videoController.play();
                  }
                  break;
                case 1:
                  await _videoController.pause();
                  await _loadAudioOnly();
                  break;
                case 2:
                  await _videoController.pause();
                  await _audioPlayer.stop();
                  await _generateTranscript();
                  break;
              }
            },
          ),
          
          const SizedBox(height: 20),
          
          Expanded(
            child: Center(
              child: _buildContent(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    switch (_selectedMode) {
      case 0:
        return Stack(
          children: [
            if (_videoController.value.isInitialized)
              AspectRatio(
                aspectRatio: _videoController.value.aspectRatio,
                child: VideoPlayer(_videoController),
              ),
            if (!_videoController.value.isInitialized)
              const CircularProgressIndicator(),
            Positioned(
              bottom: 20,
              right: 20,
              child: IconButton(
                icon: Icon(
                  _isMuted ? Icons.volume_off : Icons.volume_up,
                  color: Colors.white,
                  size: 30,
                ),
                onPressed: _toggleMute,
              ),
            ),
          ],
        );
      case 1:
        if (_isGettingDuration) {
          return const CircularProgressIndicator();
        }
        
        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.audiotrack, size: 100),
            const SizedBox(height: 20),
            StreamBuilder<Duration>(
              stream: _audioPlayer.onPositionChanged,
              builder: (context, snapshot) {
                final position = snapshot.data ?? Duration.zero;
                return Column(
                  children: [
                    Slider(
                      value: position.inMilliseconds.toDouble(),
                      max: _audioDuration?.inMilliseconds.toDouble() ?? 0,
                      onChanged: (value) async {
                        await _audioPlayer.seek(Duration(milliseconds: value.toInt()));
                      },
                    ),
                    if (_audioDuration != null)
                      Text(
                        '${position.inMinutes}:${(position.inSeconds % 60).toString().padLeft(2, '0')} / '
                        '${_audioDuration!.inMinutes}:${(_audioDuration!.inSeconds % 60).toString().padLeft(2, '0')}',
                      ),
                  ],
                );
              },
            ),
          ],
        );
      case 2:
        return Column(
          children: [
            if (_isTranscribing)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: LinearProgressIndicator(
                  value: _transcriptionProgress,
                  minHeight: 10,
                ),
              ),
            Expanded(
              child: _isLoadingTranscript
                  ? const Center(child: CircularProgressIndicator())
                  : SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        _transcript.isEmpty ? 'No transcript available' : _transcript,
                        style: const TextStyle(fontSize: 18),
                      ),
                    ),
            ),
          ],
        );
      default:
        return const Text('Invalid mode');
    }
  }
}