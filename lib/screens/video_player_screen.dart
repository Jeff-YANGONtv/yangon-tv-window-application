import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:window_manager/window_manager.dart';

import '../auth/auth_service.dart';
import '../deep_links/app_deep_link.dart';
import '../widgets/app_page_link_button.dart';

class VideoPlayerScreen extends StatefulWidget {
  const VideoPlayerScreen({
    required this.service,
    required this.url,
    required this.headers,
    required this.title,
    required this.posterUrl,
    required this.contentType,
    required this.contentId,
    this.initialPosition = 0,
    this.localFilePath,
    this.saveProgress = true,
    super.key,
  });

  final AuthService service;
  final String url;
  final Map<String, String> headers;
  final String title;
  final String posterUrl;
  final String contentType;
  final int contentId;
  final int initialPosition;
  final String? localFilePath;
  final bool saveProgress;

  @override
  State<VideoPlayerScreen> createState() => _VideoPlayerScreenState();
}

class _VideoPlayerScreenState extends State<VideoPlayerScreen> {
  late final Player _player;
  late final VideoController _videoController;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  Timer? _progressTimer;
  Timer? _controlsTimer;
  String? _error;
  bool _showControls = true;
  bool _landscapeMode = false;
  bool _muted = false;
  bool _playing = false;
  double _volume = 100;
  double _playbackSpeed = 1;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _completedSaved = false;
  int _lastSavedPosition = -1;

  bool get _isDesktop => Platform.isWindows || Platform.isLinux || Platform.isMacOS;

