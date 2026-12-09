import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Currently selected moto circuit stage (1-based).
final motoSelectedStageProvider = StateProvider<int>((ref) => 1);

/// Controls whether motorcycle racing haptics are active.
final motoHapticsEnabledProvider = StateProvider<bool>((ref) => true);

/// Visual & physics configuration for each cyber highway circuit.
class MotoTrackTheme {
  final int stage;
  final String code;
  final String name;
  final Color skyTop;
  final Color skyHorizon;
  final Color sunColor;
  final Color roadSurface;
  final Color accentPrimary;
  final Color accentSecondary;
  final double baseSpeedKmh;
  final double trafficDensity;
  final double curveIntensity;

  const MotoTrackTheme({
    required this.stage,
    required this.code,
    required this.name,
    required this.skyTop,
    required this.skyHorizon,
    required this.sunColor,
    required this.roadSurface,
    required this.accentPrimary,
    required this.accentSecondary,
    required this.baseSpeedKmh,
    required this.trafficDensity,
    required this.curveIntensity,
  });

  static const List<MotoTrackTheme> circuits = [
    MotoTrackTheme(
      stage: 1,
      code: '01',
      name: 'NEON HIGHWAY',
      skyTop: Color(0xFF050712),
      skyHorizon: Color(0xFF1A103D),
      sunColor: Color(0xFFFF2A85),
      roadSurface: Color(0xFF0D1120),
      accentPrimary: Color(0xFF00FFA3),
      accentSecondary: Color(0xFF00E5FF),
      baseSpeedKmh: 215,
      trafficDensity: 0.72,
      curveIntensity: 0.65,
    ),
    MotoTrackTheme(
      stage: 2,
      code: '02',
      name: 'SUNSET CANYON',
      skyTop: Color(0xFF120618),
      skyHorizon: Color(0xFF4A1335),
      sunColor: Color(0xFFFF9E00),
      roadSurface: Color(0xFF140D1B),
      accentPrimary: Color(0xFFFFD60A),
      accentSecondary: Color(0xFFFF2A85),
      baseSpeedKmh: 225,
      trafficDensity: 0.80,
      curveIntensity: 0.82,
    ),
    MotoTrackTheme(
      stage: 3,
      code: '03',
      name: 'EMERALD TUNNEL',
      skyTop: Color(0xFF020F12),
      skyHorizon: Color(0xFF063830),
      sunColor: Color(0xFF00FFA3),
      roadSurface: Color(0xFF091618),
      accentPrimary: Color(0xFF00FFA3),
      accentSecondary: Color(0xFF70FFE0),
      baseSpeedKmh: 232,
      trafficDensity: 0.88,
      curveIntensity: 0.90,
    ),
    MotoTrackTheme(
      stage: 4,
      code: '04',
      name: 'TOKYO EXPRESS',
      skyTop: Color(0xFF07091C),
      skyHorizon: Color(0xFF1A2557),
      sunColor: Color(0xFF00E5FF),
      roadSurface: Color(0xFF0B1024),
      accentPrimary: Color(0xFF00E5FF),
      accentSecondary: Color(0xFFE040FB),
      baseSpeedKmh: 240,
      trafficDensity: 0.94,
      curveIntensity: 0.98,
    ),
    MotoTrackTheme(
      stage: 5,
      code: '05',
      name: 'HYPERNOVA SUMMIT',
      skyTop: Color(0xFF10041E),
      skyHorizon: Color(0xFF3E0E5E),
      sunColor: Color(0xFFFF3D7F),
      roadSurface: Color(0xFF110A22),
      accentPrimary: Color(0xFFE040FB),
      accentSecondary: Color(0xFFFFD60A),
      baseSpeedKmh: 248,
      trafficDensity: 1.0,
      curveIntensity: 1.05,
    ),
  ];

  static MotoTrackTheme forStage(int stage) {
    final idx = (stage - 1).clamp(0, circuits.length - 1);
    return circuits[idx];
  }
}

enum TrafficEntityKind {
  car,
  cyberTruck,
  turboOrb,
}

/// On-road vehicle or collectible projected in pseudo-3D highway space.
class TrafficEntity {
  final double lane; // Normalized lateral position in [-1.0, 1.0]
  double z; // Normalized depth: 1.0 = horizon, 0.0 = camera/player
  final double speedFactor; // 0.35..0.75 relative to player cruise speed
  final TrafficEntityKind kind;
  final Color color;
  bool nearMissed;

