import 'package:just_audio/just_audio.dart';

class RadioPlaybackService {
  RadioPlaybackService._();
  static final RadioPlaybackService instance = RadioPlaybackService._();

  final AudioPlayer player = AudioPlayer();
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
