import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../core/admin_auth_service.dart';

class LiveRoomBroadcastScreen extends StatefulWidget {
  const LiveRoomBroadcastScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<LiveRoomBroadcastScreen> createState() => _LiveRoomBroadcastScreenState();
}

class _LiveRoomBroadcastScreenState extends State<LiveRoomBroadcastScreen> {
  MediaStream? _microphone;
  RTCPeerConnection? _sfuPublisher;
  Timer? _activityTimer;
  List<Map<String, dynamic>> _liveComments = [];
  List<Map<String, dynamic>> _liveGifts = [];
  List<Map<String, dynamic>> _liveReactions = [];
  List<Map<String, dynamic>> _bannedUsers = [];
  bool _loadingBans = false;
  String? _activityCursor;
  bool _refreshingActivity = false;
  bool _broadcasting = false;
  bool _starting = false;
  String? _error;
  Map<String, dynamic> _roomSettings = {};
  final TextEditingController _questionTextController = TextEditingController();
  bool _questionEnabled = false;
  bool _savingQuestion = false;
  bool _roomSettingsLoading = true;
  static const _diagnosticKey = 'halawin_admin_broadcast_last_stage';
  final FlutterSecureStorage _diagnosticStorage = const FlutterSecureStorage();
  String? _lastDiagnostic;

  Future<void> _markBroadcastStage(String stage) async {
    final value = '${DateTime.now().toIso8601String()}|$stage';
    try {
      await _diagnosticStorage.write(key: _diagnosticKey, value: value);
      if (mounted) setState(() => _lastDiagnostic = value);
    } catch (_) {
      // Diagnostics must never prevent the broadcast flow from continuing.
    }
  }

  Future<void> _loadBroadcastDiagnostic() async {
    try {
      final value = await _diagnosticStorage.read(key: _diagnosticKey);
      if (mounted && value != null) setState(() => _lastDiagnostic = value);
    } catch (_) {}
  }

