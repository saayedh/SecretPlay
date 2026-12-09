import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:permission_handler/permission_handler.dart';
import '../../core/app_localizations.dart';
import '../../core/relay_directory_service.dart';
import '../../core/theme.dart';
import '../../contacts/contact_model.dart';
import '../../security/auto_lock_service.dart';
import '../../security/keystore_service.dart';
import '../../cryptography/crypto_service.dart';
import '../../networking/websocket_client.dart';
import '../chat_message.dart';
import '../chat_session.dart';
import '../../ghost_touch/cards/holographic_card_designer.dart';
import '../../ghost_touch/cards/holographic_card_renderer.dart';
import '../../ghost_touch/drawing/ultimate_drawing_studio.dart';
import '../../ghost_touch/ghost_touch_theme.dart';
import '../../ghost_touch/models/hologram_models.dart';
import '../../ghost_touch/presence/presence_beacon_studio.dart';
import '../../ghost_touch/stickers/ghost_sticker_catalog.dart';
import '../../ghost_touch/stickers/ghost_sticker_painter.dart';
import '../../ghost_touch/stickers/ghost_sticker_studio.dart';
import '../widgets/cyber_sticker_sheet.dart';
import '../widgets/encrypted_photo_studio_dialog.dart';
import '../widgets/flash_hologram_overlay.dart';
import '../widgets/walkie_talkie_voice_dialog.dart';
import '../../authentication/screens/device_verification_screen.dart';
import '../../voice/screens/voice_call_screen.dart';
import '../../networking/screens/connection_status_screen.dart';
import '../../networking/screens/network_mode_screen.dart';
import '../../security/screens/security_settings_screen.dart';
import '../../game/screens/game_home_screen.dart';

// Riverpod Providers
final keystoreProvider = Provider<KeystoreService>((ref) => KeystoreService());
final cryptoServiceProvider = Provider<CryptoService>((ref) => CryptoService());
final wsClientProvider = Provider<SecretPlayWebSocketClient>((ref) => SecretPlayWebSocketClient());
final autoLockProvider = Provider<AutoLockService>((ref) => AutoLockService());

final chatSessionProvider =
    StateNotifierProvider<ChatSessionNotifier, List<EphemeralChatMessage>>((ref) {
  return ChatSessionNotifier(
    cryptoService: ref.watch(cryptoServiceProvider),
    wsClient: ref.watch(wsClientProvider),
    autoLockService: ref.watch(autoLockProvider),
    keystore: ref.watch(keystoreProvider),
  );
});

class PrivateChatScreen extends ConsumerStatefulWidget {
  final SecretContact? activeContact;

  const PrivateChatScreen({super.key, this.activeContact});

  @override
  ConsumerState<PrivateChatScreen> createState() => _PrivateChatScreenState();

  /// True while PrivateChatScreen is mounted in foreground so app-level Inbox avoids duplicate overlays.
  static bool isChatScreenActive = false;
}

class _PrivateChatScreenState extends ConsumerState<PrivateChatScreen> {
  final TextEditingController _textController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode(debugLabel: 'chat_main_input');
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<bool> _hasTextNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _peerTypingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<int> _liveRttNotifier = ValueNotifier<int>(0);
  ConnectionStatus _connectionStatus = ConnectionStatus.disconnected;
  String _activeToken = '';
  String? _myDeviceId;
  String? _peerDeviceId;
  String? _peerPublicKey;
  SimpleKeyPair? _myKeyPair;
  bool _sendNextTextAsFlash = false;
  bool _showAttachDock = false;
  int? _burnTimerSeconds;
  EphemeralChatMessage? _activeFlashHologram;
  Timer? _uiCountdownTick;
  final Set<String> _playingVoiceIds = {};
  final Map<String, Uint8List> _decodedMediaCache = {};
  Timer? _peerTypingResetTimer;
  Timer? _myTypingThrottleTimer;
  bool _sentTypingStart = false;

  StreamSubscription? _statusSub;
  StreamSubscription? _signalSub;
  StreamSubscription? _peerIdSub;
  StreamSubscription? _flashSub;
  StreamSubscription? _updateSub;
  StreamSubscription<int>? _rttSub;
  bool _showJumpToBottom = false;
  int _unreadWhileScrolledUp = 0;
  EphemeralChatMessage? _replyingToMessage;
  EphemeralChatMessage? _editingMessage;
  EphemeralChatMessage? _pinnedMessage;
  bool _isSearching = false;
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();
  bool _isPrivacyBlurActive = false;
  final Set<String> _temporarilyRevealedIds = {};
  bool _isShowingIncomingCall = false;
  bool _showHeartbeatWave = false;
  GhostReactionMeta _activeReactionMeta = GhostReactionMeta.megaHeart;
  Timer? _heartbeatWaveTimer;

  @override
  void initState() {
    super.initState();
    PrivateChatScreen.isChatScreenActive = true;
    _connectionStatus = ref.read(wsClientProvider).status;
    _liveRttNotifier.value = ref.read(wsClientProvider).lastRttMs;
    _textController.addListener(_syncHasTextState);
    _rttSub = ref.read(wsClientProvider).onRttChange.listen((ms) {
      if (mounted && _liveRttNotifier.value != ms) {
        _liveRttNotifier.value = ms;
      }
    });
    _scrollController.addListener(() {
      if (!_scrollController.hasClients) return;
      final distFromBottom = _scrollController.position.pixels;
      final shouldShow = distFromBottom > 180;
      if (shouldShow != _showJumpToBottom && mounted) {
        setState(() {
          _showJumpToBottom = shouldShow;
          if (!shouldShow) _unreadWhileScrolledUp = 0;
        });
      }
    });
    AutoLockService().addLockListener(_onAutoLock);
    AutoLockService().setStandbyServiceEnabled(true);
    GhostTouchPreferencesService.instance.load();
    _uiCountdownTick = Timer.periodic(const Duration(seconds: 1), (_) {
      final messages = ref.read(chatSessionProvider);
      if (mounted && messages.any((m) => m.expiresAtMs != null)) {
        setState(() {});
      }
    });
    _setupConnection();
  }

