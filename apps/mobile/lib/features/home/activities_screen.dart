import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';

class ActivitiesScreen extends StatefulWidget {
  const ActivitiesScreen({super.key, required this.auth, this.onBalancesChanged});
  final SupabaseAuthService auth;
  final Future<void> Function()? onBalancesChanged;

  @override
  State<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends State<ActivitiesScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  bool _loading = true;
  bool _busy = false;
  String? _error;
  List<Map<String, dynamic>> _contests = [];
  List<Map<String, dynamic>> _quizzes = [];
  List<Map<String, dynamic>> _tasks = [];
  List<Map<String, dynamic>> _entries = [];
  List<Map<String, dynamic>> _attempts = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() { _loading = true; _error = null; });
    try {
      final data = await widget.auth.getActivities();
      if (!mounted) return;
      setState(() {
        _contests = _rows(data['contests']);
        _quizzes = _rows(data['quizzes']);
        _tasks = _rows(data['tasks']);
        _entries = _rows(data['contestEntries']);
        _attempts = _rows(data['quizAttempts']);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> _rows(dynamic value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : <Map<String, dynamic>>[];

  Future<void> _enter(Map<String, dynamic> contest) async {
    setState(() => _busy = true);
    try {
      await widget.auth.enterContest(contest['id'].toString());
      await _refresh();
      if (mounted) _message('تم تسجيل مشاركتك في المسابقة.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _playQuiz(Map<String, dynamic> quiz) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => QuizPlayScreen(auth: widget.auth, campaignId: quiz['id'].toString()),
    ));
    await _refresh();
    await widget.onBalancesChanged?.call();
  }

  Future<void> _claim(Map<String, dynamic> task) async {
    setState(() => _busy = true);
    try {
      final result = await widget.auth.claimTask(task['id'].toString());
      await _refresh();
      await widget.onBalancesChanged?.call();
      if (mounted) _message('تم استلام ${result['rewardPoints'] ?? '0'} نقطة مكافأة.');
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String value) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(value)));

  String _date(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (date == null) return 'مفتوحة';
    return '${date.day}/${date.month}/${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('المسابقات والأنشطة'),
        actions: [IconButton(onPressed: _loading || _busy ? null : _refresh, icon: const Icon(Icons.refresh_rounded))],
        bottom: TabBar(controller: _tabs, isScrollable: true, tabs: const [
          Tab(text: 'المسابقات'),
          Tab(text: 'الاختبارات'),
          Tab(text: 'المهام'),
        ]),
      ),
      body: _loading ? const Center(child: CircularProgressIndicator()) : Column(children: [
        if (_error != null) Material(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(10), child: Text(_error!))),
        Expanded(child: TabBarView(controller: _tabs, children: [_contestsTab(), _quizzesTab(), _tasksTab()])),
      ]),
    );
  }

  Widget _contestsTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: _contests.isEmpty
      ? ListView(children: const [SizedBox(height: 130), Center(child: Text('لا توجد مسابقات مفتوحة حالياً.'))])
      : ListView(padding: const EdgeInsets.all(14), children: _contests.map((contest) {
          final joined = _entries.any((e) => e['contest_id'] == contest['id']);
          return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(contest['title']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
            if ((contest['description']?.toString() ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(contest['description'].toString())),
            const SizedBox(height: 8),
            Text('تبدأ: ${_date(contest['starts_at'])} • تنتهي: ${_date(contest['ends_at'])}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy || joined ? null : () => _enter(contest),
              child: Text(joined ? 'أنت مشارك بالفعل' : 'اشترك في المسابقة'),
            ),
          ])));
        }).toList(),
      ),
  );

  Widget _quizzesTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: _quizzes.isEmpty
      ? ListView(children: const [SizedBox(height: 130), Center(child: Text('لا توجد اختبارات متاحة حالياً.'))])
      : ListView(padding: const EdgeInsets.all(14), children: _quizzes.map((quiz) {
          final attempted = quiz['attempted'] == true || _attempts.any((a) => a['campaign_id'] == quiz['id']);
          return Card(child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.quiz_outlined)),
            title: Text(quiz['title']?.toString() ?? ''),
            subtitle: Text('${quiz['question_count'] ?? 0} أسئلة • حتى ${quiz['points_reward'] ?? 0} نقطة'),
            trailing: FilledButton(
              onPressed: _busy || attempted ? null : () => _playQuiz(quiz),
              child: Text(attempted ? 'مكتمل' : 'ابدأ'),
            ),
          ));
        }).toList(),
      ),
  );

  Widget _tasksTab() => RefreshIndicator(
    onRefresh: _refresh,
    child: _tasks.isEmpty
      ? ListView(children: const [SizedBox(height: 130), Center(child: Text('لا توجد مهام متاحة حالياً.'))])
      : ListView(padding: const EdgeInsets.all(14), children: _tasks.map((task) {
          final claimed = task['claimed'] == true;
          final progress = task['progress']?.toString() ?? '0';
          final target = task['target_value']?.toString() ?? '1';
          final canClaim = (int.tryParse(progress) ?? 0) >= (int.tryParse(target) ?? 1);
          return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(task['title']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w900)),
            if ((task['description']?.toString() ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 5), child: Text(task['description'].toString())),
            const SizedBox(height: 8),
            Text('التقدم: $progress / $target • المكافأة: ${task['reward_points'] ?? 0} نقطة'),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _busy || claimed || !canClaim ? null : () => _claim(task),
              child: Text(claimed ? 'تم استلام المكافأة' : canClaim ? 'استلام المكافأة' : 'أكمل المهمة أولاً'),
            ),
          ])));
        }).toList(),
      ),
  );
}

