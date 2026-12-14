import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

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
  bool _adminOnly = true;
  bool _channelActive = false;
  String _roomStatus = 'closed';
  String? _editingId;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _channels = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _roomTitle.dispose();
    _roomDescription.dispose();
    _roomUrl.dispose();
    _code.dispose();
    _channelTitle.dispose();
    _channelDescription.dispose();
    _channelUrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final results = await Future.wait([
        widget.auth.getLiveRoom(),
        widget.auth.getRadioChannels(),
      ]);
      final room = (results[0] as Map<String, dynamic>)['room'];
      if (room is Map) {
        _roomTitle.text = room['title']?.toString() ?? '';
        _roomDescription.text = room['description']?.toString() ?? '';
        _roomUrl.text = room['stream_url']?.toString() ?? '';
        _roomStatus = room['status']?.toString() ?? 'closed';
        _adminOnly = room['admin_only_publish'] == true;
      }
      if (mounted) setState(() => _channels = results[1] as List<Map<String, dynamic>>);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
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
    if (_channelTitle.text.trim().isEmpty || (_editingId == null && _code.text.trim().length < 2)) return;
    setState(() { _busy = true; _error = null; });
    try {
      await widget.auth.saveRadioChannel(
        id: _editingId,
        code: _code.text.trim().toLowerCase(),
        title: _channelTitle.text.trim(),
        description: _channelDescription.text.trim(),
        streamUrl: _channelUrl.text,
        isActive: _channelActive,
        sortOrder: 10,
      );
      _resetChannel();
      await _refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('تم حفظ القناة الإذاعية.')));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
                    FilledButton.icon(
                      onPressed: _busy ? null : _saveRoom,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('حفظ إعدادات الغرفة'),
                    ),
                  ]),
                )),
                const SizedBox(height: 22),
                _sectionTitle('قنوات الراديو', 'أضف قنوات بث خارجية أو حدّث روابطها'),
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
                      trailing: IconButton(onPressed: _busy ? null : () => _editChannel(channel), icon: const Icon(Icons.edit_outlined)),
                    ),
                  )),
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
