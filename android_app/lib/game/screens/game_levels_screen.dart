import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../moto/moto_race_engine.dart';

class GameLevelsScreen extends ConsumerWidget {
  const GameLevelsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedStage = ref.watch(motoSelectedStageProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('CIRCUITS / STAGES'),
      ),
      body: SafeArea(
        child: GridView.builder(
          padding: const EdgeInsets.all(20),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 14,
            mainAxisSpacing: 14,
            childAspectRatio: 0.92,
          ),
          itemCount: 15,
          itemBuilder: (context, index) {
            final stage = index + 1;
            final isUnlocked = stage <= MotoTrackTheme.circuits.length;
            final theme =
                isUnlocked ? MotoTrackTheme.forStage(stage) : null;
            final accent = theme?.accentPrimary ?? Colors.white24;
            final isCurrent = stage == selectedStage;

            return GestureDetector(
              onTap: isUnlocked
                  ? () {
                      ref.read(motoSelectedStageProvider.notifier).state = stage;
                      Navigator.of(context).pop();
                    }
                  : null,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                decoration: BoxDecoration(
                  color: isUnlocked
                      ? (isCurrent
                          ? accent.withOpacity(0.16)
                          : const Color(0xFF141828))
                      : Colors.white.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: isUnlocked
                        ? (isCurrent ? accent : accent.withOpacity(0.42))
                        : Colors.white12,
                    width: isCurrent ? 1.8 : 1.0,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isUnlocked
                          ? Icons.two_wheeler_rounded
                          : Icons.lock_outline_rounded,
                      color: isUnlocked ? accent : Colors.white24,
                      size: 28,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'CIRCUIT ${stage.toString().padLeft(2, '0')}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isUnlocked ? Colors.white : Colors.white38,
                        fontWeight: FontWeight.w800,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isUnlocked ? theme!.name : 'PRO LOCKED',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: isUnlocked ? accent : Colors.white24,
                        fontWeight: FontWeight.w700,
                        fontSize: 9,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
