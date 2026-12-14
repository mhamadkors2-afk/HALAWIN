import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';

class WalletConversionScreen extends StatefulWidget {
  const WalletConversionScreen({super.key,required this.authService,required this.walletBalance,required this.onCompleted});
  final SupabaseAuthService authService;
  final String walletBalance;
  final VoidCallback onCompleted;
  @override
  State<WalletConversionScreen> createState()=>_WalletConversionScreenState();
}

class _WalletConversionScreenState extends State<WalletConversionScreen>{
  final _amount=TextEditingController();
  bool _loading=true,_busy=false;
  String? _error,_message;
  int? _price;
  int get _wallet=>int.tryParse(widget.walletBalance)??0;
  int? get _entered=>int.tryParse(_amount.text.trim());
  int get _tokens=>(_entered??0)~/(_price??1);
  int get _debit=>_tokens*(_price??1);
  int get _remainder=>(_entered??0)-_debit;

  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_amount.dispose();super.dispose();}

  Future<void> _load()async{
    try{
      final data=await widget.authService.getTopupSettings();
      final settings=data['settings'];
      if(mounted)setState(()=>_price=settings is Map?int.tryParse(settings['price_syp_per_token']?.toString()??''):null);
    }catch(_){
      if(mounted)setState(()=>_error='تعذر تحميل سعر التوكن الحالي.');
    }finally{if(mounted)setState(()=>_loading=false);}
  }

  Future<void> _convert()async{
    final amount=_entered;
    if(amount==null||amount<=0||_price==null||_price!<=0||_tokens<=0){
      setState(()=>_error='أدخل مبلغاً يكفي لشراء توكن واحد على الأقل.');return;
    }
    if(amount>_wallet){
      setState(()=>_error='المبلغ المطلوب أكبر من رصيد محفظتك.');return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try{
      final key='wallet-convert-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1<<32)}';
      final result=await widget.authService.convertWalletToTokens(amountSyp:amount.toString(),idempotencyKey:key);
      final conversion=result['conversion'];
      final tokens=conversion is Map?conversion['tokens_credited']?.toString()??'$_tokens':'$_tokens';
      final debited=conversion is Map?conversion['wallet_amount_syp']?.toString()??'$_debit':'$_debit';
      if(!mounted)return;
      setState(()=>_message='تم تحويل $debited ل.س إلى $tokens توكنز. أي مبلغ متبقٍ بقي في المحفظة.');
      widget.onCompleted();
      _amount.clear();
    }catch(_){
      if(mounted)setState(()=>_error='تعذر التحويل. تحقق من رصيد المحفظة وسعر التوكن ثم حاول مجدداً.');
    }finally{if(mounted)setState(()=>_busy=false);}
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('تحويل المحفظة إلى توكنز')),
    body:_loading?const Center(child:CircularProgressIndicator()):ListView(
      padding:const EdgeInsets.all(18),children:[
        Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Icon(Icons.currency_exchange_rounded,size:42,color:Color(0xFF7548E8)),
            const SizedBox(height:8),
            const Text('تحويل داخلي فقط',textAlign:TextAlign.center,style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
            const SizedBox(height:8),
            Text('رصيد محفظتك: ${_wallet.toString()} ل.س',textAlign:TextAlign.center),
            const SizedBox(height:8),
            Text(_price==null?'سعر التوكن غير متاح حالياً.': 'سعر التوكن الواحد: ${_price.toString()} ل.س',
              textAlign:TextAlign.center,style:const TextStyle(fontWeight:FontWeight.w700)),
            const SizedBox(height:18),
            TextField(controller:_amount,keyboardType:TextInputType.number,
              decoration:const InputDecoration(labelText:'المبلغ الذي تريد تحويله من المحفظة',suffixText:'ل.س',border:OutlineInputBorder()),
              onChanged:(_)=>setState(()=>_error=null)),
            const SizedBox(height:12),
            Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(
              color:Theme.of(context).colorScheme.primaryContainer.withValues(alpha:.35),
              borderRadius:BorderRadius.circular(12)),child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text('التوكنز التي ستحصل عليها: ${_entered==null||_price==null?'—':_tokens}'),
                  Text('المبلغ المخصوم من المحفظة: ${_entered==null||_price==null?'—':_debit} ل.س'),
                  Text('المتبقي من المبلغ المدخل: ${_entered==null||_price==null?'—':_remainder} ل.س'),
                ])),
            if(_error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(_error!,style:TextStyle(color:Colors.red.shade700))),
            if(_message!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(_message!,style:TextStyle(color:Colors.green.shade700,height:1.5))),
            const SizedBox(height:14),
            FilledButton(onPressed:_busy||_price==null?null:_convert,
              child:Text(_busy?'جارٍ التحويل...':'تأكيد تحويل المحفظة')),
          ]))),
        const SizedBox(height:10),
        const Text('هذا التحويل لا يرسل أموالاً ولا يتيح السحب. يتم فقط نقل قيمة داخلية من WALLET إلى TOKENS عبر دفتر الحسابات.',
          textAlign:TextAlign.center,style:TextStyle(fontSize:12,height:1.6)),
      ],
    ),
  );
}
