import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/auth/supabase_auth_service.dart';

class ReferralsScreen extends StatefulWidget {
  const ReferralsScreen({super.key,required this.authService});
  final SupabaseAuthService authService;
  @override
  State<ReferralsScreen> createState()=>_ReferralsScreenState();
}

class _ReferralsScreenState extends State<ReferralsScreen>{
  bool _loading=true;
  String? _error;
  String _code='';
  Map<String,dynamic> _summary={};
  List<Map<String,dynamic>> _referrals=[];

  @override
  void initState(){super.initState();_load();}

  Future<void> _load()async{
    setState(()=>_loading=true);
    try{
      final data=await widget.authService.getMyReferrals();
      final rows=data['referrals'];
      if(mounted)setState((){
        _code=data['referralCode']?.toString()??'';
        _summary=data['summary'] is Map?Map<String,dynamic>.from(data['summary'] as Map):{};
        _referrals=rows is List?rows.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():[];
        _loading=false;
      });
    }catch(_){
      if(mounted)setState(() {
        _loading = false;
        _error = 'تعذر تحميل بيانات الإحالات.';
      });
    }
  }

  Future<void> _copyCode()async{
    await Clipboard.setData(ClipboardData(text:_code));
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('تم نسخ رمز الإحالة.')));
  }

  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('دعوات الأصدقاء')),
    body:_loading?const Center(child:CircularProgressIndicator()):RefreshIndicator(
      onRefresh:_load,
      child:ListView(padding:const EdgeInsets.all(18),children:[
        if(_error!=null)Text(_error!),
        Card(child:Padding(padding:const EdgeInsets.all(18),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Icon(Icons.group_add_rounded,size:42,color:Color(0xFF7548E8)),
            const SizedBox(height:8),
            const Text('رمز دعوتك إلى HALAWIN',textAlign:TextAlign.center,style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
            const SizedBox(height:8),
            SelectableText(_code.isEmpty?'—':_code,textAlign:TextAlign.center,
              style:const TextStyle(fontSize:26,fontWeight:FontWeight.w900,letterSpacing:2)),
            const SizedBox(height:12),
            OutlinedButton.icon(onPressed:_code.isEmpty?null:_copyCode,
              icon:const Icon(Icons.copy_rounded),label:const Text('نسخ رمز الدعوة')),
            const SizedBox(height:8),
            const Text('شارك الرمز مع صديقك أثناء إنشاء حسابه. تُراجع الإحالة قبل اعتماد أي مكافأة.',
              textAlign:TextAlign.center,style:TextStyle(fontSize:12,height:1.6)),
          ]))),
        const SizedBox(height:14),
        GridView.count(shrinkWrap:true,physics:const NeverScrollableScrollPhysics(),crossAxisCount:2,
          childAspectRatio:1.8,crossAxisSpacing:10,mainAxisSpacing:10,children:[
            _stat('إجمالي الدعوات',_summary['total']),
            _stat('قيد المراجعة',_summary['pending']),
            _stat('مؤهلة',_summary['qualified']),
            _stat('مرفوضة',_summary['rejected']),
            _stat('توكنز مكتسبة',_summary['tokens_earned']),
            _stat('لفات مكتسبة',_summary['free_spins_earned']),
          ]),
        const SizedBox(height:18),
        const Text('سجل الإحالات',style:TextStyle(fontSize:18,fontWeight:FontWeight.w900)),
        const SizedBox(height:8),
        if(_referrals.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(16),child:Text('لم يسجل أي صديق عبر رمزك بعد.'))),
        ..._referrals.map((item){
          final status=item['status']?.toString()??'pending';
          final label=status=='qualified'?'مؤهلة':status=='rejected'?'مرفوضة':'قيد المراجعة';
          return Card(child:ListTile(
            leading:const Icon(Icons.person_outline_rounded),
            title:Text(item['display_name']?.toString()??'عضو جديد'),
            subtitle:Text(label),
            trailing:Text(status=='qualified'?'✓':status=='rejected'?'×':'…',
              style:const TextStyle(fontWeight:FontWeight.w900,fontSize:18)),
          ));
        }),
      ]),
    ),
  );

  Widget _stat(String label,dynamic value)=>Card(child:Padding(padding:const EdgeInsets.all(12),
    child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
      Text(value?.toString()??'0',style:const TextStyle(fontSize:21,fontWeight:FontWeight.w900)),
      const SizedBox(height:4),Text(label,style:const TextStyle(fontSize:11)),
    ])));
}