  @override
  void dispose() {
    PrivateChatScreen.isChatScreenActive = false;
    AutoLockService().removeLockListener(_onAutoLock);
    _uiCountdownTick?.cancel();
    _peerTypingResetTimer?.cancel();
    _myTypingThrottleTimer?.cancel();
    _heartbeatWaveTimer?.cancel();
    _statusSub?.cancel();
    _signalSub?.cancel();
    _peerIdSub?.cancel();
    _flashSub?.cancel();
    _updateSub?.cancel();
    _rttSub?.cancel();
    _textController.removeListener(_syncHasTextState);
    _textController.clear();
    _textController.dispose();
    _searchController.dispose();
    _inputFocusNode.dispose();
    _hasTextNotifier.dispose();
    _peerTypingNotifier.dispose();
    _liveRttNotifier.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _syncHasTextState() {
    final nonEmpty = _textController.text.trim().isNotEmpty;
    if (_hasTextNotifier.value != nonEmpty) {
      _hasTextNotifier.value = nonEmpty;
    }
  }

  void _onAutoLock(String reason) {
    _textController.clear();
    if (mounted) {
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const GameHomeScreen()),
        (route) => false,
      );
    }
  }

  Future<void> _ensureNotificationPermissionNonBlocking() async {
    if (kIsWeb) return;
    try {
      final granted = await Permission.notification.isGranted;
      if (!granted) {
        AutoLockService().setTransientOverlayActive(true);
        try {
          await Permission.notification.request();
        } finally {
          AutoLockService().setTransientOverlayActive(false);
        }
      }
    } catch (_) {}
  }

  Future<void> _setupConnection() async {
    unawaited(_ensureNotificationPermissionNonBlocking());
    final keystore = ref.read(keystoreProvider);
    final wsClient = ref.read(wsClientProvider);
    final crypto = ref.read(cryptoServiceProvider);
    final sessionNotifier = ref.read(chatSessionProvider.notifier);

    // Subscribe to live WebSocket & flash streams immediately (frame 0) before any async I/O
    _bindLiveStreams(wsClient, sessionNotifier, keystore);

    // Parallelize all keystore reads into a single round-trip for instant chat open!
    final initialReads = await Future.wait<String?>([
      keystore.getOrCreateDeviceId(),
      keystore.getIdentityPrivateKey(),
      keystore.getIdentityPublicKey(),
      keystore.getMySecretNumber(),
      keystore.getPairToken(),
      keystore.getPeerDeviceId(),
      keystore.getPeerPublicKey(),
    ]);
    if (!mounted) return;

    final deviceId = initialReads[0]!;
    var myPriv = initialReads[1];
    var myPub = initialReads[2];
    var myNumber = initialReads[3];
    final storedToken = initialReads[4];
    final storedPeerId = initialReads[5];
    final storedPeerPub = initialReads[6];

    if (myPriv == null || myPub == null) {
      final generated = await crypto.generateIdentityKeyPair();
      myPriv = await crypto.exportPrivateKey(generated);
      myPub = await crypto.exportPublicKey(generated);
      await keystore.saveIdentityKeyPair(
        privateKeyBase64: myPriv,
        publicKeyBase64: myPub,
      );
    }

    final keyPair = await crypto.reconstructIdentityKeyPair(myPriv);
    _myDeviceId = deviceId;
    _myKeyPair = keyPair;

    if (myNumber == null || myNumber.isEmpty) {
      myNumber = SecretContact.deriveMySecretNumber('$deviceId:$myPub');
      unawaited(keystore.saveMySecretNumber(myNumber));
    }
    unawaited(RelayDirectoryService.registerIdentity(
      deviceId: deviceId,
      secretNumber: myNumber,
      publicKeyBase64: myPub,
    ));

    final savedToken = widget.activeContact?.roomToken ?? storedToken ?? '';
    if (savedToken.isNotEmpty) {
      unawaited(keystore.savePairToken(savedToken));
      ref.read(networkConfigProvider.notifier).setPairToken(savedToken);
    }
    if (mounted && _activeToken != savedToken) {
      setState(() => _activeToken = savedToken);
    }

    String? peerId =
        widget.activeContact != null ? widget.activeContact!.peerDeviceId : storedPeerId;
    String? peerPub =
        widget.activeContact != null ? widget.activeContact!.peerPublicKey : storedPeerPub;

    if ((peerPub == null || peerPub.isEmpty) &&
        wsClient.lastPeerDeviceId != null &&
        wsClient.lastPeerPublicKey != null) {
      peerId = wsClient.lastPeerDeviceId;
      peerPub = wsClient.lastPeerPublicKey;
    }

    if ((peerPub == null || peerPub.isEmpty) && widget.activeContact != null) {
      final lookedUp = await RelayDirectoryService.lookupBySecretNumber(
        widget.activeContact!.contactId,
      );
      if (lookedUp != null) {
        peerId = lookedUp['deviceId'];
        peerPub = lookedUp['publicKey'];
      }
    }
    _peerDeviceId = peerId;
    _peerPublicKey = peerPub;

    await sessionNotifier.switchRoom(savedToken);
    if (peerId != null && peerPub != null && peerPub.isNotEmpty) {
      sessionNotifier.initializeSession(
        myDeviceId: deviceId,
        peerDeviceId: peerId,
        peerPublicKeyBase64: peerPub,
        myIdentityKeyPair: keyPair,
      );
    }

    final netConfig = ref.read(networkConfigProvider);
    await wsClient.connect(
      config: netConfig,
      deviceId: deviceId,
      pairToken: savedToken,
      publicKey: myPub,
      signChallenge: (nonce, ts) async {
        return await crypto.signAuthChallenge(
          identityKeyPair: keyPair,
          deviceId: deviceId,
          nonce: nonce,
          timestamp: ts,
        );
      },
    );
  }

  void _bindLiveStreams(
    SecretPlayWebSocketClient wsClient,
    ChatSessionNotifier sessionNotifier,
    KeystoreService keystore,
  ) {
    _updateSub?.cancel();
    _updateSub = wsClient.onAppUpdate.listen((updatePayload) {
      if (mounted) {
        final isFa = ref.read(appLocaleProvider) == AppLang.fa;
        RelayDirectoryService.showUpdateDialogFromPush(
          context,
          updatePayload,
          isFa: isFa,
        );
      }
    });

    _flashSub?.cancel();
    _flashSub = sessionNotifier.onFlashMessage.listen((flashMsg) {
      if (mounted) {
        HapticFeedback.heavyImpact();
        setState(() => _activeFlashHologram = flashMsg);
      }
    });

    _peerIdSub?.cancel();
    _peerIdSub = wsClient.onPeerIdentity.listen((peerInfo) async {
      final pId = peerInfo['peerDeviceId'];
      final pKey = peerInfo['peerPublicKey'];
      if (pId != null && pKey != null && _myDeviceId != null && _myKeyPair != null) {
        _peerDeviceId = pId;
        _peerPublicKey = pKey;
        await keystore.savePairedPeer(
          peerDeviceId: pId,
          peerPublicKeyBase64: pKey,
        );
        final rawList = await keystore.getContactsJson();
        if (rawList != null && rawList.isNotEmpty) {
          try {
            final decoded = (jsonDecode(rawList) as List<dynamic>)
                .map((e) => SecretContact.fromJson(e as Map<String, dynamic>))
                .toList();
            bool updated = false;
            for (int i = 0; i < decoded.length; i++) {
              if (decoded[i].roomToken == _activeToken ||
                  decoded[i].contactId == widget.activeContact?.contactId) {
                decoded[i] = decoded[i].copyWith(
                  peerDeviceId: pId,
                  peerPublicKey: pKey,
                  lastActiveAt: DateTime.now().millisecondsSinceEpoch,
                );
                updated = true;
              }
            }
            if (updated) {
              await keystore.saveContactsJson(
                jsonEncode(decoded.map((c) => c.toJson()).toList()),
              );
            }
          } catch (_) {}
        }

        ref.read(chatSessionProvider.notifier).initializeSession(
              myDeviceId: _myDeviceId!,
              peerDeviceId: pId,
              peerPublicKeyBase64: pKey,
              myIdentityKeyPair: _myKeyPair!,
            );
      }
    });

    _statusSub?.cancel();
    _statusSub = wsClient.onStatusChange.listen((status) {
      if (mounted) {
        setState(() => _connectionStatus = status);
      }
    });

    _signalSub?.cancel();
    _signalSub = wsClient.onSignal.listen((payload) {
      if (!mounted) return;
      final signalType = payload['signalType'] as String?;
      final senderId = payload['senderDeviceId'] as String?;
      if (senderId != null && senderId.isNotEmpty) {
        _peerDeviceId = senderId;
      }

      if (signalType == 'typing_start') {
        _peerTypingResetTimer?.cancel();
        if (!_peerTypingNotifier.value) {
          _peerTypingNotifier.value = true;
        }
        _peerTypingResetTimer = Timer(const Duration(seconds: 4), () {
          if (mounted && _peerTypingNotifier.value) {
            _peerTypingNotifier.value = false;
          }
        });
        return;
      } else if (signalType == 'typing_stop') {
        _peerTypingResetTimer?.cancel();
        if (_peerTypingNotifier.value) {
          _peerTypingNotifier.value = false;
        }
        return;
      } else if (signalType == 'msg_react') {
        final targetId = payload['msgId'] as String?;
        final emoji = payload['emoji'] as String?;
        if (targetId != null &&
            targetId.isNotEmpty &&
            emoji != null &&
            emoji.isNotEmpty) {
          sessionNotifier.toggleReaction(targetId, emoji, actor: 'peer');
        }
        return;
      } else if (signalType == 'msg_delete') {
        final targetId = payload['msgId'] as String?;
        if (targetId != null && targetId.isNotEmpty) {
          sessionNotifier.removeMessageById(targetId);
          if (mounted &&
              (_pinnedMessage?.id == targetId ||
                  _replyingToMessage?.id == targetId ||
                  _editingMessage?.id == targetId)) {
            setState(() {
              if (_pinnedMessage?.id == targetId) _pinnedMessage = null;
              if (_replyingToMessage?.id == targetId) _replyingToMessage = null;
              if (_editingMessage?.id == targetId) _editingMessage = null;
            });
          }
        }
        return;
      } else if (signalType == 'stealth_ping') {
        AutoLockService().triggerStealthOnlinePing();
        if (mounted) {
          final s = S(ref.read(appLocaleProvider));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                s.tr(
                  '🤫 پینگ مخفی: مخاطب آنلاین شد و منتظر شماست!',
                  '🤫 Stealth ping: Partner is online!',
                ),
              ),
              behavior: SnackBarBehavior.floating,
            ),
          );
        }
        return;
      } else if (signalType == 'heartbeat_pulse') {
        final prefs = GhostTouchPreferencesService.instance.current;
        if (prefs.vibrateEnabled) {
          AutoLockService().triggerHeartbeatVibration();
        }
        if (prefs.soundEnabled) {
          unawaited(AutoLockService().playGhostTouchChime(style: 'mega_heart'));
        }
        _heartbeatWaveTimer?.cancel();
        if (mounted) {
          setState(() {
            _activeReactionMeta = GhostReactionMeta.megaHeart;
            _showHeartbeatWave = true;
          });
        }
        _heartbeatWaveTimer = Timer(const Duration(milliseconds: 2200), () {
          if (mounted) setState(() => _showHeartbeatWave = false);
        });
        return;
      } else if (signalType == 'ghost_reaction') {
        final prefs = GhostTouchPreferencesService.instance.current;
        final rType = payload['reactionType'] as String?;
        final meta = GhostReactionMeta.of(rType);
        if (prefs.vibrateEnabled) {
          AutoLockService().triggerHeartbeatVibration();
        }
        if (prefs.soundEnabled) {
          unawaited(AutoLockService().playGhostTouchChime(style: meta.key));
        }
        _heartbeatWaveTimer?.cancel();
        if (mounted) {
          setState(() {
            _activeReactionMeta = meta;
            _showHeartbeatWave = true;
          });
        }
        _heartbeatWaveTimer = Timer(const Duration(milliseconds: 2200), () {
          if (mounted) setState(() => _showHeartbeatWave = false);
        });
        return;
      }

      if (signalType == 'call_request' && !_isShowingIncomingCall) {
        _isShowingIncomingCall = true;
        bool incomingVideo = payload['isVideo'] == true;
        if (!incomingVideo) {
          final rawEnc = payload['encryptedPayload'] as String? ?? '';
          if (rawEnc.isNotEmpty) {
            try {
              final decoded = utf8.decode(base64Decode(rawEnc));
              if (decoded.contains('"video":true')) {
                incomingVideo = true;
              }
            } catch (_) {}
          }
        }
        Navigator.of(context)
            .push(
              MaterialPageRoute(
                builder: (_) => VoiceCallScreen(
                  isIncoming: true,
                  isVideoCall: incomingVideo,
                  initialPeerDeviceId: senderId ?? _peerDeviceId,
                  peerPublicKeyBase64: _peerPublicKey,
                  peerDisplayName: widget.activeContact?.alias,
                ),
              ),
            )
            .whenComplete(() {
          _isShowingIncomingCall = false;
        });
      }
    });
  }

  void _scrollToBottom() {
    if (_unreadWhileScrolledUp != 0 && mounted) {
      setState(() => _unreadWhileScrolledUp = 0);
    }
    Future.delayed(const Duration(milliseconds: 60), () {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _onTextChanged(String val) {
    // Zero setState here! _hasTextNotifier updates ONLY the Send/Mic icon when emptiness flips,
    // keeping keystroke latency at 120fps without rebuilding the chat screen or losing focus.
    final wsClient = ref.read(wsClientProvider);
    if (_myDeviceId == null) return;
    final trimmed = val.trim();

    if (trimmed.isEmpty) {
      if (_sentTypingStart) {
        _sentTypingStart = false;
        _myTypingThrottleTimer?.cancel();
        wsClient.sendRaw({
          'type': 'signal',
          'version': 1,
          'signalType': 'typing_stop',
          'senderDeviceId': _myDeviceId,
          'recipientDeviceId': _peerDeviceId ?? 'peer',
          'sessionEpoch': wsClient.sessionEpoch ?? 'offline-room',
          'encryptedPayload': '',
          'iv': '',
          'authTag': '',
          'seq': 0,
          'timestamp': DateTime.now().millisecondsSinceEpoch,
        });
      }
      return;
    }

    if (!_sentTypingStart) {
      _sentTypingStart = true;
      wsClient.sendRaw({
        'type': 'signal',
        'version': 1,
        'signalType': 'typing_start',
        'senderDeviceId': _myDeviceId,
        'recipientDeviceId': _peerDeviceId ?? 'peer',
        'sessionEpoch': wsClient.sessionEpoch ?? 'offline-room',
        'encryptedPayload': '',
        'iv': '',
        'authTag': '',
        'seq': 0,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    }

    _myTypingThrottleTimer?.cancel();
    _myTypingThrottleTimer = Timer(const Duration(seconds: 2), () {
      _sentTypingStart = false;
      wsClient.sendRaw({
        'type': 'signal',
        'version': 1,
        'signalType': 'typing_stop',
        'senderDeviceId': _myDeviceId,
        'recipientDeviceId': _peerDeviceId ?? 'peer',
        'sessionEpoch': wsClient.sessionEpoch ?? 'offline-room',
        'encryptedPayload': '',
        'iv': '',
        'authTag': '',
        'seq': 0,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  Uint8List? _getDecodedMedia(String id, String mediaBase64) {
    final cached = _decodedMediaCache[id];
    if (cached != null) return cached;
    try {
      final bytes = base64Decode(mediaBase64);
      if (_decodedMediaCache.length >= 60) {
        _decodedMediaCache.remove(_decodedMediaCache.keys.first);
      }
      _decodedMediaCache[id] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sendWithAutoLookup({
    required String text,
    ChatContentType contentType = ChatContentType.text,
    String? mediaBase64,
    String? stickerId,
    bool isFlashScreen = false,
    int? burnAfterSeconds,
    bool isOneTimeVoice = false,
    bool isCyberPitch = false,
    int? voiceDurationSec,
    String? hologramStyle,
    String? cardDataJson,
    int? displayDurationSec,
    String? cloakMode,
    String? vibePattern,
    String? decoyTitle,
    bool isPresenceCheck = false,
  }) async {
    final notifier = ref.read(chatSessionProvider.notifier);
    var sent = await notifier.sendMessage(
          text,
          contentType: contentType,
          mediaBase64: mediaBase64,
          stickerId: stickerId,
          isFlashScreen: isFlashScreen,
          burnAfterSeconds: burnAfterSeconds,
          isOneTimeVoice: isOneTimeVoice,
          isCyberPitch: isCyberPitch,
          voiceDurationSec: voiceDurationSec,
          hologramStyle: hologramStyle,
          cardDataJson: cardDataJson,
          displayDurationSec: displayDurationSec,
          cloakMode: cloakMode,
          vibePattern: vibePattern,
          decoyTitle: decoyTitle,
        );
    if (!sent &&
        notifier.lastSendError == SendError.noPeerKey &&
        widget.activeContact != null &&
        _myDeviceId != null &&
        _myKeyPair != null) {
      final lookedUp = await RelayDirectoryService.lookupBySecretNumber(
        widget.activeContact!.contactId,
      );
      if (lookedUp != null) {
        _peerDeviceId = lookedUp['deviceId'];
        _peerPublicKey = lookedUp['publicKey'];
        notifier.initializeSession(
              myDeviceId: _myDeviceId!,
              peerDeviceId: lookedUp['deviceId']!,
              peerPublicKeyBase64: lookedUp['publicKey']!,
              myIdentityKeyPair: _myKeyPair!,
            );
        sent = await notifier.sendMessage(
              text,
              contentType: contentType,
              mediaBase64: mediaBase64,
              stickerId: stickerId,
              isFlashScreen: isFlashScreen,
              burnAfterSeconds: burnAfterSeconds,
              isOneTimeVoice: isOneTimeVoice,
              isCyberPitch: isCyberPitch,
              voiceDurationSec: voiceDurationSec,
              hologramStyle: hologramStyle,
              cardDataJson: cardDataJson,
              displayDurationSec: displayDurationSec,
              cloakMode: cloakMode,
              vibePattern: vibePattern,
              decoyTitle: decoyTitle,
            );
      }
    }
    if (!sent && mounted) {
      final s = S(ref.read(appLocaleProvider));
      final err = notifier.lastSendError;
      final msgText = err == SendError.tooLarge
          ? s.tr(
              'حجم تصویر یا صدا بیش از حد مجاز است (حداکثر ~900KB).',
              'Media payload exceeds relay frame limit.',
            )
          : s.tr(
              'مخاطب هنوز یک بار وارد برنامه نشده تا کلید رمزنگاری‌اش ثبت شود. به محض ورود اولش، ارسال آفلاین فعال می‌شود!',
              'Partner has not opened the app once yet to register their E2EE key.',
            );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msgText)),
      );
    }
    if (sent && isFlashScreen && _myDeviceId != null) {
      final targetId = await _resolvePeerDeviceId();
      if (targetId != null) {
        final prefs = GhostTouchPreferencesService.instance.current;
        final st = contentType == ChatContentType.sticker
            ? CyberStickerCatalog.findById(stickerId)
            : null;
        final parsedCard = cardDataJson != null
            ? FlashCardData.fromJsonString(cardDataJson)
            : null;
        final colorHex = parsedCard != null
            ? parsedCard.accentColorHex
            : (st != null
                ? '#${(st.neonColor.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}'
                : '#FF3D9A');
        final isCloaked = cloakMode != null && cloakMode != 'open';
        final effectiveCardJson = cardDataJson ??
            ((isCloaked || vibePattern != null || decoyTitle != null || isPresenceCheck)
                ? PresenceSignalMeta(
                    cloakMode: GhostCloakModeExt.parse(cloakMode),
                    vibePattern: GhostVibePatternExt.parse(vibePattern),
                    decoyTitle: decoyTitle ?? '⚡ FARHA • همگام‌سازی انرژی مرحله',
                    isPresenceCheck: isPresenceCheck,
                  ).toJsonString()
                : null);
        final title = isCloaked
            ? (decoyTitle ?? '⚡ FARHA • همگام‌سازی انرژی مرحله')
            : (contentType == ChatContentType.flashCard
                ? '⚡ کارت هولوگرافیک فوری'
                : (st != null ? st.titleFa : '⚡ پیام هولوگرافیک فوری'));

        String? inboxMediaBase64;
        if (contentType == ChatContentType.drawing ||
            contentType == ChatContentType.image) {
          inboxMediaBase64 = mediaBase64;
        } else if (st != null) {
          inboxMediaBase64 =
              await GhostStickerArtwork.renderStickerToPngBase64(st.ghostDef);
        } else if (parsedCard?.stickerId != null &&
            parsedCard!.stickerId!.isNotEmpty) {
          inboxMediaBase64 = await GhostStickerArtwork.renderStickerToPngBase64(
            GhostStickerCatalog.findById(parsedCard.stickerId),
          );
        }

        unawaited(RelayDirectoryService.pushInboxEvent(
          recipientDeviceId: targetId,
          senderDeviceId: _myDeviceId!,
          eventType: 'flash_hologram',
          emoji: st?.emoji,
          title: title,
          body: text,
          colorHex: colorHex,
          mediaBase64: inboxMediaBase64,
          flashSeconds: displayDurationSec ?? prefs.displayDurationSec,
          roomToken: _activeToken,
          hologramStyle: hologramStyle ?? prefs.defaultStyle.name,
          cardDataJson: effectiveCardJson,
          stickerId: stickerId,
        ));
      }
    }
    _scrollToBottom();
  }

  Future<String?> _resolvePeerDeviceId() async {
    if (_peerDeviceId != null && _peerDeviceId!.isNotEmpty && _peerDeviceId != 'peer') {
      return _peerDeviceId;
    }
    final sessionPeer = ref.read(chatSessionProvider.notifier).currentPeerDeviceId;
    if (sessionPeer != null && sessionPeer.isNotEmpty && sessionPeer != 'peer') {
      _peerDeviceId = sessionPeer;
      return _peerDeviceId;
    }
    if (widget.activeContact != null) {
      final lookedUp = await RelayDirectoryService.lookupBySecretNumber(
        widget.activeContact!.contactId,
      );
      if (lookedUp != null) {
        _peerDeviceId = lookedUp['deviceId'];
        if ((_peerPublicKey == null || _peerPublicKey!.isEmpty) &&
            lookedUp['publicKey'] != null) {
          _peerPublicKey = lookedUp['publicKey'];
          if (_myDeviceId != null && _myKeyPair != null) {
            ref.read(chatSessionProvider.notifier).initializeSession(
                  myDeviceId: _myDeviceId!,
                  peerDeviceId: lookedUp['deviceId']!,
                  peerPublicKeyBase64: lookedUp['publicKey']!,
                  myIdentityKeyPair: _myKeyPair!,
                );
          }
        }
        return _peerDeviceId;
      }
    } else {
      final savedPeer = await ref.read(keystoreProvider).getPeerDeviceId();
      if (savedPeer != null && savedPeer.isNotEmpty && savedPeer != 'peer') {
        _peerDeviceId = savedPeer;
        return _peerDeviceId;
      }
    }
    return null;
  }

  Future<void> _sendMessage() async {
    final text = _textController.text;
    if (text.trim().isEmpty) return;
    _myTypingThrottleTimer?.cancel();
    if (_sentTypingStart && _myDeviceId != null) {
      _sentTypingStart = false;
      final wsClient = ref.read(wsClientProvider);
      wsClient.sendRaw({
        'type': 'signal',
        'version': 1,
        'signalType': 'typing_stop',
        'senderDeviceId': _myDeviceId,
        'recipientDeviceId': _peerDeviceId ?? 'peer',
        'sessionEpoch': wsClient.sessionEpoch ?? 'offline-room',
        'encryptedPayload': '',
        'iv': '',
        'authTag': '',
        'seq': 0,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    }
    final hadFocus = _inputFocusNode.hasFocus;
    final editingTarget = _editingMessage;
    if (editingTarget != null) {
      _textController.clear();
      setState(() => _editingMessage = null);
      if (hadFocus && mounted) {
        _inputFocusNode.requestFocus();
      }
      await ref
          .read(chatSessionProvider.notifier)
          .sendEditedMessage(editingTarget.id, text);
      return;
    }

    _textController.clear();
    final flash = _sendNextTextAsFlash;
    final replyTarget = _replyingToMessage;
    if (flash || replyTarget != null) {
      setState(() {
        _sendNextTextAsFlash = false;
        _replyingToMessage = null;
      });
    }
    if (hadFocus && mounted) {
      _inputFocusNode.requestFocus();
    }
    String outgoingText = text;
    if (replyTarget != null) {
      final rawRef = replyTarget.text.replaceAll('\n', ' ').trim();
      final snippet = rawRef.isEmpty
          ? 'Media'
          : (rawRef.length > 42 ? '${rawRef.substring(0, 42)}…' : rawRef);
      outgoingText = '╭ ↩️ $snippet\n$text';
    }
    await _sendWithAutoLookup(
      text: outgoingText,
      contentType: ChatContentType.text,
      isFlashScreen: flash,
      burnAfterSeconds: _burnTimerSeconds,
    );
  }

  void _startReply(EphemeralChatMessage msg) {
    HapticFeedback.selectionClick();
    setState(() {
      _editingMessage = null;
      _replyingToMessage = msg;
    });
    _inputFocusNode.requestFocus();
  }

  void _startEdit(EphemeralChatMessage msg) {
    HapticFeedback.selectionClick();
    setState(() {
      _replyingToMessage = null;
      _editingMessage = msg;
      _sendNextTextAsFlash = false;
      _textController.text = msg.text;
      _textController.selection =
          TextSelection.collapsed(offset: msg.text.length);
    });
    _inputFocusNode.requestFocus();
  }

  void _toggleReaction(EphemeralChatMessage msg, String emoji) {
    HapticFeedback.selectionClick();
    ref
        .read(chatSessionProvider.notifier)
        .toggleReaction(msg.id, emoji, actor: 'me');
    if (_myDeviceId == null) return;
    final wsClient = ref.read(wsClientProvider);
    wsClient.sendRaw({
      'type': 'signal',
      'version': 1,
      'signalType': 'msg_react',
      'msgId': msg.id,
      'emoji': emoji,
      'senderDeviceId': _myDeviceId,
      'recipientDeviceId': _peerDeviceId ?? 'peer',
      'sessionEpoch': wsClient.sessionEpoch ?? 'offline-room',
      'encryptedPayload': '',
      'iv': '',
      'authTag': '',
      'seq': 0,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _unsendForBoth(EphemeralChatMessage msg) {
    HapticFeedback.mediumImpact();
    ref.read(chatSessionProvider.notifier).removeMessageById(msg.id);
    if (_pinnedMessage?.id == msg.id ||
        _replyingToMessage?.id == msg.id ||
        _editingMessage?.id == msg.id) {
      setState(() {
        if (_pinnedMessage?.id == msg.id) _pinnedMessage = null;
        if (_replyingToMessage?.id == msg.id) _replyingToMessage = null;
        if (_editingMessage?.id == msg.id) _editingMessage = null;
      });
    }
    if (_myDeviceId == null) return;
    final wsClient = ref.read(wsClientProvider);
    wsClient.sendRaw({
      'type': 'signal',
      'version': 1,
      'signalType': 'msg_delete',
      'msgId': msg.id,
      'senderDeviceId': _myDeviceId,
      'recipientDeviceId': _peerDeviceId ?? 'peer',
      'sessionEpoch': wsClient.sessionEpoch ?? 'offline-room',
      'encryptedPayload': '',
      'iv': '',
      'authTag': '',
      'seq': 0,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
  }

  void _cycleBurnTimer() {
    setState(() {
      if (_burnTimerSeconds == null) {
        _burnTimerSeconds = 10;
      } else if (_burnTimerSeconds == 10) {
        _burnTimerSeconds = 30;
      } else if (_burnTimerSeconds == 30) {
        _burnTimerSeconds = 5;
      } else {
        _burnTimerSeconds = null;
      }
    });
  }

  Future<void> _openVoiceRecorder() async {
    setState(() => _showAttachDock = false);
    final isFa = ref.read(appLocaleProvider) == AppLang.fa;
    final res = await showDialog<WalkieTalkieVoiceResult>(
      context: context,
      builder: (_) => WalkieTalkieVoiceDialog(isFa: isFa),
    );
    if (res == null) return;
    await _sendWithAutoLookup(
      text: res.caption.isNotEmpty
          ? res.caption
          : (isFa ? 'پیام صوتی (${res.durationSec} ثانیه)' : 'Voice Note (${res.durationSec}s)'),
      contentType: ChatContentType.voice,
      mediaBase64: res.audioBase64,
      isFlashScreen: res.flashOnScreen,
      burnAfterSeconds: _burnTimerSeconds,
      isOneTimeVoice: res.isOneTimePlay,
      isCyberPitch: res.isCyberPitch,
      voiceDurationSec: res.durationSec,
    );
  }

  Future<void> _playVoiceMessage(EphemeralChatMessage msg) async {
    if (msg.mediaBase64 == null || _playingVoiceIds.contains(msg.id)) return;
    setState(() => _playingVoiceIds.add(msg.id));
    await WalkieTalkieVoiceService.playVoiceNote(
      audioBase64: msg.mediaBase64!,
      cyberPitch: msg.isCyberPitch,
    );
    final waitSec = (msg.voiceDurationSec ?? 3).clamp(1, 10);
    await Future.delayed(Duration(seconds: waitSec));
    if (!mounted) return;
    setState(() => _playingVoiceIds.remove(msg.id));
    if (msg.isOneTimeVoice) {
      ref.read(chatSessionProvider.notifier).removeMessageById(msg.id);
    }
  }

  Future<void> _openSketchPad({bool initialFlash = true}) async {
    setState(() => _showAttachDock = false);
    final isFa = ref.read(appLocaleProvider) == AppLang.fa;
    final res = await UltimateDrawingStudio.open(
      context,
      isFa: isFa,
      initialFlash: initialFlash,
    );
    if (res == null) return;
    await _sendWithAutoLookup(
      text: res.caption,
      contentType: ChatContentType.drawing,
      mediaBase64: res.pngBase64,
      isFlashScreen: res.flashOnLockScreen,
      burnAfterSeconds: _burnTimerSeconds,
      hologramStyle: res.hologramStyle.name,
      displayDurationSec: res.durationSec,
    );
  }

  Future<void> _openCardDesigner() async {
    setState(() => _showAttachDock = false);
    final isFa = ref.read(appLocaleProvider) == AppLang.fa;
    final res = await HolographicCardDesigner.open(
      context,
      isFa: isFa,
      initialFlash: true,
    );
    if (res == null) return;
    await _sendWithAutoLookup(
      text: res.cardData.text,
      contentType: ChatContentType.flashCard,
      stickerId: res.cardData.stickerId,
      isFlashScreen: res.flashOnScreen,
      burnAfterSeconds: _burnTimerSeconds,
      hologramStyle: res.cardData.hologramStyle.name,
      cardDataJson: res.cardData.toJsonString(),
      displayDurationSec: res.cardData.durationSec,
    );
  }

  Future<void> _sendStealthOnlinePing() async {
    if (_myDeviceId == null) return;
    final peerId = await _resolvePeerDeviceId();
    final wsClient = ref.read(wsClientProvider);
    final rawEpoch = wsClient.sessionEpoch;
    final epoch = (rawEpoch != null && rawEpoch.isNotEmpty)
        ? rawEpoch
        : 'offline-$_activeToken';
    wsClient.sendRaw({
      'type': 'signal',
      'version': 1,
      'signalType': 'stealth_ping',
      'senderDeviceId': _myDeviceId,
      'recipientDeviceId': peerId ?? _peerDeviceId ?? 'peer',
      'sessionEpoch': epoch,
      'encryptedPayload': '',
      'iv': '',
      'authTag': '',
      'seq': 0,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    if (peerId != null) {
      unawaited(RelayDirectoryService.pushInboxEvent(
        recipientDeviceId: peerId,
        senderDeviceId: _myDeviceId!,
        eventType: 'stealth_ping',
        roomToken: _activeToken,
      ));
    }
    HapticFeedback.lightImpact();
    if (mounted) {
      setState(() => _showAttachDock = false);
      final s = S(ref.read(appLocaleProvider));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            s.tr(
              '🤫 پینگ مخفی (با پوشش اعلان بازی) برای بیرون/داخل برنامه ارسال شد!',
              '🤫 Stealth disguised online ping pushed to partner!',
            ),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _sendHeartbeatPulse() async {
    if (_myDeviceId == null) return;
    final peerId = await _resolvePeerDeviceId();
    final wsClient = ref.read(wsClientProvider);
    final rawEpoch = wsClient.sessionEpoch;
    final epoch = (rawEpoch != null && rawEpoch.isNotEmpty)
        ? rawEpoch
        : 'offline-$_activeToken';
    wsClient.sendRaw({
      'type': 'signal',
      'version': 1,
      'signalType': 'heartbeat_pulse',
      'senderDeviceId': _myDeviceId,
      'recipientDeviceId': peerId ?? _peerDeviceId ?? 'peer',
      'sessionEpoch': epoch,
      'encryptedPayload': '',
      'iv': '',
      'authTag': '',
      'seq': 0,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    if (peerId != null) {
      unawaited(RelayDirectoryService.pushInboxEvent(
        recipientDeviceId: peerId,
        senderDeviceId: _myDeviceId!,
        eventType: 'heartbeat_pulse',
        roomToken: _activeToken,
      ));
    }
    final prefs = GhostTouchPreferencesService.instance.current;
    if (prefs.vibrateEnabled) {
      AutoLockService().triggerHeartbeatVibration();
    }
    if (prefs.soundEnabled) {
      unawaited(AutoLockService().playGhostTouchChime(style: 'mega_heart'));
    }
    _heartbeatWaveTimer?.cancel();
    if (mounted) {
      setState(() {
        _activeReactionMeta = GhostReactionMeta.megaHeart;
        _showHeartbeatWave = true;
        _showAttachDock = false;
      });
      final s = S(ref.read(appLocaleProvider));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            peerId != null
                ? s.tr(
                    '❤️‍🔥 تپش قلب زنده به صفحه مخاطب (حتی بیرون از برنامه) ارسال شد!',
                    '❤️‍🔥 Live Heartbeat pushed to partner!',
                  )
                : s.tr(
                    '❤️‍🔥 تپش قلب ارسال شد (منتظر ثبت شناسه مخاطب).',
                    '❤️‍🔥 Heartbeat sent.',
                  ),
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    _heartbeatWaveTimer = Timer(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _showHeartbeatWave = false);
    });
  }

  Future<void> _sendGhostReaction(String reactionKey) async {
    if (_myDeviceId == null) return;
    final meta = GhostReactionMeta.of(reactionKey);
    final peerId = await _resolvePeerDeviceId();
    final wsClient = ref.read(wsClientProvider);
    final rawEpoch = wsClient.sessionEpoch;
    final epoch = (rawEpoch != null && rawEpoch.isNotEmpty)
        ? rawEpoch
        : 'offline-$_activeToken';
    wsClient.sendRaw({
      'type': 'signal',
      'version': 1,
      'signalType': 'ghost_reaction',
      'reactionType': meta.key,
      'senderDeviceId': _myDeviceId,
      'recipientDeviceId': peerId ?? _peerDeviceId ?? 'peer',
      'sessionEpoch': epoch,
      'encryptedPayload': '',
      'iv': '',
      'authTag': '',
      'seq': 0,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
    });
    if (peerId != null) {
      unawaited(RelayDirectoryService.pushInboxEvent(
        recipientDeviceId: peerId,
        senderDeviceId: _myDeviceId!,
        eventType: 'reaction_burst',
        reactionType: meta.key,
        title: meta.titleFa,
        body: meta.titleFa,
        colorHex: GhostPalette.toHex(meta.color),
        stickerId: meta.stickerId,
        roomToken: _activeToken,
      ));
    }
    final prefs = GhostTouchPreferencesService.instance.current;
    if (prefs.vibrateEnabled) {
      AutoLockService().triggerHeartbeatVibration();
    }
    _heartbeatWaveTimer?.cancel();
    if (mounted) {
      setState(() {
        _activeReactionMeta = meta;
        _showHeartbeatWave = true;
      });
    }
    _heartbeatWaveTimer = Timer(const Duration(milliseconds: 1700), () {
      if (mounted) setState(() => _showHeartbeatWave = false);
    });
  }

  Future<void> _openPhotoStudio() async {
    setState(() => _showAttachDock = false);
    final isFa = ref.read(appLocaleProvider) == AppLang.fa;
    final res = await showDialog<SnapPhotoResult>(
      context: context,
      builder: (_) => EncryptedPhotoStudioDialog(isFa: isFa),
    );
    if (res == null) return;
    await _sendWithAutoLookup(
      text: res.caption,
      contentType: ChatContentType.image,
      mediaBase64: res.pngBase64,
      isFlashScreen: res.flashOnScreen,
      burnAfterSeconds: _burnTimerSeconds,
    );
  }

  Future<void> _openStickerSheet() async {
    setState(() => _showAttachDock = false);
    final isFa = ref.read(appLocaleProvider) == AppLang.fa;
    final res = await GhostStickerStudio.show(
      context,
      isFa: isFa,
      initialFlashOnScreen: true,
    );
    if (res == null) return;
    await _sendCyberStickerSelection(res, isFa);
  }

  Future<void> _openPresenceBeaconStudio() async {
    setState(() => _showAttachDock = false);
    final isFa = ref.read(appLocaleProvider) == AppLang.fa;
    final res = await PresenceBeaconStudio.show(
      context,
      isFa: isFa,
    );
    if (res == null) return;
    await _sendCyberStickerSelection(res, isFa);
  }

  Future<void> _sendCyberStickerSelection(
    CyberStickerSelection res,
    bool isFa,
  ) async {
    final isCloaked = res.cloakMode != GhostCloakMode.open;
    final metaJson = (isCloaked ||
            res.isPresenceCheck ||
            res.vibePattern != GhostVibePattern.heartbeat)
        ? PresenceSignalMeta(
            cloakMode: res.cloakMode,
            vibePattern: res.vibePattern,
            decoyTitle: res.decoyTitle,
            isPresenceCheck: res.isPresenceCheck,
          ).toJsonString()
        : null;
    if (res.signaturePngBase64 != null && res.signaturePngBase64!.isNotEmpty) {
      await _sendWithAutoLookup(
        text: res.customCaption.trim().isNotEmpty
            ? res.customCaption.trim()
            : (res.signatureName ?? (isFa ? 'استیکر امضای من' : 'Signature Sticker')),
        contentType: ChatContentType.drawing,
        mediaBase64: res.signaturePngBase64,
        isFlashScreen: res.flashOnScreen,
        burnAfterSeconds: _burnTimerSeconds,
        hologramStyle: res.hologramStyle.name,
        cardDataJson: metaJson,
        displayDurationSec: res.durationSec,
        cloakMode: res.cloakMode.name,
        vibePattern: res.vibePattern.name,
        decoyTitle: res.decoyTitle,
        isPresenceCheck: res.isPresenceCheck,
      );
      return;
    }
    final captionText = res.customCaption.trim().isNotEmpty
        ? res.customCaption.trim()
        : (isFa ? res.sticker.titleFa : res.sticker.titleEn);
    await _sendWithAutoLookup(
      text: captionText,
      contentType: ChatContentType.sticker,
      stickerId: res.sticker.id,
      isFlashScreen: res.flashOnScreen,
      burnAfterSeconds: _burnTimerSeconds,
      hologramStyle: res.hologramStyle.name,
      cardDataJson: metaJson,
      displayDurationSec: res.durationSec,
      cloakMode: res.cloakMode.name,
      vibePattern: res.vibePattern.name,
      decoyTitle: res.decoyTitle,
      isPresenceCheck: res.isPresenceCheck,
    );
  }

  void _openImageLightbox(String msgId, String mediaBase64) {
    final bytes = _getDecodedMedia(msgId, mediaBase64);
    if (bytes == null) return;
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Stack(
          children: [
            InteractiveViewer(
              child: Center(
                child: Image.memory(bytes, fit: BoxFit.contain),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: IconButton(
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                onPressed: () => Navigator.of(ctx).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _manualLockAndExit() {
    _textController.clear();
    // Keep native StealthStandbyService running in background for 24/7 hologram & disguised alerts,
    // while immediately wiping chat RAM and locking the UI back to Cyber Circuit!
    ref.read(wsClientProvider).disconnect();
    ref.read(chatSessionProvider.notifier).clearSession();
    ref.read(autoLockProvider).triggerLock('manual_exit', forceNotify: true);
  }

  void _startVoiceCall({bool video = false}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => VoiceCallScreen(
          isIncoming: false,
          isVideoCall: video,
          initialPeerDeviceId: _peerDeviceId,
          peerPublicKeyBase64: _peerPublicKey,
          peerDisplayName: widget.activeContact?.alias,
        ),
      ),
    );
  }

  void _openTokenSettings() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => const DeviceVerificationScreen()),
    );
  }

  void _openConnectionStatus() {
    final wsClient = ref.read(wsClientProvider);
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ConnectionStatusScreen(wsClient: wsClient)),
    );
  }

  Color _getStatusColor() {
    switch (_connectionStatus) {
      case ConnectionStatus.peerOnline:
        return const Color(0xFF00FFA3);
      case ConnectionStatus.authenticated:
      case ConnectionStatus.connected:
        return const Color(0xFFFFB800);
      case ConnectionStatus.connecting:
        return const Color(0xFF00E5FF);
      case ConnectionStatus.disconnected:
        return const Color(0xFFFF453A);
    }
  }

  String _getStatusText(S s, int rttMs) {
    final rttSuffix = rttMs > 0 ? ' • ${rttMs}ms' : '';
    switch (_connectionStatus) {
      case ConnectionStatus.peerOnline:
        return s.tr(
          'آنلاین$rttSuffix • رمزنگاری سرتاسری',
          'Online$rttSuffix • E2EE Active',
        );
      case ConnectionStatus.authenticated:
        return s.tr(
          'آماده ارسال آفلاین و آنلاین$rttSuffix',
          'Offline & Online Ready$rttSuffix',
        );
      case ConnectionStatus.connected:
        return s.tr('در حال احراز هویت...', 'Authenticating...');
      case ConnectionStatus.connecting:
        return s.tr('در حال اتصال...', 'Connecting...');
      case ConnectionStatus.disconnected:
        return s.tr('آفلاین (تلاش خودکار)', 'Offline (retrying)');
    }
  }

  @override
  Widget build(BuildContext context) {
    final messages = ref.watch(chatSessionProvider);
    final wsClient = ref.watch(wsClientProvider);
    final lang = ref.watch(appLocaleProvider);
    final s = S(lang);
    final titleText = widget.activeContact?.alias ??
        (_activeToken.isNotEmpty ? _activeToken : 'FARHA');
    final visibleMessages = (_isSearching && _searchQuery.trim().isNotEmpty)
        ? messages
            .where((m) =>
                m.text.toLowerCase().contains(_searchQuery.trim().toLowerCase()))
            .toList()
        : messages;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _manualLockAndExit,
      },
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        child: Directionality(
          textDirection: s.dir,
          child: Theme(
            data: AppThemes.privateTheme,
            child: Stack(
              children: [
                Scaffold(
                  backgroundColor: const Color(0xFF07080D),
                  appBar: AppBar(
                    backgroundColor: const Color(0xFF0D0F18),
                    leading: IconButton(
                      icon: Icon(
                        Navigator.of(context).canPop()
                            ? Icons.arrow_back_ios_new_rounded
                            : Icons.lock_rounded,
                        color: Navigator.of(context).canPop()
                            ? const Color(0xFF00E5FF)
                            : const Color(0xFFFF453A),
                        size: 20,
                      ),
                      onPressed: () {
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          _manualLockAndExit();
                        }
                      },
                    ),
                    titleSpacing: 0,
                    title: GestureDetector(
                      onTap: _openConnectionStatus,
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                colors: [Color(0xFF00FFA3), Color(0xFF00B8D4)],
                              ),
                            ),
                            child: Center(
                              child: Text(
                                titleText.characters.first.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 16,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  titleText,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                AnimatedBuilder(
                                  animation: Listenable.merge([
                                    _peerTypingNotifier,
                                    _liveRttNotifier,
                                  ]),
                                  builder: (context, _) {
                                    final peerTyping = _peerTypingNotifier.value;
                                    final rttMs = _liveRttNotifier.value;
                                    return Row(
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            color: peerTyping
                                                ? const Color(0xFF00E5FF)
                                                : _getStatusColor(),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 5),
                                        Flexible(
                                          child: Text(
                                            peerTyping
                                                ? s.tr('در حال نوشتن...', 'typing...')
                                                : _getStatusText(s, rttMs),
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: peerTyping
                                                  ? const Color(0xFF00E5FF)
                                                  : _getStatusColor(),
                                              fontSize: 11,
                                              fontWeight: peerTyping
                                                  ? FontWeight.bold
                                                  : FontWeight.normal,
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      GestureDetector(
                        onLongPress: _sendStealthOnlinePing,
                        child: IconButton(
                          visualDensity: VisualDensity.compact,
                          style: IconButton.styleFrom(
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            minimumSize: const Size(34, 36),
                          ),
                          padding: EdgeInsets.zero,
                          icon: const Icon(Icons.radar_rounded,
                              color: Color(0xFFFFD60A), size: 20),
                          tooltip: s.tr(
                            'استودیو اعلام حضور امنیتی روی صفحه 📡 (نگه‌داشتن = پینگ سریع)',
                            'Stealth Screen Presence Studio 📡 (Hold = Fast Ping)',
                          ),
                          onPressed: _openPresenceBeaconStudio,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(34, 36),
                        ),
                        padding: EdgeInsets.zero,
                        icon: Icon(
                          _isPrivacyBlurActive
                              ? Icons.visibility_rounded
                              : Icons.visibility_off_rounded,
                          color: _isPrivacyBlurActive
                              ? const Color(0xFF00FFA3)
                              : Colors.white70,
                          size: 20,
                        ),
                        tooltip: s.tr(
                          'تار کردن پیام‌ها (ضد سرک‌کشیدن)',
                          'Privacy Blur (Anti-Shoulder-Surf)',
                        ),
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          setState(() {
                            _isPrivacyBlurActive = !_isPrivacyBlurActive;
                            if (!_isPrivacyBlurActive) {
                              _temporarilyRevealedIds.clear();
                            }
                          });
                        },
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(34, 36),
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.call_rounded,
                            color: Color(0xFF00FFA3), size: 20),
                        tooltip: s.tr('تماس صوتی', 'Voice Call'),
                        onPressed: _connectionStatus == ConnectionStatus.peerOnline
                            ? () => _startVoiceCall(video: false)
                            : null,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(34, 36),
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.videocam_rounded,
                            color: Color(0xFF00E5FF), size: 20),
                        tooltip: s.tr('تماس تصویری', 'Video Call'),
                        onPressed: _connectionStatus == ConnectionStatus.peerOnline
                            ? () => _startVoiceCall(video: true)
                            : null,
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        style: IconButton.styleFrom(
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          minimumSize: const Size(34, 36),
                        ),
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.shield_rounded,
                            color: Color(0xFFFF453A), size: 20),
                        tooltip: s.tr('قفل اضطراری فوری (بازگشت به بازی)', 'Instant Panic Lock'),
                        onPressed: _manualLockAndExit,
                      ),
                      PopupMenuButton<String>(
                        padding: EdgeInsets.zero,
                        icon: const Icon(Icons.more_vert_rounded, color: Colors.white70),
                        color: const Color(0xFF171A26),
                        onSelected: (val) {
                          if (val == 'search') {
                            setState(() {
                              _isSearching = !_isSearching;
                              if (!_isSearching) {
                                _searchQuery = '';
                                _searchController.clear();
                              }
                            });
                          } else if (val == 'clear_chat') {
                            ref.read(chatSessionProvider.notifier).clearCurrentRoomHistoryPermanently();
                          } else if (val == 'lock') {
                            _manualLockAndExit();
                          } else if (val == 'lang') {
                            ref.read(appLocaleProvider.notifier).toggleLanguage();
                          } else if (val == 'token') {
                            _openTokenSettings();
                          } else if (val == 'network') {
                            Navigator.of(context)
                                .push(
                                  MaterialPageRoute(
                                    builder: (_) => NetworkModeScreen(wsClient: wsClient),
                                  ),
                                )
                                .then((_) => _setupConnection());
                          } else if (val == 'security') {
                            Navigator.of(context).push(
                              MaterialPageRoute(builder: (_) => const SecuritySettingsScreen()),
                            );
                          }
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'search',
                            child: Text(
                              _isSearching
                                  ? s.tr('❌ بستن جستجو', '❌ Close Search')
                                  : s.tr('🔍 جستجو در چت', '🔍 Search in Chat'),
                              style: const TextStyle(color: Color(0xFF00E5FF)),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'clear_chat',
                            child: Text(
                              s.tr('🗑️ پاک کردن تاریخچه این چت', '🗑️ Clear Chat History'),
                              style: const TextStyle(color: Colors.amber),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'lock',
                            child: Text(
                              s.tr('🔒 قفل فوری و خروج به بازی', '🔒 Panic Lock & Exit'),
                              style: const TextStyle(color: Color(0xFFFF453A)),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'lang',
                            child: Text(
                              s.isFa ? '🌐 Switch to English' : '🌐 تغییر زبان به فارسی',
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'token',
                            child: Text(
                              s.tr('🔑 تنظیمات توکن اتاق', '🔑 Room Token'),
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'network',
                            child: Text(
                              s.tr('📡 حالت شبکه', '📡 Network Mode'),
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                          PopupMenuItem(
                            value: 'security',
                            child: Text(
                              s.tr('🛡️ امنیت و پین فریبنده', '🛡️ Security Settings'),
                              style: const TextStyle(color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  body: Column(
                    children: [
                      // Search Strip — fixed keyed slot
                      KeyedSubtree(
                        key: const ValueKey('chat_search_slot'),
                        child: !_isSearching
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF0F1322),
                                  border: Border(
                                    bottom: BorderSide(color: Colors.white10),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.search_rounded,
                                        color: Color(0xFF00E5FF), size: 20),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: TextField(
                                        controller: _searchController,
                                        onChanged: (q) =>
                                            setState(() => _searchQuery = q),
                                        style: const TextStyle(
                                            color: Colors.white, fontSize: 13.5),
                                        decoration: InputDecoration(
                                          isDense: true,
                                          border: InputBorder.none,
                                          hintText: s.tr(
                                            'جستجو در پیام‌های این چت...',
                                            'Search encrypted chat...',
                                          ),
                                          hintStyle: const TextStyle(
                                              color: Colors.white38,
                                              fontSize: 13),
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '${visibleMessages.length}/${messages.length}',
                                      style: const TextStyle(
                                        color: Color(0xFF00FFA3),
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    IconButton(
                                      constraints: const BoxConstraints(
                                          minWidth: 32, minHeight: 32),
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(Icons.close_rounded,
                                          color: Colors.white54, size: 18),
                                      onPressed: () {
                                        setState(() {
                                          _isSearching = false;
                                          _searchQuery = '';
                                          _searchController.clear();
                                        });
                                      },
                                    ),
                                  ],
                                ),
                              ),
                      ),

                      // Pinned Message Banner — fixed keyed slot
                      KeyedSubtree(
                        key: const ValueKey('chat_pin_slot'),
                        child: _pinnedMessage == null
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 7),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF13182B),
                                  border: Border(
                                    bottom: BorderSide(
                                        color: Color(0xFFFFD60A), width: 1.0),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.push_pin_rounded,
                                        color: Color(0xFFFFD60A), size: 16),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _pinnedMessage!.text.isNotEmpty
                                            ? _pinnedMessage!.text
                                                .replaceAll('\n', ' ')
                                            : s.tr('پیام پین‌شده', 'Pinned message'),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () =>
                                          setState(() => _pinnedMessage = null),
                                      child: const Padding(
                                        padding: EdgeInsets.all(4.0),
                                        child: Icon(Icons.close_rounded,
                                            color: Colors.white54, size: 16),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),

                      // Messages List (keyed slot so sibling inserts NEVER shift TextField!)
                      Expanded(
                        key: const ValueKey('chat_messages_slot'),
                        child: Container(
                          decoration: const BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(0.0, -0.3),
                              radius: 1.3,
                              colors: [Color(0xFF101322), Color(0xFF07080D)],
                            ),
                          ),
                          child: visibleMessages.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: const EdgeInsets.all(28.0),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(18),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: const Color(0xFF00FFA3).withOpacity(0.1),
                                            border: Border.all(
                                              color: const Color(0xFF00FFA3).withOpacity(0.35),
                                            ),
                                          ),
                                          child: Icon(
                                            _isSearching && messages.isNotEmpty
                                                ? Icons.search_off_rounded
                                                : Icons.shield_moon_rounded,
                                            color: const Color(0xFF00FFA3),
                                            size: 46,
                                          ),
                                        ),
                                        const SizedBox(height: 16),
                                        Text(
                                          _isSearching && messages.isNotEmpty
                                              ? s.tr(
                                                  'نتیجه‌ای برای جستجو پیدا نشد',
                                                  'No matching messages found',
                                                )
                                              : s.tr(
                                                  'گفتگوی کاملاً رمزنگاری‌شده و بدون تاریخچه',
                                                  'End-to-End Encrypted • Zero-Disk Vault',
                                                ),
                                          textAlign: TextAlign.center,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 15,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        if (!(_isSearching && messages.isNotEmpty))
                                          Text(
                                            s.tr(
                                              'پیام، استیکر، نقاشی نئونی یا ویس بفرستید — حتی اگر مخاطب آفلاین باشد در صف امن تحویل می‌ماند.',
                                              'Send texts, stickers, neon sketches, or voice notes — even if your partner is offline.',
                                            ),
                                            textAlign: TextAlign.center,
                                            style: const TextStyle(
                                              color: Colors.white54,
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                )
                              : Stack(
                                  children: [
                                    ListView.builder(
                                      controller: _scrollController,
                                      reverse: true,
                                      cacheExtent: 640,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 14,
                                      ),
                                      itemCount: visibleMessages.length,
                                      itemBuilder: (context, index) {
                                        final m = visibleMessages[
                                            visibleMessages.length - 1 - index];
                                        return RepaintBoundary(
                                          key: ValueKey(m.id),
                                          child: _buildMessageBubble(m, s),
                                        );
                                      },
                                    ),
                                    if (_showJumpToBottom)
                                      Positioned(
                                        right: 16,
                                        bottom: 12,
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            FloatingActionButton.small(
                                              heroTag: 'chat_jump_bottom',
                                              backgroundColor:
                                                  const Color(0xFF171A26),
                                              foregroundColor:
                                                  const Color(0xFF00E5FF),
                                              onPressed: _scrollToBottom,
                                              child: const Icon(
                                                Icons
                                                    .keyboard_arrow_down_rounded,
                                              ),
                                            ),
                                            if (_unreadWhileScrolledUp > 0)
                                              Positioned(
                                                top: -6,
                                                right: -4,
                                                child: Container(
                                                  padding: const EdgeInsets
                                                      .symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(
                                                      0xFF00E5FF,
                                                    ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                      10,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    '$_unreadWhileScrolledUp',
                                                    style: const TextStyle(
                                                      color: Colors.black,
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                        ),
                      ),

                      // Typing Indicator Strip — isolated ValueListenableBuilder with fixed Key
                      // so partner typing NEVER rebuilds the screen or drops our open keyboard!
                      ValueListenableBuilder<bool>(
                        key: const ValueKey('chat_peer_typing_slot'),
                        valueListenable: _peerTypingNotifier,
                        builder: (context, peerTyping, _) {
                          if (!peerTyping) return const SizedBox.shrink();
                          return Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                            color: const Color(0xFF0E111C),
                            child: Row(
                              children: [
                                const Icon(Icons.more_horiz_rounded,
                                    color: Color(0xFF00E5FF), size: 20),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    s.tr(
                                      '$titleText در حال نوشتن است...',
                                      '$titleText is typing...',
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Color(0xFF00E5FF),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),

                      // Expandable Clean Attachment Dock (+ Menu) — fixed keyed slot
                      KeyedSubtree(
                        key: const ValueKey('chat_attach_dock_slot'),
                        child: !_showAttachDock
                            ? const SizedBox.shrink()
                            : Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: const BoxDecoration(
                            color: Color(0xFF11131E),
                            border: Border(top: BorderSide(color: Colors.white10)),
                          ),
                          child: GridView.count(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            crossAxisCount: 3,
                            mainAxisSpacing: 10,
                            crossAxisSpacing: 10,
                            childAspectRatio: 2.1,
                            children: [
                              _buildAttachTile(
                                icon: Icons.camera_alt_rounded,
                                label: s.tr('عکس', 'Photo'),
                                color: const Color(0xFF00FFA3),
                                onTap: _openPhotoStudio,
                              ),
                              _buildAttachTile(
                                icon: Icons.brush_rounded,
                                label: s.tr('نقاشی نئونی', 'Sketch'),
                                color: const Color(0xFF00E5FF),
                                onTap: () => _openSketchPad(initialFlash: true),
                              ),
                              _buildAttachTile(
                                icon: Icons.auto_awesome_rounded,
                                label: s.tr('استیکر', 'Stickers'),
                                color: const Color(0xFFFFD60A),
                                onTap: _openStickerSheet,
                              ),
                              _buildAttachTile(
                                icon: Icons.style_rounded,
                                label: s.tr('کارت هولوگرام', 'Flash Card'),
                                color: const Color(0xFFFF3D9A),
                                onTap: _openCardDesigner,
                              ),
                              _buildAttachTile(
                                icon: Icons.mic_rounded,
                                label: s.tr('ویس واکی‌تاکی', 'Voice'),
                                color: const Color(0xFFBF5AF2),
                                onTap: _openVoiceRecorder,
                              ),
                              _buildAttachTile(
                                icon: Icons.local_fire_department_rounded,
                                label: _burnTimerSeconds != null
                                    ? s.tr('نابودی ${_burnTimerSeconds}s', 'Burn ${_burnTimerSeconds}s')
                                    : s.tr('تایمر حذف', 'Burn Timer'),
                                color: const Color(0xFFFF9F0A),
                                active: _burnTimerSeconds != null,
                                onTap: _cycleBurnTimer,
                              ),
                              _buildAttachTile(
                                icon: Icons.bolt_rounded,
                                label: s.tr('فلش صفحه قفل', 'Flash Lock'),
                                color: const Color(0xFFFF007A),
                                active: _sendNextTextAsFlash,
                                onTap: () {
                                  setState(() {
                                    _sendNextTextAsFlash = !_sendNextTextAsFlash;
                                    _showAttachDock = false;
                                  });
                                },
                              ),
                              _buildAttachTile(
                                icon: Icons.radar_rounded,
                                label: s.tr('اعلام حضور امن', 'Presence Studio'),
                                color: const Color(0xFF00FFA3),
                                onTap: _openPresenceBeaconStudio,
                              ),
                              _buildAttachTile(
                                icon: Icons.notifications_active_rounded,
                                label: s.tr('پینگ مخفی', 'Stealth Ping'),
                                color: const Color(0xFFFFD60A),
                                onTap: _sendStealthOnlinePing,
                              ),
                              _buildAttachTile(
                                icon: Icons.favorite_rounded,
                                label: s.tr('تپش قلب', 'Heartbeat'),
                                color: const Color(0xFFFF2A85),
                                onTap: _sendHeartbeatPulse,
                              ),
                              _buildAttachTile(
                                icon: Icons.visibility_off_rounded,
                                label: s.tr('فلش محو ۵s', '5s Vanish'),
                                color: const Color(0xFF38BDF8),
                                active: _sendNextTextAsFlash && _burnTimerSeconds == 5,
                                onTap: () {
                                  setState(() {
                                    _sendNextTextAsFlash = true;
                                    _burnTimerSeconds = 5;
                                    _showAttachDock = false;
                                  });
                                },
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Quote-Reply / Editing Preview Strip — fixed keyed slot
                      KeyedSubtree(
                        key: const ValueKey('chat_reply_preview_slot'),
                        child: (_replyingToMessage == null &&
                                _editingMessage == null)
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF121626),
                                  border: Border(
                                    top: BorderSide(
                                      color: _editingMessage != null
                                          ? const Color(0xFF00FFA3)
                                          : const Color(0xFF00E5FF),
                                      width: 1.2,
                                    ),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      _editingMessage != null
                                          ? Icons.edit_rounded
                                          : Icons.reply_rounded,
                                      color: _editingMessage != null
                                          ? const Color(0xFF00FFA3)
                                          : const Color(0xFF00E5FF),
                                      size: 18,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        _editingMessage != null
                                            ? s.tr(
                                                'در حال ویرایش: ${_editingMessage!.text.replaceAll('\n', ' ')}',
                                                'Editing: ${_editingMessage!.text.replaceAll('\n', ' ')}',
                                              )
                                            : (_replyingToMessage!.text.isNotEmpty
                                                ? _replyingToMessage!.text
                                                    .replaceAll('\n', ' ')
                                                : s.tr('رسانه / استیکر',
                                                    'Media / Sticker')),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                    ),
                                    InkWell(
                                      onTap: () {
                                        setState(() {
                                          if (_editingMessage != null) {
                                            _editingMessage = null;
                                            _textController.clear();
                                          }
                                          _replyingToMessage = null;
                                        });
                                      },
                                      child: const Padding(
                                        padding: EdgeInsets.all(4.0),
                                        child: Icon(Icons.close_rounded,
                                            color: Colors.white54, size: 18),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),

                      // Sleek Modern Input Bar — fixed keyed slot + dedicated FocusNode
                      Container(
                        key: const ValueKey('chat_input_bar_slot'),
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                        decoration: const BoxDecoration(
                          color: Color(0xFF0D0F18),
                          border: Border(top: BorderSide(color: Colors.white10)),
                        ),
                        child: SafeArea(
                          top: false,
                          child: Row(
                            children: [
                              IconButton(
                                icon: Icon(
                                  _showAttachDock
                                      ? Icons.close_rounded
                                      : Icons.add_circle_outline_rounded,
                                  color: _showAttachDock
                                      ? const Color(0xFFFF007A)
                                      : const Color(0xFF00E5FF),
                                  size: 28,
                                ),
                                onPressed: () =>
                                    setState(() => _showAttachDock = !_showAttachDock),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.emoji_emotions_rounded,
                                  color: Color(0xFFFFD60A),
                                  size: 24,
                                ),
                                tooltip: s.tr('استیکرها', 'Stickers'),
                                onPressed: _openStickerSheet,
                              ),
                              Expanded(
                                child: TextField(
                                  key: const ValueKey('chat_main_text_field'),
                                  controller: _textController,
                                  focusNode: _inputFocusNode,
                                  textInputAction: TextInputAction.send,
                                  onChanged: _onTextChanged,
                                  onEditingComplete: _sendMessage,
                                  style: const TextStyle(color: Colors.white, fontSize: 15),
                                  decoration: InputDecoration(
                                    hintText: _sendNextTextAsFlash
                                        ? s.tr(
                                            '⚡ پیام فلش روی صفحه قفل...',
                                            '⚡ Flash message on lock screen...',
                                          )
                                        : s.tr(
                                            'پیام خود را بنویسید...',
                                            'Message...',
                                          ),
                                    hintStyle: TextStyle(
                                      color: _sendNextTextAsFlash
                                          ? const Color(0xFFFF007A)
                                          : Colors.white38,
                                      fontSize: 13,
                                    ),
                                    filled: true,
                                    fillColor: const Color(0xFF171A26),
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 11,
                                    ),
                                    suffixIcon: IconButton(
                                      tooltip: s.tr(
                                        'فلش پیام روی صفحه مخاطب ⚡',
                                        'Flash message on partner screen ⚡',
                                      ),
                                      icon: Icon(
                                        Icons.bolt_rounded,
                                        color: _sendNextTextAsFlash
                                            ? const Color(0xFFFF007A)
                                            : Colors.white38,
                                        size: 21,
                                      ),
                                      onPressed: () {
                                        HapticFeedback.selectionClick();
                                        setState(() {
                                          _sendNextTextAsFlash =
                                              !_sendNextTextAsFlash;
                                        });
                                      },
                                    ),
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(24),
                                      borderSide: _sendNextTextAsFlash
                                          ? const BorderSide(
                                              color: Color(0xFFFF007A),
                                              width: 1.4,
                                            )
                                          : BorderSide.none,
                                    ),
                                  ),
                                  onSubmitted: (_) => _sendMessage(),
                                ),
                              ),
                              const SizedBox(width: 8),
                              ValueListenableBuilder<bool>(
                                valueListenable: _hasTextNotifier,
                                builder: (context, hasText, _) {
                                  return GestureDetector(
                                    onTap: hasText ? _sendMessage : _openVoiceRecorder,
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        gradient: LinearGradient(
                                          colors: _sendNextTextAsFlash
                                              ? [const Color(0xFFFF007A), const Color(0xFFFF5E00)]
                                              : (hasText
                                                  ? [const Color(0xFF00FFA3), const Color(0xFF00E5FF)]
                                                  : [const Color(0xFF9D4EDD), const Color(0xFF5E5CE6)]),
                                        ),
                                      ),
                                      child: Icon(
                                        hasText
                                            ? (_sendNextTextAsFlash
                                                ? Icons.bolt_rounded
                                                : Icons.send_rounded)
                                            : Icons.mic_rounded,
                                        color: hasText && !_sendNextTextAsFlash
                                            ? Colors.black
                                            : Colors.white,
                                        size: 21,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                if (_activeFlashHologram != null)
                  Positioned.fill(
                    child: FlashHologramOverlay(
                      message: _activeFlashHologram!,
                      isFa: s.isFa,
                      hologramStyle: _activeFlashHologram!.hologramStyle != null
                          ? HologramStyleExt.parse(_activeFlashHologram!.hologramStyle)
                          : null,
                      cardData: _activeFlashHologram!.cardDataJson != null
                          ? FlashCardData.fromJsonString(
                              _activeFlashHologram!.cardDataJson,
                            )
                          : null,
                      autoVanishSeconds:
                          _activeFlashHologram!.displayDurationSec ??
                              GhostTouchPreferencesService
                                  .instance.current.displayDurationSec,
                      onDismiss: () => setState(() => _activeFlashHologram = null),
                      onQuickReplySketch: () => _openSketchPad(initialFlash: true),
                      onQuickReaction: _sendGhostReaction,
                      onQuickStickerReply: (stId) {
                        final st = GhostStickerCatalog.findById(stId);
                        _sendWithAutoLookup(
                          text: s.isFa ? st.titleFa : st.titleEn,
                          contentType: ChatContentType.sticker,
                          stickerId: st.id,
                          isFlashScreen: true,
                          hologramStyle: HologramStyle.floatingSticker.name,
                        );
                        setState(() => _activeFlashHologram = null);
                      },
                    ),
                  ),

                if (_showHeartbeatWave)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Center(
                        child: AnimatedScale(
                          scale: _showHeartbeatWave ? 1.1 : 0.6,
                          duration: const Duration(milliseconds: 350),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 20),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(
                                colors: [
                                  _activeReactionMeta.color.withOpacity(0.55),
                                  GhostPalette.neonPurple.withOpacity(0.14),
                                  Colors.transparent,
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: _activeReactionMeta.color.withOpacity(0.45),
                                  blurRadius: 48,
                                  spreadRadius: 12,
                                ),
                              ],
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                GhostStickerArtwork(
                                  sticker: GhostStickerCatalog.findById(
                                      _activeReactionMeta.stickerId),
                                  size: 112,
                                  reducedMotion: GhostTouchPreferencesService
                                      .instance.current.reducedMotion,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  s.tr(
                                    _activeReactionMeta.titleFa,
                                    _activeReactionMeta.titleEn,
                                  ),
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    shadows: [
                                      Shadow(color: Colors.black, blurRadius: 8),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAttachTile({
    required IconData icon,
    required String label,
    required Color color,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: active ? color.withOpacity(0.28) : color.withOpacity(0.10),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: color.withOpacity(active ? 1.0 : 0.45)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 17),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMessageActionsSheet(EphemeralChatMessage msg, S s) {
    HapticFeedback.mediumImpact();
    const quickEmojis = ['❤️', '😂', '🔥', '👍', '😮', '🙏'];
    final myReaction = msg.reactions['me'];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF131626),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Directionality(
          textDirection: s.dir,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final emoji in quickEmojis)
                        GestureDetector(
                          onTap: () {
                            Navigator.of(sheetCtx).pop();
                            _toggleReaction(msg, emoji);
                          },
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: myReaction == emoji
                                  ? const Color(0xFF00E5FF).withOpacity(0.24)
                                  : Colors.white.withOpacity(0.06),
                              shape: BoxShape.circle,
                              border: myReaction == emoji
                                  ? Border.all(color: const Color(0xFF00E5FF))
                                  : null,
                            ),
                            child: Text(
                              emoji,
                              style: const TextStyle(fontSize: 20),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const Divider(color: Colors.white10),
                ListTile(
                  leading: const Icon(Icons.reply_rounded, color: Color(0xFF00E5FF)),
                  title: Text(
                    s.tr('پاسخ به این پیام (Reply)', 'Reply to message'),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    _startReply(msg);
                  },
                ),
                if (msg.isMe && msg.contentType == ChatContentType.text)
                  ListTile(
                    leading: const Icon(Icons.edit_rounded, color: Color(0xFF00FFA3)),
                    title: Text(
                      s.tr('ویرایش پیام (رمزنگاری‌شده)', 'Edit message (E2EE)'),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _startEdit(msg);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.push_pin_rounded, color: Color(0xFFFFD60A)),
                  title: Text(
                    _pinnedMessage?.id == msg.id
                        ? s.tr('برداشتن پین پیام', 'Unpin message')
                        : s.tr('پین کردن در بالای چت', 'Pin message'),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    setState(() {
                      _pinnedMessage =
                          _pinnedMessage?.id == msg.id ? null : msg;
                    });
                  },
                ),
                if (msg.text.trim().isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.copy_rounded, color: Color(0xFF00FFA3)),
                    title: Text(
                      s.tr('کپی متن پیام', 'Copy text'),
                      style: const TextStyle(color: Colors.white, fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      Clipboard.setData(ClipboardData(text: msg.text));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(s.tr('متن کپی شد ✓', 'Copied ✓')),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.auto_awesome_rounded, color: Color(0xFFFF3D9A)),
                  title: Text(
                    s.tr('نمایش در قاب هولوگرام تمام‌صفحه ✨', 'Open in Hologram View ✨'),
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    setState(() => _activeFlashHologram = msg);
                  },
                ),
                if (msg.isMe)
                  ListTile(
                    leading: const Icon(Icons.delete_sweep_rounded, color: Color(0xFFFF9F0A)),
                    title: Text(
                      s.tr('حذف برای هر دو طرف (Unsend)', 'Unsend for Both'),
                      style: const TextStyle(color: Color(0xFFFF9F0A), fontSize: 14),
                    ),
                    onTap: () {
                      Navigator.of(sheetCtx).pop();
                      _unsendForBoth(msg);
                    },
                  ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFFFF453A)),
                  title: Text(
                    s.tr('حذف فوری از حافظه گوشی', 'Delete from RAM now'),
                    style: const TextStyle(color: Color(0xFFFF453A), fontSize: 14),
                  ),
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    ref.read(chatSessionProvider.notifier).removeMessageById(msg.id);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMessageBubble(EphemeralChatMessage msg, S s) {
    final timeStr = DateFormat('HH:mm').format(
      DateTime.fromMillisecondsSinceEpoch(msg.timestamp),
    );
    final sticker = msg.contentType == ChatContentType.sticker
        ? CyberStickerCatalog.findById(msg.stickerId)
        : null;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final remainingBurnSec = msg.expiresAtMs != null
        ? ((msg.expiresAtMs! - nowMs) / 1000).ceil().clamp(0, 999)
        : null;
    final isPlayingVoice = _playingVoiceIds.contains(msg.id);

    final isSticker = msg.contentType == ChatContentType.sticker && sticker != null;
    final isFlashCard =
        msg.contentType == ChatContentType.flashCard && msg.cardDataJson != null;

    final isBlurred =
        _isPrivacyBlurActive && !_temporarilyRevealedIds.contains(msg.id);

    Widget buildTextWithOptionalQuote() {
      if (msg.text.startsWith('╭ ↩️ ') && msg.text.contains('\n')) {
        final nlIdx = msg.text.indexOf('\n');
        final quoteSnippet = msg.text.substring(5, nlIdx).trim();
        final bodyText = msg.text.substring(nlIdx + 1);
        return Column(
          crossAxisAlignment:
              msg.isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.28),
                borderRadius: BorderRadius.circular(10),
                border: const Border(
                  left: BorderSide(color: Color(0xFF00E5FF), width: 3),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.reply_rounded,
                      color: Color(0xFF00E5FF), size: 13),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      quoteSnippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              bodyText,
              style: const TextStyle(
                  color: Colors.white, fontSize: 15, height: 1.35),
            ),
          ],
        );
      }
      return Text(
        msg.text,
        style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.35),
      );
    }

    Widget maybeBlurContent(Widget child) {
      if (!isBlurred) return child;
      return GestureDetector(
        onTap: () => setState(() => _temporarilyRevealedIds.add(msg.id)),
        child: ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
          child: child,
        ),
      );
    }

    return Dismissible(
      key: ValueKey('swipe_${msg.id}'),
      direction: DismissDirection.startToEnd,
      confirmDismiss: (_) async {
        _startReply(msg);
        return false;
      },
      background: Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.only(start: 20),
        child: const Icon(
          Icons.reply_rounded,
          color: Color(0xFF00E5FF),
          size: 24,
        ),
      ),
      child: Align(
      alignment: msg.isMe ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        onLongPress: () => _showMessageActionsSheet(msg, s),
        child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.78),
        padding: isFlashCard
            ? const EdgeInsets.all(6)
            : const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isFlashCard ? const Color(0xFF0D0E1B).withOpacity(0.65) : null,
          gradient: isFlashCard
              ? null
              : (isSticker
                  ? LinearGradient(
                      colors: [
                        sticker.neonColor.withOpacity(0.24),
                        const Color(0xFF121628).withOpacity(0.92),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    )
                  : (msg.isMe
                      ? const LinearGradient(
                          colors: [Color(0xFF007CF0), Color(0xFF00B4D8)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        )
                      : const LinearGradient(
                          colors: [Color(0xFF15192B), Color(0xFF1D233B)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ))),
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(20),
            topRight: const Radius.circular(20),
            bottomLeft: Radius.circular(msg.isMe ? 20 : 5),
            bottomRight: Radius.circular(msg.isMe ? 5 : 20),
          ),
          boxShadow: isFlashCard
              ? null
              : [
                  BoxShadow(
                    color: (isSticker
                            ? sticker.neonColor
                            : (msg.isMe ? const Color(0xFF0099FF) : Colors.black))
                        .withOpacity(isSticker ? 0.22 : 0.20),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
          border: isFlashCard
              ? null
              : (msg.isFlashScreen
                  ? Border.all(color: const Color(0xFFFF007A), width: 1.6)
                  : (remainingBurnSec != null
                      ? Border.all(color: const Color(0xFFFF9F0A), width: 1.5)
                      : Border.all(
                          color: isSticker
                              ? sticker.neonColor.withOpacity(0.6)
                              : Colors.white.withOpacity(msg.isMe ? 0.14 : 0.08),
                        ))),
        ),
        child: Column(
          crossAxisAlignment: msg.isMe ? CrossAxisAlignment.end : CrossAxisAlignment.start,
          children: [
            if (msg.isFlashScreen || remainingBurnSec != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  spacing: 8,
                  children: [
                    if (msg.isFlashScreen)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.bolt_rounded, color: Color(0xFFFFD60A), size: 14),
                          const SizedBox(width: 3),
                          Text(
                            s.tr('فلش هولوگرافیک', 'Screen Flash'),
                            style: const TextStyle(
                              color: Color(0xFFFFD60A),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    if (msg.cloakMode != null && msg.cloakMode != 'open')
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.shield_rounded, color: Color(0xFF00FFA3), size: 13),
                          const SizedBox(width: 3),
                          Text(
                            msg.cloakMode == 'decoy'
                                ? s.tr('پوشش رمزی', 'Decoy Cloak')
                                : s.tr('پرده لمسی', 'Hold Veil'),
                            style: const TextStyle(
                              color: Color(0xFF00FFA3),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    if (remainingBurnSec != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.local_fire_department_rounded,
                              color: Color(0xFFFF9F0A), size: 14),
                          const SizedBox(width: 2),
                          Text(
                            s.tr('نابودی در ${remainingBurnSec}s', 'Burns in ${remainingBurnSec}s'),
                            style: const TextStyle(
                              color: Color(0xFFFF9F0A),
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),

            if (msg.contentType == ChatContentType.voice) ...[
              InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _playVoiceMessage(msg),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.28),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFBF5AF2)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isPlayingVoice
                            ? Icons.graphic_eq_rounded
                            : Icons.play_circle_fill_rounded,
                        color: const Color(0xFF00FFA3),
                        size: 32,
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              msg.text,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${msg.isCyberPitch ? s.tr("🤖 صدای سایبری • ", "🤖 Cyber Pitch • ") : ""}${msg.isOneTimeVoice ? s.tr("💥 یک‌بارمصرف", "💥 One-Time") : s.tr("پخش", "Play")}',
                              style: const TextStyle(color: Colors.white70, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if (msg.contentType == ChatContentType.flashCard &&
                msg.cardDataJson != null) ...[
              GestureDetector(
                onTap: () => setState(() => _activeFlashHologram = msg),
                onDoubleTap: _sendHeartbeatPulse,
                child: HolographicCardRenderer(
                  data: FlashCardData.fromJsonString(msg.cardDataJson) ??
                      FlashCardData(text: msg.text),
                  isFa: s.isFa,
                  compact: true,
                  reducedMotion:
                      GhostTouchPreferencesService.instance.current.reducedMotion,
                ),
              ),
            ] else if (msg.contentType == ChatContentType.sticker && sticker != null) ...[
              GestureDetector(
                onTap: () => setState(() => _activeFlashHologram = msg),
                onDoubleTap: _sendHeartbeatPulse,
                child: Center(
                  child: Column(
                    children: [
                      GhostStickerArtwork(
                        sticker: sticker.ghostDef,
                        size: 80,
                        reducedMotion: GhostTouchPreferencesService
                            .instance.current.reducedMotion,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        msg.text.trim().isNotEmpty
                            ? msg.text
                            : (s.isFa ? sticker.titleFa : sticker.titleEn),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ] else if ((msg.contentType == ChatContentType.drawing ||
                    msg.contentType == ChatContentType.image) &&
                msg.mediaBase64 != null) ...[
              GestureDetector(
                onTap: () => _openImageLightbox(msg.id, msg.mediaBase64!),
                onDoubleTap: _sendHeartbeatPulse,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    color: const Color(0xFF09090D),
                    constraints: const BoxConstraints(maxHeight: 230),
                    child: Builder(
                      builder: (_) {
                        final bytes = _getDecodedMedia(msg.id, msg.mediaBase64!);
                        if (bytes == null) {
                          return const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white54,
                          );
                        }
                        return Image.memory(
                          bytes,
                          fit: BoxFit.contain,
                          errorBuilder: (_, __, ___) => const Icon(
                            Icons.broken_image_outlined,
                            color: Colors.white54,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (msg.text.trim().isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  msg.text,
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
              ],
            ] else ...[
              maybeBlurContent(buildTextWithOptionalQuote()),
            ],

            if (msg.reactions.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: () {
                  final counts = <String, int>{};
                  for (final emoji in msg.reactions.values) {
                    counts[emoji] = (counts[emoji] ?? 0) + 1;
                  }
                  return counts.entries.map((entry) {
                    final mine = msg.reactions['me'] == entry.key;
                    return GestureDetector(
                      onTap: () => _toggleReaction(msg, entry.key),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: mine
                              ? const Color(0xFF00E5FF).withOpacity(0.24)
                              : Colors.black.withOpacity(0.32),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: mine
                                ? const Color(0xFF00E5FF)
                                : Colors.white24,
                          ),
                        ),
                        child: Text(
                          entry.value > 1
                              ? '${entry.key} ${entry.value}'
                              : entry.key,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11.5,
                          ),
                        ),
                      ),
                    );
                  }).toList();
                }(),
              ),
            ],

            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (msg.isEdited) ...[
                  Text(
                    s.tr('ویرایش‌شده', 'edited'),
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 9.5,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  timeStr,
                  style: const TextStyle(color: Colors.white60, fontSize: 10),
                ),
                if (msg.isMe) ...[
                  const SizedBox(width: 4),
                  if (msg.status == MessageDeliveryStatus.failed)
                    GestureDetector(
                      onTap: () => ref.read(chatSessionProvider.notifier).resendFailedMessage(msg.id),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.error_outline_rounded, color: Color(0xFFFF453A), size: 14),
                          SizedBox(width: 2),
                          Text('تلاش مجدد', style: TextStyle(color: Color(0xFFFF453A), fontSize: 10)),
                        ],
                      ),
                    )
                  else
                    Icon(
                      msg.status == MessageDeliveryStatus.relayed
                          ? Icons.done_all_rounded
                          : (msg.status == MessageDeliveryStatus.sent
                              ? Icons.done_rounded
                              : Icons.schedule_rounded),
                      color: msg.status == MessageDeliveryStatus.relayed
                          ? const Color(0xFF00FFA3)
                          : Colors.white70,
                      size: 13,
                    ),
                ],
              ],
            ),
          ],
        ),
        ),
      ),
      ),
    );
  }
}
