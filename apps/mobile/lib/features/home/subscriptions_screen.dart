import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';

class SubscriptionsScreen extends StatefulWidget {
  const SubscriptionsScreen({super.key,required this.authService,required this.onBalancesChanged});
  final SupabaseAuthService authService;
  final VoidCallback onBalancesChanged;
  @override
  State<SubscriptionsScreen> createState()=>_SubscriptionsScreenState();
}

class _SubscriptionsScreenState extends State<SubscriptionsScreen>{
  bool _loading=true;
  bool _busy=false;
  String? _error,_message;
  List<Map<String,dynamic>> _plans=[];
  Map<String,dynamic>? _current;
  final Map<String,String> _pendingKeys={};

  @override
  void initState(){super.initState();_load();}

  Future<void> _load()async{
    setState(()=>_loading=true);
    try{
      final data=await widget.authService.getSubscriptions();
      final plans=data['plans'];
      final current=data['current'];
      if(mounted)setState((){
        _plans=plans is List?plans.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():[];
        _current=current is Map?Map<String,dynamic>.from(current):null;
        _loading=false;
      });
    }catch(_){
      if(mounted)setState((){
        _loading=false;
        _error='تعذر تحميل باقات الاشتراك.';
      });
    }
  }

  Future<void> _subscribe(Map<String,dynamic> plan)async{
    final code=plan['code']?.toString()??'';
    if(code.isEmpty||_busy)return;
    final price=plan['token_price']?.toString()??'0';
    final confirm=await showDialog<bool>(context:context,builder:(context)=>AlertDialog(
      title:const Text('تأكيد الاشتراك'),
      content:Text('سيتم خصم $price توكنز من رصيدك مقابل اشتراك ${plan['title']} لمدة ${plan['duration_days']} يوماً.'),
      actions:[
        TextButton(onPressed:()=>Navigator.pop(context,false),child:const Text('إلغاء')),
        FilledButton(onPressed:()=>Navigator.pop(context,true),child:const Text('تأكيد')),
      ],
    ));
    if(confirm!=true)return;
    setState((){_busy=true;_error=null;_message=null;});
    try{
      final key=_pendingKeys.putIfAbsent(code,()=> 'sub-${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1<<32)}');
      final result=await widget.authService.subscribeToPlan(planCode:code,idempotencyKey:key);
      _pendingKeys.remove(code);
      if(!mounted)return;
      setState(()=>_message='تم تفعيل اشتراك ${plan['title']}. اللفات الإضافية: ${result['freeSpinsGranted']??plan['free_spins']??0}.');
      widget.onBalancesChanged();
      await _load();
    }catch(_){
      if(mounted)setState(()=>_error='تعذر تفعيل الاشتراك. تحقق من رصيد التوكنز أو حالة الباقة.');
    }finally{
      if(mounted)setState(()=>_busy=false);
    }
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('اشتراكات HALAWIN')),
    body:_loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(
      onRefresh:_load,
      child:ListView(padding:const EdgeInsets.all(18),children:[
        if(_error!=null)Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(
          color:Colors.red.withValues(alpha:.1),borderRadius:BorderRadius.circular(12)),child:Text(_error!)),
        if(_message!=null)Container(padding:const EdgeInsets.all(12),decoration:BoxDecoration(
          color:Colors.green.withValues(alpha:.1),borderRadius:BorderRadius.circular(12)),child:Text(_message!)),
        if(_current!=null)Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('اشتراكك الحالي',style:TextStyle(fontWeight:FontWeight.w900)),
            const SizedBox(height:8),
            Text(_current!['plan_title_snapshot']?.toString()??'اشتراك نشط',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
            Text('ينتهي في: ${_current!['ends_at']}'),
          ]))),
        const SizedBox(height:12),
        const Text('الباقات المتاحة',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        if(_plans.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('لا توجد باقات اشتراك منشورة حالياً.'))),
        ..._plans.map((plan){
          final benefits=plan['benefits'];
          final benefitList=benefits is List?benefits.map((e)=>e.toString()).toList():<String>[];
          final active=_current!=null;
          return Card(child:Padding(padding:const EdgeInsets.all(17),child:Column(
            crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Row(children:[
                const Icon(Icons.workspace_premium_rounded,color:Color(0xFFFFB547),size:30),
                const SizedBox(width:10),
                Expanded(child:Text(plan['title']?.toString()??'باقة',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900))),
                Text('${plan['token_price']} توكنز',style:const TextStyle(fontWeight:FontWeight.w900,color:Color(0xFF7548E8))),
              ]),
              if((plan['description']?.toString()??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(plan['description'].toString())),
              const SizedBox(height:8),
              Text('المدة: ${plan['duration_days']} يوماً • لفات إضافية: ${plan['free_spins']??0}'),
              ...benefitList.map((benefit)=>Padding(padding:const EdgeInsets.only(top:5),child:Row(children:[
                const Icon(Icons.check_circle_outline,size:16,color:Color(0xFF21AFA5)),
                const SizedBox(width:7),Expanded(child:Text(benefit,style:const TextStyle(fontSize:12))),
              ]))),
              const SizedBox(height:12),
              FilledButton(onPressed:_busy||active?null:()=>_subscribe(plan),
                child:Text(active?'لديك اشتراك نشط':_busy?'جارٍ التفعيل...':'اشترك الآن')),
            ])));
        }),
        const SizedBox(height:10),
        const Text('تُدفع الاشتراكات بالتوكنز الداخلية فقط في هذه المرحلة. لا يوجد تجديد تلقائي أو سحب نقدي.',
          textAlign:TextAlign.center,style:TextStyle(fontSize:12,height:1.6)),
      ]),
    ),
  );
}
