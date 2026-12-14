import 'dart:math' as math;
import 'dart:math';
import 'package:flutter/material.dart';
import '../../core/auth/supabase_auth_service.dart';
import 'topup_screen.dart';

class WheelScreen extends StatefulWidget {
  const WheelScreen({super.key, required this.authService, required this.onBalancesChanged});
  final SupabaseAuthService authService;
  final VoidCallback onBalancesChanged;
  @override
  State<WheelScreen> createState() => _WheelScreenState();
}

class _WheelScreenState extends State<WheelScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  Animation<double>? _animation;
  double _rotation = 0;
  bool _loading = true;
  bool _spinning = false;
  String? _pendingSpinKey;
  String? _error;
  Map<String,dynamic> _wheel = {};
  List<Map<String,dynamic>> _segments = [];
  List<Map<String,dynamic>> _history = [];
  List<Map<String,dynamic>> _claims = [];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync:this,duration:const Duration(milliseconds:5200));
    _controller.addListener(() {
      if (_animation != null && mounted) setState(() => _rotation = _animation!.value);
    });
    _load();
  }

  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  Future<void> _load() async {
    if (mounted) { setState(() { _loading = true; _error = null; }); }
    try {
      final results=await Future.wait([
        widget.authService.getWheel(),
        widget.authService.getWheelHistory(),
        widget.authService.getPrizeClaims(),
      ]);
      final data=results[0] as Map<String,dynamic>;
      final wheel=data['wheel'];
      if (mounted) { setState(() {
        _wheel=wheel is Map?Map<String,dynamic>.from(wheel):{};
        final rows=data['segments'];
        _segments=rows is List?rows.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():[];
        _history=results[1] as List<Map<String,dynamic>>;
        _claims=results[2] as List<Map<String,dynamic>>;
        _loading=false;
      }); }
    }catch(_){
      if(mounted)setState((){_loading=false;_error='تعذر تحميل عجلة الجوائز. حاول مجدداً.';});
    }
  }

  Future<void> _openTopup() async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder:(_)=>TopupScreen(authService:widget.authService,onCompleted:widget.onBalancesChanged),
    ));
    await _load();
  }

  Future<void> _spin() async {
    if(_spinning||_segments.isEmpty)return;
    setState((){_spinning=true;_error=null;});
    try {
      final key=_pendingSpinKey ??= '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1<<32)}';
      final response=await widget.authService.spinWheel(idempotencyKey:key);
      final spin=response['spin'];
      final result=spin is Map?(spin['result']??spin['result_snapshot']):null;
      if(result is! Map)throw StateError('invalid_spin_result');
      final resultMap=Map<String,dynamic>.from(result);
      final selectedId=resultMap['segmentId']?.toString();
      final index=_segments.indexWhere((s)=>s['id']?.toString()==selectedId);
      if(index>=0){
        var before=0.0;
        for(var i=0;i<index;i++){
          before+=double.tryParse(_segments[i]['effectiveProbability']?.toString()??'0')??0;
        }
        final probability=double.tryParse(_segments[index]['effectiveProbability']?.toString()??'0')??0;
        final centerAngle=-math.pi/2+(before+probability/2)*math.pi*2;
        final delta=(-math.pi/2-centerAngle)%(math.pi*2)+math.pi*10;
        final start=_rotation;
        final end=start+delta;
        _animation=Tween<double>(begin:start,end:end).animate(
          CurvedAnimation(parent:_controller,curve:Curves.easeOutCubic),
        );
        await _controller.forward(from:0);
      }
      if (!mounted) { return; }
      await _showResult(resultMap,spin is Map?spin['claim']:null);
      await _load();
      _pendingSpinKey=null;
      widget.onBalancesChanged();
    }catch(error){
      if (mounted) { setState(() => _error = 'لم تكتمل اللفة: تحقق من رصيد التوكنز أو حالة العجلة ثم أعد المحاولة.'); }
    }finally{
      if (mounted) { setState(() => _spinning = false); }
    }
  }

  Future<void> _showResult(Map<String,dynamic> result,dynamic claim) async {
    final type=result['prizeType']?.toString()??'NO_PRIZE';
    final label=result['label']?.toString()??'نتيجة اللفة';
    final value=result['prizeValue']?.toString()??'0';
    final message=switch(type){
      'TOKENS'=>'تمت إضافة $value توكنز إلى رصيدك.',
      'POINTS'=>'تمت إضافة $value نقطة إلى رصيدك.',
      'WALLET_CREDIT'=>'تمت إضافة $value ل.س إلى رصيد محفظتك الداخلي.',
      'CASH_REWARD'=>'فزت بجائزة نقدية بقيمة $value ل.س. ستراجع الإدارة المطالبة وتوثق الصرف يدوياً؛ لا تضاف إلى رصيد المحفظة.',
      'PHYSICAL'=>'فزت بجائزة عينية. تم إنشاء مطالبة وهي بانتظار مراجعة الإدارة.',
      'COUPON'=>'فزت بقسيمة. ستظهر تفاصيل المطالبة بعد اعتمادها.',
      'SUBSCRIPTION'=>'فزت باشتراك. المطالبة بانتظار تفعيل الإدارة.',
      'FREE_SPIN'=>'حصلت على لفة مجانية إضافية.',
      _=>'حظ أوفر في المرة القادمة.',
    };
    if(!mounted)return;
    await showDialog<void>(context:context,builder:(context)=>AlertDialog(
      icon:Icon(type=='NO_PRIZE'?Icons.casino_outlined:Icons.emoji_events_rounded,
        size:48,color:const Color(0xFFFFB547)),
      title:Text(label,textAlign:TextAlign.center),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text(message,textAlign:TextAlign.center,style:const TextStyle(height:1.6)),
        if(claim is Map&&claim['claim_code']!=null)...[
          const SizedBox(height:10),
          SelectableText('رمز المطالبة: ${claim['claim_code']}',textAlign:TextAlign.center),
        ],
      ]),
      actions:[FilledButton(onPressed:()=>Navigator.pop(context),child:const Text('حسناً'))],
    ));
  }

  @override
  Widget build(BuildContext context) {
    final enabled=_wheel['enabled']==true;
    final free=(int.tryParse(_wheel['grantedFreeSpins']?.toString()??'0')??0)+
      (int.tryParse(_wheel['dailyFreeRemaining']?.toString()??'0')??0);
    final tokenCost=int.tryParse(_wheel['tokenCost']?.toString()??'0')??0;
    final tokenBalance=_wheel['tokenBalance']?.toString()??'0';
    return Scaffold(
      appBar:AppBar(title:const Text('عجلة جوائز HALAWIN'),actions:[
        IconButton(onPressed:_loading?null:_load,icon:const Icon(Icons.refresh_rounded)),
      ]),
      body:_loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(
        onRefresh:_load,
        child:ListView(padding:const EdgeInsets.all(18),children:[
          if(_error!=null)Container(padding:const EdgeInsets.all(12),
            decoration:BoxDecoration(color:Colors.red.withValues(alpha:.1),borderRadius:BorderRadius.circular(12)),
            child:Text(_error!,style:TextStyle(color:Colors.red.shade700))),
          if(!enabled||_segments.isEmpty)Card(child:Padding(padding:const EdgeInsets.all(22),
            child:Column(children:[
              const Icon(Icons.casino_outlined,size:54,color:Color(0xFF7548E8)),
              const SizedBox(height:10),
              const Text('العجلة غير متاحة حالياً',style:TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
              const SizedBox(height:6),
              const Text('سيتم تفعيل عجلة الجوائز بعد اعتماد الإدارة لإعداداتها واحتمالات الجوائز.',textAlign:TextAlign.center),
            ])))
          else ...[
            Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(children:[
              Text(_wheel['title']?.toString()??'عجلة جوائز HALAWIN',
                style:const TextStyle(fontSize:19,fontWeight:FontWeight.w900)),
              const SizedBox(height:5),
              Text('نسخة الاحتمالات رقم ${_wheel['version']??'—'}',
                style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:11)),
              const SizedBox(height:18),
              SizedBox(width:320,height:340,child:Stack(alignment:Alignment.topCenter,children:[
                Positioned(top:0,child:CustomPaint(size:const Size(30,26),painter:_WheelPointer())),
                Positioned(top:18,child:Transform.rotate(angle:_rotation,
                  child:CustomPaint(size:const Size(300,300),painter:_WheelPainter(_segments)))),
                Positioned(top:142,child:Container(width:52,height:52,decoration:BoxDecoration(
                  color:const Color(0xFF17152F),shape:BoxShape.circle,
                  border:Border.all(color:const Color(0xFFFFB547),width:3),
                  boxShadow:[BoxShadow(color:Colors.black.withValues(alpha:.2),blurRadius:8)]),
                  child:const Icon(Icons.stars_rounded,color:Color(0xFFFFB547),size:27))),
              ])),
              const SizedBox(height:10),
              Text(free>0?'لديك $free لفات مجانية':'تكلفة اللفة $tokenCost توكنز',
                style:const TextStyle(fontWeight:FontWeight.w800)),
              Text('رصيدك الحالي: $tokenBalance توكنز',
                style:TextStyle(color:Theme.of(context).colorScheme.onSurfaceVariant,fontSize:12)),
              const SizedBox(height:14),
              SizedBox(width:double.infinity,child:FilledButton.icon(
                onPressed:_spinning?null:_spin,
                icon:const Icon(Icons.casino_rounded),
                label:Text(_spinning?'العجلة تدور...':free>0?'ابدأ اللفة المجانية':'ابدأ الدوران'),
                style:FilledButton.styleFrom(padding:const EdgeInsets.symmetric(vertical:15)),
              )),
              if(free==0&&tokenCost>0&&(int.tryParse(tokenBalance) ?? 0) < tokenCost)
                TextButton.icon(onPressed:_openTopup,icon:const Icon(Icons.add_card),label:const Text('اشحن توكنز')),
            ]))),
            const SizedBox(height:18),
            const Text('الاحتمالات الفعلية للجوائز',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900)),
            const SizedBox(height:8),
            ..._segments.map((segment){
              final probability=(double.tryParse(segment['effectiveProbability']?.toString()??'0')??0)*100;
              return Card(child:ListTile(
                dense:true,title:Text(segment['label']?.toString()??'جائزة'),
                subtitle:Text(segment['prizeType']?.toString()??''),
                trailing:Text('${probability.toStringAsFixed(2)}%',style:const TextStyle(fontWeight:FontWeight.w900)),
              ));
            }),
          ],
          const SizedBox(height:18),
          const Text('سجل الفوز والمطالبات',style:TextStyle(fontSize:17,fontWeight:FontWeight.w900)),
          if(_history.isEmpty)const Padding(padding:EdgeInsets.all(14),child:Text('لا توجد لفات سابقة.')),
          ..._history.take(10).map((spin){
            final result=spin['result_snapshot'];
            final label=result is Map?result['label']?.toString()??'لفة':'لفة';
            return ListTile(leading:const Icon(Icons.history),title:Text(label),
              subtitle:Text(spin['created_at']?.toString()??''));
          }),
          if(_claims.isNotEmpty)...[
            const SizedBox(height:10),
            const Text('جوائز بانتظار التسليم',style:TextStyle(fontWeight:FontWeight.w800)),
            ..._claims.map((claim) {
            final isCash = claim['prize_type'] == 'CASH_REWARD';
            final detail = isCash
                ? '${claim['prize_value']} ${claim['currency_code'] ?? 'SYP'}'
                : 'مطالبة جائزة';
            return ListTile(
              leading: const Icon(Icons.card_giftcard, color: Color(0xFF7548E8)),
              title: Text(claim['prize_name']?.toString() ?? 'جائزة'),
              subtitle: Text('الحالة: ${claim['status']} • $detail'),
            );
          }),
          ],
        ]),
      ),
    );
  }
}

