// aura_ladder_page.dart
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

class AuraStageDef {
  final int level;
  final String title;
  final int threshold;
  final String assetPath;

  AuraStageDef(this.level, this.title, this.threshold, this.assetPath);
}

class AuraLadderPage extends StatelessWidget {
  final int currentAura;

  // Define the stages with your specific momentum numbers
  final List<AuraStageDef> stages = [
    AuraStageDef(8, "Sonorous", 10000, 'assets/svgs/aura_stage_8.svg'),
    AuraStageDef(7, "Commander", 5000, 'assets/svgs/aura_stage_7.svg'),
    AuraStageDef(6, "Formidable", 2000, 'assets/svgs/aura_stage_6.svg'),
    AuraStageDef(5, "Orchestrator", 1000, 'assets/svgs/aura_stage_5.svg'),
    AuraStageDef(4, "Resonant", 750, 'assets/svgs/aura_stage_4.svg'),
    AuraStageDef(3, "Projector", 400, 'assets/svgs/aura_stage_3.svg'),
    AuraStageDef(2, "Shaper", 200, 'assets/svgs/aura_stage_2.svg'),
    AuraStageDef(1, "Sender", 100, 'assets/svgs/aura_stage_1.svg'),
    AuraStageDef(0, "Muted", 0, 'assets/svgs/aura_stage_0.svg'),
  ];

  AuraLadderPage({super.key, required this.currentAura});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF0F0F7),
      appBar: AppBar(
        title: const Text("Aura Roadmap",
            style:
                TextStyle(color: Colors.black87, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close, color: Colors.black87),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
        itemCount: stages.length,
        itemBuilder: (context, index) {
          final stage = stages[index];
          final bool isUnlocked = currentAura >= stage.threshold;

          // Determine if this is the user's *current* active stage
          // It's active if it's unlocked, and it's the highest one unlocked.
          // Since the list is reversed (high to low), the first unlocked item we hit is the current one.
          // However, simpler logic for list generation:
          // Check if this is the highest unlocked stage.
          bool isCurrent = false;
          if (isUnlocked) {
            // If this is stage 8 (index 0), it's current.
            // Otherwise, check if the NEXT stage up (previous in this list) is locked.
            if (index == 0) {
              isCurrent = true;
            } else {
              // The stage above this one in the list (higher threshold)
              final nextStageUp = stages[index - 1];
              if (currentAura < nextStageUp.threshold) {
                isCurrent = true;
              }
            }
          }

          return _buildStageRow(context, stage, isUnlocked, isCurrent,
              index == stages.length - 1);
        },
      ),
    );
  }

  Widget _buildStageRow(BuildContext context, AuraStageDef stage,
      bool isUnlocked, bool isCurrent, bool isLast) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Timeline Line & Dot
          SizedBox(
            width: 40,
            child: Column(
              children: [
                // Top Line (only if not first item)
                Expanded(
                  child: Container(
                    width: 2,
                    color: Colors.grey.shade300,
                  ),
                ),
                // The Node Dot
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: isCurrent
                        ? Colors.purple
                        : (isUnlocked
                            ? Colors.purple.shade200
                            : Colors.grey.shade300),
                    shape: BoxShape.circle,
                    border: isCurrent
                        ? Border.all(color: Colors.purple.shade100, width: 4)
                        : null,
                  ),
                ),
                // Bottom Line (only if not last item)
                Expanded(
                  child: Container(
                    width: 2,
                    color: !isLast ? Colors.grey.shade300 : Colors.transparent,
                  ),
                ),
              ],
            ),
          ),

          // 2. The Card
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 24.0),
              child: Opacity(
                opacity: isUnlocked ? 1.0 : 0.5,
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: isCurrent
                        ? Border.all(color: Colors.purple, width: 2)
                        : null,
                    boxShadow: isCurrent
                        ? [
                            BoxShadow(
                                color: Colors.purple.withOpacity(0.2),
                                blurRadius: 10,
                                offset: const Offset(0, 4))
                          ]
                        : [
                            const BoxShadow(
                                color: Colors.black12,
                                blurRadius: 4,
                                offset: Offset(0, 2))
                          ],
                  ),
                  child: Row(
                    children: [
                      // Icon
                      SvgPicture.asset(
                        stage.assetPath,
                        width: 50,
                        height: 50,
                      ),
                      const SizedBox(width: 16),
                      // Text Info
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              stage.title,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                                color:
                                    isUnlocked ? Colors.black87 : Colors.grey,
                              ),
                            ),
                            Text(
                              "${stage.threshold} Aura",
                              style: TextStyle(
                                color: Colors.grey.shade600,
                                fontSize: 13,
                              ),
                            ),
                            if (isCurrent) ...[
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                    color: Colors.purple.shade50,
                                    borderRadius: BorderRadius.circular(4)),
                                child: Text(
                                  "Current Rank ($currentAura)",
                                  style: TextStyle(
                                      fontSize: 10,
                                      color: Colors.purple.shade700,
                                      fontWeight: FontWeight.bold),
                                ),
                              )
                            ]
                          ],
                        ),
                      ),
                      // Lock Icon
                      if (!isUnlocked)
                        const Icon(Icons.lock_outline, color: Colors.grey),
                      if (isUnlocked && !isCurrent)
                        const Icon(Icons.check_circle,
                            color: Colors.greenAccent),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
