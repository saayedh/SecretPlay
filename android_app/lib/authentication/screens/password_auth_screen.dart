import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import '../../cryptography/crypto_service.dart';
import '../../security/keystore_service.dart';
import '../../security/auto_lock_service.dart';
import '../../contacts/screens/contacts_screen.dart';

class PasswordAuthScreen extends StatefulWidget {
  final bool isFirstTimeSetup;

  const PasswordAuthScreen({super.key, this.isFirstTimeSetup = false});

  @override
  State<PasswordAuthScreen> createState() => _PasswordAuthScreenState();
}

class _PasswordAuthScreenState extends State<PasswordAuthScreen>
    with SingleTickerProviderStateMixin {
  final KeystoreService _keystore = KeystoreService();
  final CryptoService _crypto = CryptoService();
  final LocalAuthentication _localAuth = LocalAuthentication();
  final FocusNode _keyboardFocusNode = FocusNode();

  late final AnimationController _shakeCtrl;

  String _enteredPin = '';
  int _failedAttempts = 0;
  int _lockoutSeconds = 0;
  Timer? _lockoutTimer;
  String? _errorMessage;
  bool _isBusy = false;
  bool _biometricAvailable = false;

  @override
  void initState() {
    super.initState();
    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    AutoLockService().addLockListener(_onAutoLock);
    if (!widget.isFirstTimeSetup && !kIsWeb) {
      _checkBiometricSupport();
    }
  }

  Future<void> _checkBiometricSupport() async {
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (mounted && supported && canCheck) {
        setState(() => _biometricAvailable = true);
      }
    } catch (_) {}
  }

  Future<void> _unlockWithBiometrics() async {
    if (_lockoutSeconds > 0 || _isBusy || widget.isFirstTimeSetup) return;
    AutoLockService().setAuthenticatingBiometrics(true);
    try {
      final ok = await _localAuth.authenticate(
        localizedReason: 'برای باز کردن گاوصندوق فرها (FARHA) اثر انگشت را لمس کنید',
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      AutoLockService().setAuthenticatingBiometrics(false);
      if (ok && mounted) {
        HapticFeedback.mediumImpact();
        await _proceedToApp(decoyMode: false);
      }
    } catch (_) {
      AutoLockService().setAuthenticatingBiometrics(false);
    }
  }

  @override
  void dispose() {
    AutoLockService().removeLockListener(_onAutoLock);
    _enteredPin = '';
    _lockoutTimer?.cancel();
    _shakeCtrl.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _onAutoLock(String reason) {
    if (mounted) {
      setState(() => _enteredPin = '');
    }
  }

  KeyEventResult _handleHardwareKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).maybePop();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.backspace) {
      _onBackspace();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.enter || key == LogicalKeyboardKey.numpadEnter) {
      if (_enteredPin.length == 4) _submit();
      return KeyEventResult.handled;
    }
    final label = event.character ?? key.keyLabel;
    if (label.length == 1) {
      final code = label.codeUnitAt(0);
      if (code >= 48 && code <= 57) {
        _onDigitPressed(label);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  void _startLockout(int seconds) {
    setState(() {
      _lockoutSeconds = seconds;
      _errorMessage = 'تلاش ناموفق بیش از حد. $seconds ثانیه صبر کنید.';
    });
    _lockoutTimer?.cancel();
    _lockoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (_lockoutSeconds <= 1) {
        timer.cancel();
        setState(() {
          _lockoutSeconds = 0;
          _failedAttempts = 0;
          _errorMessage = null;
        });
      } else {
        setState(() {
          _lockoutSeconds--;
          _errorMessage = 'تلاش ناموفق بیش از حد. $_lockoutSeconds ثانیه صبر کنید.';
        });
      }
    });
  }

  void _onDigitPressed(String digit) {
    if (_lockoutSeconds > 0 || _isBusy) return;
    if (_enteredPin.length >= 4) return;
    HapticFeedback.lightImpact();

    setState(() {
      _enteredPin += digit;
      _errorMessage = null;
    });

    if (_enteredPin.length == 4 && !widget.isFirstTimeSetup) {
      _submit();
    }
  }

  void _onBackspace() {
    if (_lockoutSeconds > 0 || _isBusy || _enteredPin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() {
      _enteredPin = _enteredPin.substring(0, _enteredPin.length - 1);
      _errorMessage = null;
    });
  }

  Future<void> _submit() async {
    if (_lockoutSeconds > 0 || _isBusy) return;

    if (_enteredPin.length < 4) {
      setState(() => _errorMessage = 'لطفاً یک پین ۴ رقمی وارد کنید.');
      return;
    }

    final pin = _enteredPin;
    setState(() {
      _isBusy = true;
      _errorMessage = null;
    });

    try {
      if (widget.isFirstTimeSetup) {
        final saltedHash = await _crypto.hashPassphrase(pin);
        await _keystore.savePassphraseHash(saltedHash);
        _enteredPin = '';
        await _proceedToApp(decoyMode: false);
      } else {
        final storedHash = await _keystore.getPassphraseHash();
        final duressHash = await _keystore.getDuressPinHash();

        final isRealPin = storedHash != null &&
            (storedHash == pin || await _crypto.verifyPassphrase(pin, storedHash));
        final isDuressPin = !isRealPin &&
            duressHash != null &&
            duressHash.isNotEmpty &&
            (duressHash == pin || await _crypto.verifyPassphrase(pin, duressHash));

        setState(() => _enteredPin = '');

        if (isRealPin) {
          await _proceedToApp(decoyMode: false);
        } else if (isDuressPin) {
          await _proceedToApp(decoyMode: true);
        } else {
          HapticFeedback.heavyImpact();
          _shakeCtrl.forward(from: 0);
          _failedAttempts++;
          if (_failedAttempts >= 5) {
            _startLockout(15);
          } else {
            setState(() {
              _errorMessage = 'پین اشتباه است ($_failedAttempts/5)';
            });
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _proceedToApp({bool decoyMode = false}) async {
    AutoLockService().unlock(decoyMode: decoyMode);
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 240),
        pageBuilder: (_, animation, __) => const ContactsScreen(),
        transitionsBuilder: (_, animation, __, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _keyboardFocusNode,
      autofocus: true,
      onKeyEvent: _handleHardwareKey,
      child: Scaffold(
        body: Container(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0.0, -0.5),
              radius: 1.15,
              colors: [Color(0xFF151A34), Color(0xFF07080D)],
            ),
          ),
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white60),
                        tooltip: 'بازگشت به بازی (Esc)',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00FFA3).withOpacity(0.10),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: const Color(0xFF00FFA3).withOpacity(0.35),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.shield_rounded,
                                color: Color(0xFF00FFA3), size: 13),
                            SizedBox(width: 5),
                            Text(
                              'ZERO-TRACE VAULT',
                              style: TextStyle(
                                color: Color(0xFF00FFA3),
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 28.0),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Container(
                            width: 72,
                            height: 72,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(
                                colors: [Color(0xFF00FFA3), Color(0xFF00E5FF)],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF00E5FF).withOpacity(0.38),
                                  blurRadius: 24,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: const Icon(
                              Icons.lock_open_rounded,
                              color: Colors.black,
                              size: 34,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            widget.isFirstTimeSetup
                                ? 'انتخاب پین ۴ رقمی ورود'
                                : 'گاوصندوق فرها • FARHA',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.isFirstTimeSetup
                                ? 'یک کد ۴ رقمی ساده برای باز کردن سریع گفتگو انتخاب کنید'
                                : 'پین ۴ رقمی را وارد کنید (یا کلیدهای ۰ تا ۹ کیبورد را بزنید)',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                          ),
                          const SizedBox(height: 26),

                          // Glowing 4-Dot Indicator with Error Shake
                          AnimatedBuilder(
                            animation: _shakeCtrl,
                            builder: (context, child) {
                              final dx = math.sin(_shakeCtrl.value * math.pi * 4) *
                                  12.0 *
                                  (1.0 - _shakeCtrl.value);
                              return Transform.translate(
                                offset: Offset(dx, 0),
                                child: child,
                              );
                            },
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: List.generate(4, (index) {
                                final isFilled = index < _enteredPin.length;
                                final hasErr = _errorMessage != null;
                                final dotColor = hasErr
                                    ? const Color(0xFFFF453A)
                                    : const Color(0xFF00FFA3);
                                return AnimatedContainer(
                                  duration: const Duration(milliseconds: 160),
                                  margin: const EdgeInsets.symmetric(horizontal: 10),
                                  width: isFilled ? 20 : 16,
                                  height: isFilled ? 20 : 16,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isFilled
                                        ? dotColor
                                        : Colors.white.withOpacity(0.08),
                                    border: Border.all(
                                      color: isFilled
                                          ? dotColor
                                          : (hasErr
                                              ? const Color(0xFFFF453A)
                                                  .withOpacity(0.65)
                                              : const Color(0xFF00E5FF)
                                                  .withOpacity(0.45)),
                                      width: 2,
                                    ),
                                    boxShadow: isFilled
                                        ? [
                                            BoxShadow(
                                              color: dotColor.withOpacity(0.6),
                                              blurRadius: 12,
                                            ),
                                          ]
                                        : null,
                                  ),
                                );
                              }),
                            ),
                          ),

                          SizedBox(
                            height: 36,
                            child: Center(
                              child: _errorMessage != null
                                  ? Text(
                                      _errorMessage!,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(
                                        color: Color(0xFFFF453A),
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),

                          // Circular Frosted-Glass Numeric Keypad + Biometric Slot
                          SizedBox(
                            width: 264,
                            child: Column(
                              children: [
                                _buildKeyRow(['1', '2', '3']),
                                const SizedBox(height: 14),
                                _buildKeyRow(['4', '5', '6']),
                                const SizedBox(height: 14),
                                _buildKeyRow(['7', '8', '9']),
                                const SizedBox(height: 14),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                                  children: [
                                    SizedBox(
                                      width: 72,
                                      height: 72,
                                      child: (_biometricAvailable &&
                                              !widget.isFirstTimeSetup)
                                          ? Material(
                                              color: Colors.transparent,
                                              child: InkWell(
                                                borderRadius:
                                                    BorderRadius.circular(36),
                                                onTap: _unlockWithBiometrics,
                                                child: Container(
                                                  decoration: BoxDecoration(
                                                    shape: BoxShape.circle,
                                                    color: const Color(0xFF00E5FF)
                                                        .withOpacity(0.12),
                                                    border: Border.all(
                                                      color: const Color(0xFF00E5FF)
                                                          .withOpacity(0.45),
                                                    ),
                                                  ),
                                                  child: const Icon(
                                                    Icons.fingerprint_rounded,
                                                    color: Color(0xFF00E5FF),
                                                    size: 30,
                                                  ),
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                    _buildDigitButton('0'),
                                    SizedBox(
                                      width: 72,
                                      height: 72,
                                      child: IconButton(
                                        icon: const Icon(
                                          Icons.backspace_outlined,
                                          color: Colors.white70,
                                          size: 24,
                                        ),
                                        onPressed: _onBackspace,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),

                          if (widget.isFirstTimeSetup) ...[
                            const SizedBox(height: 22),
                            SizedBox(
                              width: 240,
                              child: ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF00FFA3),
                                  foregroundColor: Colors.black,
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                onPressed:
                                    (_enteredPin.length == 4 && !_isBusy)
                                        ? _submit
                                        : null,
                                child: const Text(
                                  'ثبت پین و ورود',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w800, fontSize: 15),
                                ),
                              ),
                            ),
                          ],
                        ],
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

  Widget _buildKeyRow(List<String> digits) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: digits.map(_buildDigitButton).toList(),
    );
  }

  Widget _buildDigitButton(String digit) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(36),
        onTap: () => _onDigitPressed(digit),
        child: Container(
          width: 72,
          height: 72,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: Colors.white.withOpacity(0.06),
            border: Border.all(color: Colors.white.withOpacity(0.12)),
          ),
          child: Center(
            child: Text(
              digit,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 26,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