  TrafficEntity({
    required this.lane,
    required this.z,
    required this.speedFactor,
    required this.kind,
    required this.color,
    this.nearMissed = false,
  });
}

enum MotoRaceStatus {
  ready,
  racing,
  paused,
  crashed,
  stageCleared,
}

/// Self-contained 60/120fps pseudo-3D motorcycle racing simulation engine.
class MotoRaceEngine extends ChangeNotifier {
  static const List<double> _laneCenters = [-0.72, -0.24, 0.24, 0.72];
  static const List<Color> _trafficColors = [
    Color(0xFFFF2A85),
    Color(0xFF00E5FF),
    Color(0xFFFF9E00),
    Color(0xFFB388FF),
    Color(0xFF00FFA3),
  ];

  final Random _rng;
  final List<TrafficEntity> entities = [];

  MotoRaceStatus status = MotoRaceStatus.ready;
  int stage = 1;
  int score = 0;
  int bestScore = 0;
  double distanceMeters = 0;
  double targetDistanceMeters = 1600;
  double speedKmh = 0;
  double nitro = 0.65;
  double playerX = 0.0;
  double leanAngle = 0.0;
  double roadOffset = 0.0;
  double roadCurve = 0.0;
  int nearMissCombo = 0;
  String? nearMissBannerText;
  double nearMissBannerTimer = 0.0;
  double crashShakeTimer = 0.0;

  bool isSteeringLeft = false;
  bool isSteeringRight = false;
  bool isNitroActive = false;
  bool isBraking = false;
  bool hapticsEnabled = true;

  /// Optional callback invoked on discrete race events (near miss, turbo pickup, crash).
  void Function(String event)? onHapticEvent;

  double _elapsedRaceSec = 0.0;
  double _dragLeanHint = 0.0;
  double _spawnCooldown = 0.35;

  MotoRaceEngine({Random? rng}) : _rng = rng ?? Random() {
    _resetForStage(1, targetStatus: MotoRaceStatus.ready);
  }

  MotoTrackTheme get currentTheme => MotoTrackTheme.forStage(stage);

  double get stageProgress => targetDistanceMeters > 0
      ? (distanceMeters / targetDistanceMeters).clamp(0.0, 1.0)
      : 0.0;

  void setStage(int newStage) {
    final clamped = newStage.clamp(1, 15);
    _resetForStage(clamped, targetStatus: MotoRaceStatus.ready);
    notifyListeners();
  }

  void startRace({int? stage}) {
    final targetStage = (stage ?? this.stage).clamp(1, 15);
    _resetForStage(targetStage, targetStatus: MotoRaceStatus.racing);
    speedKmh = 95.0;
    notifyListeners();
  }

  void pause() {
    if (status == MotoRaceStatus.racing) {
      status = MotoRaceStatus.paused;
      isSteeringLeft = false;
      isSteeringRight = false;
      isNitroActive = false;
      isBraking = false;
      notifyListeners();
    }
  }

  void resume() {
    if (status == MotoRaceStatus.paused) {
      status = MotoRaceStatus.racing;
      notifyListeners();
    }
  }

  void setLeft(bool active) {
    if (isSteeringLeft == active) return;
    isSteeringLeft = active;
    notifyListeners();
  }

  void setRight(bool active) {
    if (isSteeringRight == active) return;
    isSteeringRight = active;
    notifyListeners();
  }

  void setNitro(bool active) {
    if (isNitroActive == active) return;
    isNitroActive = active;
    notifyListeners();
  }

  void setBrake(bool active) {
    if (isBraking == active) return;
    isBraking = active;
    notifyListeners();
  }

  /// Applies direct horizontal drag steering in normalized [-2..2] screen space.
  void setSteer(double normalizedDelta) {
    if (status != MotoRaceStatus.racing || normalizedDelta == 0) return;
    playerX = (playerX + normalizedDelta).clamp(-0.95, 0.95);
    _dragLeanHint = (normalizedDelta * 18.0).clamp(-1.0, 1.0);
    leanAngle = (leanAngle + (_dragLeanHint - leanAngle) * 0.45).clamp(-1.0, 1.0);
    notifyListeners();
  }