class QuizPlayScreen extends StatefulWidget {
  const QuizPlayScreen({super.key, required this.auth, required this.campaignId});
  final SupabaseAuthService auth;
  final String campaignId;

  @override
  State<QuizPlayScreen> createState() => _QuizPlayScreenState();
}

class _QuizPlayScreenState extends State<QuizPlayScreen> {
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String, dynamic> _campaign = {};
  List<Map<String, dynamic>> _questions = [];
  final Map<String, int> _answers = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final data = await widget.auth.getQuiz(widget.campaignId);
      if (!mounted) return;
      setState(() {
        _campaign = data['campaign'] is Map ? Map<String, dynamic>.from(data['campaign'] as Map) : {};
        _questions = data['questions'] is List ? (data['questions'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : [];
        if (data['alreadyAttempted'] == true) _error = 'لقد شاركت في هذا الاختبار مسبقاً.';
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _submit() async {
    if (_answers.length != _questions.length) {
      setState(() => _error = 'أجب عن جميع الأسئلة قبل الإرسال.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final result = await widget.auth.submitQuiz(
        id: widget.campaignId,
        answers: _answers.entries.map((e) => {'questionId': e.key, 'optionIndex': e.value}).toList(),
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('نتيجة الاختبار'),
          content: Text('نتيجتك: ${result['score']} من ${result['totalQuestions']}\nالنقاط المكتسبة: ${result['pointsAwarded']}'),
          actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('موافق'))],
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_campaign['title']?.toString() ?? 'الاختبار')),
      body: _loading ? const Center(child: CircularProgressIndicator()) : ListView(
        padding: const EdgeInsets.all(14),
        children: [
          if (_error != null) Card(color: Theme.of(context).colorScheme.errorContainer, child: Padding(padding: const EdgeInsets.all(12), child: Text(_error!))),
          if (_questions.isEmpty) const Text('لا توجد أسئلة متاحة أو سبق لك إكمال هذا الاختبار.'),
          ..._questions.map((question) {
            final options = question['options'] is List ? question['options'] as List : const [];
            final id = question['id'].toString();
            return Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(question['question_text']?.toString() ?? '', style: const TextStyle(fontWeight: FontWeight.w900)),
              const SizedBox(height: 8),
              ...List.generate(options.length, (index) => RadioListTile<int>(
                contentPadding: EdgeInsets.zero,
                value: index,
                groupValue: _answers[id],
                onChanged: _busy ? null : (value) => setState(() { if (value != null) _answers[id] = value; }),
                title: Text(options[index].toString()),
              )),
            ])));
          }),
          if (_questions.isNotEmpty) FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'جارٍ التصحيح...' : 'إرسال الإجابات')),
        ],
      ),
    );
  }
}
