import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../chat/widgets/cyber_sticker_sheet.dart';
import '../ghost_touch_theme.dart';
import '../models/hologram_models.dart';
import '../stickers/ghost_sticker_catalog.dart';
import '../stickers/ghost_sticker_painter.dart';

class PresenceScenarioPreset {
  final String id;
  final String stickerId;
  final String titleFa;
  final String titleEn;
  final String captionFa;
  final String captionEn;
  final GhostCloakMode recommendedCloak;
  final GhostVibePattern vibePattern;
  final HologramStyle hologramStyle;
  final bool isPresenceCheck;
  final String decoyTitleFa;

  const PresenceScenarioPreset({
    required this.id,
    required this.stickerId,
    required this.titleFa,
    required this.titleEn,
    required this.captionFa,
    required this.captionEn,
    required this.recommendedCloak,
    required this.vibePattern,
    required this.hologramStyle,
    this.isPresenceCheck = false,
    this.decoyTitleFa = '⚡ FARHA • همگام‌سازی انرژی مرحله',
  });
}

/// Flagship Out-of-App Presence & Security-Cloaked Screen Projection Studio.
///
/// Designed specifically for signaling presence, checking if the partner is safe to talk,
/// or projecting an animated sticker + custom text onto the partner's phone screen when
/// they are NOT inside the app — with anti-shoulder-surfing Privacy Veils & Decoy Codes!
class PresenceBeaconStudio extends StatefulWidget {
  final bool isFa;

  const PresenceBeaconStudio({super.key, required this.isFa});

