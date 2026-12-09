import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secretplay/authentication/screens/password_auth_screen.dart';
import 'package:secretplay/authentication/screens/private_access_screen.dart';
import 'package:secretplay/game/moto/moto_race_engine.dart';
import 'package:secretplay/game/screens/game_home_screen.dart';

void main() {
  group('MotoRaceEngine', () {
    test('starts race, advances speed/distance/score on tick, and clamps steering', () {
      final engine = MotoRaceEngine(rng: Random(42));
      expect(engine.status, MotoRaceStatus.ready);
      expect(engine.score, 0);

      engine.startRace(stage: 1);
      expect(engine.status, MotoRaceStatus.racing);
      final initialSpeed = engine.speedKmh;

      // Advance simulation by 1 second in 50ms steps
      for (int i = 0; i < 20; i++) {
        engine.tick(0.05);
      }

      expect(engine.speedKmh, greaterThan(initialSpeed));
      expect(engine.distanceMeters, greaterThan(0));
      expect(engine.score, greaterThan(0));

      // Hard left steering clamps cleanly at -0.95
      engine.setLeft(true);
      for (int i = 0; i < 40; i++) {
        engine.tick(0.05);
      }
      expect(engine.playerX, inInclusiveRange(-0.95, 0.95));
      expect(engine.playerX, closeTo(-0.95, 0.05));
      engine.setLeft(false);

      // Hard right steering clamps cleanly at +0.95
      engine.setRight(true);
      for (int i = 0; i < 60; i++) {
        engine.tick(0.05);
      }
      expect(engine.playerX, inInclusiveRange(-0.95, 0.95));
      expect(engine.playerX, closeTo(0.95, 0.05));
    });

    test('nitro boosts speed past cruise speed and drains nitro reserve', () {
      final engine = MotoRaceEngine(rng: Random(7));
      engine.startRace(stage: 1);
      engine.entities.clear();
      final startingNitro = engine.nitro;

      engine.setNitro(true);
      for (int i = 0; i < 30; i++) {
        engine.entities.clear(); // keep lane clear during nitro test
        engine.tick(0.05);
      }

      expect(engine.speedKmh, greaterThan(230.0));
      expect(engine.nitro, lessThan(startingNitro));
    });

    test('near-miss awards combo bonus & banner, collision triggers crash & preserves bestScore', () {
      final engine = MotoRaceEngine(rng: Random(99));
      engine.startRace(stage: 1);
      engine.entities.clear();
      engine.speedKmh = 200.0;
      engine.playerX = 0.0;

      // Place a car just inside the near-miss lateral band (dx = 0.32)
      engine.entities.add(
        TrafficEntity(
          lane: 0.32,
          z: 0.12,
          speedFactor: 0.5,
          kind: TrafficEntityKind.car,
          color: const Color(0xFF00E5FF),
        ),
      );
      final scoreBeforeNearMiss = engine.score;
      engine.tick(0.02);

      expect(engine.nearMissCombo, 1);
      expect(engine.score, greaterThanOrEqualTo(scoreBeforeNearMiss + 150));
      expect(engine.nearMissBannerText, contains('NEAR MISS'));

      // Now place a car directly in front of player to trigger crash
      engine.entities.clear();
      engine.entities.add(
        TrafficEntity(
          lane: engine.playerX,
          z: 0.10,
          speedFactor: 0.5,
          kind: TrafficEntityKind.cyberTruck,
          color: const Color(0xFFFF2A85),
        ),
      );
      engine.tick(0.02);

      expect(engine.status, MotoRaceStatus.crashed);
      expect(engine.crashShakeTimer, greaterThan(0));
      final recordedBest = engine.bestScore;
      expect(recordedBest, greaterThan(0));

      // Restarting preserves bestScore
      engine.startRace(stage: 1);
      expect(engine.status, MotoRaceStatus.racing);
      expect(engine.score, 0);
      expect(engine.bestScore, recordedBest);
    });

    test('reaching target distance clears stage and pause/resume toggles cleanly', () {
      final engine = MotoRaceEngine(rng: Random(12));
      engine.startRace(stage: 1);

      engine.pause();
      expect(engine.status, MotoRaceStatus.paused);
      final pausedDist = engine.distanceMeters;
      engine.tick(0.05);
      expect(engine.distanceMeters, pausedDist);

      engine.resume();
      expect(engine.status, MotoRaceStatus.racing);

      engine.entities.clear();
      engine.distanceMeters = engine.targetDistanceMeters - 1.0;
      engine.speedKmh = 220.0;
      engine.tick(0.05);

      expect(engine.status, MotoRaceStatus.stageCleared);
      expect(engine.distanceMeters, engine.targetDistanceMeters);
    });
  });

  group('GameHomeScreen Widget', () {
    testWidgets('renders cyber moto dashboard on 390x844 without overflow and unlocks stealth gateway on 3 PRO taps',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: GameHomeScreen(),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('FARHA'), findsOneWidget);
      expect(find.text('KM/H'), findsOneWidget);
      expect(find.text('PRO'), findsOneWidget);
      expect(find.text('START RACE'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 3 rapid taps on PRO badge opens PrivateAccessScreen
      final proFinder = find.text('PRO');
      await tester.tap(proFinder);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(proFinder);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tap(proFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final navigatedToGateway =
          find.byType(PrivateAccessScreen).evaluate().isNotEmpty ||
              find.byType(PasswordAuthScreen).evaluate().isNotEmpty;
      expect(navigatedToGateway, isTrue);
    });
  });
}
