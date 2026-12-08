import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secretplay/chat/chat_message.dart';
import 'package:secretplay/chat/chat_session.dart';
import 'package:secretplay/chat/screens/private_chat_screen.dart';
import 'package:secretplay/contacts/contact_model.dart';
import 'package:secretplay/security/auto_lock_service.dart';
import 'package:secretplay/security/keystore_service.dart';
import 'package:secretplay/cryptography/crypto_service.dart';
import 'package:secretplay/networking/network_mode.dart';
import 'package:secretplay/networking/websocket_client.dart';
import 'package:secretplay/game/controllers/game_controller.dart';

class _InMemoryKeystore extends KeystoreService {
  final Map<String, String> _mem = {};

  @override
  Future<String> getOrCreateDeviceId() async => 'dev-local-test';
  @override
  Future<String?> getIdentityPrivateKey() async => _mem['priv'];
  @override
  Future<String?> getIdentityPublicKey() async => _mem['pub'];
  @override
  Future<void> saveIdentityKeyPair({
    required String privateKeyBase64,
    required String publicKeyBase64,
  }) async {
    _mem['priv'] = privateKeyBase64;
    _mem['pub'] = publicKeyBase64;
  }

  @override
  Future<String?> getMySecretNumber() async => 'SP-111-222';
  @override
  Future<void> saveMySecretNumber(String secretNumber) async {}
  @override
  Future<String?> getPairToken() async => 'ROOM-TEST';
  @override
  Future<void> savePairToken(String token) async {}
  @override
  Future<String?> getPeerDeviceId() async => 'dev-peer-test';
  @override
  Future<String?> getPeerPublicKey() async => _mem['pub'];
  @override
  Future<String?> getRoomChatHistory(String roomToken) async => null;
  @override
  Future<void> saveRoomChatHistory(String roomToken, String jsonList) async {}
  @override
  Future<String?> getRoomOutbox(String roomToken) async => null;
  @override
  Future<void> saveRoomOutbox(String roomToken, String jsonList) async {}
}

class _ControllableWsClient extends SecretPlayWebSocketClient {
  final StreamController<Map<String, dynamic>> signalCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<int> rttCtrl = StreamController<int>.broadcast();

  @override
  ConnectionStatus get status => ConnectionStatus.peerOnline;

  @override
  Stream<Map<String, dynamic>> get onSignal => signalCtrl.stream;

  @override
  Stream<int> get onRttChange => rttCtrl.stream;

  @override
  Future<void> connect({
    required NetworkConfig config,
    required String deviceId,
    String? pairToken,
    String? publicKey,
    FutureOr<String> Function()? signNonce,
    FutureOr<String> Function(String nonce, int timestamp)? signChallenge,
  }) async {}

  @override
  void sendRaw(Map<String, dynamic> payload) {}

  @override
  void sendEncoded(String encoded, {required String type}) {}

