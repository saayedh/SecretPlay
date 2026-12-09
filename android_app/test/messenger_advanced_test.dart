import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secretplay/chat/chat_message.dart';
import 'package:secretplay/chat/chat_session.dart';
import 'package:secretplay/chat/screens/private_chat_screen.dart';
import 'package:secretplay/contacts/contact_model.dart';
import 'package:secretplay/cryptography/crypto_service.dart';
import 'package:secretplay/networking/network_mode.dart';
import 'package:secretplay/networking/websocket_client.dart';
import 'package:secretplay/security/auto_lock_service.dart';
import 'package:secretplay/security/keystore_service.dart';

class _MemKeystore extends KeystoreService {
  final Map<String, String> _mem = {};
  String? roomHistoryJson;

  @override
  Future<String> getOrCreateDeviceId() async => 'dev-local-adv';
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
  Future<String?> getMySecretNumber() async => 'SP-222-333';
  @override
  Future<void> saveMySecretNumber(String secretNumber) async {}
  @override
  Future<String?> getPairToken() async => 'ROOM-ADV';
  @override
  Future<void> savePairToken(String token) async {}
  @override
  Future<String?> getPeerDeviceId() async => 'dev-peer-adv';
  @override
  Future<String?> getPeerPublicKey() async => _mem['pub'];
  @override
  Future<String?> getRoomChatHistory(String roomToken) async => roomHistoryJson;
  @override
  Future<void> saveRoomChatHistory(String roomToken, String jsonList) async {
    roomHistoryJson = jsonList;
  }

  @override
  Future<String?> getRoomOutbox(String roomToken) async => null;
  @override
  Future<void> saveRoomOutbox(String roomToken, String jsonList) async {}
}

class _FakeWsClient extends SecretPlayWebSocketClient {
  final StreamController<Map<String, dynamic>> signalCtrl =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<int> rttCtrl = StreamController<int>.broadcast();
  final List<Map<String, dynamic>> sentRawPayloads = [];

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
  void sendRaw(Map<String, dynamic> payload) {
    sentRawPayloads.add(payload);
  }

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

