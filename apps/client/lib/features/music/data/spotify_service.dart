import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/filesystem/filesystem_service.dart';

class SpotifyTrack {
  final String id;
  final String name;
  final String artist;
  final String album;
  final String uri;
  final String externalUrl;
  final String? previewUrl;
  final String? imageUrl;
  final int durationMs;

  const SpotifyTrack({
    required this.id,
    required this.name,
    required this.artist,
    required this.album,
    required this.uri,
    required this.externalUrl,
    this.previewUrl,
    this.imageUrl,
    this.durationMs = 0,
  });

  factory SpotifyTrack.fromJson(Map<String, dynamic> json) {
    final artists = (json['artists'] as List?) ?? const [];
    final artistNames = artists
        .whereType<Map>()
        .map((a) => a['name']?.toString() ?? '')
        .where((s) => s.isNotEmpty)
        .join(', ');
    final albumMap = json['album'] as Map<String, dynamic>?;
    final images = (albumMap?['images'] as List?) ?? const [];
    final firstImg = images.isNotEmpty && images.first is Map
        ? (images.first as Map)['url']?.toString()
        : null;
    final externalUrls = json['external_urls'] as Map<String, dynamic>?;
    final id = json['id']?.toString() ?? '';

    return SpotifyTrack(
      id: id,
      name: json['name']?.toString() ?? 'Unknown Track',
      artist: artistNames.isEmpty ? 'Unknown Artist' : artistNames,
      album: albumMap?['name']?.toString() ?? '',
      uri: json['uri']?.toString() ?? (id.isNotEmpty ? 'spotify:track:$id' : ''),
      externalUrl: externalUrls?['spotify']?.toString() ??
          (id.isNotEmpty ? 'https://open.spotify.com/track/$id' : 'https://open.spotify.com'),
      previewUrl: json['preview_url']?.toString(),
      imageUrl: firstImg,
      durationMs: (json['duration_ms'] as num?)?.toInt() ?? 0,
    );
  }
}

class SpotifyPlaylist {
  final String id;
  final String name;
  final String uri;
  final int trackCount;
  final String externalUrl;

  const SpotifyPlaylist({
    required this.id,
    required this.name,
    required this.uri,
    required this.trackCount,
    required this.externalUrl,
  });

  factory SpotifyPlaylist.fromJson(Map<String, dynamic> json) {
    final tracks = json['tracks'] as Map<String, dynamic>?;
    final externalUrls = json['external_urls'] as Map<String, dynamic>?;
    final id = json['id']?.toString() ?? '';
    return SpotifyPlaylist(
      id: id,
      name: json['name']?.toString() ?? 'Playlist',
      uri: json['uri']?.toString() ?? 'spotify:playlist:$id',
      trackCount: (tracks?['total'] as num?)?.toInt() ?? 0,
      externalUrl: externalUrls?['spotify']?.toString() ??
          'https://open.spotify.com/playlist/$id',
    );
  }
}

class SpotifyDevice {
  final String id;
  final String name;
  final String type;
  final bool isActive;
  final int volumePercent;

  const SpotifyDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.isActive,
    required this.volumePercent,
  });

  factory SpotifyDevice.fromJson(Map<String, dynamic> json) {
    return SpotifyDevice(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? 'Spotify Device',
      type: json['type']?.toString() ?? 'Device',
      isActive: json['is_active'] == true,
      volumePercent: (json['volume_percent'] as num?)?.toInt() ?? 50,
    );
  }
}

class SpotifyPlaybackState {
  final SpotifyTrack? track;
  final bool isPlaying;
  final int progressMs;
  final String? deviceId;
  final String? deviceName;
  final bool shuffleState;
  final String repeatState;

  const SpotifyPlaybackState({
    this.track,
    this.isPlaying = false,
    this.progressMs = 0,
    this.deviceId,
    this.deviceName,
    this.shuffleState = false,
    this.repeatState = 'off',
  });
}

class SpotifyApiException implements Exception {
  final int statusCode;
  final String message;

  const SpotifyApiException(this.statusCode, this.message);

