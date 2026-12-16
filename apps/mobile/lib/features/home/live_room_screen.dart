import 'dart:async';
import 'dart:math' as math;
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
  String? _autoSfuAttemptKey;
  Timer? _signalTimer;
  Timer? _roomSyncTimer;
  int _signalCursor = 0;
  String? _adminId;
  bool _rtcListening = false;
  bool _rtcConnecting = false;
  bool _pollingSignals = false;
  final _comment = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  bool _sendingComment = false;
  bool _commentBanned = false;
  String? _myUserId;
  String? _error;
  Map<String, dynamic> _room = {};
  List<Map<String, dynamic>> _comments = [];
  List<Map<String, dynamic>> _gifts = [];
  List<Map<String, dynamic>> _reactions = [];
  List<Map<String, dynamic>> _catalog = [];
  final GlobalKey _commentsKey = GlobalKey();
  final GlobalKey _giftsKey = GlobalKey();
  final List<OverlayEntry> _heartEntries = [];
  final List<Timer> _heartTimers = [];
  final Set<String> _seenReactionIds = {};

  @override
  void initState() {
    super.initState();
    _renderer.initialize();
    _refresh();
    _roomSyncTimer = Timer.periodic(const Duration(seconds: 5), (_) => _refreshRoomActivity());
  }

  @override
  void dispose() {
    _roomSyncTimer?.cancel();
    for (final timer in _heartTimers) { timer.cancel(); }
    for (final entry in _heartEntries) { entry.remove(); }
    unawaited(widget.auth.unsubscribeLiveRoomComments());
    _comment.dispose();
    _player.dispose();
    _signalTimer?.cancel();
    unawaited(_stopWebRtcListen(notify: true));
    _renderer.dispose();
    super.dispose();
  }

  int _intValue(dynamic value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }

  int? _nullableIntValue(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.auth.getLiveRoom();
      if (!mounted) return;
      final room = data['room'] is Map
          ? Map<String, dynamic>.from(data['room'] as Map)
          : <String, dynamic>{};
      setState(() {
        _room = room;
        _comments = <Map<String, dynamic>>[];
        _commentBanned = data['commentBanned'] == true;
        _gifts = <Map<String, dynamic>>[];
        _reactions = <Map<String, dynamic>>[];
        _seenReactionIds.clear();
        _catalog = _rows(data['catalog']);
      });
      _maybeAutoStartSfu(room);
      if (room['status'] == 'live') {
        if (_myUserId == null) {
          try {
            final me = await widget.auth.getCurrentUser();
            final user = me['user'];
            if (user is Map) _myUserId = user['id']?.toString();
          } catch (_) {}
        }
        await widget.auth.subscribeLiveRoomComments(
          onComment: _handleLiveComment,
          onBan: _handleCommentBan,
          onGift: _handleLiveGift,
          onReaction: _handleLiveReaction,
        );
      } else {
        await widget.auth.unsubscribeLiveRoomComments();
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<RTCSessionDescription> _setLocalDescriptionAndWait(
    RTCPeerConnection peer,
    RTCSessionDescription description,
  ) async {
    final gathered = Completer<void>();
    peer.onIceGatheringState = (state) {
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) {
        gathered.complete();
      }
    };
    await peer.setLocalDescription(description);
    if (peer.iceGatheringState != RTCIceGatheringState.RTCIceGatheringStateComplete) {
      await gathered.future.timeout(const Duration(seconds: 12),
        onTimeout: () => throw Exception('انتهت مهلة تجهيز اتصال الاستماع.'));
    }
    return await peer.getLocalDescription() ?? description;
  }

  Future<void> _startCloudflareSfuListen() async {
    if (_rtcConnecting || _rtcListening) return;
    setState(() { _rtcConnecting = true; _error = null; });
    RTCPeerConnection? peer;
    try {
      final iceConfig = await widget.auth.getLiveRoomAudioIceServers();
      final iceServers = iceConfig['iceServers'] is List
          ? (iceConfig['iceServers'] as List)
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .toList()
          : <Map<String, dynamic>>[{'urls': 'stun:stun.cloudflare.com:3478'}];
      final response = await widget.auth.subscribeLiveRoomAudio();
      final offer = response['sessionDescription'];
      final sessionToken = response['sessionToken']?.toString() ?? '';
      if (offer is! Map || offer['type'] != 'offer' || offer['sdp'] is! String || sessionToken.isEmpty) {
        throw Exception('لم يستلم التطبيق بيانات اتصال صوتية صالحة.');
      }
      peer = await createPeerConnection({
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
      });
      _peer = peer;
      peer.onTrack = (event) async {
        try {
          if (event.streams.isNotEmpty) {
            _renderer.srcObject = event.streams.first;
          } else {
            final stream = await createLocalMediaStream('halawin-sfu-audio');
            await stream.addTrack(event.track);
            _renderer.srcObject = stream;
          }
          if (mounted) setState(() {});
        } catch (error) {
          if (mounted) setState(() => _error = 'وصل مسار الصوت لكن تعذر تشغيله: $error');
        }
      };
      peer.onConnectionState = (state) {
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed && mounted) {
          setState(() => _error = 'انقطع الاتصال بخادم الصوت. أعد المحاولة.');
        }
      };
      await peer.setRemoteDescription(RTCSessionDescription(
        offer['sdp'].toString(),
        offer['type'].toString(),
      ));
      final answer = await peer.createAnswer();
      final local = await _setLocalDescriptionAndWait(peer, answer);
      if (local.sdp == null || local.sdp!.isEmpty) {
        throw Exception('تعذر تجهيز إجابة اتصال الصوت.');
      }
      await widget.auth.renegotiateLiveRoomAudio(
        sessionToken: sessionToken,
        sdp: local.sdp!,
      );
      if (peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        throw Exception('فشل اتصال الصوت مع خادم البث.');
      }
      if (peer.connectionState != RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        final connected = Completer<void>();
        peer.onConnectionState = (state) {
          if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected && !connected.isCompleted) {
            connected.complete();
          } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed && !connected.isCompleted) {
            connected.completeError(Exception('فشل اتصال الصوت مع خادم البث.'));
          }
        };
        await connected.future.timeout(const Duration(seconds: 20),
          onTimeout: () => throw Exception('لم يكتمل اتصال الاستماع خلال المهلة المحددة.'));
      }
      if (mounted) setState(() { _rtcListening = true; _error = null; });
    } catch (error) {
      final failedPeer = _peer ?? peer;
      _peer = null;
      if (failedPeer != null) {
        await failedPeer.close().catchError((_) {});
        await failedPeer.dispose().catchError((_) {});
      }
      if (mounted) setState(() => _error = error.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _rtcConnecting = false);
    }
  }

  void _maybeAutoStartSfu(Map<String, dynamic> room) {
    final isLive = room['status'] == 'live';
    final provider = room['audio_delivery_provider']?.toString();
    final publisher = room['audio_publisher_session_id']?.toString() ?? '';
    if (!isLive) {
      _autoSfuAttemptKey = null;
      if (_rtcListening || _rtcConnecting) unawaited(_stopWebRtcListen(notify: false));
      return;
    }
    if (provider != 'cloudflare_realtime_sfu' || publisher.isEmpty) return;
    if (_autoSfuAttemptKey == publisher || _rtcListening || _rtcConnecting) return;
    _autoSfuAttemptKey = publisher;
    unawaited(_startCloudflareSfuListen());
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
    if (_room['audio_delivery_provider'] == 'cloudflare_realtime_sfu') {
      await _startCloudflareSfuListen();
      return;
    }
    setState(() { _rtcConnecting = true; _error = null; });
    try {
      if (_room['status'] != 'live' || _room['admin_only_publish'] != true) {
        throw Exception('الغرفة ليست في وضع البث المباشر للإدارة.');
      }
      final initial = await widget.auth.getLiveRoomSignals();
      _signalCursor = _intValue(initial['cursor']);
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
          final id = _intValue(raw['id']);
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
                  _nullableIntValue(payload['sdpMLineIndex']),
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

  void _handleLiveComment(Map<String, dynamic> comment) {
    if (!mounted || _room['status'] != 'live') return;
    final id = comment['id']?.toString();
    if (id == null || _comments.any((item) => item['id']?.toString() == id)) return;
    setState(() {
      _comments = [..._comments, comment];
      if (_comments.length > 100) _comments = _comments.sublist(_comments.length - 100);
    });
  }

  void _handleLiveGift(Map<String, dynamic> gift) {
    if (!mounted || _room['status'] != 'live') return;
    final id = gift['id']?.toString() ?? '';
    if (id.isEmpty || _gifts.any((item) => item['id']?.toString() == id)) return;
    setState(() {
      _gifts = [gift, ..._gifts].take(30).toList();
    });
  }

  void _handleLiveReaction(Map<String, dynamic> reaction) {
    if (!mounted || _room['status'] != 'live') return;
    final id = reaction['id']?.toString() ?? '';
    if (id.isEmpty || !_seenReactionIds.add(id)) return;
    setState(() => _reactions = [reaction, ..._reactions].take(80).toList());
    if (reaction['reaction_code'] == 'heart' && reaction['user_id']?.toString() != _myUserId) {
      _showFloatingHeart();
    }
  }

  void _handleCommentBan(String userId, bool banned) {
    if (!mounted) return;
    if (userId == _myUserId) {
      setState(() => _commentBanned = banned);
      if (banned) {
        _comment.clear();
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم منعك من التعليق في هذه الغرفة. يمكنك متابعة الاستماع.')),
        );
      }
    }
    if (banned) {
      setState(() => _comments.removeWhere((item) => item['user_id']?.toString() == userId));
    }
  }

  Future<void> _sendComment() async {
    final text = _comment.text.trim();
    if (text.isEmpty || _sendingComment || _commentBanned) return;
    setState(() => _sendingComment = true);
    _comment.clear();
    try {
      final response = await widget.auth.postLiveComment(text);
      final comment = response['comment'];
      if (mounted && comment is Map) {
        _handleLiveComment(Map<String, dynamic>.from(comment));
      }
    } catch (e) {
      if (!mounted) return;
      final message = e.toString().replaceFirst('Exception: ', '');
      if (message.contains('comments_banned') || message.contains('403')) {
        setState(() => _commentBanned = true);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذر إرسال التعليق: $message')),
      );
    } finally {
      if (mounted) setState(() => _sendingComment = false);
    }
  }

  Future<void> _scrollTo(GlobalKey key) async {
    final target = key.currentContext;
    if (target == null) return;
    await Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 320), curve: Curves.easeOutCubic, alignment: .08);
  }

  Widget _roomShortcut(IconData icon, String label, VoidCallback onTap) => Expanded(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 5),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF7548E8).withValues(alpha: .16)),
          boxShadow: [BoxShadow(color: const Color(0xFF7548E8).withValues(alpha: .05), blurRadius: 10, offset: const Offset(0, 3))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, color: const Color(0xFF7548E8), size: 22),
          const SizedBox(height: 5),
          Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11)),
        ]),
      ),
    ),
  );

  Future<void> _refreshRoomActivity() async {
    try {
      final data = await widget.auth.getLiveRoom();
      if (!mounted) return;
      final room = data['room'] is Map
          ? Map<String, dynamic>.from(data['room'] as Map)
          : <String, dynamic>{};
      final wasLive = _room['status'] == 'live';
      final isLive = room['status'] == 'live';
      setState(() {
        _room = room;
        _commentBanned = data['commentBanned'] == true;
        if (!isLive) {
          _comments = [];
          _gifts = [];
          _reactions = [];
          _seenReactionIds.clear();
        }
      });
      _maybeAutoStartSfu(room);
      if (isLive && !wasLive) {
        if (_myUserId == null) {
          try {
            final me = await widget.auth.getCurrentUser();
            final user = me['user'];
            if (user is Map) _myUserId = user['id']?.toString();
          } catch (_) {}
        }
        await widget.auth.subscribeLiveRoomComments(
          onComment: _handleLiveComment,
          onBan: _handleCommentBan,
          onGift: _handleLiveGift,
          onReaction: _handleLiveReaction,
        );
      } else if (!isLive && wasLive) {
        await widget.auth.unsubscribeLiveRoomComments();
      }
    } catch (_) {}
  }

  void _showFloatingHeart() {
    final overlay = Overlay.of(context);
    late final OverlayEntry entry;
    entry = OverlayEntry(builder: (context) => Positioned(
      right: 28 + ((_heartEntries.length % 4) * 27),
      bottom: 112,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1150),
        builder: (context, value, child) => Transform.translate(
          offset: Offset(0, -190 * value),
          child: Opacity(opacity: (1 - value).clamp(0, 1),
            child: Transform.scale(scale: .65 + value * .6, child: child)),
        ),
        child: const Icon(Icons.favorite_rounded, color: Color(0xFFFF4E87), size: 38),
      ),
    ));
    _heartEntries.add(entry);
    overlay.insert(entry);
    final timer = Timer(const Duration(milliseconds: 1250), () {
      if (_heartEntries.remove(entry)) entry.remove();
    });
    _heartTimers.add(timer);
  }

  Future<void> _react(String code) async {
    if (code == 'heart') _showFloatingHeart();
    try {
      await widget.auth.sendLiveReaction(code);
      await _refreshRoomActivity();
      if (mounted && code != 'heart') {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إرسال التفاعل.')));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _openGiftTray() async {
    if (_catalog.isEmpty) return;
    final gift = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      backgroundColor: const Color(0xFF17152F),
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('اختر هدية', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 12),
            Flexible(child: GridView.builder(
              shrinkWrap: true,
              itemCount: _catalog.length,
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.05,
              ),
              itemBuilder: (context, index) {
                final item = _catalog[index];
                return InkWell(
                  borderRadius: BorderRadius.circular(15),
                  onTap: () => Navigator.pop(sheetContext, item),
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white10,
                      borderRadius: BorderRadius.circular(15),
                      border: Border.all(color: const Color(0xFFFFC65C).withValues(alpha: .55)),
                    ),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(_giftIcon(item['icon_key']?.toString()), color: const Color(0xFFFFC65C), size: 29),
                      const SizedBox(height: 6),
                      Text(item['title']?.toString() ?? 'هدية', maxLines: 1, overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                      Text('${item['token_cost'] ?? 0} توكن', style: const TextStyle(color: Color(0xFF35F4E2), fontSize: 10)),
                    ]),
                  ),
                );
              },
            )),
          ]),
        ),
      ),
    );
    if (gift != null && mounted) await _sendGift(gift);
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
    final theme = Theme.of(context);
    const violet = Color(0xFF7548E8);
    const deep = Color(0xFF17152F);
    const gold = Color(0xFFFFB547);
    return Scaffold(
      backgroundColor: const Color(0xFF080B18),
      appBar: AppBar(
        backgroundColor: const Color(0xFF080B18),
        foregroundColor: Colors.white,
        elevation: 0,
        title: const Text('HALAWIN LIVE', style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 1.4, color: Color(0xFF35F4E2))),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 22),
              children: [
                Container(
                  padding: const EdgeInsets.all(19),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [Color(0xFF17152F), Color(0xFF090D1C), Color(0xFF142A3A)],
                    ),
                    borderRadius: BorderRadius.circular(30),
                    border: Border.all(color: const Color(0xFF35F4E2).withValues(alpha: .32), width: 1.1),
                    boxShadow: [
                      BoxShadow(color: const Color(0xFF35F4E2).withValues(alpha: .10), blurRadius: 34, spreadRadius: 1, offset: const Offset(0, 12)),
                      BoxShadow(color: violet.withValues(alpha: .13), blurRadius: 28, offset: const Offset(0, 8)),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                            decoration: BoxDecoration(
                              color: live ? const Color(0x33FF5252) : Colors.white12,
                              borderRadius: BorderRadius.circular(30),
                            ),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.circle, size: 8, color: live ? const Color(0xFFFF6262) : Colors.white54),
                              const SizedBox(width: 6),
                              Text(live ? 'مباشر الآن' : 'غير مباشرة',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 12)),
                            ]),
                          ),
                          const Spacer(),
                          const Icon(Icons.graphic_eq_rounded, color: Color(0xFF35F4E2), size: 25),
                          const SizedBox(width: 6),
                          const Text('HALAWIN', style: TextStyle(color: gold, fontWeight: FontWeight.w900)),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Text(_room['title']?.toString() ?? 'غرفة هلا وين',
                        style: const TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      Text(_room['description']?.toString() ?? 'الغرفة الرسمية لمنصة هلا وين',
                        style: const TextStyle(color: Colors.white70, height: 1.45)),
                      if (live && _room['question_enabled'] == true) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFF3B2B66),
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFFFFB547).withValues(alpha: .7)),
                          ),
                          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            const Icon(Icons.quiz_rounded, color: Color(0xFFFFB547), size: 25),
                            const SizedBox(width: 10),
                            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('فقرة الأسئلة', style: TextStyle(color: Color(0xFFFFD18A), fontWeight: FontWeight.w900)),
                              const SizedBox(height: 5),
                              Text(_room['question_text']?.toString() ?? 'فقرة الأسئلة المباشرة',
                                style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.4)),
                            ])),
                          ]),
                        ),
                      ],
                      if (_commentBanned && live) ...[
                        const SizedBox(height: 10),
                        const Text('تم إيقاف التعليق لحسابك في هذه الغرفة. ما زال بإمكانك الاستماع.',
                          style: TextStyle(color: Color(0xFFFF8A8A), fontWeight: FontWeight.w700)),
                      ],
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 214,
                        child: Center(child: _LivePulseOrb(active: live)),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Container(
                            width: 58, height: 58,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(colors: [violet, Color(0xFF35F4E2)]),
                              border: Border.all(color: Colors.white70, width: 2),
                            ),
                            child: const Icon(Icons.headset_mic_rounded, color: Colors.white, size: 28),
                          ),
                          const SizedBox(width: 12),
                          const Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('إدارة HALAWIN', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                              SizedBox(height: 3),
                              Text('المتحدث الرسمي', style: TextStyle(color: Colors.white60, fontSize: 12)),
                            ],
                          )),
                          if (live && _room['admin_only_publish'] == true)
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                backgroundColor: _rtcListening ? const Color(0xFFB83D55) : const Color(0xFF21BFAF),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
                              ),
                              onPressed: _rtcConnecting ? null : _rtcListening ? () => _stopWebRtcListen() : _startWebRtcListen,
                              icon: Icon(_rtcListening ? Icons.headset_off_rounded : Icons.headphones_rounded, size: 18),
                              label: Text(_rtcConnecting ? 'اتصال...' : _rtcListening ? 'متصل' : 'استمع'),
                            ),
                        ],
                      ),
                      if (live && _room['audio_delivery_provider'] != 'cloudflare_realtime_sfu' && (_room['stream_url']?.toString().isNotEmpty ?? false)) ...[
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white30)),
                          onPressed: _toggleAudio,
                          icon: Icon(_player.playing ? Icons.pause_rounded : Icons.play_arrow_rounded),
                          label: Text(_player.playing ? 'إيقاف الصوت مؤقتاً' : 'تشغيل البث الصوتي'),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(14)),
                    child: Text(_error!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
                  ),
                ],
                const SizedBox(height: 22),
                Row(key: _commentsKey, children: [
                  const Expanded(child: Text('دردشة الغرفة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(color: violet.withValues(alpha: .12), borderRadius: BorderRadius.circular(20)),
                    child: Text('${_comments.length} تعليق', style: const TextStyle(color: violet, fontWeight: FontWeight.w800, fontSize: 11)),
                  ),
                ]),
                const SizedBox(height: 8),
                if (!live)
                  const Padding(padding: EdgeInsets.all(12), child: Text('تظهر التعليقات أثناء البث المباشر فقط.'))
                else if (!allowComments)
                  const Padding(padding: EdgeInsets.all(12), child: Text('التعليقات مغلقة من الإدارة حالياً.'))
                else if (_comments.isEmpty)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: Text('ابدأ المحادثة بكتابة أول تعليق.')))
                else
                  ..._comments.map((comment) {
                    final pending = comment['pending'] == true;
                    final memberTitle = comment['membership_title']?.toString();
                    final badgeKey = comment['membership_badge_key']?.toString() ?? 'member';
                    final badgeIcon = switch (badgeKey) {
                      'pro' => Icons.verified_rounded,
                      'plus' => Icons.workspace_premium_rounded,
                      'vip' => Icons.stars_rounded,
                      'royal' => Icons.diamond_rounded,
                      _ => Icons.workspace_premium_rounded,
                    };
                    final rawBadgeColor = comment['membership_badge_color']?.toString() ?? '#7548E8';
                    final badgeColor = Color(int.tryParse(rawBadgeColor.replaceFirst('#', 'FF'), radix: 16) ?? 0xFF7548E8);
                    final styleKey = comment['membership_comment_style']?.toString() ?? 'standard';
                    final frameKey = comment['comment_frame_key']?.toString() ?? 'standard';
                    final commentAsset = switch (frameKey) {
                      'gold' => 'assets/live_room/comments/comment_gold.png',
                      'royal' => 'assets/live_room/comments/comment_gold.png',
                      'ornate' => 'assets/live_room/comments/comment_gold.png',
                      'crystal' => 'assets/live_room/comments/comment_crystal.png',
                      'neon' => 'assets/live_room/comments/comment_neon.png',
                      _ => null,
                    };
                    final profileAssetKey = profileFrameKey == 'none' ? frameKey : profileFrameKey;
                    final profileFrameAsset = switch (profileAssetKey) {
                      'gold' => 'assets/live_room/frames/frame_gold.png',
                      'royal' => 'assets/live_room/frames/frame_gold.png',
                      'ornate' => 'assets/live_room/frames/frame_gold.png',
                      'crystal' => 'assets/live_room/frames/frame_crystal.png',
                      'neon' => 'assets/live_room/frames/frame_neon.png',
                      _ => null,
                    };
                    final profileFrameKey = comment['profile_frame_key']?.toString() ?? 'none';
                    final frameColor = switch (frameKey) {
                      'royal' => const Color(0xFFFFB547),
                      'crystal' => const Color(0xFF35F4E2),
                      'neon' => const Color(0xFF9A75FF),
                      'ornate' => const Color(0xFFD8A64E),
                      _ => badgeColor,
                    };
                    final frameGradient = switch (frameKey) {
                      'ornate' => const LinearGradient(
                        begin: Alignment.topLeft, end: Alignment.bottomRight,
                        colors: [Color(0xFFFFF1C9), Color(0xFFD8A64E), Color(0xFFFFE6A0), Color(0xFF9B6B22)],
                      ),
                      'royal' => const LinearGradient(
                        begin: Alignment.topLeft, end: Alignment.bottomRight,
                        colors: [Color(0xFFFFF0B7), Color(0xFFB87920), Color(0xFFFFD978), Color(0xFF70451A)],
                      ),
                      'crystal' => const LinearGradient(
                        begin: Alignment.topLeft, end: Alignment.bottomRight,
                        colors: [Color(0xFFE9FCFF), Color(0xFF79D7E8), Color(0xFFC9F4FF), Color(0xFF5C9EBC)],
                      ),
                      'neon' => const LinearGradient(
                        begin: Alignment.topLeft, end: Alignment.bottomRight,
                        colors: [Color(0xFF39205F), Color(0xFF9A75FF), Color(0xFF4A2B83), Color(0xFF21152F)],
                      ),
                      _ => LinearGradient(
                        begin: Alignment.topLeft, end: Alignment.bottomRight,
                        colors: [frameColor.withValues(alpha: .28), badgeColor.withValues(alpha: .12), theme.colorScheme.surface],
                      ),
                    };
                    final isPremium = memberTitle != null && memberTitle.isNotEmpty;
                    final hasCommentFrame = isPremium && frameKey != 'standard';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        image: hasCommentFrame && commentAsset != null
                            ? DecorationImage(image: AssetImage(commentAsset), fit: BoxFit.fill)
                            : null,
                        gradient: hasCommentFrame && commentAsset == null ? frameGradient : null,
                        color: hasCommentFrame ? null : (isPremium && styleKey != 'standard' ? badgeColor.withValues(alpha: .07) : Colors.transparent),
                        borderRadius: BorderRadius.circular(17),
                        border: Border.all(
                          color: hasCommentFrame ? frameColor.withValues(alpha: .92) : Colors.transparent,
                          width: hasCommentFrame ? 1.8 : 0,
                        ),
                        boxShadow: hasCommentFrame
                            ? [
                                BoxShadow(color: frameColor.withValues(alpha: .25), blurRadius: 22, spreadRadius: 1, offset: const Offset(0, 5)),
                                BoxShadow(color: Colors.white.withValues(alpha: .20), blurRadius: 3, offset: const Offset(-1, -1)),
                                BoxShadow(color: Colors.black.withValues(alpha: .08), blurRadius: 5, offset: const Offset(0, 2)),
                              ]
                            : null,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 44,
                            height: 44,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.all(3),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: profileFrameKey == 'none' ? null : LinearGradient(colors: switch (profileFrameKey) {
                                        'royal' => const [Color(0xFFFFD978), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
                                        'aurora' => const [Color(0xFF35F4E2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
                                        'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
                                        _ => const [Color(0xFFC9A7FF), Color(0xFF7548E8), Color(0xFF4A2B9A)],
                                      }),
                                      border: profileFrameKey == 'none' ? Border.all(color: violet.withValues(alpha: .18)) : Border.all(color: Colors.white.withValues(alpha: .72), width: 1.1),
                                      boxShadow: profileFrameKey == 'none' ? null : [
                                        BoxShadow(color: violet.withValues(alpha: .22), blurRadius: 11, spreadRadius: 1, offset: const Offset(0, 3)),
                                        BoxShadow(color: Colors.white.withValues(alpha: .38), blurRadius: 2, offset: const Offset(-1, -1)),
                                      ],
                                    ),
                                    child: const CircleAvatar(
                                      backgroundColor: Color(0xFFEEE8FF),
                                      child: Icon(Icons.person_rounded, color: violet, size: 18),
                                    ),
                                  ),
                                ),
                                if (profileFrameAsset != null)
                                  Image.asset(profileFrameAsset, fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const SizedBox.shrink()),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                Flexible(child: Text(comment['display_name']?.toString() ?? 'عضو',
                                  maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 12,
                                    color: isPremium ? badgeColor : theme.colorScheme.onSurface))),
                                if (isPremium) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                                    decoration: BoxDecoration(color: badgeColor.withValues(alpha: .15),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: badgeColor.withValues(alpha: .55))),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      Icon(badgeIcon, size: 11, color: badgeColor),
                                      const SizedBox(width: 3),
                                      Text(memberTitle, style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: badgeColor)),
                                    ]),
                                  ),
                                ],
                                const Spacer(),
                                if ((comment['public_id']?.toString() ?? '').isNotEmpty)
                                  Text(comment['public_id'].toString(), style: TextStyle(fontSize: 9, color: theme.colorScheme.onSurfaceVariant)),
                              ]),
                              const SizedBox(height: 3),
                              Text(comment['body']?.toString() ?? '', style: const TextStyle(height: 1.35)),
                            ],
                          )),
                          if (pending)
                            const Padding(padding: EdgeInsets.only(top: 3), child: Icon(Icons.schedule_rounded, size: 14, color: Colors.grey)),
                        ],
                      ),
                    );
                  }),
                ..._gifts.take(6).map((gift) => Padding(
                  padding: const EdgeInsetsDirectional.only(start: 48, bottom: 9),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Container(
                      constraints: const BoxConstraints(maxWidth: 310),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF4A285B), Color(0xFF27365B)]),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFFFFC65C).withValues(alpha: .8)),
                        boxShadow: [BoxShadow(color: const Color(0xFFFFC65C).withValues(alpha: .16), blurRadius: 13)],
                      ),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        CircleAvatar(
                          radius: 15,
                          backgroundColor: const Color(0xFFFFC65C).withValues(alpha: .2),
                          child: Icon(_giftIcon(gift['icon_key']?.toString()), color: const Color(0xFFFFD16A), size: 17),
                        ),
                        const SizedBox(width: 8),
                        Flexible(child: Text(
                          '${gift['display_name'] ?? 'عضو'} أرسل ${gift['gift_title'] ?? 'هدية'}',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12),
                        )),
                        const SizedBox(width: 7),
                        Text('×${gift['quantity'] ?? 1}', style: const TextStyle(color: Color(0xFF35F4E2), fontWeight: FontWeight.w900)),
                      ]),
                    ),
                  ),
                )),
                const SizedBox(height: 16),
                Offstage(offstage: true, child: SizedBox(width: 1, height: 1, child: RTCVideoView(_renderer))),
              ],
            ),
      bottomNavigationBar: live
          ? SafeArea(
              maintainBottomViewPadding: true,
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                decoration: BoxDecoration(
                  color: const Color(0xFF17182D),
                  border: Border(top: BorderSide(color: const Color(0xFF35F4E2).withValues(alpha: .25))),
                  boxShadow: [BoxShadow(color: Colors.black38, blurRadius: 16, offset: Offset(0, -4))],
                ),
                child: Row(children: [
                  Expanded(
                    child: Container(
                      height: 54,
                      padding: const EdgeInsetsDirectional.only(start: 15, end: 7, top: 3, bottom: 3),
                      decoration: const BoxDecoration(
                        image: DecorationImage(
                          image: AssetImage('assets/live_room/ui/comment_input.png'),
                          fit: BoxFit.fill,
                        ),
                      ),
                      child: TextField(
                        controller: _comment,
                        enabled: allowComments && !_commentBanned,
                        maxLength: 500,
                        minLines: 1,
                        maxLines: 1,
                        textInputAction: TextInputAction.send,
                        onSubmitted: (_) => _sendComment(),
                        style: const TextStyle(color: Colors.white, fontSize: 14),
                        decoration: InputDecoration(
                          hintText: _commentBanned ? 'التعليق موقوف لحسابك' : 'اكتب تعليقك...',
                          hintStyle: const TextStyle(color: Colors.white70),
                          counterText: '',
                          filled: false,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                          border: InputBorder.none,
                          suffixIconConstraints: const BoxConstraints.tightFor(width: 42, height: 42),
                          suffixIcon: IconButton(
                            tooltip: 'إرسال التعليق',
                            padding: EdgeInsets.zero,
                            onPressed: _sendingComment || !allowComments || _commentBanned ? null : _sendComment,
                            icon: _sendingComment
                                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                                : Image.asset('assets/live_room/ui/send_button.png', width: 36, height: 36, fit: BoxFit.contain,
                                    errorBuilder: (_, __, ___) => const Icon(Icons.send_rounded, color: Color(0xFF35F4E2), size: 20)),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'إرسال هدية',
                    onPressed: allowGifts && !_busy ? _openGiftTray : null,
                    icon: const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFC65C), size: 27),
                  ),
                  Material(
                    color: const Color(0xFF1A2639),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: 'إرسال قلب',
                      onPressed: allowReactions ? () => _react('heart') : null,
                      icon: const Icon(Icons.favorite_rounded, color: Color(0xFFFF4E87), size: 25),
                    ),
                  ),
                ]),
              ),
            )
          : null,
    );
  }

  IconData _giftIcon(String? key) {
    switch ((key ?? '').toLowerCase().replaceFirst('gift_', '')) {
      case 'rose':
      case 'flower': return Icons.local_florist_rounded;
      case 'heart': return Icons.favorite_rounded;
      case 'crown': return Icons.workspace_premium_rounded;
      case 'diamond': return Icons.diamond_rounded;
      case 'car': return Icons.directions_car_filled_rounded;
      case 'rocket': return Icons.rocket_launch_rounded;
      case 'trophy': return Icons.emoji_events_rounded;
      case 'star': return Icons.star_rounded;
      case 'cake': return Icons.cake_rounded;
      case 'coffee': return Icons.coffee_rounded;
      default: return Icons.card_giftcard_rounded;
    }
  }

}