  group('Messenger Advanced Features', () {
    test('EphemeralChatMessage serializes reactions & isEdited and loads legacy JSON safely', () {
      final msg = EphemeralChatMessage(
        id: 'm-1',
        senderDeviceId: 'dev-1',
        text: 'Edited secret text',
        timestamp: 1700000000000,
        isMe: true,
        status: MessageDeliveryStatus.relayed,
        reactions: const {'me': '❤️', 'peer': '🔥'},
        isEdited: true,
      );

      final encoded = msg.toStorageJson();
      final decoded = EphemeralChatMessage.fromStorageJson(encoded);
      expect(decoded.id, 'm-1');
      expect(decoded.text, 'Edited secret text');
      expect(decoded.reactions, {'me': '❤️', 'peer': '🔥'});
      expect(decoded.isEdited, isTrue);

      // Legacy message JSON without reactions or isEdited
      final legacy = EphemeralChatMessage.fromStorageJson({
        'id': 'm-legacy',
        'senderDeviceId': 'peer',
        'text': 'Legacy msg',
        'timestamp': 1700000000001,
        'isMe': false,
      });
      expect(legacy.reactions, isEmpty);
      expect(legacy.isEdited, isFalse);
    });

    test('ChatSessionNotifier toggleReaction & applyRemoteEdit mutate state cleanly', () {
      final crypto = CryptoService();
      final ws = _FakeWsClient();
      final notifier = ChatSessionNotifier(
        cryptoService: crypto,
        wsClient: ws,
        autoLockService: AutoLockService(),
        keystore: _MemKeystore(),
      );
      addTearDown(() {
        notifier.dispose();
        ws.dispose();
      });

      notifier.state = [
        EphemeralChatMessage(
          id: 'msg-1',
          senderDeviceId: 'dev-1',
          text: 'Original',
          timestamp: 1700000000000,
          isMe: true,
        ),
      ];

      // Add me & peer reactions
      notifier.toggleReaction('msg-1', '❤️', actor: 'me');
      notifier.toggleReaction('msg-1', '😂', actor: 'peer');
      expect(notifier.state.first.reactions, {'me': '❤️', 'peer': '😂'});

      // Switch me reaction to 🔥
      notifier.toggleReaction('msg-1', '🔥', actor: 'me');
      expect(notifier.state.first.reactions['me'], '🔥');

      // Toggle same emoji removes actor reaction
      notifier.toggleReaction('msg-1', '🔥', actor: 'me');
      expect(notifier.state.first.reactions.containsKey('me'), isFalse);
      expect(notifier.state.first.reactions['peer'], '😂');

      // Apply edit
      notifier.applyRemoteEdit('msg-1', 'Updated securely');
      expect(notifier.state.first.text, 'Updated securely');
      expect(notifier.state.first.isEdited, isTrue);
    });

    testWidgets(
        'PrivateChatScreen renders quotes/reactions/edited, toggles blur & search, handles live msg_react/msg_delete without overflow or focus loss',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 844));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final crypto = CryptoService();
      final fakeStore = _MemKeystore();
      final kp = await crypto.generateIdentityKeyPair();
      await fakeStore.saveIdentityKeyPair(
        privateKeyBase64: await crypto.exportPrivateKey(kp),
        publicKeyBase64: await crypto.exportPublicKey(kp),
      );
      fakeStore.roomHistoryJson = jsonEncode([
        EphemeralChatMessage(
          id: 'msg-q1',
          senderDeviceId: 'dev-local-adv',
          text: '╭ ↩️ سلام خوبی؟\nآره عالی‌ام!',
          timestamp: 1700000000000,
          isMe: true,
          status: MessageDeliveryStatus.relayed,
          reactions: const {'me': '❤️', 'peer': '❤️'},
          isEdited: true,
        ).toStorageJson(),
        EphemeralChatMessage(
          id: 'msg-p2',
          senderDeviceId: 'dev-peer-adv',
          text: 'Second secret message',
          timestamp: 1700000005000,
          isMe: false,
          status: MessageDeliveryStatus.relayed,
        ).toStorageJson(),
      ]);

      final fakeWs = _FakeWsClient();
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
                contactId: 'SP-222-333',
                alias: 'یار',
                roomToken: 'ROOM-ADV',
                peerDeviceId: 'dev-peer-adv',
                peerPublicKey: await fakeStore.getIdentityPublicKey(),
                addedAt: 1700000000000,
                lastActiveAt: 1700000000000,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 150));

      // Verify quote block, reaction count pill, and edited label render with zero overflow
      expect(find.text('سلام خوبی؟'), findsOneWidget);
      expect(find.text('آره عالی‌ام!'), findsOneWidget);
      expect(find.text('❤️ 2'), findsOneWidget);
      expect(
        find.text('edited').evaluate().isNotEmpty ||
            find.text('ویرایش‌شده').evaluate().isNotEmpty,
        isTrue,
      );
      expect(tester.takeException(), isNull);

      // Focus main chat input field and enter text
      final inputFinder = find.byKey(const ValueKey('chat_main_text_field'));
      await tester.tap(inputFinder);
      await tester.pump();
      await tester.enterText(inputFinder, 'در حال تایپ امن');
      await tester.pump();

      final initialEditable =
          tester.state<EditableTextState>(find.byType(EditableText));
      expect(initialEditable.widget.focusNode.hasFocus, isTrue);

      // Toggle Privacy Blur via AppBar eye icon
      await tester.tap(find.byIcon(Icons.visibility_off_rounded));
      await tester.pump();
      expect(find.byIcon(Icons.visibility_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Keyboard focus MUST stay intact during Privacy Blur toggle + live typing + msg_react + msg_delete
      fakeWs.signalCtrl.add({
        'signalType': 'typing_start',
        'senderDeviceId': 'dev-peer-adv',
      });
      fakeWs.signalCtrl.add({
        'signalType': 'msg_react',
        'msgId': 'msg-q1',
        'emoji': '🔥',
        'senderDeviceId': 'dev-peer-adv',
      });
      fakeWs.signalCtrl.add({
        'signalType': 'msg_delete',
        'msgId': 'msg-p2',
        'senderDeviceId': 'dev-peer-adv',
      });
      await tester.pump();

      expect(find.text('Second secret message'), findsNothing);
      final currentEditable = tester.state<EditableTextState>(
        find.descendant(of: inputFinder, matching: find.byType(EditableText)),
      );
      expect(identical(currentEditable, initialEditable), isTrue);
      expect(currentEditable.widget.focusNode.hasFocus, isTrue);

      // Open Search from Overflow Menu without crash/overflow
      await tester.tap(find.byIcon(Icons.more_vert_rounded));
      await tester.pumpAndSettle();
      final searchMenuItem = find.textContaining('Search').evaluate().isNotEmpty
          ? find.textContaining('Search')
          : find.textContaining('جستجو');
      await tester.tap(searchMenuItem.first);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('chat_search_slot')), findsOneWidget);
      expect(find.byIcon(Icons.search_rounded), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