  static Future<CyberStickerSelection?> show(
    BuildContext context, {
    required bool isFa,
  }) {
    return showModalBottomSheet<CyberStickerSelection>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PresenceBeaconStudio(isFa: isFa),
    );
  }

  static const List<PresenceScenarioPreset> presets = [
    PresenceScenarioPreset(
      id: 'safe_check',
      stickerId: 'presence_safe_check',
      titleFa: '🛡️ چک امنیتی حضور',
      titleEn: '🛡️ Safe-to-Talk Check',
      captionFa: 'الان شرایطت امنه؟ یه نشونه با دکمه‌های پایین بده 🤫',
      captionEn: 'Is it safe to talk right now? Tap a status pill below 🤫',
      recommendedCloak: GhostCloakMode.veil,
      vibePattern: GhostVibePattern.softWave,
      hologramStyle: HologramStyle.digitalWave,
      isPresenceCheck: true,
      decoyTitleFa: '⚡ FARHA • همگام‌سازی انرژی مرحله',
    ),
    PresenceScenarioPreset(
      id: 'online_now',
      stickerId: 'presence_online_beacon',
      titleFa: '🟢 من آنلاینم بیا پیشم',
      titleEn: "🟢 I'm Online — Join Me",
      captionFa: 'من الان داخل فرها منتظرتم، هر وقت تونستی بیا ✨',
      captionEn: "I'm online waiting for you whenever you're free ✨",
      recommendedCloak: GhostCloakMode.veil,
      vibePattern: GhostVibePattern.morseLove,
      hologramStyle: HologramStyle.particleAssembly,
      isPresenceCheck: true,
      decoyTitleFa: '🎯 FARHA • چالش امتیازی جدید آماده شد',
    ),
    PresenceScenarioPreset(
      id: 'morse_secret',
      stickerId: 'presence_morse_heart',
      titleFa: '💓••— کد مورس دوستت دارم',
      titleEn: '💓••— Secret Morse Love',
      captionFa: 'فقط خواستم بی‌صدا بدونی به یادتم ❤️',
      captionEn: 'Just a secret pulse to say you are in my heart ❤️',
      recommendedCloak: GhostCloakMode.decoy,
      vibePattern: GhostVibePattern.morseLove,
      hologramStyle: HologramStyle.floatingHeart,
      decoyTitleFa: '🔋 بهینه‌سازی هوشمند مصرف انرژی (۹۸٪)',
    ),
    PresenceScenarioPreset(
      id: 'vault_waiting',
      stickerId: 'presence_encrypted_seal',
      titleFa: '🔐 پیام مهم در گاوصندوق',
      titleEn: '🔐 Vault Message Waiting',
      captionFa: 'یک پیام مهم برات توی چت گذاشتم، سر فرصت ببین 🔐',
      captionEn: 'Left an important note in the vault — check when safe 🔐',
      recommendedCloak: GhostCloakMode.decoy,
      vibePattern: GhostVibePattern.doubleShock,
      hologramStyle: HologramStyle.neonDrawingReveal,
      decoyTitleFa: '☁️ همگام‌سازی ابری FARHA تکمیل شد',
    ),
    PresenceScenarioPreset(
      id: 'miss_you',
      stickerId: 'presence_miss_you',
      titleFa: '❤️‍🔥 دلم تنگ شده',
      titleEn: '❤️‍🔥 Missing You',
      captionFa: 'دلم خیلی برات تنگ شده همین الان ✨',
      captionEn: 'Missing you so much right now ✨',
      recommendedCloak: GhostCloakMode.veil,
      vibePattern: GhostVibePattern.heartbeat,
      hologramStyle: HologramStyle.floatingHeart,
    ),
    PresenceScenarioPreset(
      id: 'thinking_now',
      stickerId: 'presence_right_now',
      titleFa: '💭 همین لحظه به فکرتم',
      titleEn: '💭 Thinking of You',
      captionFa: 'یهو یادت افتادم، لبخند اومد رو لبم 💜',
      captionEn: 'Thought of you out of nowhere and smiled 💜',
      recommendedCloak: GhostCloakMode.open,
      vibePattern: GhostVibePattern.softWave,
      hologramStyle: HologramStyle.cosmicPortal,
    ),
    PresenceScenarioPreset(
      id: 'secret_knock',
      stickerId: 'presence_secret_knock',
      titleFa: '🔑 تق‌تق رمزی پشت در',
      titleEn: '🔑 Secret Knock',
      captionFa: 'تق‌تق... بیداری؟ اگه هستی یه علامت بده 👀',
      captionEn: 'Knock knock... awake? Send a quick sign 👀',
      recommendedCloak: GhostCloakMode.veil,
      vibePattern: GhostVibePattern.morseLove,
      hologramStyle: HologramStyle.holographicCard,
      isPresenceCheck: true,
    ),
    PresenceScenarioPreset(
      id: 'be_there_soon',
      stickerId: 'presence_coffee_sync',
      titleFa: '☕ چند دقیقه دیگه میام',
      titleEn: '☕ Be Right There',
      captionFa: 'تا چند دقیقه دیگه کارم تموم میشه و میام پیشت ☕💖',
      captionEn: 'Wrapping up in a few minutes — coming right to you ☕💖',
      recommendedCloak: GhostCloakMode.open,
      vibePattern: GhostVibePattern.softWave,
      hologramStyle: HologramStyle.floatingSticker,
    ),
    PresenceScenarioPreset(
      id: 'warm_hug',
      stickerId: 'presence_virtual_hug',
      titleFa: '🫂 بغل انرژی از راه دور',
      titleEn: '🫂 Warm Remote Hug',
      captionFa: 'یه بغل گرم و کلی انرژی مثبت برای امروزت 🫂✨',
      captionEn: 'Sending you a warm hug and positive energy 🫂✨',
      recommendedCloak: GhostCloakMode.open,
      vibePattern: GhostVibePattern.heartbeat,
      hologramStyle: HologramStyle.surpriseBurst,
    ),
    PresenceScenarioPreset(
      id: 'urgent_flare',
      stickerId: 'presence_urgent_flare',
      titleFa: '🚨 کار فوری دارم بیا!',
      titleEn: '🚨 Urgent — Come Quick!',
      captionFa: 'هر وقت دیدی سریع بیا داخل فرها، کار فوری دارم ⚡',
      captionEn: 'Open FARHA as soon as you see this — urgent! ⚡',
      recommendedCloak: GhostCloakMode.decoy,
      vibePattern: GhostVibePattern.doubleShock,
      hologramStyle: HologramStyle.digitalWave,
      isPresenceCheck: true,
      decoyTitleFa: '🎯 FARHA • رکورد مرحله ویژه شکسته شد!',
    ),
    PresenceScenarioPreset(
      id: 'goodnight',
      stickerId: 'presence_moon_whisper',
      titleFa: '🌙 شب‌بخیر رویایی',
      titleEn: '🌙 Sweet Goodnight',
      captionFa: 'شب‌بخیر قشنگم، خواب‌های خوب ببینی 🌙✨',
      captionEn: 'Goodnight, sweet dreams tonight 🌙✨',
      recommendedCloak: GhostCloakMode.veil,
      vibePattern: GhostVibePattern.softWave,
      hologramStyle: HologramStyle.cosmicPortal,
    ),
    PresenceScenarioPreset(
      id: 'morning_sun',
      stickerId: 'presence_sun_hello',
      titleFa: '☀️ صبح‌بخیر پرانرژی',
      titleEn: '☀️ Bright Good Morning',
      captionFa: 'صبحت بخیر! روز فوق‌العاده‌ای داشته باشی ☀️🧡',
      captionEn: 'Good morning! Wishing you a radiant day ☀️🧡',
      recommendedCloak: GhostCloakMode.open,
      vibePattern: GhostVibePattern.heartbeat,
      hologramStyle: HologramStyle.surpriseBurst,
    ),
  ];

  @override
  State<PresenceBeaconStudio> createState() => _PresenceBeaconStudioState();
}