  @override
  String toString() => 'Spotify ($statusCode): $message';
}

/// Manages Spotify OAuth 2.0 PKCE authentication, token persistence/refresh,
/// Web API catalog/playlist access, and Spotify Connect playback controls.
class SpotifyService {
  static const int callbackPort = 43821;
  static const String defaultRedirectUri = 'http://127.0.0.1:$callbackPort/callback';
  static const String _scopes =
      'user-read-playback-state user-modify-playback-state user-read-currently-playing user-library-read playlist-read-private playlist-read-collaborative';

  String? _clientId;
  String? _accessToken;
  String? _refreshToken;
  DateTime? _expiresAt;
  String? _displayName;
  String? _lastCodeVerifier;
  String _redirectUri = defaultRedirectUri;

  bool get isConnected => _accessToken != null && _accessToken!.isNotEmpty;
  String? get displayName => _displayName;
  String? get clientId => _clientId;
  String get redirectUri => _redirectUri;

  Future<File?> _sessionFile() async {
    if (kIsWeb) return null;
    if (FilesystemService.appDocDir == null) {
      await FilesystemService.initialize();
    }
    final baseDir = FilesystemService.appDocDir;
    if (baseDir == null) return null;
    final dataDir = Directory(p.join(baseDir.path, 'LearningOS_Data'));
    if (!await dataDir.exists()) {
      await dataDir.create(recursive: true);
    }
    return File(p.join(dataDir.path, 'spotify_session.json'));
  }

  Future<void> loadSavedSession() async {
    try {
      final file = await _sessionFile();
      if (file == null || !await file.exists()) return;
      final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      _clientId = map['client_id'] as String?;
      _accessToken = map['access_token'] as String?;
      _refreshToken = map['refresh_token'] as String?;
      _displayName = map['display_name'] as String?;
      _redirectUri = (map['redirect_uri'] as String?) ?? defaultRedirectUri;
      final expMs = map['expires_at_ms'] as int?;
      _expiresAt = expMs != null ? DateTime.fromMillisecondsSinceEpoch(expMs) : null;
    } catch (e) {
      debugPrint('Failed to load Spotify session: $e');
    }
  }

  Future<void> _saveSession() async {
    try {
      final file = await _sessionFile();
      if (file == null) return;
      await file.writeAsString(jsonEncode({
        'client_id': _clientId,
        'access_token': _accessToken,
        'refresh_token': _refreshToken,
        'display_name': _displayName,
        'redirect_uri': _redirectUri,
        'expires_at_ms': _expiresAt?.millisecondsSinceEpoch,
      }));
    } catch (e) {
      debugPrint('Failed to save Spotify session: $e');
    }
  }

