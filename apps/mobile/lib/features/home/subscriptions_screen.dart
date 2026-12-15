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

  Color _badgeColor(dynamic raw) {
    final value = raw?.toString() ?? '#7548E8';
    return Color(int.tryParse(value.replaceFirst('#', 'FF'), radix: 16) ?? 0xFF7548E8);
  }

  IconData _badgeIcon(dynamic key) => switch (key?.toString()) {
    'royal' => Icons.diamond_rounded,
    'plus' => Icons.workspace_premium_rounded,
    'pro' => Icons.verified_rounded,
    'vip' => Icons.stars_rounded,
    _ => Icons.workspace_premium_rounded,
  };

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
        if(_current!=null)Builder(builder:(context){
          final color=_badgeColor(_current!['badge_color']);
          final benefits=_current!['benefits'];
          final items=benefits is List?benefits.map((e)=>e.toString()).toList():<String>[];
          return Card(
            clipBehavior:Clip.antiAlias,
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(20),side:BorderSide(color:color.withValues(alpha:.65),width:1.4)),
            child:Container(
              decoration:BoxDecoration(
                gradient:LinearGradient(begin:Alignment.topRight,end:Alignment.bottomLeft,
                  colors:[color.withValues(alpha:.20),Theme.of(context).colorScheme.surface]),
              ),
              padding:const EdgeInsets.all(17),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Row(children:[
                  Icon(_badgeIcon(_current!['badge_key']),color:color,size:28),
                  const SizedBox(width:9),
                  const Expanded(child:Text('اشتراكك المميز مفعل',style:TextStyle(fontWeight:FontWeight.w900))),
                  Chip(label:Text(_current!['plan_title_snapshot']?.toString()??'عضوية'),backgroundColor:color.withValues(alpha:.14)),
                ]),
                const SizedBox(height:8),
                Text('ينتهي في: ${_current!['ends_at']}',style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant)),
                if((_current!['discount_percent'] as num?)?.toInt()!=null && ((_current!['discount_percent'] as num?)?.toInt()??0)>0)
                  Padding(padding:const EdgeInsets.only(top:8),child:Text('خصم المزايا: ${_current!['discount_percent']}%',style:TextStyle(color:color,fontWeight:FontWeight.w900))),
                if(items.isNotEmpty)...[
                  const SizedBox(height:10),
                  ...items.map((v)=>Padding(padding:const EdgeInsets.only(top:4),child:Row(children:[
                    Icon(Icons.check_circle_rounded,size:16,color:color),const SizedBox(width:7),Expanded(child:Text(v)),
                  ]))),
                ],
              ]),
            ),
          );
        }),
        const SizedBox(height:12),
        const Text('الباقات المتاحة',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        if(_plans.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('لا توجد باقات اشتراك منشورة حالياً.'))),
        ..._plans.map((plan){
          final benefits=plan['benefits'];
          final benefitList=benefits is List?benefits.map((e)=>e.toString()).toList():<String>[];
          final active=_current!=null;
          final badgeColor=_badgeColor(plan['badge_color']);
          final discount=(plan['discount_percent'] as num?)?.toInt()??0;
          return Card(
            clipBehavior:Clip.antiAlias,
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(19),side:BorderSide(color:badgeColor.withValues(alpha:.45))),
            child:Container(
              decoration:BoxDecoration(
                gradient:plan['comment_style']?.toString()=='standard'?null:LinearGradient(
                  begin:Alignment.topRight,end:Alignment.bottomLeft,
                  colors:[badgeColor.withValues(alpha:.13),Theme.of(context).colorScheme.surface]),
              ),
              child:Padding(padding:const EdgeInsets.all(17),child:Column(
            crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Row(children:[
                Icon(_badgeIcon(plan['badge_key']),color:badgeColor,size:30),
                const SizedBox(width:10),
                Expanded(child:Text(plan['title']?.toString()??'باقة',style:const TextStyle(fontSize:18,fontWeight:FontWeight.w900))),
                Text('${plan['token_price']} توكنز',style:TextStyle(fontWeight:FontWeight.w900,color:badgeColor)),
              ]),
              if(discount>0)Padding(padding:const EdgeInsets.only(top:8),child:Align(
                alignment:AlignmentDirectional.centerStart,
                child:Chip(avatar:Icon(Icons.local_offer_rounded,color:badgeColor,size:16),label:Text('خصم مزايا ${discount}%'),backgroundColor:badgeColor.withValues(alpha:.12)),
              )),
              if((plan['description']?.toString()??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(plan['description'].toString())),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 11),
                child: Row(children: [
                  Container(
                    width: 54, height: 54, padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(colors: switch (plan['profile_frame_key']?.toString()) {
                        'royal' => const [Color(0xFFFFF0B7), Color(0xFF9B6B22), Color(0xFFFFE7A8)],
                        'aurora' => const [Color(0xFF21D4C2), Color(0xFF7548E8), Color(0xFFB7A1FF)],
                        'gold' => const [Color(0xFFFFE6A0), Color(0xFFB57A20), Color(0xFFFFD36B)],
                        'amethyst' => const [Color(0xFFE0C8FF), Color(0xFF7548E8), Color(0xFF38206F)],
                        _ => [badgeColor.withValues(alpha: .35), badgeColor, badgeColor.withValues(alpha: .65)],
                      }),
                      border: Border.all(color: Colors.white.withValues(alpha: .85), width: 1.4),
                      boxShadow: [
                        BoxShadow(color: badgeColor.withValues(alpha: .30), blurRadius: 13, spreadRadius: 1, offset: const Offset(0, 4)),
                        const BoxShadow(color: Colors.white24, blurRadius: 2, offset: Offset(-1, -1)),
                      ],
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(2),
                      decoration: BoxDecoration(shape: BoxShape.circle, color: Theme.of(context).colorScheme.surface),
                      child: const CircleAvatar(
                        backgroundColor: Color(0xFFEEE8FF),
                        child: Icon(Icons.person_rounded, color: Color(0xFF7548E8), size: 23),
                      ),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                      decoration: BoxDecoration(
                        gradient: switch (plan['comment_frame_key']?.toString()) {
                          'royal' => const LinearGradient(colors: [Color(0xFFFFF0B7), Color(0xFFB87920), Color(0xFFFFD978)]),
                          'crystal' => const LinearGradient(colors: [Color(0xFFE9FCFF), Color(0xFF79D7E8), Color(0xFFC9F4FF)]),
                          'neon' => const LinearGradient(colors: [Color(0xFF39205F), Color(0xFF9A75FF), Color(0xFF21152F)]),
                          'ornate' => const LinearGradient(colors: [Color(0xFFFFF1C9), Color(0xFFD8A64E), Color(0xFF9B6B22)]),
                          _ => LinearGradient(colors: [badgeColor.withValues(alpha: .16), Theme.of(context).colorScheme.surface]),
                        },
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: badgeColor.withValues(alpha: .72), width: 1.4),
                        boxShadow: [
                          BoxShadow(color: badgeColor.withValues(alpha: .22), blurRadius: 13, offset: const Offset(0, 4)),
                          const BoxShadow(color: Colors.white24, blurRadius: 2, offset: Offset(-1, -1)),
                        ],
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('إطار التعليق', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: badgeColor)),
                        const SizedBox(height: 3),
                        Text('أناقة مميزة داخل الغرفة الصوتية', maxLines: 1, overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800,
                            color: plan['comment_frame_key']?.toString() == 'neon' ? Colors.white : Theme.of(context).colorScheme.onSurface)),
                      ]),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height:8),
              Text('المدة: ${plan['duration_days']} يوماً • لفات إضافية: ${plan['free_spins']??0}'),
              ...benefitList.map((benefit)=>Padding(padding:const EdgeInsets.only(top:5),child:Row(children:[
                const Icon(Icons.check_circle_outline,size:16,color:Color(0xFF21AFA5)),
                const SizedBox(width:7),Expanded(child:Text(benefit,style:const TextStyle(fontSize:12))),
              ]))),
              const SizedBox(height:12),
              FilledButton(onPressed:_busy||active?null:()=>_subscribe(plan),
                child:Text(active?'لديك اشتراك نشط':_busy?'جارٍ التفعيل...':'اشترك الآن')),
            ]))));
        }),
        const SizedBox(height:10),
        const Text('تُدفع الاشتراكات بالتوكنز الداخلية فقط في هذه المرحلة. لا يوجد تجديد تلقائي أو سحب نقدي.',
          textAlign:TextAlign.center,style:TextStyle(fontSize:12,height:1.6)),
      ]),
    ),
  );
}