class _LivePulseOrb extends StatefulWidget {
  const _LivePulseOrb({required this.active});
  final bool active;

  @override
  State<_LivePulseOrb> createState() => _LivePulseOrbState();
}

class _LivePulseOrbState extends State<_LivePulseOrb> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const cyan = Color(0xFF35F4E2);
    const purple = Color(0xFF8D70F5);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final phase = _controller.value;
        return SizedBox(
          width: 214,
          height: 214,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (var i = 0; i < 3; i++)
                Transform.scale(
                  scale: .58 + (((phase + i / 3) % 1) * .55),
                  child: Container(
                    width: 154,
                    height: 154,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: cyan.withValues(alpha: (1 - ((phase + i / 3) % 1)) * (widget.active ? .48 : .19)),
                        width: 1.3,
                      ),
                      boxShadow: [
                        BoxShadow(color: cyan.withValues(alpha: widget.active ? .07 : .025), blurRadius: 18, spreadRadius: 2),
                      ],
                    ),
                  ),
                ),
              Container(
                width: 158,
                height: 158,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const SweepGradient(colors: [cyan, purple, Color(0xFF30205C), cyan]),
                  boxShadow: [
                    BoxShadow(color: cyan.withValues(alpha: widget.active ? .28 : .12), blurRadius: 34, spreadRadius: 3),
                    BoxShadow(color: purple.withValues(alpha: .2), blurRadius: 42, offset: const Offset(8, 12)),
                  ],
                ),
              ),
              Container(
                width: 139,
                height: 139,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xFF202C48), Color(0xFF080D1C), Color(0xFF19223D)]),
                  border: Border.all(color: Colors.white.withValues(alpha: .62), width: 1.5),
                ),
              ),
              Container(
                width: 94,
                height: 94,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
                    colors: [Color(0xFF6D54B9), Color(0xFF22204A), Color(0xFF102E3A)]),
                  border: Border.all(color: cyan.withValues(alpha: .8), width: 1.2),
                  boxShadow: [BoxShadow(color: cyan.withValues(alpha: .24), blurRadius: 25, spreadRadius: 1)],
                ),
                child: const Icon(Icons.mic_rounded, color: Colors.white, size: 43),
              ),
              Positioned(
                left: 9,
                child: _WavePill(phase: phase, active: widget.active),
              ),
              Positioned(
                right: 9,
                child: _WavePill(phase: (phase + .45) % 1, active: widget.active),
              ),
              Positioned(
                top: 15,
                right: 47,
                child: Icon(Icons.auto_awesome, color: cyan.withValues(alpha: .75 + .25 * (1 - phase)), size: 17),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WavePill extends StatelessWidget {
  const _WavePill({required this.phase, required this.active});
  final double phase;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 23,
      height: 62,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: List.generate(3, (i) {
          final h = active ? 12 + 35 * (.5 + .5 * math.sin((phase * math.pi * 2) + i * 1.5)) : 8.0;
          return Container(
            width: 3.5,
            height: h,
            decoration: BoxDecoration(
              color: i == 1 ? const Color(0xFF35F4E2) : const Color(0xFF9B86F7),
              borderRadius: BorderRadius.circular(5),
              boxShadow: [BoxShadow(color: const Color(0xFF35F4E2).withValues(alpha: .35), blurRadius: 7)],
            ),
          );
        }),
      ),
    );
  }
}

