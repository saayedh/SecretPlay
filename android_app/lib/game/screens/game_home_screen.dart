import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../authentication/screens/private_access_screen.dart';
import '../../security/auto_lock_service.dart';
import '../moto/moto_race_engine.dart';
import '../moto/moto_race_painter.dart';
import 'game_levels_screen.dart';
import 'game_settings_screen.dart';

class GameHomeScreen extends ConsumerStatefulWidget {
  const GameHomeScreen({super.key});

  @override
  ConsumerState<GameHomeScreen> createState() => _GameHomeScreenState();
}

class _GameHomeScreenState extends ConsumerState<GameHomeScreen>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final MotoRaceEngine _engine;
  late final Ticker _ticker;
  Duration? _lastTickElapsed;
  bool _isRouteActive = true;
  bool _isAppResumed = true;

  int _trophyTapCount = 0;
  DateTime? _lastTapTime;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final initialStage = ref.read(motoSelectedStageProvider);
    final initialHaptics = ref.read(motoHapticsEnabledProvider);
    _engine = MotoRaceEngine()
      ..setStage(initialStage)
      ..hapticsEnabled = initialHaptics
      ..onHapticEvent = _handleEngineHaptic;

    _ticker = createTicker(_onTick);
    _engine.addListener(_syncTicker);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _engine.removeListener(_syncTicker);
    _ticker.dispose();
    _engine.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_isAppResumed == resumed) return;
    _isAppResumed = resumed;
    if (!resumed) {
      _engine.pause();
    }
    _syncTicker();
  }

  void _handleEngineHaptic(String event) {
    if (!_engine.hapticsEnabled) return;
    switch (event) {
      case 'turbo':
        HapticFeedback.selectionClick();
        break;
      case 'near_miss':
        HapticFeedback.lightImpact();
        break;
      case 'crash':
        HapticFeedback.heavyImpact();
        break;
      case 'clear':
        HapticFeedback.mediumImpact();
        break;
    }
  }

  void _syncTicker() {
    final shouldRun = _engine.status == MotoRaceStatus.racing &&
        _isRouteActive &&
        _isAppResumed;
    if (shouldRun && !_ticker.isActive) {
      _lastTickElapsed = null;
      _ticker.start();
    } else if (!shouldRun && _ticker.isActive) {
      _ticker.stop();
      _lastTickElapsed = null;
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    if (prev == null) return;
    final double dt = (elapsed - prev).inMicroseconds / 1000000.0;
    _engine.tick(dt);
  }

  void _onTrophyTapped() {
    if (_engine.hapticsEnabled) {
      HapticFeedback.selectionClick();
    }
    final now = DateTime.now();
    if (_lastTapTime == null ||
        now.difference(_lastTapTime!).inMilliseconds > 900) {
      _trophyTapCount = 1;
    } else {
      _trophyTapCount++;
    }
    _lastTapTime = now;

    if (_trophyTapCount >= 3) {
      _trophyTapCount = 0;
      _openPrivateGateway();
    }
  }

  Future<void> _openPrivateGateway() async {
    if (_engine.hapticsEnabled) {
      HapticFeedback.mediumImpact();
    }
    _engine.pause();
    _isRouteActive = false;
    _syncTicker();

    await Navigator.of(context).push(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 260),
        pageBuilder: (_, animation, __) => const PrivateAccessScreen(),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(
            opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
            child: child,
          );
        },
      ),
    );

    if (mounted) {
      _isRouteActive = true;
      _syncTicker();
    }
  }

  Future<void> _openSubScreen(Widget screen) async {
    _engine.pause();
    _isRouteActive = false;
    _syncTicker();

    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => screen),
    );

    if (mounted) {
      _isRouteActive = true;
      _syncTicker();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<int>(motoSelectedStageProvider, (_, nextStage) {
      if (nextStage != _engine.stage) {
        _engine.setStage(nextStage);
      }
    });
    ref.listen<bool>(motoHapticsEnabledProvider, (_, enabled) {
      _engine.hapticsEnabled = enabled;
    });

    return Scaffold(
      backgroundColor: const Color(0xFF050712),
      body: SafeArea(
        child: Column(
          children: [
            _buildTopHeader(),
            _buildSpeedometerHud(),
            Expanded(child: _buildRacingViewport()),
            _buildBottomControlsDock(),
          ],
        ),
      ),
    );
  }

  Widget _buildTopHeader() {
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) {
        final theme = _engine.currentTheme;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: _onTrophyTapped,
                  onLongPress: _openPrivateGateway,
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: [theme.accentPrimary, theme.accentSecondary],
                          ),
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: theme.accentPrimary.withOpacity(0.35),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.two_wheeler_rounded,
                          color: Colors.black,
                          size: 22,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'FARHA',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2.0,
                              ),
                            ),
                            Text(
                              'CIRCUIT ${_engine.stage.toString().padLeft(2, '0')} · ${theme.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: theme.accentSecondary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                onTap: _onTrophyTapped,
                onLongPress: _openPrivateGateway,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFFFD700).withOpacity(0.38),
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.emoji_events_rounded,
                        color: Color(0xFFFFD700),
                        size: 19,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'PRO',
                        style: TextStyle(
                          color: Color(0xFFFFD700),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSpeedometerHud() {
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) {
        final theme = _engine.currentTheme;
        final speedInt = _engine.speedKmh.round();
        final dist = _engine.distanceMeters.round();
        final target = _engine.targetDistanceMeters.round();

        return GestureDetector(
          onLongPress: _openPrivateGateway,
          child: Container(
            margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1222),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: theme.accentSecondary.withOpacity(0.26)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    // Digital Speedometer + Neutral 'N' Covert Unread LED
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.45),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: theme.accentPrimary.withOpacity(0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '$speedInt',
                            style: TextStyle(
                              color: _engine.isNitroActive
                                  ? const Color(0xFF00E5FF)
                                  : Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                              fontFamily: 'monospace',
                              height: 1.0,
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Padding(
                            padding: EdgeInsets.only(bottom: 2),
                            child: Text(
                              'KM/H',
                              style: TextStyle(
                                color: Colors.white54,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 7),
                          // Disguised Neutral Gear LED that glows green when covert signal arrives
                          ValueListenableBuilder<bool>(
                            valueListenable:
                                AutoLockService().hasCovertUnreadSignal,
                            builder: (_, hasSignal, __) {
                              return Container(
                                width: 17,
                                height: 17,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: hasSignal
                                      ? const Color(0xFF00FFA3).withOpacity(0.22)
                                      : Colors.white.withOpacity(0.05),
                                  border: Border.all(
                                    color: hasSignal
                                        ? const Color(0xFF00FFA3)
                                        : Colors.white24,
                                    width: 1.2,
                                  ),
                                  boxShadow: hasSignal
                                      ? [
                                          BoxShadow(
                                            color: const Color(0xFF00FFA3)
                                                .withOpacity(0.75),
                                            blurRadius: 8,
                                          ),
                                        ]
                                      : null,
                                ),
                                child: Text(
                                  'N',
                                  style: TextStyle(
                                    color: hasSignal
                                        ? const Color(0xFF00FFA3)
                                        : Colors.white30,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w900,
                                    height: 1.0,
                                  ),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildHudMetric(
                        'SCORE',
                        '${_engine.score}',
                        theme.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildHudMetric(
                        'BEST',
                        '${_engine.bestScore}',
                        const Color(0xFFFFD700),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildHudMetric(
                        'DIST',
                        '${dist}m/$target',
                        theme.accentSecondary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: _engine.stageProgress,
                    minHeight: 5,
                    backgroundColor: Colors.white.withOpacity(0.08),
                    valueColor: AlwaysStoppedAnimation<Color>(theme.accentPrimary),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHudMetric(String label, String value, Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withOpacity(0.22)),
      ),
      child: Column(
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: accent,
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w900,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRacingViewport() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Container(
          decoration: BoxDecoration(
            border: Border.all(color: Colors.white.withOpacity(0.12)),
            borderRadius: BorderRadius.circular(24),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth > 0 ? constraints.maxWidth : 360.0;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragUpdate: (details) {
                  _engine.setSteer(details.delta.dx / (width * 0.42));
                },
                onTap: () {
                  if (_engine.status == MotoRaceStatus.ready) {
                    _engine.startRace();
                  }
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: CustomPaint(
                        painter: MotoRacePainter(_engine),
                        size: Size.infinite,
                      ),
                    ),
                    // Top-right Pause button during active race
                    ListenableBuilder(
                      listenable: _engine,
                      builder: (context, _) {
                        return Stack(
                          children: [
                            if (_engine.status == MotoRaceStatus.racing)
                              Positioned(
                                top: 10,
                                right: 10,
                                child: InkWell(
                                  onTap: _engine.pause,
                                  borderRadius: BorderRadius.circular(14),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.55),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: Colors.white.withOpacity(0.18),
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.pause_rounded,
                                      color: Colors.white,
                                      size: 20,
                                    ),
                                  ),
                                ),
                              ),
                            if (_engine.nearMissBannerText != null &&
                                _engine.status == MotoRaceStatus.racing)
                              Positioned(
                                top: 14,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFD60A)
                                          .withOpacity(0.18),
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: const Color(0xFFFFD60A),
                                      ),
                                    ),
                                    child: Text(
                                      _engine.nearMissBannerText!,
                                      style: const TextStyle(
                                        color: Color(0xFFFFD60A),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            if (_engine.status != MotoRaceStatus.racing)
                              _buildStatusOverlay(),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildStatusOverlay() {
    final theme = _engine.currentTheme;
    late final String title;
    late final String subtitle;
    late final String ctaLabel;
    late final Color accent;
    late final VoidCallback onPrimary;
    VoidCallback? onSecondary;
    String? secondaryLabel;

    switch (_engine.status) {
      case MotoRaceStatus.ready:
        title = theme.name;
        subtitle = 'Swipe or use ◀ ▶ to weave · NITRO for max speed';
        ctaLabel = 'START RACE';
        accent = theme.accentPrimary;
        onPrimary = () => _engine.startRace();
        break;
      case MotoRaceStatus.paused:
        title = 'RACE PAUSED';
        subtitle =
            'Score ${_engine.score} · ${_engine.distanceMeters.round()}m covered';
        ctaLabel = 'RESUME';
        accent = theme.accentSecondary;
        onPrimary = _engine.resume;
        secondaryLabel = 'RESTART';
        onSecondary = () => _engine.startRace();
        break;
      case MotoRaceStatus.crashed:
        title = 'WIPEOUT!';
        subtitle = 'Score ${_engine.score} · Best ${_engine.bestScore}';
        ctaLabel = 'RETRY';
        accent = const Color(0xFFFF2A55);
        onPrimary = () => _engine.startRace();
        break;
      case MotoRaceStatus.stageCleared:
        title = 'CIRCUIT ${_engine.stage} CLEARED!';
        subtitle = 'Score ${_engine.score} · Best ${_engine.bestScore}';
        ctaLabel = 'NEXT CIRCUIT →';
        accent = const Color(0xFF00FFA3);
        onPrimary = () {
          final next = (_engine.stage % 5) + 1;
          ref.read(motoSelectedStageProvider.notifier).state = next;
          _engine.startRace(stage: next);
        };
        break;
      case MotoRaceStatus.racing:
        return const SizedBox.shrink();
    }

    return Container(
      color: Colors.black.withOpacity(0.54),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(20),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: BoxDecoration(
          color: const Color(0xFF0E1222).withOpacity(0.95),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: accent.withOpacity(0.75), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: accent.withOpacity(0.24),
              blurRadius: 24,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: accent,
                fontSize: 18,
                fontWeight: FontWeight.w900,
                letterSpacing: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (onSecondary != null && secondaryLabel != null) ...[
                  OutlinedButton(
                    onPressed: onSecondary,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white70,
                      side: const BorderSide(color: Colors.white24),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 11,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      secondaryLabel,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                ElevatedButton(
                  onPressed: onPrimary,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    ctaLabel,
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                      letterSpacing: 0.8,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomControlsDock() {
    return ListenableBuilder(
      listenable: _engine,
      builder: (context, _) {
        final theme = _engine.currentTheme;
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF0E1222),
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: Colors.white.withOpacity(0.08)),
            ),
            child: Row(
              children: [
                IconButton(
                  icon: const Icon(
                    Icons.map_rounded,
                    size: 22,
                    color: Colors.white70,
                  ),
                  tooltip: 'Circuits',
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                  padding: EdgeInsets.zero,
                  onPressed: () => _openSubScreen(const GameLevelsScreen()),
                ),
                const SizedBox(width: 4),
                Expanded(
                  flex: 3,
                  child: _buildHoldPad(
                    active: _engine.isSteeringLeft,
                    accent: theme.accentSecondary,
                    onStateChange: _engine.setLeft,
                    child: const Icon(
                      Icons.chevron_left_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 2,
                  child: _buildHoldPad(
                    active: _engine.isBraking,
                    accent: const Color(0xFFFF2A55),
                    onStateChange: _engine.setBrake,
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'BRAKE',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: _buildHoldPad(
                    active: _engine.isNitroActive,
                    accent: const Color(0xFF00FFA3),
                    onStateChange: _engine.setNitro,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'NITRO',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.7,
                              ),
                            ),
                          ),
                          const SizedBox(height: 3),
                          SizedBox(
                            width: 46,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                value: _engine.nitro,
                                minHeight: 4,
                                backgroundColor: Colors.white12,
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  Color(0xFF00FFA3),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  flex: 3,
                  child: _buildHoldPad(
                    active: _engine.isSteeringRight,
                    accent: theme.accentSecondary,
                    onStateChange: _engine.setRight,
                    child: const Icon(
                      Icons.chevron_right_rounded,
                      color: Colors.white,
                      size: 28,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  icon: const Icon(
                    Icons.tune_rounded,
                    size: 22,
                    color: Colors.white70,
                  ),
                  tooltip: 'Settings',
                  constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
                  padding: EdgeInsets.zero,
                  onPressed: () => _openSubScreen(const GameSettingsScreen()),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHoldPad({
    required bool active,
    required Color accent,
    required ValueChanged<bool> onStateChange,
    required Widget child,
  }) {
    return Listener(
      onPointerDown: (_) => onStateChange(true),
      onPointerUp: (_) => onStateChange(false),
      onPointerCancel: (_) => onStateChange(false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        height: 46,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active
              ? accent.withOpacity(0.32)
              : Colors.white.withOpacity(0.06),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: active ? accent : accent.withOpacity(0.38),
            width: active ? 1.8 : 1.0,
          ),
        ),
        child: child,
      ),
    );
  }
}