  Future<void> disconnect() async {
    _accessToken = null;
    _refreshToken = null;
    _expiresAt = null;
    _displayName = null;
    try {
      final file = await _sessionFile();
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> connectWithAccessToken(String token, {String? clientId}) async {
    _accessToken = token.trim();
    if (clientId != null && clientId.trim().isNotEmpty) {
      _clientId = clientId.trim();
    }
    _refreshToken = null;
    _expiresAt = DateTime.now().add(const Duration(minutes: 55));
    await fetchCurrentUser();
    await _saveSession();
  }

  String _generateRandomString(int length) {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~';
    final rand = Random.secure();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)]).join();
  }

  String _codeChallengeFor(String verifier) {
    final digest = sha256.convert(utf8.encode(verifier));
    return base64UrlEncode(digest.bytes).replaceAll('=', '');
  }

  /// Builds the Spotify OAuth PKCE URL and launches it in the browser.
  /// On Desktop (Linux/Windows/macOS), listens on 127.0.0.1:43821 to catch
  /// the redirect automatically when [listenLoopback] is true.
  Future<bool> startPkceLogin({
    required String clientId,
    String redirectUri = defaultRedirectUri,
    bool listenLoopback = true,
  }) async {
    _clientId = clientId.trim();
    _redirectUri = redirectUri.trim().isEmpty ? defaultRedirectUri : redirectUri.trim();
    _lastCodeVerifier = _generateRandomString(64);
    final challenge = _codeChallengeFor(_lastCodeVerifier!);
    final state = _generateRandomString(24);

    final authUri = Uri.https('accounts.spotify.com', '/authorize', {
      'client_id': _clientId!,
      'response_type': 'code',
      'redirect_uri': _redirectUri,
      'code_challenge_method': 'S256',
      'code_challenge': challenge,
      'scope': _scopes,
      'state': state,
    });

    final isDesktop = !kIsWeb && (Platform.isLinux || Platform.isWindows || Platform.isMacOS);
    if (isDesktop && listenLoopback && _redirectUri.startsWith('http://127.0.0.1:$callbackPort')) {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, callbackPort);
      try {
        await launchUrl(authUri, mode: LaunchMode.externalApplication);
        final request = await server.first.timeout(const Duration(minutes: 3));
        final code = request.uri.queryParameters['code'];
        final returnedState = request.uri.queryParameters['state'];
        final err = request.uri.queryParameters['error'];

        request.response.statusCode = HttpStatus.ok;
        request.response.headers.contentType = ContentType.html;
        if (code != null && returnedState == state) {
          request.response.write(
            '<html><body style="font-family:sans-serif;padding:32px;background:#121212;color:#1DB954;">'
            '<h2>Spotify Connected to Study Mastery</h2>'
            '<p>You can close this browser tab and return to the app.</p>'
            '</body></html>',
          );
          await request.response.close();
          await exchangeAuthorizationCode(code);
          return true;
        } else {
          request.response.write(
            '<html><body style="font-family:sans-serif;padding:32px;background:#121212;color:#ff5c5c;">'
            '<h2>Spotify Authorization Cancelled</h2>'
            '<p>${err ?? 'No authorization code received.'}</p>'
            '</body></html>',
          );
          await request.response.close();
          return false;
        }
      } finally {
        await server.close(force: true);
      }
    } else {
      await launchUrl(authUri, mode: LaunchMode.externalApplication);
      return false; // Caller prompts for redirected URL / code paste on mobile.
    }
  }

  /// Completes PKCE login from a pasted callback URL (`http://.../?code=...`) or raw code.
  Future<void> completeLoginFromRedirect(String input) async {
    final trimmed = input.trim();
    String? code;
    if (trimmed.contains('code=')) {
      final uri = Uri.tryParse(trimmed);
      code = uri?.queryParameters['code'];
    } else {
      code = trimmed;
    }
    if (code == null || code.isEmpty) {
      throw const SpotifyApiException(400, 'Could not find authorization code in pasted URL.');
    }
    await exchangeAuthorizationCode(code);
  }

  Future<void> exchangeAuthorizationCode(String code) async {
    if (_clientId == null || _lastCodeVerifier == null) {
      throw const SpotifyApiException(400, 'PKCE login session was not started.');
    }
    final res = await http.post(
      Uri.https('accounts.spotify.com', '/api/token'),
      headers: {'Content-Type': 'application/x-www-form-urlencoded'},
      body: {
        'client_id': _clientId!,
        'grant_type': 'authorization_code',
        'code': code,
        'redirect_uri': _redirectUri,
        'code_verifier': _lastCodeVerifier!,
      },
    ).timeout(const Duration(seconds: 15));

    if (res.statusCode != 200) {
      throw SpotifyApiException(res.statusCode, res.body);
    }

    final data = jsonDecode(res.body) as Map<String, dynamic>;
    _accessToken = data['access_token'] as String?;
    _refreshToken = (data['refresh_token'] as String?) ?? _refreshToken;
    final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
    _expiresAt = DateTime.now().add(Duration(seconds: expiresIn - 60));

    await fetchCurrentUser();
    await _saveSession();
  }

  Future<void> _ensureFreshToken() async {
    if (_accessToken == null) {
      throw const SpotifyApiException(401, 'Not connected to Spotify.');
    }
    if (_expiresAt != null && DateTime.now().isAfter(_expiresAt!)) {
      if (_refreshToken != null && _clientId != null) {
        final res = await http.post(
          Uri.https('accounts.spotify.com', '/api/token'),
          headers: {'Content-Type': 'application/x-www-form-urlencoded'},
          body: {
            'grant_type': 'refresh_token',
            'refresh_token': _refreshToken!,
            'client_id': _clientId!,
          },
        ).timeout(const Duration(seconds: 15));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          _accessToken = data['access_token'] as String?;
          _refreshToken = (data['refresh_token'] as String?) ?? _refreshToken;
          final expiresIn = (data['expires_in'] as num?)?.toInt() ?? 3600;
          _expiresAt = DateTime.now().add(Duration(seconds: expiresIn - 60));
          await _saveSession();
          return;
        }
      }
      throw const SpotifyApiException(401, 'Spotify token expired. Please reconnect.');
    }
  }

  Future<http.Response> _request(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? jsonBody,
  }) async {
    await _ensureFreshToken();
    final uri = Uri.https('api.spotify.com', '/v1$path', query);
    final headers = {
      'Authorization': 'Bearer $_accessToken',
      if (jsonBody != null) 'Content-Type': 'application/json',
    };

    late http.Response res;
    switch (method) {
      case 'GET':
        res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 12));
        break;
      case 'PUT':
        res = await http
            .put(uri, headers: headers, body: jsonBody != null ? jsonEncode(jsonBody) : null)
            .timeout(const Duration(seconds: 12));
        break;
      case 'POST':
        res = await http
            .post(uri, headers: headers, body: jsonBody != null ? jsonEncode(jsonBody) : null)
            .timeout(const Duration(seconds: 12));
        break;
      default:
        throw ArgumentError('Unsupported HTTP method $method');
    }

    if (res.statusCode >= 400) {
      String msg = res.reasonPhrase ?? 'API Error';
      try {
        final decoded = jsonDecode(res.body);
        if (decoded is Map && decoded['error'] is Map) {
          msg = decoded['error']['message']?.toString() ?? msg;
        }
      } catch (_) {}
      throw SpotifyApiException(res.statusCode, msg);
    }
    return res;
  }

  Future<String?> fetchCurrentUser() async {
    final res = await _request('GET', '/me');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    _displayName = (data['display_name'] as String?) ?? (data['id'] as String?) ?? 'Spotify User';
    await _saveSession();
    return _displayName;
  }

  Future<List<SpotifyDevice>> fetchDevices() async {
    final res = await _request('GET', '/me/player/devices');
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (data['devices'] as List?) ?? const [];
    return list.whereType<Map<String, dynamic>>().map(SpotifyDevice.fromJson).toList();
  }

  Future<SpotifyPlaybackState?> fetchPlaybackState() async {
    final res = await _request('GET', '/me/player');
    if (res.statusCode == 204 || res.body.isEmpty) return null;
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final item = data['item'] as Map<String, dynamic>?;
    final device = data['device'] as Map<String, dynamic>?;
    return SpotifyPlaybackState(
      track: item != null ? SpotifyTrack.fromJson(item) : null,
      isPlaying: data['is_playing'] == true,
      progressMs: (data['progress_ms'] as num?)?.toInt() ?? 0,
      deviceId: device?['id']?.toString(),
      deviceName: device?['name']?.toString(),
      shuffleState: data['shuffle_state'] == true,
      repeatState: data['repeat_state']?.toString() ?? 'off',
    );
  }

  Future<List<SpotifyPlaylist>> fetchUserPlaylists() async {
    final res = await _request('GET', '/me/playlists', query: {'limit': '25'});
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['items'] as List?) ?? const [];
    return items.whereType<Map<String, dynamic>>().map(SpotifyPlaylist.fromJson).toList();
  }

  Future<List<SpotifyTrack>> fetchPlaylistTracks(String playlistId) async {
    final res = await _request('GET', '/playlists/$playlistId/tracks', query: {'limit': '40'});
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['items'] as List?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => item['track'])
        .whereType<Map<String, dynamic>>()
        .where((t) => (t['id']?.toString().isNotEmpty ?? false))
        .map(SpotifyTrack.fromJson)
        .toList();
  }

  Future<List<SpotifyTrack>> fetchSavedTracks() async {
    final res = await _request('GET', '/me/tracks', query: {'limit': '30'});
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final items = (data['items'] as List?) ?? const [];
    return items
        .whereType<Map<String, dynamic>>()
        .map((item) => item['track'])
        .whereType<Map<String, dynamic>>()
        .map(SpotifyTrack.fromJson)
        .toList();
  }

  Future<List<SpotifyTrack>> searchTracks(String query) async {
    final res = await _request('GET', '/search', query: {
      'q': query,
      'type': 'track',
      'limit': '25',
    });
    final data = jsonDecode(res.body) as Map<String, dynamic>;
    final tracks = (data['tracks']?['items'] as List?) ?? const [];
    return tracks.whereType<Map<String, dynamic>>().map(SpotifyTrack.fromJson).toList();
  }

  Future<void> transferPlayback(String deviceId, {bool play = true}) async {
    await _request('PUT', '/me/player', jsonBody: {
      'device_ids': [deviceId],
      'play': play,
    });
  }

  Future<void> play({
    String? trackUri,
    String? contextUri,
    List<String>? uris,
    String? deviceId,
  }) async {
    final body = <String, dynamic>{};
    if (contextUri != null) {
      body['context_uri'] = contextUri;
    } else if (uris != null && uris.isNotEmpty) {
      body['uris'] = uris;
    } else if (trackUri != null) {
      body['uris'] = [trackUri];
    }

    await _request(
      'PUT',
      '/me/player/play',
      query: deviceId != null && deviceId.isNotEmpty ? {'device_id': deviceId} : null,
      jsonBody: body.isEmpty ? null : body,
    );
  }

  Future<void> pause({String? deviceId}) async {
    await _request(
      'PUT',
      '/me/player/pause',
      query: deviceId != null && deviceId.isNotEmpty ? {'device_id': deviceId} : null,
    );
  }

  Future<void> next({String? deviceId}) async {
    await _request(
      'POST',
      '/me/player/next',
      query: deviceId != null && deviceId.isNotEmpty ? {'device_id': deviceId} : null,
    );
  }

  Future<void> previous({String? deviceId}) async {
    await _request(
      'POST',
      '/me/player/previous',
      query: deviceId != null && deviceId.isNotEmpty ? {'device_id': deviceId} : null,
    );
  }

  Future<void> seek(int positionMs, {String? deviceId}) async {
    await _request('PUT', '/me/player/seek', query: {
      'position_ms': positionMs.toString(),
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    });
  }

  Future<void> setVolume(int volumePercent, {String? deviceId}) async {
    await _request('PUT', '/me/player/volume', query: {
      'volume_percent': volumePercent.clamp(0, 100).toString(),
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    });
  }

  Future<void> setShuffle(bool state, {String? deviceId}) async {
    await _request('PUT', '/me/player/shuffle', query: {
      'state': state.toString(),
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    });
  }

  Future<void> setRepeat(String state, {String? deviceId}) async {
    await _request('PUT', '/me/player/repeat', query: {
      'state': state,
      if (deviceId != null && deviceId.isNotEmpty) 'device_id': deviceId,
    });
  }

  /// Opens a Spotify URI or URL in the native Spotify app or web browser.
  static Future<bool> openInSpotify(String uriOrUrl) async {
    final trimmed = uriOrUrl.trim();
    if (trimmed.isEmpty) return false;
    Uri? target;
    if (trimmed.startsWith('spotify:')) {
      final parts = trimmed.split(':');
      if (parts.length >= 3) {
        final webUri = Uri.https('open.spotify.com', '/${parts[1]}/${parts[2]}');
        final appUri = Uri.parse(trimmed);
        if (await canLaunchUrl(appUri)) {
          return launchUrl(appUri, mode: LaunchMode.externalApplication);
        }
        target = webUri;
      }
    }
    target ??= Uri.tryParse(trimmed);
    if (target == null) return false;
    return launchUrl(target, mode: LaunchMode.externalApplication);
  }
}
