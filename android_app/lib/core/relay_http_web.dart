import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:web/web.dart' as web;

Future<String?> relayHttpGet(String url) async {
  for (int attempt = 0; attempt < 2; attempt++) {
    try {
      final resp = await web.window
          .fetch(url.toJS)
          .toDart
          .timeout(const Duration(seconds: 8));
      if (resp.ok) {
        final txt =
            await resp.text().toDart.timeout(const Duration(seconds: 5));
        return txt.toDart;
      }
    } catch (_) {
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
  return null;
}

Future<String?> relayHttpPost(String url, Map<String, dynamic> body) async {
  final payloadJson = jsonEncode(body);
  for (int attempt = 0; attempt < 2; attempt++) {
    try {
      final headers = web.Headers();
      headers.append('Content-Type', 'application/json');
      final init = web.RequestInit(
        method: 'POST',
        headers: headers,
        body: payloadJson.toJS,
      );
      final resp = await web.window
          .fetch(url.toJS, init)
          .toDart
          .timeout(const Duration(seconds: 9));
      if (resp.ok) {
        final txt =
            await resp.text().toDart.timeout(const Duration(seconds: 5));
        return txt.toDart;
      }
    } catch (_) {
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
  return null;
}

void openExternalUrlInBrowser(String url) {
  try {
    web.window.open(url, '_blank');
  } catch (_) {}
}
