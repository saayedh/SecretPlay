import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/constants.dart';
import '../../core/relay_directory_service.dart';
import '../websocket_client.dart';

class ConnectionStatusScreen extends StatefulWidget {
  final SecretPlayWebSocketClient wsClient;

  const ConnectionStatusScreen({super.key, required this.wsClient});

  @override
  State<ConnectionStatusScreen> createState() => _ConnectionStatusScreenState();
}

class _ConnectionStatusScreenState extends State<ConnectionStatusScreen> {
  int _wsRttMs = 0;
  int? _httpRelayPingMs;
  bool _isProbingHttp = false;
  Timer? _pingTimer;
  StreamSubscription<int>? _rttSub;
  StreamSubscription<ConnectionStatus>? _statusSub;

  @override
  void initState() {
    super.initState();
    _wsRttMs = widget.wsClient.lastRttMs;
    _rttSub = widget.wsClient.onRttChange.listen((ms) {
      if (mounted) setState(() => _wsRttMs = ms);
    });
    _statusSub = widget.wsClient.onStatusChange.listen((_) {
      if (mounted) setState(() {});
    });
    _runLiveProbe();
    _pingTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      widget.wsClient.sendRaw({
        'type': 'ping',
        'version': 1,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  @override
  void dispose() {
    _pingTimer?.cancel();
    _rttSub?.cancel();
    _statusSub?.cancel();
    super.dispose();
  }

  Future<void> _runLiveProbe({bool reconnectSocket = false}) async {
    if (_isProbingHttp) return;
    setState(() => _isProbingHttp = true);
    if (reconnectSocket) {
      HapticFeedback.mediumImpact();
      widget.wsClient.forceReconnectNow();
    } else {
      widget.wsClient.sendRaw({
        'type': 'ping',
        'version': 1,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
      });
    }
    final httpMs = await RelayDirectoryService.measureRelayPingMs();
    if (!mounted) return;
    setState(() {
      _httpRelayPingMs = httpMs;
      _isProbingHttp = false;
    });
  }

  String _formatUptime() {
    final since = widget.wsClient.connectedSince;
    if (since == null) return 'در انتظار احراز هویت';
    final diff = DateTime.now().difference(since);
    if (diff.inMinutes < 1) return '${diff.inSeconds} ثانیه';
    if (diff.inHours < 1) return '${diff.inMinutes} دقیقه و ${diff.inSeconds % 60} ثانیه';
    return '${diff.inHours} ساعت و ${diff.inMinutes % 60} دقیقه';
  }

  Color _qualityColor(int? ms) {
    if (ms == null || ms <= 0) return Colors.white54;
    if (ms < 180) return const Color(0xFF00FFA3);
    if (ms < 450) return const Color(0xFFFFD60A);
    return const Color(0xFFFF453A);
  }

  @override
  Widget build(BuildContext context) {
    final st = widget.wsClient.status;
    final isHealthy = st == ConnectionStatus.peerOnline ||
        st == ConnectionStatus.authenticated;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFF07080D),
        appBar: AppBar(
          backgroundColor: const Color(0xFF0D0F18),
          title: const Text(
            'رادار زنده شبکه و امنیت (Telemetry)',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(18),
            children: [
              // Hero Health Card
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: isHealthy
                        ? [const Color(0xFF092A22), const Color(0xFF0E1324)]
                        : [const Color(0xFF2B1218), const Color(0xFF0E1324)],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: isHealthy
                        ? const Color(0xFF00FFA3).withOpacity(0.55)
                        : const Color(0xFFFF453A).withOpacity(0.55),
                  ),
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 46,
                          height: 46,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: (isHealthy
                                    ? const Color(0xFF00FFA3)
                                    : const Color(0xFFFF9500))
                                .withOpacity(0.16),
                          ),
                          child: Icon(
                            isHealthy
                                ? Icons.bolt_rounded
                                : Icons.sync_problem_rounded,
                            color: isHealthy
                                ? const Color(0xFF00FFA3)
                                : const Color(0xFFFF9500),
                            size: 26,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                st == ConnectionStatus.peerOnline
                                    ? 'متصل و هم‌زمان با مخاطب (Peer Online)'
                                    : (st == ConnectionStatus.authenticated
                                        ? 'متصل به رله ابری کلودفلر (آماده ارسال)'
                                        : 'در حال برقراری اتصال مجدد...'),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 4),
                              const Text(
                                AppConstants.cloudflareHttpBase,
                                style: TextStyle(
                                  color: Color(0xFF00E5FF),
                                  fontSize: 11,
                                  fontFamily: 'monospace',
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF00E5FF),
                          foregroundColor: Colors.black,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: _isProbingHttp
                            ? null
                            : () => _runLiveProbe(reconnectSocket: true),
                        icon: _isProbingHttp
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.black,
                                ),
                              )
                            : const Icon(Icons.bolt_rounded, size: 18),
                        label: Text(
                          _isProbingHttp
                              ? 'در حال تست سلامت کلودفلر و بازسازی سوکت...'
                              : '🔄 بازسازی سوکت و تست زنده سلامت سرور',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              _buildStatusTile(
                'پینگ واقعی سوکت زنده (WebSocket RTT)',
                _wsRttMs > 0 ? '$_wsRttMs ms' : 'در حال سنجش...',
                _qualityColor(_wsRttMs),
              ),
              const SizedBox(height: 10),
              _buildStatusTile(
                'پینگ مستقیم سرور کلودفلر (HTTPS Edge)',
                _isProbingHttp
                    ? 'در حال تست...'
                    : (_httpRelayPingMs != null
                        ? '$_httpRelayPingMs ms ✓'
                        : 'عدم پاسخ (بررسی اینترنت)'),
                _qualityColor(_httpRelayPingMs),
              ),
              const SizedBox(height: 10),
              _buildStatusTile(
                'مدت پایداری نشست فعلی',
                _formatUptime(),
                const Color(0xFF64D2FF),
              ),
              const SizedBox(height: 10),
              _buildStatusTile(
                'تعداد بازسازی خودکار اتصال',
                '${widget.wsClient.totalReconnects}',
                Colors.white70,
              ),
              const SizedBox(height: 10),
              _buildStatusTile(
                'شناسه نشست هم‌زمان (Session Epoch)',
                widget.wsClient.sessionEpoch ?? 'آماده (صف تحویل آفلاین فعال)',
                Colors.white70,
              ),
              const SizedBox(height: 10),
              _buildStatusTile(
                'معماری رمزنگاری سرتاسری',
                'X25519 + ChaCha20-Poly1305 + Ed25519',
                const Color(0xFF00FFA3),
              ),
              const SizedBox(height: 10),
              _buildStatusTile(
                'حفاظت خروج و مخفی‌سازی از برنامه‌های اخیر',
                'فعال ✓ (قفل آنی به پوشش بازی FARHA)',
                const Color(0xFF00FFA3),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatusTile(String title, String val, Color valColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF131624),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withOpacity(0.06)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(
            child: Text(
              title,
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              val,
              textAlign: TextAlign.left,
              style: TextStyle(
                color: valColor,
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
