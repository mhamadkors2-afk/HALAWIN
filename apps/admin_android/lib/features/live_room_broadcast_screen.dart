import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import '../core/admin_auth_service.dart';

class LiveRoomBroadcastScreen extends StatefulWidget {
  const LiveRoomBroadcastScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<LiveRoomBroadcastScreen> createState() => _LiveRoomBroadcastScreenState();
}

class _LiveRoomBroadcastScreenState extends State<LiveRoomBroadcastScreen> {
  static const _rtcConfig = {
    'iceServers': [
      {'urls': 'stun:stun.l.google.com:19302'},
    ],
    'sdpSemantics': 'unified-plan',
  };

  MediaStream? _microphone;
  Timer? _pollTimer;
  final Map<String, RTCPeerConnection> _peers = {};
  int _cursor = 0;
  bool _broadcasting = false;
  bool _starting = false;
  bool _polling = false;
  String? _error;

  @override
  void dispose() {
    _stopBroadcast(notify: false);
    super.dispose();
  }

  Future<void> _startBroadcast() async {
    if (_starting || _broadcasting) return;
    setState(() { _starting = true; _error = null; });
    try {
      final roomData = await widget.auth.getLiveRoom();
      final room = roomData['room'];
      if (room is! Map || room['status'] != 'live' || room['admin_only_publish'] != true) {
        throw Exception('افتح الغرفة واجعل حالتها مباشرة مع تفعيل النشر للإدارة أولاً.');
      }
      final initial = await widget.auth.getLiveRoomSignals();
      _cursor = (initial['cursor'] as num?)?.toInt() ?? 0;
      _microphone = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      });
      if (_microphone?.getAudioTracks().isEmpty ?? true) {
        throw Exception('لم يتم الحصول على مسار صوتي من الميكروفون.');
      }
      if (!mounted) return;
      setState(() => _broadcasting = true);
      _pollTimer = Timer.periodic(const Duration(milliseconds: 900), (_) => _pollSignals());
      await _pollSignals();
    } catch (e) {
      await _releaseMedia();
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _pollSignals() async {
    if (!_broadcasting || _polling) return;
    _polling = true;
    try {
      final data = await widget.auth.getLiveRoomSignals(afterId: _cursor);
      final signals = data['signals'];
      if (signals is List) {
        for (final raw in signals) {
          if (raw is! Map) continue;
          final id = (raw['id'] as num?)?.toInt() ?? 0;
          if (id > _cursor) _cursor = id;
          final sender = raw['sender_id']?.toString() ?? '';
          final event = raw['event_type']?.toString() ?? '';
          final payload = raw['payload'] is Map ? Map<String, dynamic>.from(raw['payload'] as Map) : <String, dynamic>{};
          if (sender.isEmpty) continue;
          if (event == 'join') {
            await _offerTo(sender);
          } else if (event == 'answer') {
            final peer = _peers[sender];
            final sdp = payload['sdp']?.toString();
            final type = payload['type']?.toString() ?? 'answer';
            if (peer != null && sdp != null) {
              await peer.setRemoteDescription(RTCSessionDescription(sdp, type));
            }
          } else if (event == 'ice') {
            final peer = _peers[sender];
            final candidate = payload['candidate']?.toString();
            if (peer != null && candidate != null) {
              try {
                await peer.addCandidate(RTCIceCandidate(
                  candidate,
                  payload['sdpMid']?.toString(),
                  (payload['sdpMLineIndex'] as num?)?.toInt(),
                ));
              } catch (_) {}
            }
          } else if (event == 'leave') {
            await _closePeer(sender);
          }
        }
      }
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      _polling = false;
    }
  }

  Future<void> _offerTo(String userId) async {
    if (_peers.containsKey(userId)) return;
    if (_peers.length >= 8) {
      await widget.auth.sendLiveRoomSignal(
        eventType: 'leave',
        targetId: userId,
        payload: {'reason': 'listener_limit_reached'},
      );
      return;
    }
    final stream = _microphone;
    if (stream == null) return;
    final peer = await createPeerConnection(_rtcConfig);
    _peers[userId] = peer;
    for (final track in stream.getAudioTracks()) {
      await peer.addTrack(track, stream);
    }
    peer.onIceCandidate = (candidate) {
      final value = candidate.candidate;
      if (value == null || value.isEmpty) return;
      unawaited(widget.auth.sendLiveRoomSignal(
        eventType: 'ice',
        targetId: userId,
        payload: {
          'candidate': value,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      ));
    };
    final offer = await peer.createOffer();
    await peer.setLocalDescription(offer);
    await widget.auth.sendLiveRoomSignal(
      eventType: 'offer',
      targetId: userId,
      payload: {'sdp': offer.sdp, 'type': offer.type},
    );
    if (mounted) setState(() {});
  }

  Future<void> _closePeer(String userId) async {
    final peer = _peers.remove(userId);
    if (peer != null) {
      await peer.close();
      await peer.dispose();
    }
    if (mounted) setState(() {});
  }

  Future<void> _stopBroadcast({bool notify = true}) async {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (notify && _broadcasting) {
      await widget.auth.sendLiveRoomSignal(eventType: 'leave', payload: {'reason': 'broadcast_stopped'}).catchError((_) {});
    }
    final ids = _peers.keys.toList();
    for (final id in ids) {
      await _closePeer(id);
    }
    await _releaseMedia();
    if (mounted) setState(() => _broadcasting = false);
  }

  Future<void> _releaseMedia() async {
    final stream = _microphone;
    _microphone = null;
    if (stream != null) {
      for (final track in stream.getTracks()) {
        await track.stop();
      }
      await stream.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('البث الصوتي المباشر')),
      body: ListView(padding: const EdgeInsets.all(18), children: [
        Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(children: [
          Icon(_broadcasting ? Icons.mic_rounded : Icons.mic_off_rounded, size: 54,
            color: _broadcasting ? const Color(0xFF21D4C2) : Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(_broadcasting ? 'أنت تبث الآن من ميكروفون الجهاز' : 'البث غير نشط',
            style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          const SizedBox(height: 6),
          Text('المستمعون المتصلون: ${_peers.length} / 8'),
          const SizedBox(height: 16),
          if (!_broadcasting)
            FilledButton.icon(
              onPressed: _starting ? null : _startBroadcast,
              icon: const Icon(Icons.mic_rounded),
              label: Text(_starting ? 'جارٍ تشغيل الميكروفون...' : 'بدء البث من هذا الجهاز'),
            )
          else
            FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => _stopBroadcast(),
              icon: const Icon(Icons.stop_circle_outlined),
              label: const Text('إيقاف البث'),
            ),
        ]))),
        if (_error != null) Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: Padding(padding: const EdgeInsets.all(14), child: Text(_error!)),
        ),
        const SizedBox(height: 10),
        const Text(
          'وضع اختبار مجاني: الصوت ينتقل مباشرة بين جهاز الإدارة وأجهزة المستمعين عبر WebRTC مع خادم STUN عام. لا يوجد خادم TURN مدفوع؛ لذلك قد تفشل بعض الشبكات المقيدة، كما أن هذا النمط مناسب لاختبار محدود وليس لبث جماهيري واسع.',
          style: TextStyle(fontSize: 12, height: 1.5),
        ),
      ]),
    );
  }
}
