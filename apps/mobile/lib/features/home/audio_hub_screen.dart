import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import '../../core/auth/supabase_auth_service.dart';
import 'live_room_screen.dart';

class AudioHubScreen extends StatefulWidget {
  const AudioHubScreen({super.key, required this.auth});
  final SupabaseAuthService auth;

  @override
  State<AudioHubScreen> createState() => _AudioHubScreenState();
}

class _AudioHubScreenState extends State<AudioHubScreen> {
  final AudioPlayer _player = AudioPlayer();
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _overview = {};
  String? _activeTitle;
  String? _activeUrl;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.auth.getPublicOverview();
      if (mounted) setState(() => _overview = data);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _play(String title, String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      setState(() => _error = 'رابط البث غير صالح أو لا يستخدم HTTPS.');
      return;
    }
    try {
      setState(() { _error = null; _activeTitle = title; _activeUrl = rawUrl; });
      await _player.setUrl(rawUrl);
      await _player.play();
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر تشغيل البث: ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _playChannel(Map<String, dynamic> channel, List<Map<String, dynamic>> tracks) async {
    final title = channel['title']?.toString() ?? 'إذاعة HALAWIN';
    final validTracks = tracks.where((track) {
      final uri = Uri.tryParse(track['public_url']?.toString() ?? '');
      return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
    }).toList();
    if (validTracks.isEmpty) {
      final url = channel['stream_url']?.toString() ?? '';
      if (url.isNotEmpty) {
        await _play(title, url);
      } else if (mounted) {
        setState(() => _error = 'لا توجد ملفات صوتية منشورة في هذه القناة بعد.');
      }
      return;
    }
    try {
      setState(() { _error = null; _activeTitle = title; _activeUrl = 'playlist:${channel['code'] ?? ''}'; });
      final source = ConcatenatingAudioSource(
        children: validTracks.map((track) => AudioSource.uri(
          Uri.parse(track['public_url'].toString()),
          tag: track['title']?.toString() ?? title,
        )).toList(),
      );
      await _player.setLoopMode(LoopMode.all);
      await _player.setAudioSource(source);
      await _player.play();
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر تشغيل قائمة الراديو: ${e.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<void> _toggle() async {
    if (_player.playing) {
      await _player.pause();
    } else if (_activeUrl != null) {
      await _player.play();
    }
  }

  Future<void> _openLiveRoom() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => LiveRoomScreen(auth: widget.auth),
    ));
    await _load();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final room = _overview['room'] is Map
        ? Map<String, dynamic>.from(_overview['room'] as Map)
        : <String, dynamic>{};
    final channels = (_overview['radio'] is List ? _overview['radio'] as List : const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final programs = (_overview['radioPrograms'] is List ? _overview['radioPrograms'] as List : const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    final radioTracks = (_overview['radioTracks'] is List ? _overview['radioTracks'] as List : const [])
        .whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('الراديو والغرفة المباشرة'),
        actions: [IconButton(onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  Container(
                    width: 52, height: 52,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFF21D4C2), Color(0xFF7548E8)]),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.graphic_eq_rounded, color: Colors.white, size: 28),
                  ),
                  const SizedBox(width: 13),
                  const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('صوت HALAWIN', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                    Text('إذاعات وبرامج وغرفة المنصة الرسمية'),
                  ])),
                ]),
              ),
            ),
            if (_error != null) Card(
              color: Theme.of(context).colorScheme.errorContainer,
              child: Padding(padding: const EdgeInsets.all(14), child: Text(_error!)),
            ),
            const SizedBox(height: 8),
            Text('الغرفة المباشرة', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            Card(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.mic_external_on_rounded)),
                title: Text(room['title']?.toString() ?? 'غرفة هلا وين'),
                subtitle: Text(room['status'] == 'live' ? 'البث المباشر متاح الآن' : 'لا يوجد بث مباشر حالياً'),
                trailing: room['status'] == 'live'
                    ? FilledButton(onPressed: _openLiveRoom, child: const Text('دخول الغرفة'))
                    : const Chip(label: Text('غير مباشر')),
              ),
            ),
            const SizedBox(height: 16),
            Text('قنوات الراديو', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            if (_loading) const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            else if (channels.isEmpty)
              const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد قناة بث مفعّلة حالياً. ستظهر القنوات هنا بعد إعدادها من الإدارة.')))
            else
              ...channels.map((channel) => Card(
                margin: const EdgeInsets.only(top: 9),
                child: ListTile(
                  leading: const CircleAvatar(child: Icon(Icons.radio_rounded)),
                  title: Text(channel['title']?.toString() ?? 'قناة إذاعية'),
                  subtitle: Text(channel['description']?.toString() ?? 'إذاعة HALAWIN'),
                  trailing: IconButton(
                    tooltip: 'تشغيل القناة',
                    onPressed: () => _playChannel(channel, radioTracks.where((track) => track['channel_code']?.toString() == channel['code']?.toString()).toList()),
                    icon: const Icon(Icons.play_circle_fill_rounded, size: 34),
                  ),
                ),
              )),
            const SizedBox(height: 16),
            Text('جدول البرامج', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
            if (programs.isEmpty)
              const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد برامج منشورة في الجدول حالياً.')))
            else
              ...programs.map((program) => Card(
                margin: const EdgeInsets.only(top: 8),
                child: ListTile(
                  leading: const Icon(Icons.schedule_rounded),
                  title: Text(program['title']?.toString() ?? 'برنامج'),
                  subtitle: Text('${program['channel_title'] ?? 'HALAWIN Radio'} • ${program['host_name'] ?? 'إذاعة HALAWIN'}'),
                  trailing: Text(_time(program['starts_at'])),
                ),
              )),
            const SizedBox(height: 100),
          ],
        ),
      ),
      bottomNavigationBar: StreamBuilder<PlayerState>(
        stream: _player.playerStateStream,
        builder: (context, snapshot) {
          if (_activeTitle == null) return const SizedBox.shrink();
          final playing = snapshot.data?.playing ?? false;
          return SafeArea(
            child: Material(
              elevation: 12,
              child: ListTile(
                leading: Icon(playing ? Icons.equalizer_rounded : Icons.pause_circle_outline_rounded, color: const Color(0xFF21D4C2)),
                title: Text(_activeTitle!, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(playing ? 'يتم التشغيل الآن' : 'متوقف مؤقتاً'),
                trailing: IconButton(onPressed: _toggle, icon: Icon(playing ? Icons.pause_rounded : Icons.play_arrow_rounded)),
              ),
            ),
          );
        },
      ),
    );
  }

  String _time(dynamic raw) {
    final value = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (value == null) return '—';
    return '${value.day}/${value.month} • ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';
  }
}
