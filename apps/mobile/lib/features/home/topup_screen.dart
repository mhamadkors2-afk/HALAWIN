import 'dart:math';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/auth/supabase_auth_service.dart';

class TopupScreen extends StatefulWidget {
  const TopupScreen({super.key, required this.authService, required this.onCompleted});
  final SupabaseAuthService authService;
  final VoidCallback onCompleted;
  @override
  State<TopupScreen> createState() => _TopupScreenState();
}

class _TopupScreenState extends State<TopupScreen> {
  final _value = TextEditingController();
  final _reference = TextEditingController();
  final _note = TextEditingController();
  final _convertValue = TextEditingController();
  bool _tokensMode = true;
  bool _loading = true;
  bool _busy = false;
  String? _error;
  Map<String,dynamic>? _settings;
  List<Map<String,dynamic>> _orders = [];
  int _walletBalance = 0;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() {
    _value.dispose(); _reference.dispose(); _note.dispose(); _convertValue.dispose();
    super.dispose();
  }

  int? get _price => int.tryParse(_settings?['price_syp_per_token']?.toString() ?? '');
  int? get _input => int.tryParse(_value.text.trim());
  int? get _tokens {
    final value = _input, price = _price;
    if (value == null || value <= 0 || price == null || price <= 0) return null;
    return _tokensMode ? value : value ~/ price;
  }
  int? get _amount {
    final value = _input, price = _price;
    if (value == null || value <= 0 || price == null || price <= 0) return null;
    return _tokensMode ? value * price : value;
  }
  int? get _convertInput => int.tryParse(_convertValue.text.trim());
  int get _convertTokens {
    final amount = _convertInput ?? 0, price = _price ?? 0;
    return price <= 0 ? 0 : amount ~/ price;
  }
  int get _convertDebit => _convertTokens * (_price ?? 0);

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final values = await Future.wait([
        widget.authService.getTopupSettings(),
        widget.authService.getTopupOrders(),
        widget.authService.getEconomyBalances(),
      ]);
      final data = values[0] as Map<String,dynamic>;
      final economy = values[2] as Map<String,dynamic>;
      var wallet = 0;
      final rows = economy['balances'];
      if (rows is List) {
        for (final row in rows.whereType<Map>()) {
          if (row['unit_code'] == 'WALLET') wallet = int.tryParse(row['balance']?.toString() ?? '') ?? 0;
        }
      }
      if (mounted) {
        setState(() {
          _settings = data['settings'] is Map ? Map<String,dynamic>.from(data['settings'] as Map) : null;
          _orders = values[1] as List<Map<String,dynamic>>;
          _walletBalance = wallet;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) { setState(() { _loading = false; _error = 'تعذر تحميل بيانات الشحن والمحفظة. حاول مجدداً.'; }); }
    }
  }