  void _resetForStage(int targetStage, {required MotoRaceStatus targetStatus}) {
    stage = targetStage;
    status = targetStatus;
    score = 0;
    distanceMeters = 0;
    targetDistanceMeters = (1200 + targetStage * 400).toDouble();
    speedKmh = 0;
    nitro = 0.65;
    playerX = 0.0;
    leanAngle = 0.0;
    roadOffset = 0.0;
    roadCurve = 0.0;
    nearMissCombo = 0;
    nearMissBannerText = null;
    nearMissBannerTimer = 0.0;
    crashShakeTimer = 0.0;
    isSteeringLeft = false;
    isSteeringRight = false;
    isNitroActive = false;
    isBraking = false;
    _elapsedRaceSec = 0.0;
    _dragLeanHint = 0.0;
    _spawnCooldown = 0.25;
    entities.clear();
  }

  /// Advances physics, road curvature, traffic spawning, and collision checks by [rawDt] seconds.
  void tick(double rawDt) {
    if (status != MotoRaceStatus.racing || rawDt <= 0) return;
    final dt = rawDt.clamp(0.0, 0.05);
    final theme = currentTheme;

    _elapsedRaceSec += dt;
    if (nearMissBannerTimer > 0) {
      nearMissBannerTimer = max(0.0, nearMissBannerTimer - dt);
      if (nearMissBannerTimer == 0) {
        nearMissBannerText = null;
      }
    }
    if (crashShakeTimer > 0) {
      crashShakeTimer = max(0.0, crashShakeTimer - dt);
    }

    // 1. Speed & Nitro physics
    final bool boosting = isNitroActive && nitro > 0.02 && !isBraking;
    final double targetSpeed = isBraking
        ? 75.0
        : (boosting ? 320.0 : theme.baseSpeedKmh + (stage - 1) * 4.0);

    if (boosting) {
      nitro = max(0.0, nitro - 0.28 * dt);
      if (nitro <= 0.0) {
        isNitroActive = false;
      }
    } else {
      nitro = min(1.0, nitro + (isBraking ? 0.045 : 0.035) * dt);
    }

    if (speedKmh < targetSpeed) {
      final accelRate = boosting ? 210.0 : 115.0;
      speedKmh = min(targetSpeed, speedKmh + accelRate * dt);
    } else if (speedKmh > targetSpeed) {
      final decelRate = isBraking ? 250.0 : 95.0;
      speedKmh = max(targetSpeed, speedKmh - decelRate * dt);
    }

    // 2. Smooth road curvature & scrolling stripe phase
    roadCurve = (sin(_elapsedRaceSec * 0.62) * 0.65 +
            sin(_elapsedRaceSec * 0.27 + 1.1) * 0.35) *
        theme.curveIntensity;

    final double metersDelta = (speedKmh / 3.6) * dt;
    distanceMeters += metersDelta;
    roadOffset = (roadOffset + metersDelta * 0.055) % 1.0;

    final int scoreGain =
        max(1, (metersDelta * (boosting ? 2.4 : 1.4)).round());
    score += scoreGain;
    if (score > bestScore) {
      bestScore = score;
    }

    // 3. Steering & lean physics
    final double steerInput =
        (isSteeringRight ? 1.0 : 0.0) - (isSteeringLeft ? 1.0 : 0.0);
    if (steerInput != 0) {
      playerX += steerInput * 1.55 * dt;
      _dragLeanHint = 0.0;
    } else {
      _dragLeanHint *= max(0.0, 1.0 - dt * 10.0);
    }

    // Gentle centrifugal pull on sharp bends keeps riding engaging
    playerX -= roadCurve * (speedKmh / 320.0) * 0.16 * dt;
    playerX = playerX.clamp(-0.95, 0.95);

    final double targetLean =
        steerInput != 0 ? steerInput : _dragLeanHint;
    leanAngle += (targetLean - leanAngle) * min(1.0, dt * 11.0);

    // 4. Advance & collide entities
    bool crashedNow = false;
    for (int i = entities.length - 1; i >= 0; i--) {
      final entity = entities[i];
      final double approachRate =
          (speedKmh / 220.0) * (1.0 - entity.speedFactor * 0.42) * 0.56;
      entity.z -= approachRate * dt;

      if (entity.z < -0.15) {
        entities.removeAt(i);
        continue;
      }

      final double dx = (entity.lane - playerX).abs();

      if (entity.kind == TrafficEntityKind.turboOrb) {
        if (entity.z <= 0.16 && entity.z >= 0.0 && dx < 0.26) {
          score += 250;
          if (score > bestScore) bestScore = score;
          nitro = min(1.0, nitro + 0.25);
          nearMissBannerText = 'TURBO ORB +250';
          nearMissBannerTimer = 1.1;
          onHapticEvent?.call('turbo');
          entities.removeAt(i);
        }
        continue;
      }

      // Collision hitbox with vehicles
      if (entity.z >= 0.04 && entity.z <= 0.14 && dx < 0.22) {
        crashedNow = true;
        break;
      }

      // Near-miss combo detection
      if (!entity.nearMissed &&
          entity.z < 0.14 &&
          entity.z >= 0.01 &&
          dx >= 0.23 &&
          dx <= 0.52 &&
          speedKmh > 130) {
        entity.nearMissed = true;
        nearMissCombo++;
        final int bonus = 150 * nearMissCombo;
        score += bonus;
        if (score > bestScore) bestScore = score;
        nitro = min(1.0, nitro + 0.12);
        nearMissBannerText = 'NEAR MISS x$nearMissCombo +$bonus';
        nearMissBannerTimer = 1.25;
        onHapticEvent?.call('near_miss');
      }
    }

    if (crashedNow) {
      status = MotoRaceStatus.crashed;
      crashShakeTimer = 0.45;
      isSteeringLeft = false;
      isSteeringRight = false;
      isNitroActive = false;
      isBraking = false;
      if (score > bestScore) {
        bestScore = score;
      }
      onHapticEvent?.call('crash');
      notifyListeners();
      return;
    }

    // 5. Fair traffic spawning
    _spawnCooldown -= dt * (speedKmh / 210.0) * theme.trafficDensity;
    if (_spawnCooldown <= 0) {
      _trySpawnWave();
      _spawnCooldown = 0.62 + _rng.nextDouble() * 0.45;
    }

    // 6. Stage completion check
    if (distanceMeters >= targetDistanceMeters) {
      distanceMeters = targetDistanceMeters;
      status = MotoRaceStatus.stageCleared;
      isSteeringLeft = false;
      isSteeringRight = false;
      isNitroActive = false;
      isBraking = false;
      if (score > bestScore) {
        bestScore = score;
      }
      onHapticEvent?.call('clear');
    }

    notifyListeners();
  }

