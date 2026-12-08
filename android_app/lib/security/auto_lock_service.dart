import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

typedef LockCallback = void Function(String reason);

class AutoLockService with WidgetsBindingObserver {
  static const MethodChannel _securityChannel = MethodChannel('com.secretplay.app/security');

  static final AutoLockService _instance = AutoLockService._internal();
  factory AutoLockService() => _instance;

  AutoLockService._internal() {
    _initPlatformListener();
  }

  bool _isLocked = true;
  bool get isLocked => _isLocked;

  /// True when unlocked via the secondary Duress / Decoy PIN (shows harmless decoy contacts & empty vault)
  bool _isDecoyMode = false;
  bool get isDecoyMode => _isDecoyMode;

  /// Shake-to-Lock / Panic Escape toggle (enabled by default)
  bool _shakeToLockEnabled = true;
  bool get shakeToLockEnabled => _shakeToLockEnabled;
  void setShakeToLockEnabled(bool value) {
    _shakeToLockEnabled = value;
  }

  bool _isAuthenticatingBiometrics = false;
  void setAuthenticatingBiometrics(bool value) {
    _isAuthenticatingBiometrics = value;
  }

  /// Temporary suspension while user opens QR camera, photo picker, or system dialogs.
  /// Auto-expires after 20 seconds so it can NEVER remain stuck true.
  bool _isTransientOverlayActive = false;
  Timer? _transientSafetyTimer;
  void setTransientOverlayActive(bool value) {
    _transientSafetyTimer?.cancel();
    _isTransientOverlayActive = value;
    if (value) {
      _transientSafetyTimer = Timer(const Duration(seconds: 20), () {
        _isTransientOverlayActive = false;
      });
    }
  }

  /// Strict auto-lock on ANY app exit / backgrounding is ALWAYS ON by default!
  /// Native StealthStandbyService runs independently in Kotlin so lock-screen holograms
  /// and disguised alerts continue working 24/7 while Flutter is safely locked on GameHomeScreen.
  bool _strictBackgroundAutoLock = true;
  bool get strictBackgroundAutoLock => _strictBackgroundAutoLock;
  void setStrictBackgroundAutoLock(bool value) {
    _strictBackgroundAutoLock = value;
    syncExcludeFromRecents(value);
  }

  /// Subtle covert signal flag when a background event arrived while locked
  final ValueNotifier<bool> hasCovertUnreadSignal = ValueNotifier<bool>(false);
  void markCovertUnreadSignal(bool value) {
    hasCovertUnreadSignal.value = value;
  }

  final List<LockCallback> _lockListeners = [];
  final StreamController<int> _updateProgressController = StreamController<int>.broadcast();
  Stream<int> get onUpdateProgress => _updateProgressController.stream;

  void addLockListener(LockCallback callback) {
    _lockListeners.add(callback);
  }

  void removeLockListener(LockCallback callback) {
    _lockListeners.remove(callback);
  }

  void startObserving() {
    WidgetsBinding.instance.addObserver(this);
  }

  void stopObserving() {
    WidgetsBinding.instance.removeObserver(this);
  }

  void _initPlatformListener() {
    try {
      _securityChannel.setMethodCallHandler((call) async {
        if (call.method == 'onForceGameLock') {
          // Unconditional lock triggered when opening from any notification or Recents
          _isAuthenticatingBiometrics = false;
          _isTransientOverlayActive = false;
          triggerLock('force_game_lock_intent', forceNotify: true);
        } else if (call.method == 'onAppBackgrounded') {
          if (!_isAuthenticatingBiometrics && !_isTransientOverlayActive) {
            triggerLock('platform_background_exit', forceNotify: true);
          }
        } else if (call.method == 'onShakeDetected') {
          if (_shakeToLockEnabled) {
            triggerLock('shake_to_lock_panic', forceNotify: true);
          }
        } else if (call.method == 'onUpdateProgress') {
          final pct = call.arguments as int? ?? 0;
          _updateProgressController.add(pct);
        }
      });
    } catch (_) {
      // Ignore in non-platform unit tests
    }
  }

  Future<void> syncExcludeFromRecents(bool exclude) async {
    if (kIsWeb) return;
    try {
      await _securityChannel.invokeMethod('setExcludeFromRecents', {
        'exclude': exclude,
      });
    } catch (_) {}
  }

  Future<void> wakeScreenForFlashMessage({
    required String title,
    required String subtitle,
  }) async {
    if (kIsWeb) return;
    try {
      await _securityChannel.invokeMethod('wakeAndShowFlashAlert', {
        'title': title,
        'subtitle': subtitle,
      });
    } catch (_) {}
  }

  Future<void> setStandbyServiceEnabled(bool enabled) async {
    if (kIsWeb) return;
    try {
      await _securityChannel.invokeMethod(
        enabled ? 'startStandbyService' : 'stopStandbyService',
      );
    } catch (_) {}
  }

  /// Sends a 100% disguised innocent game notification + secret signature vibration pattern
  Future<void> triggerStealthOnlinePing({
    String title = '🎮 FARHA',
    String body = 'جایزه روزانه شما آماده است! 💎',
  }) async {
    if (kIsWeb) {
      HapticFeedback.heavyImpact();
      return;
    }
    try {
      await _securityChannel.invokeMethod('triggerStealthOnlinePing', {
        'title': title,
        'body': body,
      });
    } catch (_) {}
  }