  Future<void> _openPaymentLink() async {
    final raw = _settings?['sham_cash_payment_url']?.toString() ?? '';
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _submit() async {
    final input = _input, amount = _amount;
    if (input == null || input <= 0 || amount == null || amount <= 0 ||
        (_tokensMode && (_tokens == null || _tokens! <= 0))) {
      setState(() => _error = 'أدخل كمية أو مبلغاً صحيحاً.');
      return;
    }
    if (_reference.text.trim().length < 4) {
      setState(() => _error = 'أدخل رقم عملية التحويل الظاهر في شام كاش.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      await widget.authService.createTopup(
        mode: _tokensMode ? 'tokens' : 'amount',
        value: input.toString(),
        transferReference: _reference.text.trim(),
        note: _note.text,
      );
      if (!mounted) return;
      _value.clear(); _reference.clear(); _note.clear();
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_tokensMode
          ? 'تم إرسال طلب شراء التوكنز. ستضاف بعد موافقة المدير.'
          : 'تم إرسال طلب شحن المحفظة. سيضاف الرصيد بعد موافقة المدير.'),
      ));
      widget.onCompleted();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر إرسال الطلب. ربما رقم التحويل مستخدم مسبقاً أو إعدادات الشحن غير متاحة.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _convertWallet() async {
    final requested = _convertInput;
    if (requested == null || requested <= 0 || _convertTokens <= 0) {
      setState(() => _error = 'أدخل مبلغاً يكفي لشراء توكن واحد على الأقل.');
      return;
    }
    if (_convertDebit > _walletBalance) {
      setState(() => _error = 'رصيد المحفظة غير كافٍ لهذه العملية.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      final key = '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
      final result = await widget.authService.convertWalletToTokens(
        amountSyp: requested.toString(),
        idempotencyKey: key,
      );
      if (!mounted) return;
      _convertValue.clear();
      await _load();
      if (!mounted) return;
      final conversion = result['conversion'];
      final credited = conversion is Map ? conversion['tokens_credited'] : null;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم تحويل الرصيد وإضافة $credited توكنز.')),
      );
      widget.onCompleted();
    } catch (_) {
      if (mounted) setState(() => _error = 'تعذر تحويل رصيد المحفظة. تحقق من الرصيد وسعر التوكن.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _settings?['enabled'] == true && _price != null;
    return Scaffold(
      appBar: AppBar(title: const Text('المحفظة وشحن التوكنز')),
      body: _loading ? const Center(child: CircularProgressIndicator()) : RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(18), children: [
          Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Row(children: [Icon(Icons.account_balance_wallet_outlined,color:Color(0xFF7548E8)),
                SizedBox(width:8),Text('رصيد محفظتك',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900))]),
              const SizedBox(height:8),
              Text('$_walletBalance ل.س',style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900,color:Color(0xFF7548E8))),
              const Text('رصيد داخلي غير قابل للسحب، ويمكن استخدامه حصراً لشراء توكنز المنصة.',
                style:TextStyle(fontSize:12,height:1.6)),
              if (enabled) ...[
                const Divider(height:24),
                const Text('تحويل رصيد المحفظة إلى توكنز',style:TextStyle(fontWeight:FontWeight.w800)),
                const SizedBox(height:8),
                Text('سعر التوكن الواحد: $_price ل.س'),
                const SizedBox(height:10),
                TextField(controller:_convertValue,keyboardType:TextInputType.number,
                  decoration:const InputDecoration(labelText:'المبلغ الذي تريد تحويله من المحفظة',border:OutlineInputBorder()),
                  onChanged:(_) => setState((){})),
                const SizedBox(height:10),
                Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(
                  color:Theme.of(context).colorScheme.primaryContainer.withValues(alpha:.35),
                  borderRadius:BorderRadius.circular(12)),
                  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text('التوكنز التي ستحصل عليها: $_convertTokens'),
                    Text('المبلغ الذي سيُخصم: $_convertDebit ل.س'),
                    Text('المتبقي في المحفظة بعد التحويل: ${_walletBalance-_convertDebit} ل.س'),
                  ])),
                const SizedBox(height:12),
                FilledButton.tonal(onPressed:_busy?null:_convertWallet,
                  child:Text(_busy?'جارٍ التنفيذ...':'تحويل الرصيد إلى توكنز')),
              ],
            ],
          ))),
          const SizedBox(height:16),
          Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Row(children:[Icon(Icons.token,color:Color(0xFF7548E8)),SizedBox(width:8),
                Text('شحن رصيدك عبر شام كاش',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900))]),
              const SizedBox(height:8),
              if (!enabled) const Text('الشحن غير متاح حالياً. لم تعتمد الإدارة سعر التوكن أو لم تفعّل استقبال الطلبات.'),
              if (enabled) ...[
                Text('سعر التوكن الواحد: $_price ل.س',style:const TextStyle(fontWeight:FontWeight.w700)),
                const SizedBox(height:14),
                SegmentedButton<bool>(
                  segments:const [
                    ButtonSegment(value:true,label:Text('شراء توكنز مباشرة')),
                    ButtonSegment(value:false,label:Text('شحن المحفظة')),
                  ],
                  selected:{_tokensMode},
                  onSelectionChanged:(v)=>setState((){_tokensMode=v.first;_value.clear();}),
                ),
                const SizedBox(height:14),
                TextField(controller:_value,keyboardType:TextInputType.number,
                  decoration:InputDecoration(
                    labelText:_tokensMode?'كمية التوكنز المطلوبة':'مبلغ الشحن بالليرة السورية',
                    border:const OutlineInputBorder()),
                  onChanged:(_) => setState((){})),
                const SizedBox(height:12),
                Container(padding:const EdgeInsets.all(13),decoration:BoxDecoration(
                  color:Theme.of(context).colorScheme.primaryContainer.withValues(alpha:.35),
                  borderRadius:BorderRadius.circular(13)),
                  child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text('المبلغ المطلوب تحويله: ${_amount?.toString() ?? '—'} ل.س'),
                    const SizedBox(height:4),
                    Text(_tokensMode
                      ? 'التوكنز التي ستضاف بعد القبول: ${_tokens?.toString() ?? '—'}'
                      : 'رصيد المحفظة الذي سيضاف بعد القبول: ${_amount?.toString() ?? '—'} ل.س'),
                  ])),
                const SizedBox(height:16),
                const Text('حوّل المبلغ إلى شام كاش ثم أرسل رقم العملية للتحقق.',style:TextStyle(fontWeight:FontWeight.w700)),
                const SizedBox(height:8),
                if((_settings?['sham_cash_instructions']?.toString() ?? '').isNotEmpty)
                  Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(
                    border:Border.all(color:Theme.of(context).dividerColor),borderRadius:BorderRadius.circular(12)),
                    child:Text(_settings!['sham_cash_instructions'].toString(),style:const TextStyle(height:1.7))),
                if((_settings?['sham_cash_payment_url']?.toString() ?? '').isNotEmpty)
                  Padding(padding:const EdgeInsets.only(top:10),child:OutlinedButton.icon(
                    onPressed:_openPaymentLink,icon:const Icon(Icons.open_in_new),label:const Text('فتح رابط شام كاش'))),
                const SizedBox(height:14),
                TextField(controller:_reference,decoration:const InputDecoration(
                  labelText:'رقم عملية التحويل',border:OutlineInputBorder()),textDirection:TextDirection.ltr),
                const SizedBox(height:10),
                TextField(controller:_note,maxLines:2,decoration:const InputDecoration(
                  labelText:'ملاحظة (اختياري)',border:OutlineInputBorder())),
                if(_error!=null)Padding(padding:const EdgeInsets.only(top:10),
                  child:Text(_error!,style:TextStyle(color:Colors.red.shade700))),
                const SizedBox(height:14),
                FilledButton(onPressed:_busy?null:_submit,
                  child:Text(_busy?'جارٍ إرسال الطلب...':'إرسال طلب الشحن')),
                const SizedBox(height:8),
                const Text('لا يُضاف الرصيد أو التوكنز بمجرد إرسال الطلب. تتم الإضافة فقط بعد تحقق الإدارة من وصول التحويل وقبول الطلب.',
                  style:TextStyle(fontSize:11,height:1.6)),
              ],
            ],
          ))),
          const SizedBox(height:18),
          const Text('سجل طلبات الشحن',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
          const SizedBox(height:8),
          if(_orders.isEmpty) const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('لا توجد طلبات شحن بعد.'))),
          ..._orders.map((order){
            final status=order['status']?.toString()??'pending';
            final label=status=='approved'?'مقبول':status=='rejected'?'مرفوض':status=='cancelled'?'ملغى':'قيد المراجعة';
            final wallet=order['credit_unit_code']=='WALLET';
            final credited=wallet ? '${order['wallet_amount_syp']} ل.س رصيد محفظة' : '${order['tokens_to_credit']} توكنز';
            return Card(child:ListTile(
              leading:Icon(status=='approved'?Icons.check_circle:status=='rejected'?Icons.cancel_outlined:Icons.hourglass_top,
                color:status=='approved'?Colors.green:status=='rejected'?Colors.red:Colors.orange),
              title:Text('$credited • ${order['payable_amount_syp']} ل.س'),
              subtitle:Text('رقم العملية: ${order['transfer_reference']}\n$label${order['admin_note']==null?'':' • ${order['admin_note']}'}'),
              isThreeLine:true,
            ));
          }),
        ]),
      ),
    );
  }
}
