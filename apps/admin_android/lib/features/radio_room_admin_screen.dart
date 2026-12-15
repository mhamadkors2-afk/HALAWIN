import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';
import 'live_room_broadcast_screen.dart';

class RadioRoomAdminScreen extends StatefulWidget {
  const RadioRoomAdminScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<RadioRoomAdminScreen> createState() => _RadioRoomAdminScreenState();
}

class _RadioRoomAdminScreenState extends State<RadioRoomAdminScreen> {
  final _roomTitle = TextEditingController();
  final _roomDescription = TextEditingController();
  final _roomUrl = TextEditingController();
  final _code = TextEditingController();
  final _channelTitle = TextEditingController();
  final _channelDescription = TextEditingController();
  final _channelUrl = TextEditingController();
  final _programTitle = TextEditingController();
  final _programHost = TextEditingController();
  final _programDescription = TextEditingController();
  bool _adminOnly = true;
  bool _allowComments = false;
  bool _allowReactions = false;
  bool _allowGifts = false;
  bool _channelActive = false;
  bool _radioEnabled = true;
  String _roomStatus = 'closed';
  String? _editingId;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _channels = [];
  List<Map<String, dynamic>> _programs = [];
  List<Map<String, dynamic>> _radioTracks = [];
  String? _programChannelId;
  DateTime _programStart = DateTime.now().add(const Duration(hours: 1));
  DateTime _programEnd = DateTime.now().add(const Duration(hours: 2));
  bool _programPublished = false;
  Timer? _activityTimer;
  bool _activityLoading = false;
  List<Map<String, dynamic>> _roomComments = [];
  List<Map<String, dynamic>> _roomGifts = [];

  @override
  void initState() {
    super.initState();
    _refresh();
    _refreshActivity();
    _activityTimer = Timer.periodic(const Duration(seconds: 5), (_) => _refreshActivity());
  }

  @override
  void dispose() {
    _activityTimer?.cancel();
    _roomTitle.dispose();
    _roomDescription.dispose();
    _roomUrl.dispose();
    _code.dispose();
    _channelTitle.dispose();
    _channelDescription.dispose();
    _channelUrl.dispose();
    _programTitle.dispose();
    _programHost.dispose();
    _programDescription.dispose();
    super.dispose();
  }