  /// Plays a double-thump heartbeat vibration pattern on Android (or haptic pulse on Web)
  Future<void> triggerHeartbeatVibration() async {
    if (kIsWeb) {
      HapticFeedback.mediumImpact();
      return;
    }
    try {
      await _securityChannel.invokeMethod('triggerHeartbeatVibration');
    } catch (_) {}
  }

  /// Plays a gentle futuristic chime for Ghost Touch events if device isn't silent.
  Future<void> playGhostTouchChime({String style = 'default'}) async {
    if (kIsWeb) {
      try {
        await SystemSound.play(SystemSoundType.click);
      } catch (_) {}
      return;
    }
    try {
      await _securityChannel.invokeMethod('playGhostTouchChime', {
        'style': style,
      });
    } catch (_) {}
  }

  /// Configures & starts the native 24/7 background OkHttp WebSocket engine (StealthStandbyService)
  Future<void> configureNativeStandbyEngine({
    required String deviceId,
    String wsBase = 'wss://secretplay-relay.jhadi1668.workers.dev',
  }) async {
    if (kIsWeb || deviceId.isEmpty) return;
    try {
      await _securityChannel.invokeMethod('configureStandbyEngine', {
        'deviceId': deviceId,
        'wsBase': wsBase,
      });
    } catch (_) {}
  }

  Future<Map<String, bool>> checkOverlayAndBatteryStatus() async {
    if (kIsWeb) {
      return const {
        'canDrawOverlays': true,
        'ignoringBatteryOptimizations': true,
        'hasUsageAccess': true,
        'canUseFullScreenIntent': true,
      };
    }
    try {
      final res = await _securityChannel.invokeMapMethod<String, dynamic>(
        'checkSmartDisplayPermissions',
      );
      return {
        'canDrawOverlays': res?['canDrawOverlays'] == true,
        'ignoringBatteryOptimizations': res?['ignoringBatteryOptimizations'] == true,
        'hasUsageAccess': res?['hasUsageAccess'] == true,
        'canUseFullScreenIntent': res?['canUseFullScreenIntent'] != false,
      };
    } catch (_) {
      return const {
        'canDrawOverlays': false,
        'ignoringBatteryOptimizations': false,
        'hasUsageAccess': false,
        'canUseFullScreenIntent': true,
      };
    }
  }

  Future<List<Map<String, String>>> getInstalledApps() async {
    if (kIsWeb) return const [];
    try {
      final raw = await _securityChannel.invokeListMethod<dynamic>('getInstalledApps');
      if (raw == null) return const [];
      return raw
          .whereType<Map>()
          .map((m) => {
                'packageName': (m['packageName'] ?? '').toString(),
                'appName': (m['appName'] ?? '').toString(),
              })
          .where((m) => m['packageName']!.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> requestUsageAccessPermission() async {
    if (kIsWeb) return;
    setTransientOverlayActive(true);
    try {
      await _securityChannel.invokeMethod('requestUsageAccessPermission');
    } catch (_) {}
  }

  Future<void> requestFullScreenIntentPermission() async {
    if (kIsWeb) return;
    setTransientOverlayActive(true);
    try {
      await _securityChannel.invokeMethod('requestFullScreenIntentPermission');
    } catch (_) {}
  }

  Future<void> requestOverlayPermission() async {
    if (kIsWeb) return;
    setTransientOverlayActive(true);
    try {
      await _securityChannel.invokeMethod('requestOverlayPermission');
    } catch (_) {}
  }

  Future<void> requestIgnoreBatteryOptimizations() async {
    if (kIsWeb) return;
    setTransientOverlayActive(true);
    try {
      await _securityChannel.invokeMethod('requestIgnoreBatteryOptimizations');
    } catch (_) {}
  }

  Future<bool> testOverlayHeartbeat() async {
    if (kIsWeb) {
      HapticFeedback.mediumImpact();
      return true;
    }
    try {
      final ok = await _securityChannel.invokeMethod<bool>('testOverlayHeartbeat');
      return ok == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> syncGhostTouchNativePrefs(Map<String, dynamic> prefs) async {
    if (kIsWeb) return;
    try {
      await _securityChannel.invokeMethod('syncGhostTouchPrefs', prefs);
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    if (kIsWeb || _isAuthenticatingBiometrics || _isTransientOverlayActive) {
      return;
    }

    // Never lock on 'inactive' (triggered by keyboard language selector, notification shade, or permission popups)
    if (state == AppLifecycleState.inactive) {
      return;
    }

    // Immediately lock back to Cyber Circuit game whenever the app leaves the foreground!
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      triggerLock('lifecycle_${state.name}', forceNotify: true);
    }
  }

  void unlock({bool decoyMode = false}) {
    _isLocked = false;
    _isDecoyMode = decoyMode;
    hasCovertUnreadSignal.value = false;
  }

  void triggerLock(String reason, {bool forceNotify = false}) {
    final wasAlreadyLocked = _isLocked;
    _isLocked = true;
    _isDecoyMode = false;
    if (wasAlreadyLocked && !forceNotify) return;
    debugPrint('[AutoLock] Triggering immediate lock! Reason: $reason');

    for (final listener in List.of(_lockListeners)) {
      try {
        listener(reason);
      } catch (e) {
        debugPrint('[AutoLock] Error in lock listener: $e');
      }
    }
  }
}