class _PresenceBeaconStudioState extends State<PresenceBeaconStudio>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  late final TextEditingController _captionCtrl;

  late PresenceScenarioPreset _activePreset;
  late GhostStickerDef _selectedSticker;
  late GhostCloakMode _cloakMode;
  late GhostVibePattern _vibePattern;
  late HologramStyle _hologramStyle;
  late String _decoyTitle;
  late bool _isPresenceCheck;
  int _durationSec = 9;
  bool _previewAsStranger = false;

  static const List<String> _decoyOptionsFa = [
    '⚡ FARHA • همگام‌سازی انرژی مرحله',
    '🔋 بهینه‌سازی هوشمند مصرف باتری (۹۸٪)',
    '☁️ همگام‌سازی ابری FARHA تکمیل شد',
    '🎯 جایزه روزانه مرحله بعد فعال شد',
  ];

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat();
    _activePreset = PresenceBeaconStudio.presets.first;
    _selectedSticker = GhostStickerCatalog.findById(_activePreset.stickerId);
    _cloakMode = _activePreset.recommendedCloak;
    _vibePattern = _activePreset.vibePattern;
    _hologramStyle = _activePreset.hologramStyle;
    _decoyTitle = _activePreset.decoyTitleFa;
    _isPresenceCheck = _activePreset.isPresenceCheck;
    _previewAsStranger = _cloakMode != GhostCloakMode.open;
    _captionCtrl = TextEditingController(
      text: widget.isFa ? _activePreset.captionFa : _activePreset.captionEn,
    );
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _captionCtrl.dispose();
    super.dispose();
  }

  void _applyPreset(PresenceScenarioPreset preset) {
    HapticFeedback.selectionClick();
    setState(() {
      _activePreset = preset;
      _selectedSticker = GhostStickerCatalog.findById(preset.stickerId);
      _cloakMode = preset.recommendedCloak;
      _vibePattern = preset.vibePattern;
      _hologramStyle = preset.hologramStyle;
      _decoyTitle = preset.decoyTitleFa;
      _isPresenceCheck = preset.isPresenceCheck;
      _captionCtrl.text = widget.isFa ? preset.captionFa : preset.captionEn;
      _previewAsStranger = preset.recommendedCloak != GhostCloakMode.open;
    });
  }

  void _sendNow() {
    HapticFeedback.mediumImpact();
    Navigator.of(context).pop(
      CyberStickerSelection(
        sticker: CyberSticker.fromGhostDef(_selectedSticker),
        flashOnScreen: true,
        hologramStyle: _hologramStyle,
        durationSec: _durationSec,
        customCaption: _captionCtrl.text.trim(),
        cloakMode: _cloakMode,
        vibePattern: _vibePattern,
        decoyTitle: _decoyTitle,
        isPresenceCheck: _isPresenceCheck,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isFa = widget.isFa;
    final screenH = MediaQuery.of(context).size.height;
    final accent = _selectedSticker.primaryColor;
    final presenceStickers =
        GhostStickerCatalog.byCategory(GhostStickerCategory.presence);

    return Directionality(
      textDirection: isFa ? TextDirection.rtl : TextDirection.ltr,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Container(
          height: screenH * 0.88,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF141830), GhostPalette.deepSpace],
            ),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border(
              top: BorderSide(color: accent.withOpacity(0.85), width: 1.8),
            ),
          ),
          child: Column(
            children: [
              Container(
                width: 46,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              // Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent.withOpacity(0.18),
                        border: Border.all(color: accent.withOpacity(0.55)),
                      ),
                      child: Icon(Icons.radar_rounded, color: accent, size: 20),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isFa
                                ? 'اعلام حضور هوشمند و استیکر امنیتی روی صفحه'
                                : 'FARHA Stealth Presence & Screen Studio',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            isFa
                                ? 'مخصوص زمانی که طرف مقابل بیرون از برنامه است (ضدنگاه غریبه)'
                                : 'Project stickers & coded presence outside the app safely',
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.58),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white60),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(14, 2, 14, 14),
                  children: [
                    // 1. Live Dual-Persona Preview Stage (Partner View vs Bystander View!)
                    GhostGlassCard(
                      accentColor: accent,
                      borderRadius: 22,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Row(
                                  children: [
                                    Icon(
                                      _previewAsStranger
                                          ? Icons.visibility_off_rounded
                                          : Icons.visibility_rounded,
                                      size: 15,
                                      color: _previewAsStranger
                                          ? GhostPalette.amberGold
                                          : GhostPalette.neonGreen,
                                    ),
                                    const SizedBox(width: 5),
                                    Flexible(
                                      child: Text(
                                        _previewAsStranger
                                            ? (isFa
                                                ? 'نمای دید غریبه (قبل از لمس رمزی)'
                                                : 'Stranger View (Cloaked)')
                                            : (isFa
                                                ? 'نمای بازشده برای یار شما ✨'
                                                : 'Partner Revealed View ✨'),
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: _previewAsStranger
                                              ? GhostPalette.amberGold
                                              : GhostPalette.neonGreen,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (_cloakMode != GhostCloakMode.open) ...[
                                const SizedBox(width: 6),
                                InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () => setState(() =>
                                      _previewAsStranger = !_previewAsStranger),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withOpacity(0.08),
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(color: Colors.white24),
                                    ),
                                    child: Text(
                                      _previewAsStranger
                                          ? (isFa
                                              ? '🔓 تست رمزگشایی'
                                              : '🔓 Test Reveal')
                                          : (isFa
                                              ? '🔒 تست دید غریبه'
                                              : '🔒 Test Cloak'),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (_previewAsStranger &&
                              _cloakMode != GhostCloakMode.open)
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 16),
                              decoration: BoxDecoration(
                                color: const Color(0xFF0C1020),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: accent.withOpacity(0.45),
                                ),
                              ),
                              child: Column(
                                children: [
                                  Icon(
                                    _cloakMode == GhostCloakMode.decoy
                                        ? Icons.bolt_rounded
                                        : Icons.fingerprint_rounded,
                                    color: accent,
                                    size: 36,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    _decoyTitle,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w800,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    isFa
                                        ? 'نگه‌داشتن انگشت (۱ ثانیه) یا دابل‌تپ برای مشاهده پیام محرمانه 🔐'
                                        : 'Hold 1s or Double-Tap to reveal secret hologram 🔐',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 10.5,
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            Row(
                              children: [
                                GhostStickerArtwork(
                                  sticker: _selectedSticker,
                                  size: 82,
                                  sharedAnimation: _animCtrl,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        isFa
                                            ? _selectedSticker.titleFa
                                            : _selectedSticker.titleEn,
                                        style: TextStyle(
                                          color: accent,
                                          fontSize: 13,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        _captionCtrl.text.trim().isEmpty
                                            ? (isFa
                                                ? _selectedSticker.titleFa
                                                : _selectedSticker.titleEn)
                                            : _captionCtrl.text,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          height: 1.35,
                                        ),
                                      ),
                                      if (_isPresenceCheck) ...[
                                        const SizedBox(height: 6),
                                        Wrap(
                                          spacing: 4,
                                          children: [
                                            _miniReplyPreview('🟢 آزادم'),
                                            _miniReplyPreview('⏳ ۵ دقیقه'),
                                            _miniReplyPreview('🔴 پیش جمع‌ام'),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 2. Ready-Made Smart Presence Scenarios
                    Text(
                      isFa
                          ? '۱. سناریوهای آماده اعلام حضور بیرون از برنامه:'
                          : '1. Smart Out-of-App Presence Scenarios:',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: PresenceBeaconStudio.presets.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 7),
                        itemBuilder: (_, idx) {
                          final p = PresenceBeaconStudio.presets[idx];
                          final active = _activePreset.id == p.id;
                          return ChoiceChip(
                            label: Text(
                              isFa ? p.titleFa : p.titleEn,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: active
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                              ),
                            ),
                            selected: active,
                            selectedColor: accent.withOpacity(0.32),
                            onSelected: (_) => _applyPreset(p),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 3. Pick Any Presence Vector Sticker
                    Text(
                      isFa
                          ? '۲. انتخاب استیکر متحرک حضور (${presenceStickers.length} طرح):'
                          : '2. Presence Animated Vector Artwork:',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      height: 68,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: presenceStickers.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, idx) {
                          final st = presenceStickers[idx];
                          final selected = st.id == _selectedSticker.id;
                          return GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedSticker = st);
                            },
                            child: AnimatedContainer(
                              duration: GhostMotion.microTap,
                              width: 64,
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: selected
                                    ? st.primaryColor.withOpacity(0.24)
                                    : Colors.white.withOpacity(0.04),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: selected
                                      ? st.primaryColor
                                      : Colors.white12,
                                  width: selected ? 1.6 : 1.0,
                                ),
                              ),
                              child: GhostStickerArtwork(
                                sticker: st,
                                size: 46,
                                sharedAnimation: _animCtrl,
                              ),
                            ),
                          );
                        },
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 4. Custom Screen Text Input
                    Text(
                      isFa
                          ? '۳. متن همراه استیکر روی صفحه گوشی طرف مقابل:'
                          : '3. Live Screen Message Text:',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _captionCtrl,
                      maxLines: 2,
                      minLines: 1,
                      onChanged: (_) => setState(() {}),
                      style: const TextStyle(color: Colors.white, fontSize: 13.5),
                      decoration: InputDecoration(
                        hintText: isFa
                            ? 'متنی که همراه استیکر روی صفحه باز می‌شود...'
                            : 'Message displayed with the sticker...',
                        hintStyle: const TextStyle(
                            color: Colors.white38, fontSize: 12),
                        suffixIcon: _captionCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear_rounded,
                                    color: Colors.white54, size: 18),
                                onPressed: () {
                                  _captionCtrl.clear();
                                  setState(() {});
                                },
                              )
                            : null,
                        filled: true,
                        fillColor: const Color(0xFF161B30),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: accent.withOpacity(0.4)),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // 5. Security Cloak Mode Selector
                    Text(
                      isFa
                          ? '۴. حالت امنیتی نمایش بیرون از برنامه (ضدنگاه اطرافیان):'
                          : '4. Out-of-App Security Cloak Level:',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: GhostCloakMode.values.map((mode) {
                        final selected = _cloakMode == mode;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(12),
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _cloakMode = mode;
                                  _previewAsStranger =
                                      mode != GhostCloakMode.open;
                                });
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    vertical: 9, horizontal: 6),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? GhostPalette.electricCyan
                                          .withOpacity(0.20)
                                      : Colors.white.withOpacity(0.04),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: selected
                                        ? GhostPalette.electricCyan
                                        : Colors.white12,
                                  ),
                                ),
                                child: Column(
                                  children: [
                                    Icon(
                                      mode.icon,
                                      size: 18,
                                      color: selected
                                          ? GhostPalette.electricCyan
                                          : Colors.white60,
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      mode.shortLabel(isFa),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: selected
                                            ? Colors.white
                                            : Colors.white70,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),

                    if (_cloakMode != GhostCloakMode.open) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _decoyOptionsFa.map((title) {
                          final active = _decoyTitle == title;
                          return ChoiceChip(
                            label: Text(
                              title,
                              style: const TextStyle(fontSize: 10.5),
                            ),
                            selected: active,
                            selectedColor:
                                GhostPalette.amberGold.withOpacity(0.25),
                            onSelected: (_) =>
                                setState(() => _decoyTitle = title),
                          );
                        }).toList(),
                      ),
                    ],

                    const SizedBox(height: 12),

                    // 6. Tactile Vibration Rhythm + 2-Way Status Reply Switch
                    Text(
                      isFa
                          ? '۵. الگوی لرزش رمزی در جیب مخاطب:'
                          : '5. Secret Pocket Vibration Signature:',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: GhostVibePattern.values.map((vp) {
                        final active = _vibePattern == vp;
                        return ChoiceChip(
                          label: Text(
                            vp.label(isFa),
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: active,
                          selectedColor:
                              GhostPalette.neonPink.withOpacity(0.28),
                          onSelected: (_) =>
                              setState(() => _vibePattern = vp),
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 6),
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: GhostPalette.neonGreen,
                      title: Text(
                        isFa
                            ? 'دکمه‌های پاسخ وضعیت سریع روی پاپ‌آپ (آزادم / ۵ دقیقه / پیش جمع‌ام)'
                            : 'Include 1-Tap Presence Status Reply Buttons',
                        style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600),
                      ),
                      value: _isPresenceCheck,
                      onChanged: (v) => setState(() => _isPresenceCheck = v),
                    ),
                  ],
                ),
              ),

              // Bottom Primary Action Bar
              Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: const BoxDecoration(
                  color: Color(0xFF0E1120),
                  border: Border(top: BorderSide(color: Colors.white10)),
                ),
                child: SafeArea(
                  top: false,
                  child: Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () {
                          const opts = [5, 7, 9, 12, 15, 20];
                          final idx = opts.indexOf(_durationSec);
                          setState(() =>
                              _durationSec = opts[(idx + 1) % opts.length]);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 12),
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.06),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: Text(
                            '⏱ ${_durationSec}s',
                            style: const TextStyle(
                              color: GhostPalette.neonGreen,
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: _sendNow,
                          icon: Icon(_cloakMode.icon, size: 18),
                          label: Text(
                            isFa
                                ? 'پرتاب روی صفحه مخاطب (${_cloakMode.shortLabel(true)})'
                                : 'Beam to Partner Screen (${_cloakMode.shortLabel(false)})',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _miniReplyPreview(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white24),
      ),
      child: Text(
        text,
        style: const TextStyle(color: Colors.white70, fontSize: 9.5),
      ),
    );
  }
}
