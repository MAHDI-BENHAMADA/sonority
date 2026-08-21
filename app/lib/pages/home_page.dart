// home_page.dart
import 'dart:ui';
import 'dart:math';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:device_info_plus/device_info_plus.dart';

// INTERNAL IMPORTS
import 'camera_page.dart';
import 'VideoManagerPage.dart';
import 'InterestsPage.dart';
import 'prompt_service.dart';
import 'video_saving_utilities.dart';
import 'aura_ladder_page.dart'; // Ensure you created this file from the previous step!

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

/// ----------------------------------------------------------------------------
/// AURA AVATAR WIDGET
/// Displays the specific SVG based on the user's current score (Momentum Plan).
/// ----------------------------------------------------------------------------
class AuraAvatar extends StatelessWidget {
  final int currentAura;

  const AuraAvatar({super.key, required this.currentAura});

  String _getAssetPath(int aura) {
    if (aura >= 10000) return 'assets/svgs/aura_stage_8.svg';
    if (aura >= 5000) return 'assets/svgs/aura_stage_7.svg';
    if (aura >= 2000) return 'assets/svgs/aura_stage_6.svg';
    if (aura >= 1000) return 'assets/svgs/aura_stage_5.svg';
    if (aura >= 750) return 'assets/svgs/aura_stage_4.svg';
    if (aura >= 400) return 'assets/svgs/aura_stage_3.svg';
    if (aura >= 200) return 'assets/svgs/aura_stage_2.svg';
    if (aura >= 100) return 'assets/svgs/aura_stage_1.svg';
    return 'assets/svgs/aura_stage_0.svg';
  }

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      _getAssetPath(currentAura),
      width: 120,
      height: 120,
    );
  }
}

class _HomePageState extends State<HomePage> {
  int _currentIndex = 0;

  // --- AURA SYSTEM STATE ---
  int _currentAura = 0;
  bool _hasRecordedToday = false;
  bool _hasReviewedToday = false;

  late List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    _checkAuraSystem(); // Run the decay/load logic on startup

    _pages = [
      _HomeContent(
        currentAura: 0, // Will update via setState
        hasRecordedToday: false,
        onRecordingComplete: _addRecordingAura,
      ),
      VideoManagerPage(
        onReviewCompleted: _addReviewingAura,
      ),
    ];
  }

  // ===========================================================================
  // 🔮 AURA SYSTEM LOGIC (MOMENTUM & ECONOMY)
  // ===========================================================================

  String _getDateKey(DateTime date) {
    return "${date.year}-${date.month}-${date.day}";
  }

  Future<void> _checkAuraSystem() async {
    final prefs = await SharedPreferences.getInstance();

    // 1. Load Current State
    int aura = prefs.getInt('user_aura') ?? 0;
    String? lastActiveStr = prefs.getString('last_active_date');

    // 2. Flags for today
    final todayStr = _getDateKey(DateTime.now());
    final lastRecStr = prefs.getString('last_recording_date');
    final lastRevStr = prefs.getString('last_review_date');

    // 3. Calculate Decay (-20 per missed day)
    if (lastActiveStr != null) {
      final lastActiveDate = DateTime.parse(lastActiveStr);
      final now = DateTime.now();

      // Calculate difference in days (ignoring time)
      final diff = DateTime(now.year, now.month, now.day)
          .difference(DateTime(
              lastActiveDate.year, lastActiveDate.month, lastActiveDate.day))
          .inDays;

      // If diff > 1, they missed (diff - 1) days.
      if (diff > 1) {
        int daysMissed = diff - 1;
        int penalty = daysMissed * 20; // Penalty: 20 per day
        aura = (aura - penalty).clamp(0, 999999);
      }
    }

    // 4. Update "Last Active" to today
    await prefs.setString('last_active_date', DateTime.now().toIso8601String());

    if (mounted) {
      setState(() {
        _currentAura = aura;
        _hasRecordedToday = (lastRecStr == todayStr);
        _hasReviewedToday = (lastRevStr == todayStr);
      });
    }
  }

  /// Adds +60 Aura for RECORDING
  Future<void> _addRecordingAura() async {
    if (_hasRecordedToday) return;

    final prefs = await SharedPreferences.getInstance();
    final today = _getDateKey(DateTime.now());

    int newAura = _currentAura + 60; // Reward: +60

    await prefs.setInt('user_aura', newAura);
    await prefs.setString('last_recording_date', today);
    await prefs.setString('last_active_date', DateTime.now().toIso8601String());

    setState(() {
      _currentAura = newAura;
      _hasRecordedToday = true;
    });

    _showAuraToast("+60 Aura (Recording)");
  }

  /// Adds +40 Aura for REVIEWING
  Future<void> _addReviewingAura() async {
    if (_hasReviewedToday) return;

    final prefs = await SharedPreferences.getInstance();
    final today = _getDateKey(DateTime.now());

    int newAura = _currentAura + 40; // Reward: +40

    await prefs.setInt('user_aura', newAura);
    await prefs.setString('last_review_date', today);
    await prefs.setString('last_active_date', DateTime.now().toIso8601String());

    setState(() {
      _currentAura = newAura;
      _hasReviewedToday = true;
    });

    _showAuraToast("+40 Aura (Review)");
  }

  void _showAuraToast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(Icons.bolt, color: Colors.amberAccent),
            const SizedBox(width: 10),
            Text(message, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
        backgroundColor: Colors.purple.shade900,
        duration: const Duration(seconds: 2),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  // ===========================================================================

  void _onTabTapped(int index) {
    setState(() {
      _currentIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    // Update HomeContent with latest Aura data
    _pages[0] = _HomeContent(
      currentAura: _currentAura,
      hasRecordedToday: _hasRecordedToday,
      onRecordingComplete: _addRecordingAura,
    );

    // Ensure VideoManager has the Review callback
    _pages[1] = VideoManagerPage(
      onReviewCompleted: _addReviewingAura,
    );

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: _currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _onTabTapped,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.photo_library_outlined),
            activeIcon: Icon(Icons.photo_library),
            label: 'Practice Log',
          ),
        ],
        backgroundColor: Colors.transparent,
        elevation: 0,
        selectedItemColor: Colors.black87,
        unselectedItemColor: Colors.grey.shade400,
        showSelectedLabels: false,
        showUnselectedLabels: false,
        type: BottomNavigationBarType.fixed,
      ),
    );
  }
}

