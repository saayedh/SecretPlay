import 'dart:async';
import 'dart:convert';
import 'dart:io';

final HttpClient _sharedRelayClient = HttpClient()
  ..connectionTimeout = const Duration(seconds: 6)
  ..idleTimeout = const Duration(seconds: 20);

Future<String?> relayHttpGet(String url) async {
  for (int attempt = 0; attempt < 2; attempt++) {
    try {
      return await _doGetOnce(url).timeout(const Duration(seconds: 8));
    } catch (_) {
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
  return null;
}

Future<String?> _doGetOnce(String url) async {
  final req = await _sharedRelayClient.getUrl(Uri.parse(url));
  req.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');
  final res = await req.close();
  if (res.statusCode >= 200 && res.statusCode < 300) {
    return await res.transform(utf8.decoder).join();
  }
  await res.drain<void>();
  return null;
}

Future<String?> relayHttpPost(String url, Map<String, dynamic> body) async {
  final encodedBytes = utf8.encode(jsonEncode(body));
  for (int attempt = 0; attempt < 2; attempt++) {
    try {
      return await _doPostOnce(url, encodedBytes)
          .timeout(const Duration(seconds: 9));
    } catch (_) {
      if (attempt == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }
  }
  return null;
}

Future<String?> _doPostOnce(String url, List<int> encodedBytes) async {
  final req = await _sharedRelayClient.postUrl(Uri.parse(url));
  req.headers.contentType = ContentType('application', 'json', charset: 'utf-8');
  req.add(encodedBytes);
  final res = await req.close();
  if (res.statusCode >= 200 && res.statusCode < 300) {
    return await res.transform(utf8.decoder).join();
  }
  await res.drain<void>();
  return null;
}

void openExternalUrlInBrowser(String url) {}