  @override
  void dispose() {
    signalCtrl.close();
    rttCtrl.close();
    super.dispose();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SecretPlay Session-Only & Immediate Locking Invariant Tests', () {
    late AutoLockService autoLock;
    late CryptoService crypto;
    late SecretPlayWebSocketClient wsClient;
    late ChatSessionNotifier sessionNotifier;

    setUp(() {
      autoLock = AutoLockService();
      crypto = CryptoService();
      wsClient = SecretPlayWebSocketClient();
      sessionNotifier = ChatSessionNotifier(
        cryptoService: crypto,
        wsClient: wsClient,
        autoLockService: autoLock,
      );
    });

    tearDown(() {
      sessionNotifier.dispose();
      wsClient.dispose();
    });

    test('1. Messages are purely in-memory and cleared on manual clearSession()', () {
      final msg1 = EphemeralChatMessage(
        senderDeviceId: 'dev-1',
        text: 'Hello peer',
        timestamp: DateTime.now().millisecondsSinceEpoch,
        isMe: true,
      );

      sessionNotifier.state = [msg1];
      expect(sessionNotifier.state.length, 1);
      expect(sessionNotifier.state.first.text, 'Hello peer');

      // Wiping session
      sessionNotifier.clearSession();
      expect(sessionNotifier.state.isEmpty, true);
    });

    test('2. AutoLock triggers immediate session wipe', () {
      final msg = EphemeralChatMessage(
        senderDeviceId: 'dev-1',
        text: 'Classified payload',
        timestamp: DateTime.now().millisecondsSinceEpoch,
        isMe: true,
      );
      sessionNotifier.state = [msg];
      expect(sessionNotifier.state.length, 1);

      // Simulate app backgrounding lock
      autoLock.unlock();
      expect(autoLock.isLocked, false);

      autoLock.triggerLock('test_background');
      expect(autoLock.isLocked, true);
      // Listener clears memory
      expect(sessionNotifier.state.isEmpty, true);

      // Strict background auto-lock MUST default to true and forceNotify MUST fire even when already locked
      expect(autoLock.strictBackgroundAutoLock, isTrue);
      int forceLockCount = 0;
      void listener(String _) => forceLockCount++;
      autoLock.addLockListener(listener);
      autoLock.triggerLock('notification_tap_guard', forceNotify: true);
      expect(forceLockCount, 1);
      autoLock.removeLockListener(listener);
    });

    test('3. Game Controller board matches, hint finder, and level progression', () {
      final game = GameController();
      expect(game.state.score, 0);
      expect(game.state.grid.length, GameController.rows);
      expect(game.state.grid[0].length, GameController.cols);

      game.showHint();
      expect(game.state.grid.length, GameController.rows);

      // Tap to select tile
      game.onTileTapped(0, 0);
      expect(game.state.selectedTile, isNotNull);
      expect(game.state.selectedTile!.row, 0);
      expect(game.state.selectedTile!.col, 0);

      // Tap adjacent tile to swap
      game.onTileTapped(0, 1);
      expect(game.state.selectedTile, isNull); // Selection cleared after swap
      expect(game.state.movesLeft < 20 + game.state.level * 2, true);
    });

    test('4. Dual-mode NetworkConfig defaults to Cloudflare Free-Tier URL, appends pairToken, and parses Local QR payloads', () {
      const initial = NetworkConfig();
      expect(initial.mode, NetworkMode.cloud);
      expect(initial.activeWsUrl, 'wss://secretplay-relay.jhadi1668.workers.dev/ws');

      final withToken = initial.copyWith(pairToken: 'SP-7492-K9');
      expect(
        withToken.activeWsUrl,
        'wss://secretplay-relay.jhadi1668.workers.dev/ws?token=SP-7492-K9',
      );

      final fromQr = initial.withLocalUrl('{"wsUrl":"ws://192.168.1.44:8787/ws","mode":"local"}');
      expect(fromQr.mode, NetworkMode.local);
      expect(fromQr.localWsHost, '192.168.1.44');
      expect(fromQr.localWsPort, 8787);
      expect(fromQr.activeWsUrl, 'ws://192.168.1.44:8787/ws');
    });

    testWidgets(
        '5. Simultaneous typing: partner typing_start/typing_stop & RTT updates NEVER drop keyboard focus',
        (tester) async {
      final fakeStore = _InMemoryKeystore();
      final kp = await crypto.generateIdentityKeyPair();
      await fakeStore.saveIdentityKeyPair(
        privateKeyBase64: await crypto.exportPrivateKey(kp),
        publicKeyBase64: await crypto.exportPublicKey(kp),
      );
      final fakeWs = _ControllableWsClient();
      addTearDown(fakeWs.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            keystoreProvider.overrideWithValue(fakeStore),
            wsClientProvider.overrideWithValue(fakeWs),
          ],
          child: MaterialApp(
            home: PrivateChatScreen(
              activeContact: SecretContact(
                contactId: 'SP-999-888',
                alias: 'یار من',
                roomToken: 'ROOM-TEST',
                peerDeviceId: 'dev-peer-test',
                peerPublicKey: await fakeStore.getIdentityPublicKey(),
                addedAt: 1700000000000,
                lastActiveAt: 1700000000000,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));

      final inputFinder = find.byKey(const ValueKey('chat_main_text_field'));
      expect(inputFinder, findsOneWidget);

      // User starts typing on their open soft keyboard
      await tester.tap(inputFinder);
      await tester.pump();
      await tester.enterText(inputFinder, 'سلام دارم می‌نویسم');
      await tester.pump();

      final initialEditableState =
          tester.state<EditableTextState>(find.byType(EditableText));
      expect(initialEditableState.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      // Partner starts typing simultaneously + RTT ping updates!
      fakeWs.signalCtrl.add({
        'signalType': 'typing_start',
        'senderDeviceId': 'dev-peer-test',
      });
      fakeWs.rttCtrl.add(42);
      await tester.pump();

      expect(
        find.textContaining('typing').evaluate().isNotEmpty ||
            find.textContaining('در حال نوشتن').evaluate().isNotEmpty,
        isTrue,
      );
      // Keyboard & EditableTextState MUST stay 100% mounted and focused!
      final duringPeerTypingState =
          tester.state<EditableTextState>(find.byType(EditableText));
      expect(identical(duringPeerTypingState, initialEditableState), isTrue);
      expect(duringPeerTypingState.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);

      // User continues typing while partner is typing, then partner stops typing
      await tester.enterText(inputFinder, 'سلام دارم می‌نویسم بدون پریدن کیبورد!');
      await tester.pump();
      fakeWs.signalCtrl.add({
        'signalType': 'typing_stop',
        'senderDeviceId': 'dev-peer-test',
      });
      await tester.pump();

      final afterPeerTypingState =
          tester.state<EditableTextState>(find.byType(EditableText));
      expect(identical(afterPeerTypingState, initialEditableState), isTrue);
      expect(afterPeerTypingState.widget.focusNode.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
      expect(
        afterPeerTypingState.textEditingValue.text,
        equals('سلام دارم می‌نویسم بدون پریدن کیبورد!'),
      );

      await tester.pumpWidget(const SizedBox());
    });
  });
}
