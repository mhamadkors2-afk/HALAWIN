import 'package:flutter/material.dart';
import '../core/admin_auth_service.dart';

class ContentAdminScreen extends StatefulWidget {
  const ContentAdminScreen({super.key, required this.auth});
  final AdminAuthService auth;

  @override
  State<ContentAdminScreen> createState() => _ContentAdminScreenState();
}

class _ContentAdminScreenState extends State<ContentAdminScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this);
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _contests = [];
  List<Map<String, dynamic>> _quizzes = [];
  List<Map<String, dynamic>> _tasks = [];
  List<Map<String, dynamic>> _gifts = [];

  final _contestTitle = TextEditingController();
  final _contestDescription = TextEditingController();
  String _contestStatus = 'draft';

  final _quizTitle = TextEditingController();
  final _quizDescription = TextEditingController();
  final _quizPoints = TextEditingController(text: '10');
  final _questionText = TextEditingController();
  final _optionsText = TextEditingController();
  final _correctIndex = TextEditingController(text: '0');
  final List<Map<String, dynamic>> _questions = [];
  String _quizStatus = 'draft';

  final _taskCode = TextEditingController();
  final _taskTitle = TextEditingController();
  final _taskDescription = TextEditingController();
  final _taskTarget = TextEditingController(text: '1');
  final _taskReward = TextEditingController(text: '10');
  String _taskType = 'profile_complete';
  bool _taskActive = false;

  final _giftCode = TextEditingController();
  final _giftTitle = TextEditingController();
  final _giftIcon = TextEditingController(text: 'gift_star');
  final _giftCost = TextEditingController(text: '10');
  bool _giftActive = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final controller in [
      _contestTitle,_contestDescription,_quizTitle,_quizDescription,_quizPoints,
      _questionText,_optionsText,_correctIndex,_taskCode,_taskTitle,_taskDescription,
      _taskTarget,_taskReward,_giftCode,_giftTitle,_giftIcon,_giftCost,
    ]) { controller.dispose(); }
    super.dispose();
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.auth.getAdminActivities();
      if (mounted) setState(() {
        _contests = _rows(data['contests']);
        _quizzes = _rows(data['quizzes']);
        _tasks = _rows(data['tasks']);
        _gifts = _rows(data['gifts']);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action, String success) async {
    setState(() { _busy = true; _error = null; });
    try {
      await action();
      await _refresh();
      if (mounted) _message(success);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  Future<void> _createContest() async {
    if (_contestTitle.text.trim().isEmpty) return;
    await _run(() => widget.auth.createContest(
      title: _contestTitle.text.trim(),
      description: _contestDescription.text.trim(),
      status: _contestStatus,
    ), 'تم إنشاء المسابقة.');
    _contestTitle.clear();
    _contestDescription.clear();
  }

  void _addQuestion() {
    final text = _questionText.text.trim();
    final options = _optionsText.text.split('\n').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
    final correct = int.tryParse(_correctIndex.text);
    if (text.isEmpty || options.length < 2 || options.length > 6 || correct == null || correct < 0 || correct >= options.length) {
      setState(() => _error = 'أدخل السؤال وخيارين على الأقل، وحدد رقم الإجابة الصحيحة بدءاً من صفر.');
      return;
    }
    setState(() {
      _questions.add({'questionText': text, 'options': options, 'correctOptionIndex': correct});
      _questionText.clear();
      _optionsText.clear();
      _correctIndex.text = '0';
      _error = null;
    });
  }

  Future<void> _createQuiz() async {
    if (_quizTitle.text.trim().isEmpty || _questions.isEmpty) {
      setState(() => _error = 'أدخل عنوان الاختبار وأضف سؤالاً واحداً على الأقل.');
      return;
    }
    await _run(() => widget.auth.createQuiz(
      title: _quizTitle.text.trim(),
      description: _quizDescription.text.trim(),
      pointsReward: int.tryParse(_quizPoints.text) ?? 0,
      questions: List<Map<String, dynamic>>.from(_questions),
      status: _quizStatus,
    ), 'تم إنشاء الاختبار وأسئلته.');
    _quizTitle.clear();
    _quizDescription.clear();
    _questions.clear();
  }

  Future<void> _createTask() async {
    if (_taskCode.text.trim().isEmpty || _taskTitle.text.trim().isEmpty) return;
    await _run(() => widget.auth.createTask(
      code: _taskCode.text.trim().toLowerCase(),
      title: _taskTitle.text.trim(),
      description: _taskDescription.text.trim(),
      taskType: _taskType,
      targetValue: int.tryParse(_taskTarget.text) ?? 1,
      rewardPoints: int.tryParse(_taskReward.text) ?? 0,
      isActive: _taskActive,
    ), 'تم إنشاء المهمة.');
    _taskCode.clear();
    _taskTitle.clear();
    _taskDescription.clear();
  }

  Future<void> _createGift() async {
    if (_giftCode.text.trim().isEmpty || _giftTitle.text.trim().isEmpty) return;
    await _run(() => widget.auth.createGift(
      code: _giftCode.text.trim().toLowerCase(),
      title: _giftTitle.text.trim(),
      iconKey: _giftIcon.text.trim(),
      tokenCost: int.tryParse(_giftCost.text) ?? 0,
      isActive: _giftActive,
    ), 'تم إنشاء الهدية.');
    _giftCode.clear();
    _giftTitle.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('استوديو المحتوى والفعاليات'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
        bottom: TabBar(controller: _tabs, isScrollable: true, tabs: const [
          Tab(text: 'المسابقات'),
          Tab(text: 'الاختبارات'),
          Tab(text: 'المهام'),
          Tab(text: 'الهدايا'),
        ]),
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
        if (_error != null) Material(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!))),
        Expanded(child: TabBarView(controller: _tabs, children: [
          _contestsTab(),_quizzesTab(),_tasksTab(),_giftsTab(),
        ])),
      ]),
    );
  }

  Widget _contestsTab() => ListView(padding: const EdgeInsets.all(14), children: [
    _formCard('إنشاء مسابقة', [
      _field(_contestTitle, 'عنوان المسابقة'),
      _field(_contestDescription, 'الوصف', maxLines: 2),
      DropdownButtonFormField<String>(
        initialValue: _contestStatus,
        decoration: const InputDecoration(labelText: 'الحالة'),
        items: const [
          DropdownMenuItem(value: 'draft', child: Text('مسودة')),
          DropdownMenuItem(value: 'scheduled', child: Text('مجدولة')),
          DropdownMenuItem(value: 'active', child: Text('نشطة')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _contestStatus = v ?? 'draft'),
      ),
      FilledButton(onPressed: _busy ? null : _createContest, child: const Text('إنشاء المسابقة')),
    ]),
    _listTitle('المسابقات المسجلة', _contests.length),
    ..._contests.map((item) => Card(child: ListTile(
      title: Text(item['title']?.toString() ?? ''),
      subtitle: Text(item['status']?.toString() ?? ''),
      trailing: PopupMenuButton<String>(
        onSelected: (status) => _run(() => widget.auth.updateContestStatus(id: item['id'].toString(), status: status), 'تم تحديث حالة المسابقة.'),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'active', child: Text('تفعيل')),
          PopupMenuItem(value: 'closed', child: Text('إغلاق')),
          PopupMenuItem(value: 'archived', child: Text('أرشفة')),
        ],
      ),
    ))),
  ]);

  Widget _quizzesTab() => ListView(padding: const EdgeInsets.all(14), children: [
    _formCard('إنشاء اختبار', [
      _field(_quizTitle, 'عنوان الاختبار'),
      _field(_quizDescription, 'الوصف', maxLines: 2),
      _field(_quizPoints, 'مكافأة النقاط عند الإجابة الصحيحة'),
      DropdownButtonFormField<String>(
        initialValue: _quizStatus,
        decoration: const InputDecoration(labelText: 'الحالة'),
        items: const [
          DropdownMenuItem(value: 'draft', child: Text('مسودة')),
          DropdownMenuItem(value: 'scheduled', child: Text('مجدول')),
          DropdownMenuItem(value: 'active', child: Text('نشط')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _quizStatus = v ?? 'draft'),
      ),
      const Divider(height: 22),
      const Text('إضافة سؤال', style: TextStyle(fontWeight: FontWeight.w900)),
      _field(_questionText, 'نص السؤال', maxLines: 2),
      _field(_optionsText, 'الخيارات — كل خيار في سطر', maxLines: 4),
      _field(_correctIndex, 'رقم الإجابة الصحيحة (يبدأ من 0)'),
      OutlinedButton.icon(onPressed: _busy ? null : _addQuestion, icon: const Icon(Icons.add), label: Text('إضافة السؤال (${_questions.length})')),
      ..._questions.asMap().entries.map((entry) => ListTile(
        dense: true,
        title: Text('سؤال ${entry.key + 1}: ${entry.value['questionText']}'),
        subtitle: Text('الخيارات: ${(entry.value['options'] as List).length} • الصحيحة: ${entry.value['correctOptionIndex']}'),
        trailing: IconButton(onPressed: _busy ? null : () => setState(() => _questions.removeAt(entry.key)), icon: const Icon(Icons.delete_outline)),
      )),
      FilledButton(onPressed: _busy ? null : _createQuiz, child: const Text('إنشاء الاختبار كاملاً')),
    ]),
    _listTitle('الاختبارات', _quizzes.length),
    ..._quizzes.map((item) => Card(child: ListTile(
      title: Text(item['title']?.toString() ?? ''),
      subtitle: Text('${item['question_count'] ?? 0} أسئلة • ${item['status']}'),
      trailing: PopupMenuButton<String>(
        onSelected: (status) => _run(() => widget.auth.updateQuizStatus(id: item['id'].toString(), status: status), 'تم تحديث حالة الاختبار.'),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'active', child: Text('تفعيل')),
          PopupMenuItem(value: 'closed', child: Text('إغلاق')),
          PopupMenuItem(value: 'archived', child: Text('أرشفة')),
        ],
      ),
    ))),
  ]);

  Widget _tasksTab() => ListView(padding: const EdgeInsets.all(14), children: [
    _formCard('إنشاء مهمة مكافآت', [
      _field(_taskCode, 'رمز المهمة'),
      _field(_taskTitle, 'عنوان المهمة'),
      _field(_taskDescription, 'الوصف', maxLines: 2),
      DropdownButtonFormField<String>(
        initialValue: _taskType,
        decoration: const InputDecoration(labelText: 'نوع الإنجاز'),
        items: const [
          DropdownMenuItem(value: 'profile_complete', child: Text('إكمال الملف الشخصي')),
          DropdownMenuItem(value: 'qualified_referrals', child: Text('إحالات مؤهلة')),
          DropdownMenuItem(value: 'quiz_completed', child: Text('إكمال اختبارات')),
          DropdownMenuItem(value: 'contest_entries', child: Text('مشاركات مسابقات')),
          DropdownMenuItem(value: 'market_delivered', child: Text('طلبات متجر مستلمة')),
        ],
        onChanged: _busy ? null : (v) => setState(() => _taskType = v ?? 'profile_complete'),
      ),
      _field(_taskTarget, 'الهدف المطلوب'),
      _field(_taskReward, 'نقاط المكافأة'),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: _taskActive, onChanged: _busy ? null : (v) => setState(() => _taskActive = v), title: const Text('تفعيل المهمة')),
      FilledButton(onPressed: _busy ? null : _createTask, child: const Text('إنشاء المهمة')),
    ]),
    _listTitle('المهام', _tasks.length),
    ..._tasks.map((item) => Card(child: SwitchListTile(
      value: item['is_active'] == true,
      onChanged: _busy ? null : (v) => _run(() => widget.auth.updateTaskActive(id: item['id'].toString(), isActive: v), 'تم تحديث المهمة.'),
      title: Text(item['title']?.toString() ?? ''),
      subtitle: Text('${item['task_type']} • ${item['reward_points']} نقطة'),
    ))),
  ]);

  Widget _giftsTab() => ListView(padding: const EdgeInsets.all(14), children: [
    _formCard('إضافة هدية', [
      _field(_giftCode, 'رمز الهدية'),
      _field(_giftTitle, 'اسم الهدية'),
      _field(_giftIcon, 'رمز الأيقونة'),
      _field(_giftCost, 'التكلفة بالتوكنز'),
      SwitchListTile(contentPadding: EdgeInsets.zero, value: _giftActive, onChanged: _busy ? null : (v) => setState(() => _giftActive = v), title: const Text('إتاحة الهدية في الغرفة')),
      FilledButton(onPressed: _busy ? null : _createGift, child: const Text('إنشاء الهدية')),
    ]),
    _listTitle('الهدايا', _gifts.length),
    ..._gifts.map((item) => Card(child: ListTile(
      leading: const Icon(Icons.card_giftcard_rounded),
      title: Text(item['title']?.toString() ?? ''),
      subtitle: Text('${item['token_cost']} توكنز • ${item['is_active'] == true ? 'مفعلة' : 'متوقفة'}'),
    ))),
  ]);

  Widget _field(TextEditingController controller, String label, {int maxLines = 1}) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: TextField(controller: controller, maxLines: maxLines, decoration: InputDecoration(labelText: label)),
  );

  Widget _formCard(String title, List<Widget> children) => Card(
    child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(title, style: const TextStyle(fontWeight: FontWeight.w900)),
      const SizedBox(height: 10),
      ...children,
    ])),
  );

  Widget _listTitle(String title, int count) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Text('$title • $count', style: Theme.of(context).textTheme.titleMedium),
  );
}