  Future<void> _refreshActivity() async {
    if (_activityLoading) return;
    _activityLoading = true;
    try {
      final data = await widget.auth.getLiveRoomActivity();
      if (!mounted) return;
      setState(() {
        _roomComments = (data['comments'] is List)
            ? (data['comments'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
        _roomGifts = (data['gifts'] is List)
            ? (data['gifts'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : [];
      });
    } catch (_) {
      // Activity refresh is intentionally silent; it must not block room controls.
    } finally {
      _activityLoading = false;
    }
  }

  Future<void> _moderateComment(int id, String status) async {
    try {
      await widget.auth.moderateLiveRoomComment(commentId: id, status: status);
      await _refreshActivity();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(status == 'visible' ? 'تم إظهار التعليق.' : status == 'hidden' ? 'تم إخفاء التعليق.' : 'تم حذف التعليق من العرض.'),
        ));
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    }
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        widget.auth.getLiveRoom(),
        widget.auth.getRadioChannels(),
        widget.auth.getRadioPrograms(),
        widget.auth.getRadioTracks(),
      ]);
      final radioEnabled = await widget.auth.getRadioEnabled();
      final room = (results[0] as Map<String, dynamic>)['room'];
      if (room is Map) {
        _roomTitle.text = room['title']?.toString() ?? '';
        _roomDescription.text = room['description']?.toString() ?? '';
        _roomUrl.text = room['stream_url']?.toString() ?? '';
        _roomStatus = room['status']?.toString() ?? 'closed';
        _adminOnly = room['admin_only_publish'] == true;
        _allowComments = room['allow_comments'] == true;
        _allowReactions = room['allow_reactions'] == true;
        _allowGifts = room['allow_gifts'] == true;
      }
      if (mounted) setState(() {
        _radioEnabled = radioEnabled;
        _channels = results[1] as List<Map<String, dynamic>>;
        _programs = results[2] as List<Map<String, dynamic>>;
        _radioTracks = results[3] as List<Map<String, dynamic>>;
        _programChannelId ??= _channels.isNotEmpty ? _channels.first['id']?.toString() : null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _setRadioEnabled(bool value) async {
    final previous = _radioEnabled;
    setState(() { _radioEnabled = value; _busy = true; _error = null; });
    try {
      await widget.auth.setRadioEnabled(value);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(value ? 'تم تشغيل الراديو لجميع المستخدمين.' : 'تم إيقاف الراديو لجميع المستخدمين.'),
      ));
    } catch (e) {
      if (mounted) setState(() {
        _radioEnabled = previous;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveRoom() async {
    if (_roomTitle.text.trim().isEmpty) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.saveLiveRoom(
        title: _roomTitle.text.trim(),
        description: _roomDescription.text.trim(),
        status: _roomStatus,
        adminOnlyPublish: _adminOnly,
        allowComments: _allowComments,
        allowReactions: _allowReactions,
        allowGifts: _allowGifts,
        streamUrl: _roomUrl.text,
      );
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ إعدادات الغرفة.')));
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _editChannel(Map<String, dynamic> channel) {
    setState(() {
      _editingId = channel['id']?.toString();
      _code.text = channel['code']?.toString() ?? '';
      _channelTitle.text = channel['title']?.toString() ?? '';
      _channelDescription.text = channel['description']?.toString() ?? '';
      _channelUrl.text = channel['stream_url']?.toString() ?? '';
      _channelActive = channel['is_active'] == true;
    });
  }

  void _resetChannel() {
    setState(() {
      _editingId = null;
      _code.clear();
      _channelTitle.clear();
      _channelDescription.clear();
      _channelUrl.clear();
      _channelActive = false;
    });
  }

  Future<void> _saveChannel() async {
    final code = _code.text.trim().toLowerCase();
    final title = _channelTitle.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('أدخل اسم القناة قبل الحفظ.')),
      );
      return;
    }
    if (_editingId == null && !RegExp(r'^[a-z0-9][a-z0-9_-]{1,39}
    try {
      await widget.auth.saveRadioChannel(
        id: _editingId,
        code: code,
        title: title,
        description: _channelDescription.text.trim(),
        streamUrl: _channelUrl.text.trim(),
        isActive: _channelActive,
        sortOrder: 10,
      );
      _resetChannel();
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ القناة الإذاعية بنجاح.')),
        );
      }
    } catch (e) {
      final message = e.toString().replaceFirst('Exception: ', '');
      if (mounted) {
        setState(() => _error = message);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ القناة: $message'), duration: const Duration(seconds: 6)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickProgramDate({required bool start}) async {
    final current = start ? _programStart : _programEnd;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null || !mounted) return;
    final selected = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (start) {
        _programStart = selected;
        if (!_programEnd.isAfter(selected)) _programEnd = selected.add(const Duration(hours: 1));
      } else {
        _programEnd = selected;
      }
    });
  }

  Future<void> _uploadTrack(Map<String, dynamic> channel) async {
    final channelId = channel['id']?.toString() ?? '';
    if (channelId.isEmpty || _busy) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        if (mounted) setState(() => _error = 'تعذر قراءة الملف من الجهاز.');
        return;
      }
      if (bytes.lengthInBytes > 52428800) {
        if (mounted) setState(() => _error = 'حجم الملف يتجاوز الحد المسموح (50 ميغابايت).');
        return;
      }
      final extension = file.extension?.toLowerCase() ?? '';
      const mimeTypes = {
        'mp3': 'audio/mpeg',
        'm4a': 'audio/mp4',
        'mp4': 'audio/mp4',
        'aac': 'audio/aac',
        'ogg': 'audio/ogg',
        'wav': 'audio/wav',
      };
      final mimeType = mimeTypes[extension];
      if (mimeType == null) {
        if (mounted) setState(() => _error = 'صيغة الملف غير مدعومة. استخدم MP3 أو M4A أو AAC أو OGG أو WAV.');
        return;
      }
      final title = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim();
      setState(() { _busy = true; _error = null; });
      await widget.auth.uploadRadioTrack(
        channelId: channelId,
        title: title.isEmpty ? 'مقطع صوتي' : title,
        fileName: file.name,
        bytes: bytes,
        mimeType: mimeType,
        sortOrder: _radioTracks.where((t) => t['channel_id']?.toString() == channelId).length,
      );
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم رفع "${title.isEmpty ? 'مقطع صوتي' : title}" إلى ${channel['title'] ?? 'القناة'} وإضافته إلى قائمة التشغيل.')),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleTrack(Map<String, dynamic> track) async {
    setState(() => _busy = true);
    try {
      await widget.auth.setRadioTrackActive(
        id: track['id'].toString(),
        title: track['title']?.toString() ?? '',
        isActive: track['is_active'] != true,
        sortOrder: (track['sort_order'] as num?)?.toInt() ?? 0,
      );
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createProgram() async {
    final channelId = _programChannelId;
    if (channelId == null || _programTitle.text.trim().isEmpty || !_programEnd.isAfter(_programStart)) {
      setState(() => _error = 'أدخل اسم البرنامج واختر قناة ووقت نهاية بعد وقت البداية.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.createRadioProgram(
        channelId: channelId,
        title: _programTitle.text.trim(),
        hostName: _programHost.text.trim(),
        description: _programDescription.text.trim(),
        startsAt: _programStart,
        endsAt: _programEnd,
        isPublished: _programPublished,
      );
      _programTitle.clear();
      _programHost.clear();
      _programDescription.clear();
      await _refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إنشاء البرنامج الإذاعي.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _dateLabel(DateTime value) =>
      '${value.day}/${value.month}/${value.year} • ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الراديو والغرفة المباشرة'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(14), child: Text(_error!)),
                ),
                _sectionTitle('الغرفة الرسمية', 'تحكم بحالة الغرفة ومصدر البث الصوتي'),
                const SizedBox(height: 10),
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextField(controller: _roomTitle, decoration: const InputDecoration(labelText: 'اسم الغرفة')),
                    const SizedBox(height: 10),
                    TextField(controller: _roomDescription, maxLines: 2, decoration: const InputDecoration(labelText: 'وصف الغرفة')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _roomStatus,
                      decoration: const InputDecoration(labelText: 'حالة الغرفة'),
                      items: const [
                        DropdownMenuItem(value: 'closed', child: Text('مغلقة')),
                        DropdownMenuItem(value: 'scheduled', child: Text('مجدولة')),
                        DropdownMenuItem(value: 'live', child: Text('مباشر')),
                      ],
                      onChanged: _busy ? null : (value) => setState(() => _roomStatus = value ?? 'closed'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _roomUrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: 'رابط البث الصوتي HTTPS', hintText: 'https://...'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _adminOnly,
                      onChanged: _busy ? null : (value) => setState(() => _adminOnly = value),
                      title: const Text('النشر الصوتي للإدارة فقط'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _allowComments,
                      onChanged: _busy ? null : (value) => setState(() => _allowComments = value),
                      title: const Text('السماح بالتعليقات النصية'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _allowReactions,
                      onChanged: _busy ? null : (value) => setState(() => _allowReactions = value),
                      title: const Text('السماح بالتفاعلات'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _allowGifts,
                      onChanged: _busy ? null : (value) => setState(() => _allowGifts = value),
                      title: const Text('السماح بإرسال الهدايا بالتوكنز'),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _saveRoom,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('حفظ إعدادات الغرفة'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy || _roomStatus != 'live'
                          ? null
                          : () => Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => LiveRoomBroadcastScreen(auth: widget.auth),
                              )),
                      icon: const Icon(Icons.mic_rounded),
                      label: const Text('بدء البث الصوتي من ميكروفون الجهاز'),
                    ),
                  ]),
                )),
                const SizedBox(height: 22),
                Row(children: [
                  Expanded(child: _sectionTitle('نشاط الغرفة المباشر', 'التعليقات والهدايا الواردة تتحدث تلقائياً')),
                  IconButton(
                    tooltip: 'تحديث النشاط',
                    onPressed: _activityLoading ? null : _refreshActivity,
                    icon: const Icon(Icons.sync_rounded),
                  ),
                ]),
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        const Icon(Icons.chat_bubble_rounded, color: Color(0xFF7548E8)),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('التعليقات', style: TextStyle(fontWeight: FontWeight.w900))),
                        Text('${_roomComments.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      ]),
                      if (_roomComments.isEmpty)
                        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Text('لا توجد تعليقات حتى الآن.', textAlign: TextAlign.center))
                      else
                        ..._roomComments.take(12).map((comment) {
                          final id = int.tryParse(comment['id']?.toString() ?? '');
                          final status = comment['moderation_status']?.toString() ?? 'visible';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFF7548E8).withValues(alpha: .12),
                              child: const Icon(Icons.person_rounded, color: Color(0xFF7548E8)),
                            ),
                            title: Text(comment['display_name']?.toString() ?? 'عضو',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                            subtitle: Text(comment['body']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing: id == null ? null : PopupMenuButton<String>(
                              tooltip: 'إشراف التعليق',
                              onSelected: (value) => _moderateComment(id, value),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'visible', child: Text('إظهار')),
                                PopupMenuItem(value: 'hidden', child: Text('إخفاء')),
                                PopupMenuItem(value: 'removed', child: Text('إزالة')),
                              ],
                              icon: Icon(status == 'visible' ? Icons.more_vert_rounded : Icons.visibility_off_rounded),
                            ),
                          );
                        }),
                      const Divider(height: 22),
                      Row(children: [
                        const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFB547)),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('الهدايا المرسلة', style: TextStyle(fontWeight: FontWeight.w900))),
                        Text('${_roomGifts.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      ]),
                      if (_roomGifts.isEmpty)
                        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Text('لم تُرسل هدايا بعد.', textAlign: TextAlign.center))
                      else
                        ..._roomGifts.take(10).map((gift) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            backgroundColor: Color(0x22FFB547),
                            child: Icon(Icons.redeem_rounded, color: Color(0xFFFFB547)),
                          ),
                          title: Text('${gift['display_name'] ?? 'عضو'} • ${gift['gift_title'] ?? 'هدية'}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          subtitle: Text('${gift['quantity'] ?? 1} × ${gift['total_tokens'] ?? '0'} توكنز'),
                        )),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          onPressed: _activityLoading ? null : _refreshActivity,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('تحديث النشاط'),
                        ),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 22),
                _sectionTitle('قنوات الراديو', 'أضف قنوات بث خارجية أو حدّث روابطها'),
                const SizedBox(height: 10),
                Card(child: SwitchListTile(
                  value: _radioEnabled,
                  onChanged: _busy ? null : _setRadioEnabled,
                  secondary: Icon(_radioEnabled ? Icons.radio_rounded : Icons.radio_button_off_rounded,
                    color: _radioEnabled ? const Color(0xFF21D4C2) : Theme.of(context).colorScheme.error),
                  title: const Text('تشغيل الراديو لجميع المستخدمين', style: TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text(_radioEnabled
                    ? 'القنوات والمقاطع المنشورة ظاهرة وقابلة للتشغيل.'
                    : 'تم إخفاء القنوات وإيقاف التشغيل عند تحديث التطبيق.'),
                )),
                const SizedBox(height: 10),
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(_editingId == null ? 'إضافة قناة جديدة' : 'تعديل القناة', style: const TextStyle(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _code,
                      enabled: _editingId == null,
                      decoration: const InputDecoration(labelText: 'رمز القناة', hintText: 'main-radio'),
                    ),
                    const SizedBox(height: 10),
                    TextField(controller: _channelTitle, decoration: const InputDecoration(labelText: 'اسم القناة')),
                    const SizedBox(height: 10),
                    TextField(controller: _channelDescription, decoration: const InputDecoration(labelText: 'وصف القناة')),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _channelUrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: 'رابط البث HTTPS', hintText: 'https://...'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _channelActive,
                      onChanged: _busy ? null : (value) => setState(() => _channelActive = value),
                      title: const Text('تفعيل القناة للمستخدمين'),
                    ),
                    Row(children: [
                      Expanded(child: FilledButton(
                        onPressed: _busy ? null : _saveChannel,
                        child: Text(_editingId == null ? 'إضافة القناة' : 'حفظ التعديلات'),
                      )),
                      if (_editingId != null) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: _busy ? null : _resetChannel, child: const Text('إلغاء')),
                      ],
                    ]),
                  ]),
                )),
                const SizedBox(height: 10),
                if (_channels.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد قنوات مسجلة.')))
                else
                  ..._channels.map((channel) => Card(
                    child: ListTile(
                      leading: Icon(channel['is_active'] == true ? Icons.radio : Icons.radio_button_off, color: const Color(0xFF21D4C2)),
                      title: Text(channel['title']?.toString() ?? ''),
                      subtitle: Text(channel['stream_url']?.toString() ?? 'لا يوجد رابط بث'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'رفع ملف صوتي',
                            onPressed: _busy ? null : () => _uploadTrack(channel),
                            icon: const Icon(Icons.upload_file_rounded),
                          ),
                          IconButton(onPressed: _busy ? null : () => _editChannel(channel), icon: const Icon(Icons.edit_outlined)),
                        ],
                      ),
                    ),
                  )),
                const SizedBox(height: 10),
                _sectionTitle('المقاطع الصوتية', 'إدارة ترتيب المقاطع وتشغيلها ضمن قائمة القناة'),
                const SizedBox(height: 8),
                if (_radioTracks.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('لا توجد ملفات صوتية مرفوعة بعد. استخدم زر الرفع بجانب القناة.')))
                else
                  ..._radioTracks.map((track) => Card(
                    child: ListTile(
                      leading: Icon(track['is_active'] == true ? Icons.music_note_rounded : Icons.music_off_rounded),
                      title: Text(track['title']?.toString() ?? 'مقطع صوتي'),
                      subtitle: Text(_channels.firstWhere(
                        (c) => c['id']?.toString() == track['channel_id']?.toString(),
                        orElse: () => {'title': 'قناة غير معروفة'},
                      )['title']?.toString() ?? 'قناة'),
                      trailing: Switch(
                        value: track['is_active'] == true,
                        onChanged: _busy ? null : (_) => _toggleTrack(track),
                      ),
                    ),
                  )),
                const SizedBox(height: 22),
                _sectionTitle('جدول البرامج', 'أنشئ البرامج وحدد وقت البث والقناة'),
                const SizedBox(height: 10),
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextField(controller: _programTitle, decoration: const InputDecoration(labelText: 'اسم البرنامج')),
                    const SizedBox(height: 10),
                    TextField(controller: _programHost, decoration: const InputDecoration(labelText: 'اسم المذيع أو المضيف')),
                    const SizedBox(height: 10),
                    TextField(controller: _programDescription, maxLines: 2, decoration: const InputDecoration(labelText: 'وصف البرنامج')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _channels.any((c) => c['id']?.toString() == _programChannelId) ? _programChannelId : null,
                      decoration: const InputDecoration(labelText: 'قناة البرنامج'),
                      items: _channels.map((channel) => DropdownMenuItem(
                        value: channel['id'].toString(),
                        child: Text(channel['title']?.toString() ?? ''),
                      )).toList(),
                      onChanged: _busy ? null : (value) => setState(() => _programChannelId = value),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickProgramDate(start: true),
                      icon: const Icon(Icons.event_available_rounded),
                      label: Text('بداية البرنامج: ${_dateLabel(_programStart)}'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickProgramDate(start: false),
                      icon: const Icon(Icons.event_busy_rounded),
                      label: Text('نهاية البرنامج: ${_dateLabel(_programEnd)}'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _programPublished,
                      onChanged: _busy ? null : (value) => setState(() => _programPublished = value),
                      title: const Text('نشر البرنامج للمستخدمين'),
                    ),
                    FilledButton(onPressed: _busy || _channels.isEmpty ? null : _createProgram, child: const Text('حفظ البرنامج')),
                  ]),
                )),
                if (_programs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ..._programs.map((program) => Card(
                    child: ListTile(
                      leading: Icon(program['is_published'] == true ? Icons.event_available : Icons.event_note),
                      title: Text(program['title']?.toString() ?? ''),
                      subtitle: Text('${program['channel_title'] ?? ''} • ${program['starts_at'] ?? ''}'),
                      trailing: Text(program['is_published'] == true ? 'منشور' : 'مسودة'),
                    ),
                  )),
                ],
                const SizedBox(height: 28),
                const Text(
                  'تنبيه تقني: التطبيق يشغّل روابط البث الصوتي HTTPS التي توفرها الإدارة. لم يتم إنشاء خادم استضافة صوتية مدفوع أو تلقائي؛ يجب أن يكون رابط البث متاحاً فعلياً حتى يسمع المستخدمون الصوت.',
                  style: TextStyle(fontSize: 12, height: 1.5),
                ),
              ],
            ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
).hasMatch(code)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('رمز القناة يجب أن يكون من 2 إلى 40 حرفاً: أحرف إنجليزية صغيرة أو أرقام أو - أو _. مثال: main-radio')),
      );
      return;
    }
    final streamUrl = _channelUrl.text.trim();
    if (streamUrl.isNotEmpty) {
      final uri = Uri.tryParse(streamUrl);
      if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('رابط البث غير صالح. يجب أن يبدأ بـ https://')),
        );
        return;
      }
    }
    if (_channelActive && streamUrl.isEmpty) {
      final hasActiveTrack = _editingId != null && _radioTracks.any((track) =>
          track['channel_id']?.toString() == _editingId && track['is_active'] == true);
      if (!hasActiveTrack) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لا يمكن تفعيل القناة دون رابط بث HTTPS أو مقطع صوتي فعال في قائمة التشغيل.')),
        );
        return;
      }
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.saveRadioChannel(
        id: _editingId,
        code: code,
        title: title,
        description: _channelDescription.text.trim(),
        streamUrl: _channelUrl.text.trim(),
        isActive: _channelActive,
        sortOrder: 10,
      );
      _resetChannel();
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('تم حفظ القناة الإذاعية بنجاح.')),
        );
      }
    } catch (e) {
      final message = e.toString().replaceFirst('Exception: ', '');
      if (mounted) {
        setState(() => _error = message);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذر حفظ القناة: $message'), duration: const Duration(seconds: 6)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickProgramDate({required bool start}) async {
    final current = start ? _programStart : _programEnd;
    final date = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null || !mounted) return;
    final selected = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    setState(() {
      if (start) {
        _programStart = selected;
        if (!_programEnd.isAfter(selected)) _programEnd = selected.add(const Duration(hours: 1));
      } else {
        _programEnd = selected;
      }
    });
  }

  Future<void> _uploadTrack(Map<String, dynamic> channel) async {
    final channelId = channel['id']?.toString() ?? '';
    if (channelId.isEmpty || _busy) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.audio,
        allowMultiple: false,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.single;
      final bytes = file.bytes;
      if (bytes == null || bytes.isEmpty) {
        if (mounted) setState(() => _error = 'تعذر قراءة الملف من الجهاز.');
        return;
      }
      if (bytes.lengthInBytes > 52428800) {
        if (mounted) setState(() => _error = 'حجم الملف يتجاوز الحد المسموح (50 ميغابايت).');
        return;
      }
      final extension = file.extension?.toLowerCase() ?? '';
      const mimeTypes = {
        'mp3': 'audio/mpeg',
        'm4a': 'audio/mp4',
        'mp4': 'audio/mp4',
        'aac': 'audio/aac',
        'ogg': 'audio/ogg',
        'wav': 'audio/wav',
      };
      final mimeType = mimeTypes[extension];
      if (mimeType == null) {
        if (mounted) setState(() => _error = 'صيغة الملف غير مدعومة. استخدم MP3 أو M4A أو AAC أو OGG أو WAV.');
        return;
      }
      final title = file.name.replaceFirst(RegExp(r'\.[^.]+$'), '').trim();
      setState(() { _busy = true; _error = null; });
      await widget.auth.uploadRadioTrack(
        channelId: channelId,
        title: title.isEmpty ? 'مقطع صوتي' : title,
        fileName: file.name,
        bytes: bytes,
        mimeType: mimeType,
        sortOrder: _radioTracks.where((t) => t['channel_id']?.toString() == channelId).length,
      );
      await _refresh();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تم رفع "${title.isEmpty ? 'مقطع صوتي' : title}" إلى ${channel['title'] ?? 'القناة'} وإضافته إلى قائمة التشغيل.')),
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleTrack(Map<String, dynamic> track) async {
    setState(() => _busy = true);
    try {
      await widget.auth.setRadioTrackActive(
        id: track['id'].toString(),
        title: track['title']?.toString() ?? '',
        isActive: track['is_active'] != true,
        sortOrder: (track['sort_order'] as num?)?.toInt() ?? 0,
      );
      await _refresh();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _createProgram() async {
    final channelId = _programChannelId;
    if (channelId == null || _programTitle.text.trim().isEmpty || !_programEnd.isAfter(_programStart)) {
      setState(() => _error = 'أدخل اسم البرنامج واختر قناة ووقت نهاية بعد وقت البداية.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.createRadioProgram(
        channelId: channelId,
        title: _programTitle.text.trim(),
        hostName: _programHost.text.trim(),
        description: _programDescription.text.trim(),
        startsAt: _programStart,
        endsAt: _programEnd,
        isPublished: _programPublished,
      );
      _programTitle.clear();
      _programHost.clear();
      _programDescription.clear();
      await _refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم إنشاء البرنامج الإذاعي.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _dateLabel(DateTime value) =>
      '${value.day}/${value.month}/${value.year} • ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('الراديو والغرفة المباشرة'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null) Card(
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Padding(padding: const EdgeInsets.all(14), child: Text(_error!)),
                ),
                _sectionTitle('الغرفة الرسمية', 'تحكم بحالة الغرفة ومصدر البث الصوتي'),
                const SizedBox(height: 10),
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextField(controller: _roomTitle, decoration: const InputDecoration(labelText: 'اسم الغرفة')),
                    const SizedBox(height: 10),
                    TextField(controller: _roomDescription, maxLines: 2, decoration: const InputDecoration(labelText: 'وصف الغرفة')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _roomStatus,
                      decoration: const InputDecoration(labelText: 'حالة الغرفة'),
                      items: const [
                        DropdownMenuItem(value: 'closed', child: Text('مغلقة')),
                        DropdownMenuItem(value: 'scheduled', child: Text('مجدولة')),
                        DropdownMenuItem(value: 'live', child: Text('مباشر')),
                      ],
                      onChanged: _busy ? null : (value) => setState(() => _roomStatus = value ?? 'closed'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _roomUrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: 'رابط البث الصوتي HTTPS', hintText: 'https://...'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _adminOnly,
                      onChanged: _busy ? null : (value) => setState(() => _adminOnly = value),
                      title: const Text('النشر الصوتي للإدارة فقط'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _allowComments,
                      onChanged: _busy ? null : (value) => setState(() => _allowComments = value),
                      title: const Text('السماح بالتعليقات النصية'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _allowReactions,
                      onChanged: _busy ? null : (value) => setState(() => _allowReactions = value),
                      title: const Text('السماح بالتفاعلات'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _allowGifts,
                      onChanged: _busy ? null : (value) => setState(() => _allowGifts = value),
                      title: const Text('السماح بإرسال الهدايا بالتوكنز'),
                    ),
                    FilledButton.icon(
                      onPressed: _busy ? null : _saveRoom,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('حفظ إعدادات الغرفة'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy || _roomStatus != 'live'
                          ? null
                          : () => Navigator.of(context).push(MaterialPageRoute(
                                builder: (_) => LiveRoomBroadcastScreen(auth: widget.auth),
                              )),
                      icon: const Icon(Icons.mic_rounded),
                      label: const Text('بدء البث الصوتي من ميكروفون الجهاز'),
                    ),
                  ]),
                )),
                const SizedBox(height: 22),
                Row(children: [
                  Expanded(child: _sectionTitle('نشاط الغرفة المباشر', 'التعليقات والهدايا الواردة تتحدث تلقائياً')),
                  IconButton(
                    tooltip: 'تحديث النشاط',
                    onPressed: _activityLoading ? null : _refreshActivity,
                    icon: const Icon(Icons.sync_rounded),
                  ),
                ]),
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        const Icon(Icons.chat_bubble_rounded, color: Color(0xFF7548E8)),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('التعليقات', style: TextStyle(fontWeight: FontWeight.w900))),
                        Text('${_roomComments.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      ]),
                      if (_roomComments.isEmpty)
                        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Text('لا توجد تعليقات حتى الآن.', textAlign: TextAlign.center))
                      else
                        ..._roomComments.take(12).map((comment) {
                          final id = int.tryParse(comment['id']?.toString() ?? '');
                          final status = comment['moderation_status']?.toString() ?? 'visible';
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: CircleAvatar(
                              backgroundColor: const Color(0xFF7548E8).withValues(alpha: .12),
                              child: const Icon(Icons.person_rounded, color: Color(0xFF7548E8)),
                            ),
                            title: Text(comment['display_name']?.toString() ?? 'عضو',
                              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                            subtitle: Text(comment['body']?.toString() ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
                            trailing: id == null ? null : PopupMenuButton<String>(
                              tooltip: 'إشراف التعليق',
                              onSelected: (value) => _moderateComment(id, value),
                              itemBuilder: (_) => const [
                                PopupMenuItem(value: 'visible', child: Text('إظهار')),
                                PopupMenuItem(value: 'hidden', child: Text('إخفاء')),
                                PopupMenuItem(value: 'removed', child: Text('إزالة')),
                              ],
                              icon: Icon(status == 'visible' ? Icons.more_vert_rounded : Icons.visibility_off_rounded),
                            ),
                          );
                        }),
                      const Divider(height: 22),
                      Row(children: [
                        const Icon(Icons.card_giftcard_rounded, color: Color(0xFFFFB547)),
                        const SizedBox(width: 8),
                        const Expanded(child: Text('الهدايا المرسلة', style: TextStyle(fontWeight: FontWeight.w900))),
                        Text('${_roomGifts.length}', style: const TextStyle(fontWeight: FontWeight.w900)),
                      ]),
                      if (_roomGifts.isEmpty)
                        const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Text('لم تُرسل هدايا بعد.', textAlign: TextAlign.center))
                      else
                        ..._roomGifts.take(10).map((gift) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const CircleAvatar(
                            backgroundColor: Color(0x22FFB547),
                            child: Icon(Icons.redeem_rounded, color: Color(0xFFFFB547)),
                          ),
                          title: Text('${gift['display_name'] ?? 'عضو'} • ${gift['gift_title'] ?? 'هدية'}',
                            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                          subtitle: Text('${gift['quantity'] ?? 1} × ${gift['total_tokens'] ?? '0'} توكنز'),
                        )),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton.icon(
                          onPressed: _activityLoading ? null : _refreshActivity,
                          icon: const Icon(Icons.refresh_rounded, size: 17),
                          label: const Text('تحديث النشاط'),
                        ),
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 22),
                _sectionTitle('قنوات الراديو', 'أضف قنوات بث خارجية أو حدّث روابطها'),
                const SizedBox(height: 10),
                Card(child: SwitchListTile(
                  value: _radioEnabled,
                  onChanged: _busy ? null : _setRadioEnabled,
                  secondary: Icon(_radioEnabled ? Icons.radio_rounded : Icons.radio_button_off_rounded,
                    color: _radioEnabled ? const Color(0xFF21D4C2) : Theme.of(context).colorScheme.error),
                  title: const Text('تشغيل الراديو لجميع المستخدمين', style: TextStyle(fontWeight: FontWeight.w900)),
                  subtitle: Text(_radioEnabled
                    ? 'القنوات والمقاطع المنشورة ظاهرة وقابلة للتشغيل.'
                    : 'تم إخفاء القنوات وإيقاف التشغيل عند تحديث التطبيق.'),
                )),
                const SizedBox(height: 10),
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(_editingId == null ? 'إضافة قناة جديدة' : 'تعديل القناة', style: const TextStyle(fontWeight: FontWeight.w900)),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _code,
                      enabled: _editingId == null,
                      decoration: const InputDecoration(labelText: 'رمز القناة', hintText: 'main-radio'),
                    ),
                    const SizedBox(height: 10),
                    TextField(controller: _channelTitle, decoration: const InputDecoration(labelText: 'اسم القناة')),
                    const SizedBox(height: 10),
                    TextField(controller: _channelDescription, decoration: const InputDecoration(labelText: 'وصف القناة')),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _channelUrl,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(labelText: 'رابط البث HTTPS', hintText: 'https://...'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _channelActive,
                      onChanged: _busy ? null : (value) => setState(() => _channelActive = value),
                      title: const Text('تفعيل القناة للمستخدمين'),
                    ),
                    Row(children: [
                      Expanded(child: FilledButton(
                        onPressed: _busy ? null : _saveChannel,
                        child: Text(_editingId == null ? 'إضافة القناة' : 'حفظ التعديلات'),
                      )),
                      if (_editingId != null) ...[
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: _busy ? null : _resetChannel, child: const Text('إلغاء')),
                      ],
                    ]),
                  ]),
                )),
                const SizedBox(height: 10),
                if (_channels.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(18), child: Text('لا توجد قنوات مسجلة.')))
                else
                  ..._channels.map((channel) => Card(
                    child: ListTile(
                      leading: Icon(channel['is_active'] == true ? Icons.radio : Icons.radio_button_off, color: const Color(0xFF21D4C2)),
                      title: Text(channel['title']?.toString() ?? ''),
                      subtitle: Text(channel['stream_url']?.toString() ?? 'لا يوجد رابط بث'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'رفع ملف صوتي',
                            onPressed: _busy ? null : () => _uploadTrack(channel),
                            icon: const Icon(Icons.upload_file_rounded),
                          ),
                          IconButton(onPressed: _busy ? null : () => _editChannel(channel), icon: const Icon(Icons.edit_outlined)),
                        ],
                      ),
                    ),
                  )),
                const SizedBox(height: 10),
                _sectionTitle('المقاطع الصوتية', 'إدارة ترتيب المقاطع وتشغيلها ضمن قائمة القناة'),
                const SizedBox(height: 8),
                if (_radioTracks.isEmpty)
                  const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('لا توجد ملفات صوتية مرفوعة بعد. استخدم زر الرفع بجانب القناة.')))
                else
                  ..._radioTracks.map((track) => Card(
                    child: ListTile(
                      leading: Icon(track['is_active'] == true ? Icons.music_note_rounded : Icons.music_off_rounded),
                      title: Text(track['title']?.toString() ?? 'مقطع صوتي'),
                      subtitle: Text(_channels.firstWhere(
                        (c) => c['id']?.toString() == track['channel_id']?.toString(),
                        orElse: () => {'title': 'قناة غير معروفة'},
                      )['title']?.toString() ?? 'قناة'),
                      trailing: Switch(
                        value: track['is_active'] == true,
                        onChanged: _busy ? null : (_) => _toggleTrack(track),
                      ),
                    ),
                  )),
                const SizedBox(height: 22),
                _sectionTitle('جدول البرامج', 'أنشئ البرامج وحدد وقت البث والقناة'),
                const SizedBox(height: 10),
                Card(child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    TextField(controller: _programTitle, decoration: const InputDecoration(labelText: 'اسم البرنامج')),
                    const SizedBox(height: 10),
                    TextField(controller: _programHost, decoration: const InputDecoration(labelText: 'اسم المذيع أو المضيف')),
                    const SizedBox(height: 10),
                    TextField(controller: _programDescription, maxLines: 2, decoration: const InputDecoration(labelText: 'وصف البرنامج')),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      initialValue: _channels.any((c) => c['id']?.toString() == _programChannelId) ? _programChannelId : null,
                      decoration: const InputDecoration(labelText: 'قناة البرنامج'),
                      items: _channels.map((channel) => DropdownMenuItem(
                        value: channel['id'].toString(),
                        child: Text(channel['title']?.toString() ?? ''),
                      )).toList(),
                      onChanged: _busy ? null : (value) => setState(() => _programChannelId = value),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickProgramDate(start: true),
                      icon: const Icon(Icons.event_available_rounded),
                      label: Text('بداية البرنامج: ${_dateLabel(_programStart)}'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : () => _pickProgramDate(start: false),
                      icon: const Icon(Icons.event_busy_rounded),
                      label: Text('نهاية البرنامج: ${_dateLabel(_programEnd)}'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: _programPublished,
                      onChanged: _busy ? null : (value) => setState(() => _programPublished = value),
                      title: const Text('نشر البرنامج للمستخدمين'),
                    ),
                    FilledButton(onPressed: _busy || _channels.isEmpty ? null : _createProgram, child: const Text('حفظ البرنامج')),
                  ]),
                )),
                if (_programs.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  ..._programs.map((program) => Card(
                    child: ListTile(
                      leading: Icon(program['is_published'] == true ? Icons.event_available : Icons.event_note),
                      title: Text(program['title']?.toString() ?? ''),
                      subtitle: Text('${program['channel_title'] ?? ''} • ${program['starts_at'] ?? ''}'),
                      trailing: Text(program['is_published'] == true ? 'منشور' : 'مسودة'),
                    ),
                  )),
                ],
                const SizedBox(height: 28),
                const Text(
                  'تنبيه تقني: التطبيق يشغّل روابط البث الصوتي HTTPS التي توفرها الإدارة. لم يتم إنشاء خادم استضافة صوتية مدفوع أو تلقائي؛ يجب أن يكون رابط البث متاحاً فعلياً حتى يسمع المستخدمون الصوت.',
                  style: TextStyle(fontSize: 12, height: 1.5),
                ),
              ],
            ),
    );
  }

  Widget _sectionTitle(String title, String subtitle) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900)),
      const SizedBox(height: 4),
      Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
