import 'dart:async';
import 'dart:io';
import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/spotify_service.dart';

enum _MusicSourceMode { lofi, local, spotify }

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  late AudioPlayer _audioPlayer;
  bool _isPlaying = false;
  double _volume = 0.5;

  final List<String> _assetPlaylist = [
    'audio/lofi_1.mp3',
    'audio/lofi_2.mp3',
    'audio/lofi_3.mp3',
  ];

  List<String> _localPlaylist = [];
  _MusicSourceMode _sourceMode = _MusicSourceMode.lofi;
  int _currentIndex = 0;

  Duration _duration = Duration.zero;
  Duration _position = Duration.zero;
  bool _isShuffle = false;
  int _repeatMode = 1; // 0: None, 1: All, 2: One

  // Spotify state
  final SpotifyService _spotify = SpotifyService();
  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _linkController = TextEditingController();
  bool _spotifyBusy = false;
  bool _usingSpotifyConnect = false;
  String? _selectedDeviceId;
  List<SpotifyDevice> _spotifyDevices = [];
  List<SpotifyPlaylist> _spotifyPlaylists = [];
  List<SpotifyTrack> _spotifyTracks = [];
  SpotifyTrack? _currentSpotifyTrack;
  String _spotifyListTab = 'liked'; // 'liked', 'playlists', 'search'
  Timer? _spotifyPollTimer;

  @override
  void initState() {
    super.initState();
    _audioPlayer = AudioPlayer();
    _audioPlayer.setReleaseMode(ReleaseMode.stop);
    _audioPlayer.setVolume(_volume);

    _audioPlayer.onDurationChanged.listen((d) {
      if (mounted && !_usingSpotifyConnect) setState(() => _duration = d);
    });
    _audioPlayer.onPositionChanged.listen((pos) {
      if (mounted && !_usingSpotifyConnect) setState(() => _position = pos);
    });

    _audioPlayer.onPlayerComplete.listen((event) {
      if (_usingSpotifyConnect || _sourceMode == _MusicSourceMode.spotify) {
        if (_repeatMode == 2 && _currentSpotifyTrack?.previewUrl != null) {
          _audioPlayer.play(UrlSource(_currentSpotifyTrack!.previewUrl!));
        } else {
          if (mounted) setState(() => _isPlaying = false);
        }
        return;
      }
      if (_repeatMode == 2) {
        if (_isPlaying) _audioPlayer.play(_getCurrentLocalOrAssetSource());
      } else if (_repeatMode == 1 || _isShuffle) {
        _playNext();
      } else {
        final listLength = (_sourceMode == _MusicSourceMode.local && _localPlaylist.isNotEmpty)
            ? _localPlaylist.length
            : _assetPlaylist.length;
        if (_currentIndex == listLength - 1) {
          setState(() => _isPlaying = false);
        } else {
          _playNext();
        }
      }
    });

    _loadLocalAudio();
    _initSpotify();
  }

  Future<void> _initSpotify() async {
    await _spotify.loadSavedSession();
    if (!mounted) return;
    if (_spotify.isConnected) {
      await _refreshSpotifyOverview();
    }
    setState(() {});
  }

  Future<void> _loadLocalAudio() async {
    if (kIsWeb) return;
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final audioDir = Directory(p.join(appDir.path, 'custom_audio'));
      if (await audioDir.exists()) {
        final files = audioDir.listSync();
        const exts = {'.mp3', '.wav', '.m4a', '.ogg', '.aac', '.flac'};
        if (mounted) {
          setState(() {
            _localPlaylist = files
                .where((f) => exts.contains(p.extension(f.path).toLowerCase()))
                .map((f) => f.path)
                .toList();
          });
        }
      }
    } catch (e) {
      debugPrint('Error loading local audio: $e');
    }
  }

  Future<void> _importAudio() async {
    final results = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp3', 'wav', 'm4a', 'ogg', 'aac', 'flac'],
      allowMultiple: true,
    );

    if (results.isEmpty) return;

    try {
      final appDir = await getApplicationDocumentsDirectory();
      final audioDir = Directory(p.join(appDir.path, 'custom_audio'));
      if (!await audioDir.exists()) {
        await audioDir.create(recursive: true);
      }

      int imported = 0;
      for (final file in results) {
        if (file.path == null) continue;
        final sourceFile = File(file.path!);
        final newPath = p.join(audioDir.path, file.name);
        await sourceFile.copy(newPath);
        imported++;
      }

      await _loadLocalAudio();
      if (mounted && imported > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Imported $imported audio file(s).')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error importing file(s): $e')),
        );
      }
    }
  }

  @override
  void dispose() {
    _spotifyPollTimer?.cancel();
    _searchController.dispose();
    _linkController.dispose();
    _audioPlayer.dispose();
    super.dispose();
  }

  Source _getCurrentLocalOrAssetSource() {
    if (_sourceMode == _MusicSourceMode.local && _localPlaylist.isNotEmpty) {
      return DeviceFileSource(_localPlaylist[_currentIndex % _localPlaylist.length]);
    }
    return AssetSource(_assetPlaylist[_currentIndex % _assetPlaylist.length]);
  }

  Future<void> _togglePlay() async {
    if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
      try {
        if (_isPlaying) {
          await _spotify.pause(deviceId: _selectedDeviceId);
        } else {
          await _spotify.play(deviceId: _selectedDeviceId);
        }
        setState(() => _isPlaying = !_isPlaying);
        await _syncSpotifyPlaybackState();
      } catch (e) {
        _showSnack(e.toString());
      }
      return;
    }

    if (_sourceMode == _MusicSourceMode.spotify && !_usingSpotifyConnect) {
      if (_isPlaying) {
        await _audioPlayer.pause();
        setState(() => _isPlaying = false);
      } else if (_currentSpotifyTrack?.previewUrl != null) {
        await _audioPlayer.play(UrlSource(_currentSpotifyTrack!.previewUrl!));
        setState(() => _isPlaying = true);
      }
      return;
    }

    if (_isPlaying) {
      await _audioPlayer.pause();
    } else {
      await _audioPlayer.play(_getCurrentLocalOrAssetSource());
    }
    setState(() => _isPlaying = !_isPlaying);
  }

  Future<void> _playNext() async {
    if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
      try {
        await _spotify.next(deviceId: _selectedDeviceId);
        await Future.delayed(const Duration(milliseconds: 350));
        await _syncSpotifyPlaybackState();
      } catch (e) {
        _showSnack(e.toString());
      }
      return;
    }

    if (_sourceMode == _MusicSourceMode.spotify && _spotifyTracks.isNotEmpty) {
      final nextIdx = (_currentIndex + 1) % _spotifyTracks.length;
      await _playSpotifyTrack(_spotifyTracks[nextIdx], index: nextIdx);
      return;
    }

    final listLength = (_sourceMode == _MusicSourceMode.local && _localPlaylist.isNotEmpty)
        ? _localPlaylist.length
        : _assetPlaylist.length;
    if (_isShuffle && listLength > 1) {
      int nextIndex;
      do {
        nextIndex = DateTime.now().millisecondsSinceEpoch % listLength;
      } while (nextIndex == _currentIndex);
      _currentIndex = nextIndex;
    } else {
      _currentIndex = (_currentIndex + 1) % listLength;
    }

    if (_isPlaying) {
      await _audioPlayer.play(_getCurrentLocalOrAssetSource());
    }
    setState(() {});
  }

  Future<void> _playPrevious() async {
    if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
      try {
        await _spotify.previous(deviceId: _selectedDeviceId);
        await Future.delayed(const Duration(milliseconds: 350));
        await _syncSpotifyPlaybackState();
      } catch (e) {
        _showSnack(e.toString());
      }
      return;
    }

    if (_sourceMode == _MusicSourceMode.spotify && _spotifyTracks.isNotEmpty) {
      final prevIdx = (_currentIndex - 1 + _spotifyTracks.length) % _spotifyTracks.length;
      await _playSpotifyTrack(_spotifyTracks[prevIdx], index: prevIdx);
      return;
    }

    final listLength = (_sourceMode == _MusicSourceMode.local && _localPlaylist.isNotEmpty)
        ? _localPlaylist.length
        : _assetPlaylist.length;
    _currentIndex = (_currentIndex - 1 + listLength) % listLength;
    if (_isPlaying) {
      await _audioPlayer.play(_getCurrentLocalOrAssetSource());
    }
    setState(() {});
  }

  void _switchSourceMode(_MusicSourceMode mode) async {
    if (mode == _MusicSourceMode.local && _localPlaylist.isEmpty) {
      _showSnack('No local audio yet — tap Import Audio to add MP3/WAV/M4A files.');
    }

    final wasPlaying = _isPlaying;
    _spotifyPollTimer?.cancel();

    setState(() {
      _sourceMode = mode;
      _isPlaying = false;
      _currentIndex = 0;
      _duration = Duration.zero;
      _position = Duration.zero;
      if (mode != _MusicSourceMode.spotify) {
        _usingSpotifyConnect = false;
      }
    });

    if (wasPlaying) {
      try {
        await _audioPlayer.stop();
      } catch (_) {}
    }

    if (mode == _MusicSourceMode.spotify && _spotify.isConnected) {
      await _refreshSpotifyOverview();
      _startSpotifyPolling();
    }
  }

  void _startSpotifyPolling() {
    _spotifyPollTimer?.cancel();
    _spotifyPollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      if (mounted && _sourceMode == _MusicSourceMode.spotify && _spotify.isConnected && _usingSpotifyConnect) {
        _syncSpotifyPlaybackState();
      }
    });
  }

  Future<void> _refreshSpotifyOverview() async {
    if (!_spotify.isConnected) return;
    setState(() => _spotifyBusy = true);
    try {
      final results = await Future.wait([
        _spotify.fetchDevices(),
        _spotify.fetchUserPlaylists(),
        _spotify.fetchSavedTracks(),
      ]);
      final devices = results[0] as List<SpotifyDevice>;
      final playlists = results[1] as List<SpotifyPlaylist>;
      final saved = results[2] as List<SpotifyTrack>;

      String? activeId = _selectedDeviceId;
      for (final d in devices) {
        if (d.isActive) {
          activeId = d.id;
          break;
        }
      }
      activeId ??= devices.isNotEmpty ? devices.first.id : null;

      if (mounted) {
        setState(() {
          _spotifyDevices = devices;
          _selectedDeviceId = activeId;
          _spotifyPlaylists = playlists;
          if (_spotifyTracks.isEmpty) {
            _spotifyTracks = saved;
          }
        });
      }
      await _syncSpotifyPlaybackState();
    } catch (e) {
      _showSnack(e.toString());
    } finally {
      if (mounted) setState(() => _spotifyBusy = false);
    }
  }

  Future<void> _syncSpotifyPlaybackState() async {
    if (!_spotify.isConnected) return;
    try {
      final state = await _spotify.fetchPlaybackState();
      if (state == null || !mounted) return;
      setState(() {
        if (state.track != null) {
          _currentSpotifyTrack = state.track;
          _duration = Duration(milliseconds: state.track!.durationMs);
          _position = Duration(milliseconds: state.progressMs);
        }
        if (state.deviceId != null) {
          _selectedDeviceId = state.deviceId;
        }
        if (_usingSpotifyConnect || state.isPlaying) {
          _usingSpotifyConnect = true;
          _isPlaying = state.isPlaying;
          _isShuffle = state.shuffleState;
          _repeatMode = state.repeatState == 'track'
              ? 2
              : (state.repeatState == 'context' ? 1 : 0);
        }
      });
    } catch (_) {}
  }

  Future<void> _searchSpotify() async {
    final q = _searchController.text.trim();
    if (q.isEmpty) return;
    setState(() => _spotifyBusy = true);
    try {
      final tracks = await _spotify.searchTracks(q);
      if (mounted) {
        setState(() {
          _spotifyTracks = tracks;
          _spotifyListTab = 'search';
        });
      }
    } catch (e) {
      _showSnack(e.toString());
    } finally {
      if (mounted) setState(() => _spotifyBusy = false);
    }
  }

  Future<void> _loadPlaylistTracks(SpotifyPlaylist playlist) async {
    setState(() => _spotifyBusy = true);
    try {
      final tracks = await _spotify.fetchPlaylistTracks(playlist.id);
      if (mounted) {
        setState(() {
          _spotifyTracks = tracks;
          _spotifyListTab = 'search';
        });
      }
      _showSnack('Loaded ${tracks.length} tracks from "${playlist.name}"');
    } catch (e) {
      _showSnack(e.toString());
    } finally {
      if (mounted) setState(() => _spotifyBusy = false);
    }
  }

  Future<void> _playSpotifyTrack(SpotifyTrack track, {int index = 0}) async {
    await _audioPlayer.stop();
    setState(() {
      _currentSpotifyTrack = track;
      _currentIndex = index;
    });

    if (_spotify.isConnected && (_selectedDeviceId != null || _spotifyDevices.isNotEmpty)) {
      try {
        await _spotify.play(
          trackUri: track.uri,
          deviceId: _selectedDeviceId,
        );
        setState(() {
          _usingSpotifyConnect = true;
          _isPlaying = true;
          _duration = Duration(milliseconds: track.durationMs);
          _position = Duration.zero;
        });
        _startSpotifyPolling();
        await Future.delayed(const Duration(milliseconds: 350));
        await _syncSpotifyPlaybackState();
        return;
      } catch (e) {
        // Fall through to 30s preview or external Spotify launch
        debugPrint('Spotify Connect play fallback: $e');
      }
    }

    if (track.previewUrl != null && track.previewUrl!.isNotEmpty) {
      await _audioPlayer.play(UrlSource(track.previewUrl!));
      setState(() {
        _usingSpotifyConnect = false;
        _isPlaying = true;
      });
      _showSnack('Playing 30s preview in-app (no active Spotify Connect device / Premium required for full control).');
      return;
    }

    final launched = await SpotifyService.openInSpotify(track.uri.isNotEmpty ? track.uri : track.externalUrl);
    if (!launched) {
      _showSnack('No in-app preview available; open Spotify on your device to connect.');
    }
  }

  Future<void> _playSpotifyPlaylist(SpotifyPlaylist playlist) async {
    if (_spotify.isConnected && (_selectedDeviceId != null || _spotifyDevices.isNotEmpty)) {
      try {
        await _spotify.play(
          contextUri: playlist.uri,
          deviceId: _selectedDeviceId,
        );
        setState(() {
          _usingSpotifyConnect = true;
          _isPlaying = true;
        });
        _startSpotifyPolling();
        await Future.delayed(const Duration(milliseconds: 400));
        await _syncSpotifyPlaybackState();
        return;
      } catch (e) {
        _showSnack('Could not start on Spotify Connect ($e). Opening playlist tracks...');
      }
    }
    await _loadPlaylistTracks(playlist);
  }

  void _showSpotifyConnectDialog() {
    final clientIdCtrl = TextEditingController(text: _spotify.clientId ?? '');
    final redirectCtrl = TextEditingController(text: _spotify.redirectUri);
    final tokenCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect Spotify'),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Connect via Spotify OAuth PKCE (recommended) or paste a Spotify Web API access token.',
                  style: TextStyle(fontSize: 13, color: Colors.grey),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: clientIdCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Spotify Client ID',
                    hintText: 'From developer.spotify.com/dashboard',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: redirectCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Redirect URI',
                    helperText: 'Add this exact URI in your Spotify App settings',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final cid = clientIdCtrl.text.trim();
                      if (cid.isEmpty) {
                        _showSnack('Please enter your Spotify Client ID.');
                        return;
                      }
                      Navigator.pop(ctx);
                      await _runPkceLoginFlow(cid, redirectCtrl.text.trim());
                    },
                    icon: const Icon(Icons.login),
                    label: const Text('Authorize in Browser (PKCE)'),
                  ),
                ),
                const Divider(height: 28),
                const Text(
                  'Or Quick Connect with Access Token:',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: tokenCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Spotify Access Token',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final tok = tokenCtrl.text.trim();
              if (tok.isEmpty) return;
              Navigator.pop(ctx);
              setState(() => _spotifyBusy = true);
              try {
                await _spotify.connectWithAccessToken(
                  tok,
                  clientId: clientIdCtrl.text.trim(),
                );
                await _refreshSpotifyOverview();
                _startSpotifyPolling();
              } catch (e) {
                _showSnack(e.toString());
              } finally {
                if (mounted) setState(() => _spotifyBusy = false);
              }
            },
            child: const Text('Use Token'),
          ),
        ],
      ),
    );
  }

  Future<void> _runPkceLoginFlow(String clientId, String redirectUri) async {
    setState(() => _spotifyBusy = true);
    try {
      final completedAutomatically = await _spotify.startPkceLogin(
        clientId: clientId,
        redirectUri: redirectUri,
      );
      if (completedAutomatically) {
        await _refreshSpotifyOverview();
        _startSpotifyPolling();
        _showSnack('Connected to Spotify as ${_spotify.displayName ?? "User"}');
        return;
      }

      if (!mounted) return;
      final pasteCtrl = TextEditingController();
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Complete Spotify Login'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'After approving in your browser, paste the redirected callback URL (or ?code= value) here:',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pasteCtrl,
                decoration: const InputDecoration(
                  hintText: 'http://127.0.0.1:43821/callback?code=...',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                final val = pasteCtrl.text.trim();
                Navigator.pop(ctx);
                if (val.isNotEmpty) {
                  try {
                    await _spotify.completeLoginFromRedirect(val);
                    await _refreshSpotifyOverview();
                    _startSpotifyPolling();
                    _showSnack('Connected to Spotify as ${_spotify.displayName ?? "User"}');
                  } catch (e) {
                    _showSnack(e.toString());
                  }
                }
              },
              child: const Text('Complete Login'),
            ),
          ],
        ),
      );
    } catch (e) {
      _showSnack('Spotify login failed: $e');
    } finally {
      if (mounted) setState(() => _spotifyBusy = false);
    }
  }

  void _showSnack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final localOrAssetList =
        _sourceMode == _MusicSourceMode.local ? _localPlaylist : _assetPlaylist;

    String nowPlayingTitle;
    String nowPlayingSub;
    if (_sourceMode == _MusicSourceMode.spotify) {
      nowPlayingTitle = _currentSpotifyTrack?.name ?? 'Spotify Connect';
      nowPlayingSub = _currentSpotifyTrack != null
          ? '${_currentSpotifyTrack!.artist}${_usingSpotifyConnect ? ' • Remote Device' : ' • In-App Preview'}'
          : (_spotify.isConnected
              ? 'Connected as ${_spotify.displayName ?? "Spotify User"}'
              : 'Connect Spotify or open a Spotify link');
    } else if (_sourceMode == _MusicSourceMode.local) {
      nowPlayingTitle = 'Local Library';
      nowPlayingSub = _localPlaylist.isNotEmpty
          ? p.basename(_localPlaylist[_currentIndex % _localPlaylist.length])
          : 'No local tracks imported';
    } else {
      nowPlayingTitle = '24/7 Lo-Fi Radio';
      nowPlayingSub = p.basename(_assetPlaylist[_currentIndex % _assetPlaylist.length]);
    }

    final bool hasTrackControls = _sourceMode == _MusicSourceMode.spotify
        ? (_usingSpotifyConnect || _currentSpotifyTrack?.previewUrl != null)
        : localOrAssetList.isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Music Player', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 24)),
        actions: [
          if (_sourceMode == _MusicSourceMode.spotify && _spotify.isConnected)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh Spotify Devices & Library',
              onPressed: _refreshSpotifyOverview,
            ),
          if (_sourceMode == _MusicSourceMode.spotify && _spotify.isConnected)
            IconButton(
              icon: const Icon(Icons.logout),
              tooltip: 'Disconnect Spotify',
              onPressed: () async {
                await _spotify.disconnect();
                _spotifyPollTimer?.cancel();
                setState(() {
                  _usingSpotifyConnect = false;
                  _spotifyDevices = [];
                  _spotifyPlaylists = [];
                  _spotifyTracks = [];
                  _currentSpotifyTrack = null;
                });
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: SegmentedButton<_MusicSourceMode>(
              segments: const [
                ButtonSegment(
                  value: _MusicSourceMode.lofi,
                  icon: Icon(Icons.radio),
                  label: Text('Lo-Fi Radio'),
                ),
                ButtonSegment(
                  value: _MusicSourceMode.local,
                  icon: Icon(Icons.library_music),
                  label: Text('Local'),
                ),
                ButtonSegment(
                  value: _MusicSourceMode.spotify,
                  icon: Icon(Icons.graphic_eq),
                  label: Text('Spotify'),
                ),
              ],
              selected: {_sourceMode},
              onSelectionChanged: (sel) => _switchSourceMode(sel.first),
            ),
          ),
          const SizedBox(height: 16),

          // Now playing card
          Card(
            elevation: 4,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: (_sourceMode == _MusicSourceMode.spotify
                              ? const Color(0xFF1DB954)
                              : theme.colorScheme.primary)
                          .withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      _sourceMode == _MusicSourceMode.spotify
                          ? Icons.graphic_eq
                          : (_sourceMode == _MusicSourceMode.local ? Icons.library_music : Icons.radio),
                      size: 48,
                      color: _sourceMode == _MusicSourceMode.spotify
                          ? const Color(0xFF1DB954)
                          : theme.colorScheme.primary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    nowPlayingTitle,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    nowPlayingSub,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Text(_formatDuration(_position), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                      Expanded(
                        child: Slider(
                          value: _position.inSeconds
                              .toDouble()
                              .clamp(0.0, _duration.inSeconds > 0 ? _duration.inSeconds.toDouble() : 1.0),
                          min: 0,
                          max: _duration.inSeconds > 0 ? _duration.inSeconds.toDouble() : 1.0,
                          onChanged: hasTrackControls
                              ? (val) async {
                                  final ms = val.toInt() * 1000;
                                  if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
                                    await _spotify.seek(ms, deviceId: _selectedDeviceId);
                                  } else {
                                    await _audioPlayer.seek(Duration(seconds: val.toInt()));
                                  }
                                }
                              : null,
                        ),
                      ),
                      Text(_formatDuration(_duration), style: const TextStyle(fontSize: 12, color: Colors.grey)),
                    ],
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton(
                        icon: Icon(
                          Icons.shuffle,
                          color: _isShuffle ? theme.colorScheme.primary : Colors.grey,
                        ),
                        onPressed: () async {
                          final next = !_isShuffle;
                          setState(() => _isShuffle = next);
                          if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
                            try {
                              await _spotify.setShuffle(next, deviceId: _selectedDeviceId);
                            } catch (e) {
                              _showSnack(e.toString());
                            }
                          }
                        },
                        tooltip: 'Shuffle',
                      ),
                      IconButton(
                        icon: const Icon(Icons.skip_previous, size: 34),
                        onPressed: hasTrackControls ? _playPrevious : null,
                      ),
                      const SizedBox(width: 12),
                      FloatingActionButton(
                        heroTag: 'music_play_fab',
                        onPressed: hasTrackControls ? _togglePlay : null,
                        backgroundColor: _sourceMode == _MusicSourceMode.spotify
                            ? const Color(0xFF1DB954)
                            : theme.colorScheme.primary,
                        child: Icon(_isPlaying ? Icons.pause : Icons.play_arrow, size: 32),
                      ),
                      const SizedBox(width: 12),
                      IconButton(
                        icon: const Icon(Icons.skip_next, size: 34),
                        onPressed: hasTrackControls ? _playNext : null,
                      ),
                      IconButton(
                        icon: Icon(
                          _repeatMode == 2 ? Icons.repeat_one : Icons.repeat,
                          color: _repeatMode == 0 ? Colors.grey : theme.colorScheme.primary,
                        ),
                        onPressed: () async {
                          final next = (_repeatMode + 1) % 3;
                          setState(() => _repeatMode = next);
                          if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
                            const states = ['off', 'context', 'track'];
                            try {
                              await _spotify.setRepeat(states[next], deviceId: _selectedDeviceId);
                            } catch (e) {
                              _showSnack(e.toString());
                            }
                          }
                        },
                        tooltip: 'Repeat Mode',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const Icon(Icons.volume_down),
                      Expanded(
                        child: Slider(
                          value: _volume,
                          onChanged: (val) async {
                            setState(() => _volume = val);
                            if (_sourceMode == _MusicSourceMode.spotify && _usingSpotifyConnect) {
                              try {
                                await _spotify.setVolume((val * 100).round(), deviceId: _selectedDeviceId);
                              } catch (_) {}
                            } else {
                              await _audioPlayer.setVolume(val);
                            }
                          },
                        ),
                      ),
                      const Icon(Icons.volume_up),
                    ],
                  ),
                  if (_sourceMode == _MusicSourceMode.local || _sourceMode == _MusicSourceMode.lofi)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: _importAudio,
                        icon: const Icon(Icons.file_download),
                        label: const Text('Import Audio Files'),
                      ),
                    ),
                  if (_sourceMode == _MusicSourceMode.spotify && _currentSpotifyTrack != null)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () => SpotifyService.openInSpotify(
                          _currentSpotifyTrack!.uri.isNotEmpty
                              ? _currentSpotifyTrack!.uri
                              : _currentSpotifyTrack!.externalUrl,
                        ),
                        icon: const Icon(Icons.open_in_new),
                        label: const Text('Open in Spotify'),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          if (_sourceMode == _MusicSourceMode.spotify)
            ..._buildSpotifySection(theme)
          else
            Card(
              child: Column(
                children: [
                  for (int index = 0; index < localOrAssetList.length; index++)
                    ListTile(
                      leading: Icon(
                        index == (_currentIndex % localOrAssetList.length)
                            ? Icons.volume_up
                            : Icons.music_note,
                        color: index == (_currentIndex % localOrAssetList.length)
                            ? theme.colorScheme.primary
                            : Colors.grey,
                      ),
                      title: Text(
                        p.basename(localOrAssetList[index]),
                        style: TextStyle(
                          fontWeight: index == (_currentIndex % localOrAssetList.length)
                              ? FontWeight.bold
                              : FontWeight.normal,
                          color: index == (_currentIndex % localOrAssetList.length)
                              ? theme.colorScheme.primary
                              : null,
                        ),
                      ),
                      onTap: () async {
                        setState(() {
                          _currentIndex = index;
                          _isPlaying = true;
                        });
                        await _audioPlayer.play(_getCurrentLocalOrAssetSource());
                      },
                    ),
                  if (localOrAssetList.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No local tracks imported yet.'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _buildSpotifySection(ThemeData theme) {
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.link, color: Color(0xFF1DB954)),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Spotify Connectivity',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _spotifyBusy ? null : _showSpotifyConnectDialog,
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFF1DB954)),
                    icon: Icon(_spotify.isConnected ? Icons.verified_user : Icons.login),
                    label: Text(_spotify.isConnected ? 'Reconnect' : 'Connect Spotify'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _linkController,
                      decoration: const InputDecoration(
                        hintText: 'Paste Spotify track/playlist URL or spotify: URI...',
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () async {
                      final link = _linkController.text.trim();
                      if (link.isEmpty) return;
                      if (_spotify.isConnected && link.startsWith('spotify:')) {
                        try {
                          if (link.contains(':playlist:') || link.contains(':album:')) {
                            await _spotify.play(contextUri: link, deviceId: _selectedDeviceId);
                          } else {
                            await _spotify.play(trackUri: link, deviceId: _selectedDeviceId);
                          }
                          setState(() {
                            _usingSpotifyConnect = true;
                            _isPlaying = true;
                          });
                          return;
                        } catch (_) {}
                      }
                      await SpotifyService.openInSpotify(link);
                    },
                    child: const Text('Play / Open'),
                  ),
                ],
              ),
              if (_spotify.isConnected) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Icon(Icons.devices, size: 18, color: Colors.grey),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: _spotifyDevices.any((d) => d.id == _selectedDeviceId)
                            ? _selectedDeviceId
                            : null,
                        hint: Text(
                          _spotifyDevices.isEmpty
                              ? 'No active Spotify Connect device found (open Spotify app)'
                              : 'Select Spotify Connect device',
                          overflow: TextOverflow.ellipsis,
                        ),
                        items: _spotifyDevices
                            .map((d) => DropdownMenuItem(
                                  value: d.id,
                                  child: Text('${d.name} (${d.type})${d.isActive ? ' • Active' : ''}'),
                                ))
                            .toList(),
                        onChanged: (id) async {
                          if (id == null) return;
                          setState(() => _selectedDeviceId = id);
                          try {
                            await _spotify.transferPlayback(id, play: false);
                            await _syncSpotifyPlaybackState();
                          } catch (e) {
                            _showSnack(e.toString());
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      if (_spotify.isConnected) ...[
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _searchController,
                        decoration: const InputDecoration(
                          hintText: 'Search Spotify tracks...',
                          prefixIcon: Icon(Icons.search),
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _searchSpotify(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: _spotifyBusy ? null : _searchSpotify,
                      child: const Text('Search'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Tracks'),
                      selected: _spotifyListTab != 'playlists',
                      onSelected: (_) => setState(() => _spotifyListTab = 'liked'),
                    ),
                    ChoiceChip(
                      label: Text('Playlists (${_spotifyPlaylists.length})'),
                      selected: _spotifyListTab == 'playlists',
                      onSelected: (_) => setState(() => _spotifyListTab = 'playlists'),
                    ),
                  ],
                ),
                if (_spotifyBusy)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: LinearProgressIndicator(),
                  ),
                const SizedBox(height: 8),
                if (_spotifyListTab == 'playlists')
                  ..._spotifyPlaylists.map(
                    (pl) => ListTile(
                      leading: const Icon(Icons.queue_music, color: Color(0xFF1DB954)),
                      title: Text(pl.name),
                      subtitle: Text('${pl.trackCount} tracks'),
                      trailing: Wrap(
                        spacing: 4,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.list),
                            tooltip: 'View Tracks',
                            onPressed: () => _loadPlaylistTracks(pl),
                          ),
                          IconButton(
                            icon: const Icon(Icons.play_arrow),
                            tooltip: 'Play Playlist',
                            onPressed: () => _playSpotifyPlaylist(pl),
                          ),
                        ],
                      ),
                      onTap: () => _loadPlaylistTracks(pl),
                    ),
                  )
                else ...[
                  if (_spotifyTracks.isEmpty && !_spotifyBusy)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No Spotify tracks loaded yet. Search or select a playlist.'),
                    ),
                  for (int i = 0; i < _spotifyTracks.length; i++)
                    ListTile(
                      leading: Icon(
                        _currentSpotifyTrack?.id == _spotifyTracks[i].id
                            ? Icons.equalizer
                            : Icons.music_note,
                        color: _currentSpotifyTrack?.id == _spotifyTracks[i].id
                            ? const Color(0xFF1DB954)
                            : Colors.grey,
                      ),
                      title: Text(_spotifyTracks[i].name),
                      subtitle: Text(_spotifyTracks[i].artist),
                      trailing: IconButton(
                        icon: const Icon(Icons.open_in_new, size: 18),
                        tooltip: 'Open in Spotify',
                        onPressed: () => SpotifyService.openInSpotify(_spotifyTracks[i].externalUrl),
                      ),
                      onTap: () => _playSpotifyTrack(_spotifyTracks[i], index: i),
                    ),
                ],
              ],
            ),
          ),
        ),
      ],
    ];
  }
}