  @override
  void initState() {
    super.initState();
    _player = Player(configuration: const PlayerConfiguration(title: 'Yangon TV'));
    _videoController = VideoController(_player);
    _subscriptions.add(_player.stream.playing.listen((value) {
      if (mounted) setState(() => _playing = value);
    }));
    _subscriptions.add(_player.stream.position.listen((value) {
      if (!mounted) return;
      setState(() => _position = value);
      if (_duration > Duration.zero && value >= _duration && !_completedSaved) {
        _completedSaved = true;
        unawaited(_saveProgress(completed: true, force: true));
      }
    }));
    _subscriptions.add(_player.stream.duration.listen((value) {
      if (mounted) setState(() => _duration = value);
    }));
    _subscriptions.add(_player.stream.error.listen((message) {
      if (mounted && message.trim().isNotEmpty) setState(() => _error = message);
    }));
    unawaited(_toggleLandscape());
    unawaited(_initializePlayer());
    _progressTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _saveProgress(),
    );
  }

  Future<void> _initializePlayer() async {
    final path = widget.localFilePath;
    final uri = path == null ? Uri.tryParse(widget.url) : null;
    if (path == null && (uri == null || uri.scheme != 'https')) {
      if (mounted) setState(() => _error = 'The video link is not valid.');
      return;
    }
    try {
      final media = path != null
          ? Media(path)
          : Media(widget.url, httpHeaders: widget.headers);
      await _player.open(media, play: false);
      final resumeAt = widget.initialPosition;
      if (resumeAt > 0 && resumeAt < _duration.inSeconds - 5) {
        await _player.seek(Duration(seconds: resumeAt));
      }
      if (_playbackSpeed != 1) await _player.setRate(_playbackSpeed);
      await _player.play();
      _revealControlsTemporarily();
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = widget.localFilePath != null
              ? 'This downloaded video could not be opened. It may be incomplete or no longer available on this device.'
              : 'YGNTV could not open this protected stream. The video may not have an uploaded rendition yet.';
        });
      }
    }
  }

  Future<void> _saveProgress({bool completed = false, bool force = false}) async {
    if (!widget.saveProgress) return;
    final position = _position.inSeconds.clamp(0, 1 << 30);
    final duration = _duration.inSeconds;
    if (duration <= 0 || (!force && position - _lastSavedPosition < 15)) return;
    _lastSavedPosition = position;
    try {
      await widget.service.updateViewingProgress(
        contentType: widget.contentType,
        contentId: widget.contentId,
        positionSeconds: position,
        durationSeconds: duration,
        completed: completed,
      );
    } catch (_) {}
  }

  Future<void> _togglePlayback() async {
    if (_duration <= Duration.zero) return;
    if (_playing) {
      await _player.pause();
      await _saveProgress(force: true);
    } else {
      await _player.play();
    }
    _revealControlsTemporarily();
  }

  Future<void> _seek(double seconds) async {
    await _player.seek(Duration(seconds: seconds.round()));
    _revealControlsTemporarily();
  }

  Future<void> _seekRelative(int seconds) async {
    final target = (_position.inSeconds + seconds)
        .clamp(0, _duration.inSeconds)
        .toInt();
    await _player.seek(Duration(seconds: target));
    _revealControlsTemporarily();
  }

  Future<void> _toggleMute() async {
    if (_muted) {
      await _player.setVolume(_volume);
      if (mounted) setState(() => _muted = false);
    } else {
      await _player.setVolume(0);
      if (mounted) setState(() => _muted = true);
    }
    _revealControlsTemporarily();
  }

  void _revealControlsTemporarily() {
    _controlsTimer?.cancel();
    if (!mounted) return;
    if (!_showControls) setState(() => _showControls = true);
    _controlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _showControls = false);
    });
  }

  void _toggleControls() {
    if (_showControls) {
      _controlsTimer?.cancel();
      setState(() => _showControls = false);
    } else {
      _revealControlsTemporarily();
    }
  }

  Future<void> _toggleLandscape() async {
    final next = !_landscapeMode;
    if (_isDesktop) {
      await windowManager.setFullScreen(next);
    } else if (next) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    }
    if (mounted) {
      setState(() => _landscapeMode = next);
      _revealControlsTemporarily();
    }
  }

  Future<void> _exitFullscreenOrBack() async {
    if (_landscapeMode) {
      await _toggleLandscape();
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _setPlaybackSpeed(double speed) async {
    _playbackSpeed = speed;
    await _player.setRate(speed);
    if (mounted) setState(() {});
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.space) {
      unawaited(_togglePlayback());
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      unawaited(_seekRelative(-10));
    } else if (key == LogicalKeyboardKey.arrowRight) {
      unawaited(_seekRelative(10));
    } else if (key == LogicalKeyboardKey.keyF) {
      unawaited(_toggleLandscape());
    } else if (key == LogicalKeyboardKey.keyM) {
      unawaited(_toggleMute());
    } else if (key == LogicalKeyboardKey.escape) {
      unawaited(_exitFullscreenOrBack());
    } else {
      return KeyEventResult.ignored;
    }
    _revealControlsTemporarily();
    return KeyEventResult.handled;
  }

  Widget _skipButton({required bool forward}) => IconButton.filledTonal(
    tooltip: forward ? 'Forward 10 seconds' : 'Back 10 seconds',
    onPressed: () => unawaited(_seekRelative(forward ? 10 : -10)),
    icon: SizedBox(
      width: 42,
      height: 42,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(forward ? Icons.forward_rounded : Icons.replay_rounded, size: 36),
          Positioned(
            bottom: 4,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFF35333A),
                borderRadius: BorderRadius.circular(4),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 2),
                child: Text('10', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900)),
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _speedMenu() => PopupMenuButton<double>(
    tooltip: 'Playback speed',
    initialValue: _playbackSpeed,
    onSelected: (speed) => unawaited(_setPlaybackSpeed(speed)),
    itemBuilder: (context) => [1, 2, 3, 5, 10]
        .map((speed) => PopupMenuItem<double>(
              value: speed.toDouble(),
              child: Text('$speed×${speed == _playbackSpeed ? '  ✓' : ''}'),
            ))
        .toList(growable: false),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      child: Text('${_playbackSpeed.toStringAsFixed(_playbackSpeed % 1 == 0 ? 0 : 1)}×', style: const TextStyle(fontWeight: FontWeight.w800)),
    ),
  );

  @override
  void dispose() {
    _progressTimer?.cancel();
    _controlsTimer?.cancel();
    unawaited(_saveProgress(force: true));
    for (final subscription in _subscriptions) unawaited(subscription.cancel());
    unawaited(_player.dispose());
    if (_isDesktop) {
      unawaited(windowManager.setFullScreen(false));
    } else {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
      unawaited(SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = _duration.inSeconds;
    final position = _position.inSeconds;
    final sliderMax = duration > 0 ? duration.toDouble() : 1.0;
    final sliderValue = position.toDouble().clamp(0, sliderMax).toDouble();
    final videoParams = _player.state.videoParams;
    final aspectRatio = (videoParams.w ?? 0) > 0 && (videoParams.h ?? 0) > 0
        ? videoParams.w! / videoParams.h!
        : 16 / 9;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: _landscapeMode
          ? null
          : AppBar(
              backgroundColor: const Color(0xFF09090D),
              title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              actions: [
                if (widget.contentId > 0 && {'movie', 'episode'}.contains(widget.contentType)) AppPageLinkButton(uri: AppDeepLink.linkFor('watch/${widget.contentType}/${widget.contentId}')),
                IconButton(tooltip: _muted ? 'Unmute' : 'Mute', onPressed: _toggleMute, icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded)),
                _speedMenu(),
                IconButton(tooltip: 'Fullscreen', onPressed: () => unawaited(_toggleLandscape()), icon: const Icon(Icons.fullscreen_rounded)),
              ],
            ),
      body: SafeArea(
        top: false,
        bottom: !_landscapeMode,
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: AspectRatio(
                  aspectRatio: aspectRatio,
                  child: _error != null
                      ? _errorState()
                      : Focus(
                          autofocus: true,
                          onKeyEvent: _onKeyEvent,
                          child: GestureDetector(
                            onTap: _toggleControls,
                            onDoubleTap: () => unawaited(_toggleLandscape()),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Video(controller: _videoController),
                                if (_duration <= Duration.zero && _error == null) const Center(child: CircularProgressIndicator(color: Color(0xFFE5454F))),
                                if (_showControls) _controlsOverlay(sliderMax, sliderValue, duration, position),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (!_landscapeMode)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 22),
                child: Row(
                  children: [
                    const Icon(Icons.verified_user_outlined, color: Color(0xFFE8C27E), size: 18),
                    const SizedBox(width: 9),
                    Expanded(child: Text(widget.localFilePath != null ? 'Downloaded video · available offline on this device' : _duration > Duration.zero ? 'Protected YGNTV playback · progress saves automatically' : 'Opening the protected YGNTV stream…', style: const TextStyle(color: Color(0xFFA4A1AA), fontSize: 11))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _controlsOverlay(double sliderMax, double sliderValue, int duration, int position) => Stack(
    fit: StackFit.expand,
    children: [
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x66000000), Color(0x00000000), Color(0x99000000)], stops: [0, .45, 1]))),
      Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [_skipButton(forward: false), const SizedBox(width: 16), IconButton.filledTonal(onPressed: _togglePlayback, iconSize: 42, icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded)), const SizedBox(width: 16), _skipButton(forward: true)]),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
            child: Row(children: [Text(_timeLabel(position), style: const TextStyle(fontSize: 10, fontFeatures: [FontFeature.tabularFigures()])), Expanded(child: Slider(min: 0, max: sliderMax, value: sliderValue.toDouble(), onChanged: duration > 0 ? _seek : null)), Text(_timeLabel(duration), style: const TextStyle(fontSize: 10, fontFeatures: [FontFeature.tabularFigures()]))]),
          ),
        ],
      ),
      if (_landscapeMode)
        Positioned(
          top: 2,
          left: 4,
          right: 4,
          child: Row(children: [IconButton(tooltip: 'Back', onPressed: _exitFullscreenOrBack, icon: const Icon(Icons.arrow_back_rounded)), Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))), IconButton(tooltip: _muted ? 'Unmute' : 'Mute', onPressed: _toggleMute, icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded)), _speedMenu(), IconButton(tooltip: 'Exit fullscreen', onPressed: () => unawaited(_toggleLandscape()), icon: const Icon(Icons.fullscreen_exit_rounded))]),
        ),
    ],
  );

  Widget _errorState() => Padding(
    padding: const EdgeInsets.all(26),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      const Icon(Icons.error_outline_rounded, color: Color(0xFFE8C27E), size: 34),
      const SizedBox(height: 12),
      Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFE4E1E6), height: 1.45)),
      const SizedBox(height: 10),
      const Text('Playback needs an active Premium entitlement and a published video rendition.', textAlign: TextAlign.center, style: TextStyle(color: Color(0xFFA4A1AA), fontSize: 11, height: 1.4)),
    ]),
  );
}

String _timeLabel(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final remainder = safe % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = remainder.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$minutes:$ss';
}