  Future<void> _clearBroadcastDiagnostic() async {
    try {
      await _diagnosticStorage.delete(key: _diagnosticKey);
    } catch (_) {}
    if (mounted) setState(() => _lastDiagnostic = null);
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  @override
  void initState() {
    super.initState();
    _loadRoomSettings();
    _loadBannedUsers();
    _loadBroadcastDiagnostic();
  }

  @override
  void dispose() {
    unawaited(_stopBroadcast(notify: true));
    _questionTextController.dispose();
    super.dispose();
  }

  Future<void> _loadRoomSettings() async {
    try {
      final data = await widget.auth.getLiveRoom();
      final room = data['room'];
      if (!mounted || room is! Map) return;
      setState(() {
        _roomSettings = Map<String, dynamic>.from(room);
        _questionEnabled = _roomSettings['question_enabled'] == true;
        _questionTextController.text = _roomSettings['question_text']?.toString() ?? '';
        _roomSettingsLoading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _roomSettingsLoading = false);
    }
  }

  Future<void> _loadBannedUsers() async {
    if (_loadingBans) return;
    _loadingBans = true;
    try {
      final rows = await widget.auth.getLiveRoomBans();
      if (mounted) setState(() => _bannedUsers = rows);
    } catch (_) {
      // Keep the room controls usable if the moderation list is temporarily unavailable.
    } finally {
      _loadingBans = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _unbanUser(Map<String, dynamic> row) async {
    final userId = row['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    try {
      await widget.auth.unbanLiveRoomUser(userId: userId);
      await _loadBannedUsers();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم رفع منع التعليق عن المستخدم.')),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _saveQuestionSettings(bool enabled) async {
    final text = _questionTextController.text.trim();
    if (enabled && text.isEmpty) {
      setState(() => _error = 'اكتب نص فقرة الأسئلة قبل تفعيلها.');
      return;
    }
    setState(() { _savingQuestion = true; _error = null; });
    try {
      final room = _roomSettings;
      final response = await widget.auth.saveLiveRoom(
        title: room['title']?.toString() ?? 'غرفة هلا وين',
        description: room['description']?.toString() ?? '',
        status: room['status']?.toString() ?? 'closed',
        adminOnlyPublish: room['admin_only_publish'] == true,
        allowComments: room['allow_comments'] == true,
        allowReactions: room['allow_reactions'] == true,
        allowGifts: room['allow_gifts'] == true,
        streamUrl: room['stream_url']?.toString() ?? '',
        questionEnabled: enabled,
        questionText: text,
      );
      final updated = response['room'];
      if (mounted) setState(() {
        _questionEnabled = enabled;
        if (updated is Map) _roomSettings = Map<String, dynamic>.from(updated);
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(enabled ? 'تم تفعيل فقرة الأسئلة.' : 'تم إيقاف فقرة الأسئلة.')),
      );
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _savingQuestion = false);
    }
  }

  void _handleLiveComment(Map<String, dynamic> comment) {
    if (!mounted || !_broadcasting) return;
    final id = comment['id']?.toString();
    if (id == null || _liveComments.any((row) => row['id']?.toString() == id)) return;
    setState(() {
      _liveComments = [..._liveComments, comment];
      if (_liveComments.length > 200) _liveComments = _liveComments.sublist(_liveComments.length - 200);
    });
  }

  void _handleLiveGift(Map<String, dynamic> gift) {
    if (!mounted || !_broadcasting) return;
    final id = gift['id']?.toString() ?? '';
    if (id.isEmpty || _liveGifts.any((item) => item['id']?.toString() == id)) return;
    setState(() => _liveGifts = [gift, ..._liveGifts].take(100).toList());
  }

  void _handleLiveReaction(Map<String, dynamic> reaction) {
    if (!mounted || !_broadcasting) return;
    final id = reaction['id']?.toString() ?? '';
    if (id.isEmpty || _liveReactions.any((item) => item['id']?.toString() == id)) return;
    setState(() => _liveReactions = [reaction, ..._liveReactions].take(200).toList());
  }

  void _handleCommentBan(String userId, bool banned) {
    if (!mounted) return;
    if (banned) setState(() => _liveComments.removeWhere((row) => row['user_id']?.toString() == userId));
  }

  Future<void> _banUser(Map<String, dynamic> row) async {
    final userId = row['user_id']?.toString() ?? '';
    if (userId.isEmpty) return;
    final controller = TextEditingController(text: 'مخالفة قواعد الغرفة');
    final reason = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('منع المستخدم من التعليق'),
        content: TextField(
          controller: controller,
          maxLength: 500,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'سبب الحظر'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, controller.text.trim()), child: const Text('تأكيد الحظر')),
        ],
      ),
    );
    controller.dispose();
    if (reason == null || reason.trim().length < 3) return;
    try {
      await widget.auth.banLiveRoomUser(userId: userId, reason: reason);
      if (mounted) {
        setState(() => _liveComments.removeWhere((item) => item['user_id']?.toString() == userId));
        await _loadBannedUsers();
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم منع المستخدم من التعليق.')));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<RTCSessionDescription> _setLocalDescriptionAndWait(
    RTCPeerConnection peer,
    RTCSessionDescription description,
  ) async {
    final gathered = Completer<void>();
    peer.onIceGatheringState = (state) {
      unawaited(_markBroadcastStage('تغيّرت حالة تجميع ICE: $state'));
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete && !gathered.isCompleted) {
        gathered.complete();
      }
    };
    await _markBroadcastStage('بدء تثبيت الوصف المحلي عبر WebRTC');
    await peer.setLocalDescription(description);
    await _markBroadcastStage('نجح تثبيت الوصف المحلي؛ حالة ICE: ${peer.iceGatheringState}');
    if (peer.iceGatheringState != RTCIceGatheringState.RTCIceGatheringStateComplete) {
      await _markBroadcastStage('انتظار اكتمال تجميع ICE بمهلة 12 ثانية');
      await gathered.future.timeout(const Duration(seconds: 12),
        onTimeout: () => throw Exception('انتهت مهلة تجهيز اتصال الصوت. تحقق من اتصال الإنترنت.'));
    }
    await _markBroadcastStage('اكتمل تجميع ICE؛ قراءة الوصف المحلي');
    return await peer.getLocalDescription() ?? description;
  }

  String? _audioMidFromSdp(String? sdp) {
    if (sdp == null || sdp.isEmpty) return null;
    final sections = sdp.split(RegExp(r'(?=m=)'));
    for (final section in sections) {
      if (!section.startsWith('m=audio')) continue;
      final match = RegExp(r'(?:^|\r?\n)a=mid:([^\r\n]+)').firstMatch(section);
      if (match != null) return match.group(1)?.trim();
    }
    return null;
  }

  Future<void> _waitForSfuConnection(RTCPeerConnection peer) async {
    if (peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateConnected) return;
    if (peer.connectionState == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
      throw Exception('تعذر إنشاء اتصال آمن مع خادم البث.');
    }
    final connected = Completer<void>();
    peer.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected && !connected.isCompleted) {
        connected.complete();
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed && !connected.isCompleted) {
        connected.completeError(Exception('تعذر إنشاء اتصال آمن مع خادم البث.'));
      }
    };
    await connected.future.timeout(const Duration(seconds: 20),
      onTimeout: () => throw Exception('لم يكتمل الاتصال بخادم البث خلال المهلة المحددة.'));
  }

  Future<void> _startBroadcast() async {
    if (_starting || _broadcasting) return;
    setState(() { _starting = true; _error = null; });
    RTCPeerConnection? peer;
    try {
      await _markBroadcastStage('بدأ طلب البث؛ التحقق من إعدادات الغرفة');
      final roomData = await widget.auth.getLiveRoom();
      final room = roomData['room'];
      if (room is! Map || room['status'] != 'live' || room['admin_only_publish'] != true) {
        throw Exception('افتح الغرفة واجعل حالتها مباشرة مع تفعيل النشر للإدارة أولاً.');
      }
      await _markBroadcastStage('طلب إذن الميكروفون وتهيئة الصوت');
      _microphone = await navigator.mediaDevices.getUserMedia({
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
          'sampleRate': 48000,
        },
        'video': false,
      });
      await _markBroadcastStage('تم فتح الميكروفون؛ فحص المسار الصوتي');
      final tracks = _microphone?.getAudioTracks() ?? [];
      if (tracks.isEmpty) throw Exception('لم يتم الحصول على مسار صوتي من الميكروفون.');

      await _markBroadcastStage('جلب إعدادات ICE وTURN');
      final iceConfig = await widget.auth.getLiveRoomAudioIceServers();
      // Normalize Cloudflare's ICE response into one URL per native server.
      // This avoids passing mixed String/List URL shapes into Android WebRTC.
      final iceServers = <Map<String, dynamic>>[];
      final rawIceServers = iceConfig['iceServers'];
      if (rawIceServers is List) {
        for (final rawServer in rawIceServers.whereType<Map>()) {
          final server = Map<String, dynamic>.from(rawServer);
          final rawUrls = server['urls'] ?? server['url'];
          final urls = rawUrls is String
              ? <String>[rawUrls]
              : rawUrls is List
                  ? rawUrls.whereType<String>().toList()
                  : <String>[];
          for (final url in urls) {
            if (!(url.startsWith('stun:') || url.startsWith('stuns:') ||
                url.startsWith('turn:') || url.startsWith('turns:'))) {
              continue;
            }
            final normalized = <String, dynamic>{'urls': url};
            final username = server['username'];
            final credential = server['credential'];
            if (username is String && username.isNotEmpty) normalized['username'] = username;
            if (credential is String && credential.isNotEmpty) normalized['credential'] = credential;
            iceServers.add(normalized);
          }
        }
      }
      if (iceServers.isEmpty) {
        iceServers.add({'urls': 'stun:stun.cloudflare.com:3478'});
      }
      await _markBroadcastStage('تم تجهيز ${iceServers.length} خادم ICE بصيغة Android المتوافقة');
      await _markBroadcastStage('إنشاء اتصال WebRTC مع خادم البث');
      peer = await createPeerConnection({
        'iceServers': iceServers,
        'sdpSemantics': 'unified-plan',
      });
      _sfuPublisher = peer;
      await _markBroadcastStage('إضافة مسار الميكروفون إلى اتصال WebRTC');
      await peer.addTransceiver(
        track: tracks.first,
        init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendOnly),
      );
      // Keep the published Opus stream near the 24 Kbps planning target.
      try {
        final sender = (await peer.getSenders()).firstWhere((item) => item.track?.kind == 'audio');
        final parameters = sender.parameters;
        final encodings = parameters.encodings;
        if (encodings != null && encodings.isNotEmpty) {
          encodings.first.maxBitrate = 24000;
          await sender.setParameters(parameters);
        }
      } catch (_) {
        // Device-specific WebRTC implementations may not expose bitrate controls.
      }
      await _markBroadcastStage('بدء إنشاء عرض SDP عبر WebRTC');
      final offer = await peer.createOffer();
      await _markBroadcastStage('تم إنشاء عرض SDP؛ تثبيت الوصف المحلي');
      final local = await _setLocalDescriptionAndWait(peer, offer);
      await _markBroadcastStage('تم تثبيت الوصف المحلي؛ فحص وصف ICE');
      final mid = _audioMidFromSdp(local.sdp);
      if (mid == null || local.sdp == null) {
        throw Exception('تعذر تحديد مسار الميكروفون لإرساله إلى خادم البث.');
      }

      await _markBroadcastStage('إرسال جلسة النشر إلى Cloudflare SFU');
      final published = await widget.auth.publishLiveRoomAudio(sdp: local.sdp!, mid: mid);
      final answer = published['sessionDescription'];
      if (answer is! Map || answer['type'] != 'answer' || answer['sdp'] is! String) {
        throw Exception('لم يرجع خادم البث وصف اتصال صالحاً.');
      }
      await _markBroadcastStage('استلام إجابة SFU وتثبيت الاتصال');
      await peer.setRemoteDescription(RTCSessionDescription(
        answer['sdp'].toString(),
        answer['type'].toString(),
      ));
      await _markBroadcastStage('انتظار اكتمال اتصال البث');
      await _waitForSfuConnection(peer);
      if (!mounted) {
        await widget.auth.stopLiveRoomAudio().catchError((_) {});
        return;
      }

      await _markBroadcastStage('اتصل البث؛ بدء استقبال التعليقات والهدايا');
      _activityCursor = DateTime.now().toUtc().toIso8601String();
      setState(() {
        _broadcasting = true;
        _liveComments = [];
        _liveGifts = [];
        _liveReactions = [];
      });
      await widget.auth.subscribeLiveRoomComments(
        onComment: _handleLiveComment,
        onBan: _handleCommentBan,
        onGift: _handleLiveGift,
        onReaction: _handleLiveReaction,
      );
      await _refreshLiveActivity();
      if (!_broadcasting || !mounted) return;
      _activityTimer = Timer.periodic(const Duration(seconds: 2), (_) => _refreshLiveActivity());
      await _markBroadcastStage('البث يعمل بنجاح');
    } catch (e) {
      await _markBroadcastStage('توقف أثناء بدء البث: ${e.runtimeType} - $e');
      await widget.auth.stopLiveRoomAudio().catchError((_) {});
      final failedPeer = _sfuPublisher ?? peer;
      _sfuPublisher = null;
      if (failedPeer != null) {
        await failedPeer.close().catchError((_) {});
        await failedPeer.dispose().catchError((_) {});
      }
      await _releaseMedia();
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  List<Map<String, dynamic>> _mergeActivityRows(
    List<Map<String, dynamic>> current,
    List<Map<String, dynamic>> incoming,
  ) {
    final merged = <String, Map<String, dynamic>>{};
    for (final row in [...current, ...incoming]) {
      final id = row['id']?.toString();
      final key = (id != null && id.isNotEmpty)
          ? id
          : '${row['created_at']}_${row['body'] ?? row['reaction_code'] ?? row['gift_title'] ?? ''}';
      merged[key] = row;
    }
    final rows = merged.values.toList();
    rows.sort((a, b) {
      final aTime = DateTime.tryParse(a['created_at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = DateTime.tryParse(b['created_at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return rows;
  }

  List<Map<String, dynamic>> _combinedActivity() {
    final rows = <Map<String, dynamic>>[
      ..._liveComments.map((row) => {...row, '_activityType': 'comment'}),
      ..._liveGifts.map((row) => {...row, '_activityType': 'gift'}),
      ..._liveReactions.map((row) => {...row, '_activityType': 'reaction'}),
    ];
    rows.sort((a, b) {
      final aTime = DateTime.tryParse(a['created_at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bTime = DateTime.tryParse(b['created_at']?.toString() ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bTime.compareTo(aTime);
    });
    return rows;
  }

  Future<void> _refreshLiveActivity() async {
    if (!_broadcasting || _refreshingActivity) return;
    _refreshingActivity = true;
    try {
      final data = await widget.auth.getLiveRoomActivity(after: _activityCursor);
      if (!mounted) return;
      if (data['roomLive'] == false) {
        _activityTimer?.cancel();
        _activityTimer = null;
        _activityCursor = null;
        setState(() { _liveComments = []; _liveGifts = []; _liveReactions = []; });
        await _stopBroadcast(notify: false);
        return;
      }
      final gifts = _rows(data['gifts']);
      final reactions = _rows(data['reactions']);
      setState(() {
        if (_activityCursor == null) {
          _liveGifts = _mergeActivityRows([], gifts);
          _liveReactions = _mergeActivityRows([], reactions);
        } else {
          _liveGifts = _mergeActivityRows(_liveGifts, gifts);
          _liveReactions = _mergeActivityRows(_liveReactions, reactions);
        }
        _activityCursor = data['nextCursor']?.toString() ?? _activityCursor;
      });
    } catch (_) {
      // Activity polling is best-effort and must not interrupt the microphone stream.
    } finally {
      _refreshingActivity = false;
    }
  }

  Future<void> _stopBroadcast({bool notify = true}) async {
    await widget.auth.unsubscribeLiveRoomComments();
    _activityTimer?.cancel();
    _activityTimer = null;
    if (notify && _broadcasting) {
      await widget.auth.stopLiveRoomAudio().catchError((error) {
        if (mounted) setState(() => _error = 'تعذر إنهاء جلسة الصوت على الخادم: $error');
      });
      try {
        final data = await widget.auth.getLiveRoom();
        final room = data['room'];
        if (room is Map && room['status'] == 'live') {
          await widget.auth.saveLiveRoom(
            title: room['title']?.toString() ?? 'غرفة هلا وين',
            description: room['description']?.toString() ?? '',
            status: 'closed',
            adminOnlyPublish: room['admin_only_publish'] == true,
            allowComments: room['allow_comments'] == true,
            allowReactions: room['allow_reactions'] == true,
            allowGifts: room['allow_gifts'] == true,
            streamUrl: room['stream_url']?.toString() ?? '',
            questionEnabled: _questionEnabled,
            questionText: _questionTextController.text.trim(),
          );
        }
      } catch (_) {
        // Keep local media teardown independent from room-state updates.
      }
    }
    final peer = _sfuPublisher;
    _sfuPublisher = null;
    if (peer != null) {
      await peer.close().catchError((_) {});
      await peer.dispose().catchError((_) {});
    }
    await _releaseMedia();
    if (mounted) setState(() {
      _broadcasting = false;
      _activityCursor = null;
      _liveComments = [];
      _liveGifts = [];
      _liveReactions = [];
    });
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

  bool _muted = false;

  void _toggleMute() {
    final tracks = _microphone?.getAudioTracks() ?? [];
    if (tracks.isEmpty) return;
    _muted = !_muted;
    for (final track in tracks) {
      track.enabled = !_muted;
    }
    if (mounted) setState(() {});
  }

  Widget _activityList(
    List<Map<String, dynamic>> rows,
    Widget Function(Map<String, dynamic>) builder,
    String emptyText,
  ) {
    if (rows.isEmpty) {
      return Center(child: Text(emptyText, style: const TextStyle(color: Colors.grey, fontSize: 12)));
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 5),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const Divider(height: 1),
      itemBuilder: (_, index) => builder(rows[index]),
    );
  }

  IconData _reactionIcon(String? code) => switch (code) {
    'like' => Icons.thumb_up_alt_rounded,
    'laugh' => Icons.sentiment_very_satisfied_rounded,
    'cry' => Icons.sentiment_dissatisfied_rounded,
    'happy' => Icons.mood_rounded,
    'angry' => Icons.sentiment_very_dissatisfied_rounded,
    'heart' => Icons.favorite_rounded,
    'clap' => Icons.waving_hand_rounded,
    _ => Icons.auto_awesome_rounded,
  };

  String _reactionLabel(String? code) => switch (code) {
    'like' => 'إعجاب',
    'laugh' => 'يضحك',
    'cry' => 'يبكي',
    'happy' => 'سعيد',
    'angry' => 'غاضب',
    'heart' => 'قلب',
    'clap' => 'تصفيق',
    _ => 'تفاعل',
  };

  @override
  Widget build(BuildContext context) {
    const violet = Color(0xFF7548E8);
    const deep = Color(0xFF17152F);
    const teal = Color(0xFF21D4C2);
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: theme.brightness == Brightness.dark ? const Color(0xFF11101B) : const Color(0xFFF6F5FB),
      appBar: AppBar(
        title: const Text('إدارة الغرفة الصوتية', style: TextStyle(fontWeight: FontWeight.w900)),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_lastDiagnostic != null)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF20243A),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: teal.withValues(alpha: .45)),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.bug_report_rounded, color: teal),
                const SizedBox(width: 9),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('آخر مرحلة تشخيص محفوظة', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(_lastDiagnostic!, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ])),
                IconButton(onPressed: _clearBroadcastDiagnostic, tooltip: 'مسح التشخيص', icon: const Icon(Icons.delete_outline, color: Colors.white70)),
              ]),
            ),
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: [Color(0xFF30245E), deep, Color(0xFF241B43)],
              ),
              borderRadius: BorderRadius.circular(26),
              boxShadow: [BoxShadow(color: violet.withValues(alpha: .18), blurRadius: 22, offset: const Offset(0, 10))],
            ),
            child: Column(children: [
              Row(children: [
                const Icon(Icons.graphic_eq_rounded, color: teal, size: 27),
                const SizedBox(width: 8),
                const Text('HALAWIN LIVE', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: _broadcasting ? const Color(0x33FF5252) : Colors.white12,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(_broadcasting ? 'على الهواء' : 'غير نشط',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11)),
                ),
              ]),
              const SizedBox(height: 28),
              Container(
                width: 92, height: 92,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [violet, teal]),
                  border: Border.all(color: Colors.white70, width: 3),
                  boxShadow: [BoxShadow(color: teal.withValues(alpha: .25), blurRadius: 25)],
                ),
                child: Icon(_muted ? Icons.mic_off_rounded : Icons.mic_rounded, color: Colors.white, size: 42),
              ),
              const SizedBox(height: 14),
              Text(_broadcasting ? (_muted ? 'الميكروفون مكتوم' : 'أنت المتحدث الآن') : 'جاهز لبدء البث',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 20)),
              const SizedBox(height: 7),
              Text('البث موحّد عبر Cloudflare Realtime SFU',
                style: const TextStyle(color: Colors.white70, fontSize: 13)),
              const SizedBox(height: 22),
              if (!_broadcasting)
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: teal, foregroundColor: deep, padding: const EdgeInsets.symmetric(vertical: 15)),
                    onPressed: _starting ? null : _startBroadcast,
                    icon: const Icon(Icons.mic_rounded),
                    label: Text(_starting ? 'جارٍ تهيئة الميكروفون...' : 'بدء البث الصوتي'),
                  ),
                )
              else
                Row(children: [
                  Expanded(child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white38), padding: const EdgeInsets.symmetric(vertical: 13)),
                    onPressed: _toggleMute,
                    icon: Icon(_muted ? Icons.mic_off_rounded : Icons.mic_rounded),
                    label: Text(_muted ? 'إلغاء الكتم' : 'كتم الميكروفون'),
                  )),
                  const SizedBox(width: 10),
                  Expanded(child: FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB83D55), padding: const EdgeInsets.symmetric(vertical: 13)),
                    onPressed: () => _stopBroadcast(),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('إنهاء البث'),
                  )),
                ]),
            ]),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: theme.colorScheme.outlineVariant.withValues(alpha: .5)),
            ),
            child: Row(children: [
              const Icon(Icons.people_alt_rounded, color: violet, size: 25),
              const SizedBox(width: 12),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('المستمعون', style: TextStyle(fontWeight: FontWeight.w900)),
                SizedBox(height: 3),
                Text('توزيع صوتي عبر خادم SFU', style: TextStyle(fontSize: 11, color: Colors.grey)),
              ])),
              Text('SFU', style: const TextStyle(fontWeight: FontWeight.w900, color: violet)),
            ]),
          ),
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: violet.withValues(alpha: .25)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.quiz_rounded, color: Color(0xFFFFB547)),
                const SizedBox(width: 8),
                const Expanded(child: Text('فقرة الأسئلة', style: TextStyle(fontWeight: FontWeight.w900))),
                Switch(
                  value: _questionEnabled,
                  onChanged: (_savingQuestion || _roomSettingsLoading || _roomSettings.isEmpty) ? null : _saveQuestionSettings,
                ),
              ]),
              TextField(
                controller: _questionTextController,
                maxLength: 300,
                minLines: 1,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'النص الذي سيظهر للمستخدمين',
                  hintText: 'مثلاً: اطرح سؤالك على مقدم الغرفة',
                  border: OutlineInputBorder(),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton.icon(
                  onPressed: (_savingQuestion || _roomSettingsLoading || _roomSettings.isEmpty) ? null : () => _saveQuestionSettings(_questionEnabled),
                  icon: const Icon(Icons.save_rounded),
                  label: Text(_savingQuestion ? 'جارٍ الحفظ...' : 'حفظ فقرة الأسئلة'),
                ),
              ),
            ]),
          ),
          Container(
            margin: const EdgeInsets.only(top: 14),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFFB83D55).withValues(alpha: .25)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.shield_rounded, color: Color(0xFFB83D55)),
                const SizedBox(width: 8),
                const Expanded(child: Text('الممنوعون من التعليق', style: TextStyle(fontWeight: FontWeight.w900))),
                Text('${_bannedUsers.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                IconButton(
                  tooltip: 'تحديث القائمة',
                  onPressed: _loadingBans ? null : _loadBannedUsers,
                  icon: const Icon(Icons.refresh_rounded, size: 19),
                ),
              ]),
              if (_loadingBans && _bannedUsers.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_bannedUsers.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 10),
                  child: Text('لا يوجد مستخدمون ممنوعون حالياً.', style: TextStyle(color: Colors.grey)),
                )
              else
                ..._bannedUsers.map((row) => ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    radius: 17,
                    backgroundColor: Color(0x22B83D55),
                    child: Icon(Icons.person_off_rounded, color: Color(0xFFB83D55), size: 18),
                  ),
                  title: Text(row['display_name']?.toString() ?? 'عضو',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                  subtitle: Text(
                    '${row['public_id'] ?? row['user_id']} • ${row['reason'] ?? 'بدون سبب'}',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10),
                  ),
                  trailing: TextButton(
                    onPressed: () => _unbanUser(row),
                    child: const Text('رفع المنع'),
                  ),
                )),
            ]),
          ),
          if (_broadcasting) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: violet.withValues(alpha: .28)),
                boxShadow: [BoxShadow(color: violet.withValues(alpha: .08), blurRadius: 18, offset: const Offset(0, 7))],
              ),
              child: DefaultTabController(
                length: 4,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(children: [
                      const Icon(Icons.dynamic_feed_rounded, color: violet),
                      const SizedBox(width: 8),
                      const Expanded(child: Text('التفاعل المباشر', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16))),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: const Color(0x1F21D4C2), borderRadius: BorderRadius.circular(20)),
                        child: const Text('تحديث تلقائي', style: TextStyle(color: Color(0xFF168F84), fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    TabBar(
                      isScrollable: true,
                      tabAlignment: TabAlignment.start,
                      labelPadding: const EdgeInsets.symmetric(horizontal: 10),
                      labelColor: violet,
                      unselectedLabelColor: theme.colorScheme.onSurfaceVariant,
                      indicatorColor: teal,
                      tabs: [
                        Tab(text: 'الكل ${_liveComments.length + _liveGifts.length + _liveReactions.length}'),
                        Tab(text: 'التعليقات ${_liveComments.length}'),
                        Tab(text: 'الهدايا ${_liveGifts.length}'),
                        Tab(text: 'التفاعلات ${_liveReactions.length}'),
                      ],
                    ),
                    SizedBox(
                      height: 265,
                      child: TabBarView(children: [
                        _activityList(_combinedActivity(), (row) {
                          final type = row['_activityType']?.toString();
                          if (type == 'comment') {
                            return ListTile(
                              dense: true,
                              leading: const CircleAvatar(radius: 16, child: Icon(Icons.person_outline_rounded, size: 17)),
                              title: Text(row['display_name']?.toString() ?? 'عضو', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                              subtitle: Text(row['body']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                              trailing: IconButton(tooltip: 'منع المستخدم من التعليق', onPressed: () => _banUser(row), icon: const Icon(Icons.block_rounded, size: 18, color: Color(0xFFB83D55))),
                            );
                          }
                          if (type == 'gift') {
                            return ListTile(
                              dense: true,
                              leading: const CircleAvatar(radius: 16, backgroundColor: Color(0x22FFB547), child: Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFB547), size: 17)),
                              title: Text('${row['display_name'] ?? 'عضو'} أرسل ${row['gift_title'] ?? 'هدية'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                              subtitle: Text('${row['quantity'] ?? 1} × ${row['total_tokens'] ?? 0} توكنز'),
                            );
                          }
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(radius: 16, backgroundColor: teal.withValues(alpha: .14), child: Icon(_reactionIcon(row['reaction_code']?.toString()), color: teal, size: 17)),
                            title: Text(row['display_name']?.toString() ?? 'عضو', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                            subtitle: Text(_reactionLabel(row['reaction_code']?.toString())),
                            trailing: const Icon(Icons.bolt_rounded, size: 16, color: teal),
                          );
                        }, 'لا يوجد نشاط في هذه الجلسة.'),
                        _activityList(_liveComments, (row) => ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: const CircleAvatar(radius: 16, child: Icon(Icons.person_outline_rounded, size: 17)),
                          title: Text(row['display_name']?.toString() ?? 'عضو', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          subtitle: Text(row['body']?.toString() ?? '', maxLines: 3, overflow: TextOverflow.ellipsis),
                          trailing: IconButton(tooltip: 'منع المستخدم من التعليق', onPressed: () => _banUser(row), icon: const Icon(Icons.block_rounded, color: Color(0xFFB83D55), size: 18)),
                        ), 'لا توجد تعليقات في هذه الجلسة.'),
                        _activityList(_liveGifts, (row) => ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: const CircleAvatar(radius: 16, backgroundColor: Color(0x22FFB547), child: Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFB547), size: 17)),
                          title: Text('${row['display_name'] ?? 'عضو'} أرسل ${row['gift_title'] ?? 'هدية'}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          subtitle: Text('${row['quantity'] ?? 1} × ${row['total_tokens'] ?? 0} توكنز'),
                        ), 'لم تصل هدايا بعد.'),
                        _activityList(_liveReactions, (row) => ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                          leading: CircleAvatar(radius: 16, backgroundColor: teal.withValues(alpha: .14), child: Icon(_reactionIcon(row['reaction_code']?.toString()), color: teal, size: 17)),
                          title: Text(row['display_name']?.toString() ?? 'عضو', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 12)),
                          subtitle: Text(_reactionLabel(row['reaction_code']?.toString())),
                        ), 'لا توجد تفاعلات بعد.'),
                      ]),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(14)),
              child: Text(_error!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
            ),
          ],
          const SizedBox(height: 14),
          const Text(
            'وضع تشغيل مجاني محدود: يتم نقل الصوت مباشرة بين جهاز الإدارة وأجهزة المستمعين عبر WebRTC وخادم STUN عام. لا يوجد خادم TURN مدفوع؛ لذلك قد لا تنجح بعض الشبكات المقيدة، وهذا النمط مناسب للاختبار المحدود وليس للبث الجماهيري واسع النطاق.',
            style: TextStyle(fontSize: 12, height: 1.55, color: Colors.grey),
          ),
        ],
      ),
    );
  }
}