class _HomeContent extends StatefulWidget {
  final int currentAura;
  final bool hasRecordedToday;
  final VoidCallback onRecordingComplete;

  const _HomeContent({
    required this.currentAura,
    required this.hasRecordedToday,
    required this.onRecordingComplete,
  });

  @override
  State<_HomeContent> createState() => _HomeContentState();
}

class _HomeContentState extends State<_HomeContent>
    with TickerProviderStateMixin {
  CameraController? _preController;
  CameraDescription? _preCamera;
  bool _isCameraPreInitialized = false;
  AndroidDeviceInfo? _androidInfo;

  String _currentPrompt = "Loading prompt...";
  String _currentChallengeType = "Topic";
  bool _isPromptMode = true;

  String? _lastAdvice;

  late AnimationController _cardAnimationController;
  late Animation<Offset> _cardAnimation;

  late AnimationController _breatheController;
  late Animation<double> _breatheAnimation;

  final List<String> _randomWords = const [
    "Challenge",
    "Journey",
    "Success",
    "Failure",
    "Creativity",
    "Technology",
    "Happiness",
    "Nature",
    "Future",
    "Memories"
  ];

  @override
  void initState() {
    super.initState();
    _generatePrompt();
    _preInitializeCamera();
    _loadLastAdvice();

    _cardAnimationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _cardAnimation = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(1.0, 0.0),
    ).animate(CurvedAnimation(
      parent: _cardAnimationController,
      curve: Curves.easeOut,
    ));

    _breatheController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);
    _breatheAnimation = Tween<double>(begin: 1.0, end: 1.03).animate(
      CurvedAnimation(parent: _breatheController, curve: Curves.easeInOut),
    );
  }

  Future<void> _loadLastAdvice() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _lastAdvice = prefs.getString('last_session_advice');
      // Clear out the old error message if it's trapped in cache
      if (_lastAdvice != null && _lastAdvice!.contains("Backend not configured")) {
        _lastAdvice = null;
        prefs.remove('last_session_advice');
      }
    });
  }

  @override
  void dispose() {
    _cardAnimationController.dispose();
    _breatheController.dispose();
    _preController?.dispose();
    super.dispose();
  }

  Future<void> _preInitializeCamera() async {
    if (_isCameraPreInitialized || _preController != null) return;
    try {
      _androidInfo ??= await DeviceInfoPlugin().androidInfo;

      final cameras = await availableCameras();
      _preCamera = cameras.firstWhere(
        (camera) => camera.lensDirection == CameraLensDirection.front,
        orElse: () => cameras.first,
      );

      _preController = CameraController(
        _preCamera!,
        ResolutionPreset.high,
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.yuv420,
      );

      await _preController!.initialize();
      if (mounted) {
        setState(() => _isCameraPreInitialized = true);
      }
    } catch (e) {
      debugPrint("Camera pre-init error: $e");
    }
  }

  void _navigateToCamera() async {
    if (!_isCameraPreInitialized || _preController == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Camera initializing...')),
      );
      return;
    }

    final readyController = _preController!;
    _preController = null;
    setState(() => _isCameraPreInitialized = false);

    final result = await Navigator.push(
      context,
      PageRouteBuilder(
        transitionDuration: Duration.zero,
        pageBuilder: (context, animation1, animation2) =>
            CameraPage.preInitialized(
          controller: readyController,
          prompt: _currentPrompt,
        ),
      ),
    );

    readyController.dispose();
    _preInitializeCamera();

    if (result != null && result is Map<String, dynamic>) {
      VideoSavingUtilities.showNamingDialog(
        context: context,
        currentAura: widget.currentAura,
        onSave: (customName) {
          VideoSavingUtilities.handleClipSaving(
            context: context,
            file: result['file'],
            clipStartTime: result['clipStartTime'],
            clipEndTime: result['clipEndTime'],
            bgStartTime: result['bgStartTime'],
            customName: customName,
            onSuccess: () {
              // TRIGGER AURA UPDATE (Recording)
              widget.onRecordingComplete();
            },
          );
        },
      );
    }
  }

  Future<void> _generatePrompt() async {
    final promptService = PromptService();
    final prompt = await promptService.generatePromptFromInterests();
    if (mounted) {
      setState(() {
        _currentPrompt = prompt ?? "Failed to generate prompt.";
      });
    }
  }

  String _generateRandomWord() {
    final random = Random();
    return _randomWords[random.nextInt(_randomWords.length)];
  }

  void _onSwipe(DragEndDetails details) {
    if (details.primaryVelocity! > 200 && !_isPromptMode) {
      _isPromptMode = true;
      _currentChallengeType = "Topic";
      _triggerCardAnimation(fromLeft: true);
    } else if (details.primaryVelocity! < -200 && _isPromptMode) {
      _isPromptMode = false;
      _currentChallengeType = "Random Word";
      _triggerCardAnimation(fromLeft: false);
    }
  }

  void _triggerCardAnimation({required bool fromLeft}) {
    _cardAnimationController.reset();
    _cardAnimation = Tween<Offset>(
      begin: fromLeft ? const Offset(-1.0, 0.0) : const Offset(1.0, 0.0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _cardAnimationController,
      curve: Curves.easeOut,
    ));
    _cardAnimationController.forward();
    if (_isPromptMode) {
      _generatePrompt();
    } else {
      setState(() {
        _currentPrompt = _generateRandomWord();
      });
    }
  }

  /// Helper to visualize next goal
  String _getNextGoalText(int current) {
    if (current < 100) return "Goal: 100";
    if (current < 200) return "Goal: 200";
    if (current < 400) return "Goal: 400";
    if (current < 750) return "Goal: 750";
    if (current < 1000) return "Goal: 1K";
    if (current < 2000) return "Goal: 2K";
    if (current < 5000) return "Goal: 5K";
    if (current < 10000) return "Goal: 10K";
    return "Master";
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F0F7),
      resizeToAvoidBottomInset: false,
      body: GestureDetector(
        onHorizontalDragEnd: _onSwipe,
        onVerticalDragEnd: (details) {
          if (details.primaryVelocity! < -200) {
            if (_isPromptMode)
              _generatePrompt();
            else
              setState(() => _currentPrompt = _generateRandomWord());
          }
        },
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24.0),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                // TOP SECTION: Header + Card + Aura
                Column(
                  children: [
                    const SizedBox(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                            icon: const Icon(Icons.person_outline, size: 28),
                            onPressed: () {}),
                        const Text('SONORITY',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                letterSpacing: 2,
                                fontSize: 18)),
                        IconButton(
                          icon: Icon(
                              _isPromptMode
                                  ? Icons.lightbulb_outline
                                  : Icons.shuffle_outlined,
                              size: 28),
                          onPressed: () {
                            _onSwipe(DragEndDetails(
                                primaryVelocity: _isPromptMode ? -201 : 201));
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 30),

                    // --- CHALLENGE CARD ---
                    SlideTransition(
                      position: _cardAnimation,
                      child: Container(
                        padding: const EdgeInsets.all(20),
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.all(Radius.circular(20)),
                          boxShadow: [
                            BoxShadow(
                                color: Color(0x0C000000),
                                blurRadius: 15,
                                offset: Offset(0, 5)),
                          ],
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_currentChallengeType,
                                      style: const TextStyle(
                                          color: Colors.grey, fontSize: 14)),
                                  const SizedBox(height: 8),
                                  Text(_currentPrompt,
                                      style: const TextStyle(
                                          color: Colors.black87,
                                          fontSize: 20,
                                          fontWeight: FontWeight.bold)),
                                ],
                              ),
                            ),
                            Container(
                              margin: const EdgeInsets.only(left: 10),
                              decoration: BoxDecoration(
                                  color: Colors.grey.shade200,
                                  shape: BoxShape.circle),
                              child: IconButton(
                                icon: const Icon(Icons.add,
                                    color: Colors.black54),
                                onPressed: () {
                                  Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                              builder: (_) =>
                                                  const InterestsPage()))
                                      .then((_) => _generatePrompt());
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 30),

                    // --- AURA DISPLAY (CLICKABLE LADDER) ---
                    GestureDetector(
                      onTap: () {
                        // Navigate to the Ladder View
                        Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (_) => AuraLadderPage(
                                    currentAura: widget.currentAura)));
                      },
                      child: Column(
                        children: [
                          AuraAvatar(currentAura: widget.currentAura),
                          const SizedBox(height: 10),
                          Text(
                            '${widget.currentAura} Aura',
                            style: TextStyle(
                              color: widget.currentAura > 0
                                  ? Colors.purple.shade700
                                  : Colors.grey.shade500,
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              letterSpacing: 0.5,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                _getNextGoalText(widget.currentAura),
                                style: TextStyle(
                                    color: Colors.grey.shade400,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(width: 4),
                              Icon(Icons.arrow_forward_ios,
                                  size: 10, color: Colors.grey.shade400)
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                // BOTTOM SECTION: Tips + Record Button
                Column(
                  children: [
                    if (_lastAdvice != null)
                      Container(
                        margin: const EdgeInsets.only(bottom: 100),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 20, vertical: 15),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                          border:
                              Border.all(color: Colors.pink.withOpacity(0.1)),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.pink.withOpacity(0.05),
                              blurRadius: 10,
                              offset: const Offset(0, 4),
                            )
                          ],
                        ),
                        child: Column(
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.auto_awesome,
                                    size: 16, color: Colors.pink.shade300),
                                const SizedBox(width: 8),
                                Text("COACH TIP",
                                    style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.pink.shade300,
                                        letterSpacing: 1.2)),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _lastAdvice!.replaceAll('-', '•'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.black87,
                                height: 1.4,
                              ),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    AnimatedBuilder(
                        animation: _breatheAnimation,
                        builder: (context, child) {
                          final glowDelta =
                              (_breatheAnimation.value - 1.0) * 300;
                          return Transform.scale(
                            scale: _breatheAnimation.value,
                            child: GestureDetector(
                              onTap: _navigateToCamera,
                              child: Container(
                                width: 180,
                                height: 180,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  gradient: const RadialGradient(
                                    colors: [
                                      Color(0xFFFE8DA1),
                                      Color(0xFFF55A7A)
                                    ],
                                    stops: [0.0, 1.0],
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: const Color(0x99F55A7A)
                                          .withOpacity(_isCameraPreInitialized
                                              ? 0.6
                                              : 0.2),
                                      blurRadius: 25 + glowDelta,
                                      spreadRadius: 2 + glowDelta / 5,
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: _isCameraPreInitialized
                                      ? const SizedBox.shrink()
                                      : const SizedBox(
                                          width: 50,
                                          height: 50,
                                          child: CircularProgressIndicator(
                                              color: Colors.white,
                                              strokeWidth: 4),
                                        ),
                                ),
                              ),
                            ),
                          );
                        }),
                    const SizedBox(height: 20),
                    Text(
                      _isCameraPreInitialized
                          ? 'RECORD SONO'
                          : 'INITIALIZING...',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: _isCameraPreInitialized
                            ? Colors.black54
                            : Colors.grey,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