  void _trySpawnWave() {
    // Ensure vertical spacing near the horizon so walls cannot form
    double highestZ = 0.0;
    for (final e in entities) {
      if (e.z > highestZ) highestZ = e.z;
    }
    if (highestZ > 0.78) return;

    final int laneIdx = _rng.nextInt(_laneCenters.length);
    final bool spawnOrb = _rng.nextDouble() < 0.18;

    if (spawnOrb) {
      entities.add(
        TrafficEntity(
          lane: _laneCenters[laneIdx],
          z: 1.0,
          speedFactor: 0.25,
          kind: TrafficEntityKind.turboOrb,
          color: const Color(0xFFFFD60A),
        ),
      );
      return;
    }

    final kind = _rng.nextDouble() < 0.30
        ? TrafficEntityKind.cyberTruck
        : TrafficEntityKind.car;
    final color = _trafficColors[_rng.nextInt(_trafficColors.length)];
    entities.add(
      TrafficEntity(
        lane: _laneCenters[laneIdx],
        z: 1.0,
        speedFactor: 0.38 + _rng.nextDouble() * 0.28,
        kind: kind,
        color: color,
      ),
    );

    // Optionally spawn a second car on a non-adjacent lane, always leaving at least 2 lanes clear
    if (_rng.nextDouble() < 0.38) {
      final candidates = [0, 1, 2, 3].where((i) => i != laneIdx).toList();
      final secondIdx = candidates[_rng.nextInt(candidates.length)];
      entities.add(
        TrafficEntity(
          lane: _laneCenters[secondIdx],
          z: 0.96,
          speedFactor: 0.40 + _rng.nextDouble() * 0.25,
          kind: TrafficEntityKind.car,
          color: _trafficColors[_rng.nextInt(_trafficColors.length)],
        ),
      );
    }
  }
}
