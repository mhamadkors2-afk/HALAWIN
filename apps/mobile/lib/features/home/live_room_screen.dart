import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:just_audio/just_audio.dart';
import '../../core/auth/supabase_auth_service.dart';

class LiveRoomScreen extends StatefulWidget {
  const LiveRoomScreen({super.key, required this.auth});
  final SupabaseAuthService auth;

  @override
  State<LiveRoomScreen> createState() => _LiveRoomScreenState();
}

class _LiveRoomScreenState extends State<LiveRoomScreen> {
  final AudioPlayer _player = AudioPlayer();
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  RTCPeerConnection? _peer;
  Timer? _signalTimer;
  int _signalCursor = 0;
  String? _adminId;
  bool _rtcListening = false;
  bool _rtcConnecting = false;
  bool _pollingSignals = false;
  final _comment = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _room = {};
  List<Map<String, dynamic>> _comments = [];
  List<Map<String, dynamic>> _gifts = [];
  List<Map<String, dynamic>> _catalog = [];

  @override
  void initState() {
    super.initState();
    _renderer.initialize();
    _refresh();
  }

  @override
  void dispose() {
    _comment.dispose();
    _player.dispose();
    _signalTimer?.cancel();
    unawaited(_stopWebRtcListen(notify: true));
    _renderer.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.auth.getLiveRoom();
      if (!mounted) return;
      setState(() {
        _room = data['room'] is Map ? Map<String, dynamic>.from(data['room'] as Map) : {};
        _comments = _rows(data['comments']);
        _gifts = _rows(data['gifts']);
        _catalog = _rows(data['catalog']);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleAudio() async {
    final url = _room['stream_url']?.toString() ?? '';
    if (url.isEmpty) {
      setState(() => _error = 'لم يتم إعداد رابط البث الصوتي بعد.');
      return;
    }
    try {
      if (_player.playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.idle) await _player.setUrl(url);
        await _player.play();
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذر تشغيل البث: $e');
    }
  }

  Future<void> _startWebRtcListen() async {
    if (_rtcConnecting || _rtcListening) return;
    setState(() { _rtcConnecting = true; _error = null; });
    try {
      if (_room['status'] != 'live' || _room['admin_only_publish'] != true) {
        throw Exception('الغرفة ليست في وضع البث المباشر للإدارة.');
      }
      final initial = await widget.auth.getLiveRoomSignals();
      _signalCursor = (initial['cursor'] as num?)?.toInt() ?? 0;
      await widget.auth.sendLiveRoomSignal(eventType: 'join', payload: {'client': 'flutter-android'});
      if (!mounted) return;
      setState(() => _rtcListening = true);
      _signalTimer = Timer.periodic(const Duration(milliseconds: 900), (_) => _pollWebRtcSignals());
      await _pollWebRtcSignals();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      await _stopWebRtcListen(notify: false);
    } finally {
      if (mounted) setState(() => _rtcConnecting = false);
    }
  }

  Future<void> _pollWebRtcSignals() async {
    if (!_rtcListening || _pollingSignals) return;
    _pollingSignals = true;
    try {
      final data = await widget.auth.getLiveRoomSignals(afterId: _signalCursor);
      if (data['roomLive'] == false) {
        await _stopWebRtcListen(notify: false);
        if (mounted) setState(() => _error = 'انتهى البث الصوتي.');
        return;
      }
      final signals = data['signals'];
      if (signals is List) {
        for (final raw in signals) {
          if (raw is! Map) continue;
          final id = (raw['id'] as num?)?.toInt() ?? 0;
          if (id > _signalCursor) _signalCursor = id;
          final sender = raw['sender_id']?.toString() ?? '';
          final event = raw['event_type']?.toString() ?? '';
          final payload = raw['payload'] is Map ? Map<String, dynamic>.from(raw['payload'] as Map) : <String, dynamic>{};
          if (event == 'offer' && sender.isNotEmpty) {
            await _answerOffer(sender, payload);
          } else if (event == 'ice' && _peer != null) {
            final candidate = payload['candidate']?.toString();
            if (candidate != null) {
              try {
                await _peer!.addCandidate(RTCIceCandidate(
                  candidate,
                  payload['sdpMid']?.toString(),
                  (payload['sdpMLineIndex'] as num?)?.toInt(),
                ));
              } catch (_) {}
            }
          } else if (event == 'leave') {
            await _stopWebRtcListen(notify: false);
            if (mounted) setState(() => _error = 'توقف البث من الإدارة.');
            return;
          }
        }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      _pollingSignals = false;
    }
  }

  Future<void> _answerOffer(String adminId, Map<String, dynamic> payload) async {
    final sdp = payload['sdp']?.toString();
    if (sdp == null) return;
    await _peer?.close();
    await _peer?.dispose();
    _adminId = adminId;
    final peer = await createPeerConnection({
      'iceServers': [{'urls': 'stun:stun.l.google.com:19302'}],
      'sdpSemantics': 'unified-plan',
    });
    _peer = peer;
    peer.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        _renderer.srcObject = event.streams.first;
        if (mounted) setState(() {});
      }
    };
    peer.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      unawaited(widget.auth.sendLiveRoomSignal(
        eventType: 'ice',
        targetId: adminId,
        payload: {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      ));
    };
    await peer.setRemoteDescription(RTCSessionDescription(sdp, payload['type']?.toString() ?? 'offer'));
    final answer = await peer.createAnswer();
    await peer.setLocalDescription(answer);
    await widget.auth.sendLiveRoomSignal(
      eventType: 'answer',
      targetId: adminId,
      payload: {'sdp': answer.sdp, 'type': answer.type},
    );
  }

  Future<void> _stopWebRtcListen({bool notify = true}) async {
    _signalTimer?.cancel();
    _signalTimer = null;
    if (notify && _rtcListening && _adminId != null) {
      await widget.auth.sendLiveRoomSignal(eventType: 'leave', targetId: _adminId, payload: {}).catchError((_) {});
    }
    final peer = _peer;
    _peer = null;
    if (peer != null) {
      await peer.close();
      await peer.dispose();
    }
    _renderer.srcObject = null;
    _adminId = null;
    if (mounted) setState(() => _rtcListening = false);
  }

  Future<void> _sendComment() async {
    final text = _comment.text.trim();
    if (text.isEmpty) return;
    setState(() => _busy = true);
    try {
      await widget.auth.postLiveComment(text);
      _comment.clear();
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _react(String code) async {
    try {
      await widget.auth.sendLiveReaction(code);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم تسجيل تفاعلك.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _sendGift(Map<String, dynamic> gift) async {
    final controller = TextEditingController(text: '1');
    final quantity = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('إرسال ${gift['title']}'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'الكمية (1 إلى 100)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(context, int.tryParse(controller.text)), child: const Text('إرسال')),
        ],
      ),
    );
    controller.dispose();
    if (quantity == null || quantity < 1 || quantity > 100) return;
    setState(() => _busy = true);
    try {
      final result = await widget.auth.sendLiveGift(
        giftCode: gift['code'].toString(),
        quantity: quantity,
        idempotencyKey: 'room-gift-${gift['code']}-${DateTime.now().microsecondsSinceEpoch}',
      );
      await _refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('أرسلت الهدية مقابل ${result['gift']?['total_tokens'] ?? ''} توكنز.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = _room['status'] == 'live';
    final allowComments = _room['allow_comments'] == true;
    final allowReactions = _room['allow_reactions'] == true;
    final allowGifts = _room['allow_gifts'] == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(_room['title']?.toString() ?? 'غرفة هلا وين'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(live ? Icons.radio_button_checked : Icons.radio_button_off, color: live ? Colors.red : Colors.grey),
              const SizedBox(width: 8),
              Text(live ? 'الغرفة على الهواء' : 'الغرفة غير مباشرة', style: const TextStyle(fontWeight: FontWeight.w900)),
            ]),
            const SizedBox(height: 8),
            Text(_room['description']?.toString() ?? ''),
            const SizedBox(height: 12),
            if (live && _room['admin_only_publish'] == true) FilledButton.icon(
              onPressed: _rtcConnecting ? null : _rtcListening ? () => _stopWebRtcListen() : _startWebRtcListen,
              icon: Icon(_rtcListening ? Icons.headset_off_rounded : Icons.headphones_rounded),
              label: Text(_rtcConnecting ? 'جارٍ الاتصال...' : _rtcListening ? 'إيقاف الاستماع المباشر' : 'استمع إلى ميكروفون الإدارة مباشرة'),
            ),
            if (live && (_room['stream_url']?.toString().isNotEmpty ?? false)) OutlinedButton.icon(
              onPressed: _toggleAudio,
              icon: Icon(_player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
              label: Text(_player.playing ? 'إيقاف رابط البث مؤقتاً' : 'استمع إلى رابط البث'),
            ),
            Offstage(
              offstage: true,
              child: SizedBox(width: 1, height: 1, child: RTCVideoView(_renderer)),
            ),
          ]))),
          if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
          if (allowReactions) ...[
            const SizedBox(height: 12),
            const Text('التفاعلات', style: TextStyle(fontWeight: FontWeight.w900)),
            Wrap(spacing: 8, children: [
              _reaction('like','إعجاب'),
              _reaction('heart','قلب'),
              _reaction('laugh','ضحك'),
              _reaction('clap','تصفيق'),
              _reaction('wow','مذهل'),
            ]),
          ],
          if (allowGifts) ...[
            const SizedBox(height: 16),
            const Text('الهدايا', style: TextStyle(fontWeight: FontWeight.w900)),
            Wrap(spacing: 8, runSpacing: 8, children: _catalog.map((gift) => ActionChip(
              avatar: const Icon(Icons.card_giftcard_rounded, size: 17),
              label: Text('${gift['title']} • ${gift['token_cost']}'),
              onPressed: _busy ? null : () => _sendGift(gift),
            )).toList()),
          ],
          const SizedBox(height: 18),
          const Text('دردشة الغرفة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
          if (allowComments) Row(children: [
            Expanded(child: TextField(
              controller: _comment,
              maxLength: 500,
              decoration: const InputDecoration(hintText: 'اكتب تعليقاً محترماً...', counterText: ''),
            )),
            IconButton(onPressed: _busy ? null : _sendComment, icon: const Icon(Icons.send_rounded, color: Color(0xFF21D4C2))),
          ]) else const Text('التعليقات مغلقة من الإدارة حالياً.'),
          if (_comments.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('لا توجد تعليقات بعد.')),
          ..._comments.map((comment) => Card(
            child: ListTile(
              dense: true,
              leading: const CircleAvatar(radius: 17, child: Icon(Icons.person_outline_rounded, size: 18)),
              title: Text(comment['display_name']?.toString() ?? 'عضو'),
              subtitle: Text(comment['body']?.toString() ?? ''),
            ),
          )),
          if (_gifts.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('الهدايا الأخيرة', style: TextStyle(fontWeight: FontWeight.w900)),
            ..._gifts.take(10).map((gift) => ListTile(
              leading: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFB547)),
              title: Text('${gift['display_name'] ?? 'عضو'} أرسل ${gift['gift_title'] ?? 'هدية'}'),
              subtitle: Text('${gift['quantity']} • ${gift['total_tokens']} توكنز'),
            )),
          ],
        ],
      ),
    );
  }

  Widget _reaction(String code, String label) => ActionChip(
    avatar: const Icon(Icons.favorite_border_rounded, size: 17),
    label: Text(label),
    onPressed: () => _react(code),
  );
}
