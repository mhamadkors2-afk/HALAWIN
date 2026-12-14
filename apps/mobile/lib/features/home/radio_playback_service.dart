import 'package:flutter/foundation.dart';\nimport 'package:just_audio/just_audio.dart';

class RadioPlaybackService {
  RadioPlaybackService._();
  static final RadioPlaybackService instance = RadioPlaybackService._();

  AudioPlayer? _player;\n  AudioPlayer get player => _player ??= _createPlayer();\n  final ValueNotifier<bool> isPlaying = ValueNotifier<bool>(false);\n\n  AudioPlayer _createPlayer() {\n    final created = AudioPlayer();\n    created.playerStateStream.listen((state) => isPlaying.value = state.playing);\n    return created;\n  }
  String? activeTitle;
  String? activeUrl;
  String? activeChannelCode;

  Future<void> playStream({required String title, required String url}) async {
    activeTitle = title;
    activeUrl = url;
    activeChannelCode = null;
    await player.setLoopMode(LoopMode.off);
    await player.setUrl(url);
    await player.play();
  }

  Future<void> playPlaylist({
    required String title,
    required String channelCode,
    required List<Map<String, dynamic>> tracks,
  }) async {
    final valid = tracks.where((track) {
      final uri = Uri.tryParse(track['public_url']?.toString() ?? '');
      return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
    }).toList();
    if (valid.isEmpty) throw StateError('لا توجد ملفات صالحة للتشغيل.');
    activeTitle = title;
    activeChannelCode = channelCode;
    activeUrl = 'playlist:$channelCode';
    final source = ConcatenatingAudioSource(
      children: valid.map((track) => AudioSource.uri(
        Uri.parse(track['public_url'].toString()),
        tag: track['title']?.toString() ?? title,
      )).toList(),
    );
    await player.setLoopMode(LoopMode.all);
    await player.setAudioSource(source);
    await player.play();
  }

  Future<void> toggle() async {
    if (player.playing) {
      await player.pause();
    } else if (activeUrl != null) {
      await player.play();
    }
  }

  Future<void> stop() async {
    await player.stop();
    activeTitle = null;
    activeUrl = null;
    activeChannelCode = null;
  }
}