class _WheelPointer extends CustomPainter {
  @override
  void paint(Canvas canvas,Size size){
    final path=Path()..moveTo(size.width/2, size.height)..lineTo(0,0)..lineTo(size.width,0)..close();
    canvas.drawPath(path,Paint()..color=const Color(0xFFFFB547)..style=PaintingStyle.fill);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate)=>false;
}

class _WheelPainter extends CustomPainter {
  _WheelPainter(this.segments);
  final List<Map<String,dynamic>> segments;
  static const colors=[
    Color(0xFF7548E8),Color(0xFF21AFA5),Color(0xFFB05D9D),Color(0xFF403A72),
    Color(0xFFE0A33B),Color(0xFF6452A4),Color(0xFF287C85),Color(0xFF9A6BC1),
    Color(0xFFB87940),Color(0xFF4F477D),Color(0xFF248C7E),Color(0xFF8054C7),
  ];
  @override
  void paint(Canvas canvas,Size size){
    if(segments.isEmpty)return;
    final center=Offset(size.width/2,size.height/2);
    final radius=math.min(size.width,size.height)/2;
    final rect=Rect.fromCircle(center:center,radius:radius);
    var start=-math.pi/2;
    for(var i=0;i<segments.length;i++){
      final probability=double.tryParse(segments[i]['effectiveProbability']?.toString()??'0')??0;
      final sweep=probability*math.pi*2;
      if(sweep<=0)continue;
      final paint=Paint()..color=colors[i%colors.length]..style=PaintingStyle.fill;
      canvas.drawArc(rect,start,sweep,true,paint);
      final border=Paint()..color=Colors.white.withValues(alpha:.72)..style=PaintingStyle.stroke..strokeWidth=1.2;
      canvas.drawArc(rect,start,sweep,true,border);
      final angle=start+sweep/2;
      final label=segments[i]['label']?.toString()??'';
      final text=TextPainter(
        text:TextSpan(text:label,style:const TextStyle(color:Colors.white,fontSize:10,fontWeight:FontWeight.w800)),
        textDirection:TextDirection.rtl,textAlign:TextAlign.center,maxLines:2,
      )..layout(maxWidth:radius*.58);
      canvas.save();
      canvas.translate(center.dx,center.dy);
      canvas.rotate(angle);
      text.paint(canvas,Offset(radius*.30-text.width/2,-text.height/2));
      canvas.restore();
      start+=sweep;
    }
    canvas.drawCircle(center,radius,Paint()..color=const Color(0xFFFFB547)..style=PaintingStyle.stroke..strokeWidth=4);
  }
  @override
  bool shouldRepaint(covariant _WheelPainter oldDelegate)=>oldDelegate.segments!=segments;
}
