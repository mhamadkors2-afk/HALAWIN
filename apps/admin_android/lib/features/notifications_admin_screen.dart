import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class NotificationsAdminScreen extends StatefulWidget {
  const NotificationsAdminScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<NotificationsAdminScreen> createState() => _NotificationsAdminScreenState();
}

class _NotificationsAdminScreenState extends State<NotificationsAdminScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  final _publicId = TextEditingController();
  String _audience = 'all';
  bool _sending = false;
  int? _lastSentCount;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    _publicId.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_title.text.trim().isEmpty || _body.text.trim().isEmpty) {
      setState(() => _error = 'أدخل عنوان الإشعار ونصه أولاً.');
      return;
    }
    if (_audience == 'user' && _publicId.text.trim().isEmpty) {
      setState(() => _error = 'أدخل المعرّف العام للمستخدم المستهدف.');
      return;
    }
    if (_audience == 'all') {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تأكيد الإرسال العام'),
          content: const Text('سيصل هذا الإشعار إلى جميع حسابات المستخدمين. هل تريد المتابعة؟'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('إلغاء')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('إرسال للجميع')),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    setState(() { _sending = true; _error = null; _lastSentCount = null; });
    try {
      final result = await widget.auth.sendNotification(
        title: _title.text.trim(),
        body: _body.text.trim(),
        audience: _audience,
        publicId: _audience == 'user' ? _publicId.text.trim() : null,
      );
      if (!mounted) return;
      setState(() => _lastSentCount = int.tryParse(result['sentCount']?.toString() ?? '0') ?? 0);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('تم إرسال الإشعار إلى $_lastSentCount مستخدم.'),
      ));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('الإشعارات العائمة')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFF2D2457), Color(0xFF17152F)]),
              borderRadius: BorderRadius.circular(20),
              boxShadow: [BoxShadow(color: const Color(0xFF7548E8).withValues(alpha: .18), blurRadius: 18, offset: const Offset(0, 7))],
            ),
            child: Row(children: [
              const Icon(Icons.notifications_active_rounded, color: Color(0xFFFFB547), size: 28),
              const SizedBox(width: 12),
              const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('إشعار عائم للمستخدمين', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                SizedBox(height: 4),
                Text('يظهر داخل التطبيق ويُحفظ في صندوق الإشعارات.', style: TextStyle(color: Colors.white70, fontSize: 12)),
              ])),
            ]),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            value: _audience,
            decoration: const InputDecoration(labelText: 'المستهدفون'),
            items: const [
              DropdownMenuItem(value: 'all', child: Text('جميع المستخدمين')),
              DropdownMenuItem(value: 'user', child: Text('مستخدم محدد')),
            ],
            onChanged: _sending ? null : (value) => setState(() => _audience = value ?? 'all'),
          ),
          if (_audience == 'user') ...[
            const SizedBox(height: 12),
            TextField(controller: _publicId, decoration: const InputDecoration(labelText: 'المعرّف العام للمستخدم')),
          ],
          const SizedBox(height: 12),
          TextField(controller: _title, maxLength: 160, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'عنوان الإشعار')),
          TextField(controller: _body, minLines: 3, maxLines: 6, maxLength: 1000, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'نص الإشعار')),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF7548E8).withValues(alpha: .25)),
              boxShadow: [BoxShadow(color: const Color(0xFF7548E8).withValues(alpha: .07), blurRadius: 12, offset: const Offset(0, 4))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('معاينة الإشعار', style: TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              Text(_title.text.isEmpty ? 'عنوان الإشعار' : _title.text, style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text(_body.text.isEmpty ? 'سيظهر نص الإشعار هنا.' : _body.text, maxLines: 3, overflow: TextOverflow.ellipsis),
            ]),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
          if (_lastSentCount != null) ...[
            const SizedBox(height: 12),
            Text('آخر إرسال: $_lastSentCount مستلماً', style: const TextStyle(color: Colors.green, fontWeight: FontWeight.w800)),
          ],
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: _sending ? null : _send,
            icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.send_rounded),
            label: Text(_sending ? 'جارٍ الإرسال...' : _audience == 'all' ? 'إرسال للجميع' : 'إرسال للمستخدم'),
          ),
        ],
      ),
    );
  }
}
