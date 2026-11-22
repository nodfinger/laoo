import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../app/theme/laoo_typography.dart';
import '../../core/api/api_client.dart';
import '../../core/widgets/timed_snack_bar.dart';
import '../company/ocr/business_card_ocr_ui.dart';

class ApprovalEndingDialog extends StatefulWidget {
  const ApprovalEndingDialog({super.key, required this.api, required this.menuCode, required this.menuName, required this.canManage});
  final ApiClient api;
  final String menuCode, menuName;
  final bool canManage;
  @override
  State<ApprovalEndingDialog> createState() => _ApprovalEndingDialogState();
}

class _ApprovalEndingDialogState extends State<ApprovalEndingDialog> {
  final endings=<TextEditingController>[];
  final finalEnding=TextEditingController();
  String first='ENDING',second='POSITION';
  bool loading=true,saving=false;
  String? error;
  int requiredSteps=0;
  String get path => '/api/company/approval-assignment/${Uri.encodeComponent(widget.menuCode)}/ending';
  @override
  void initState(){super.initState();load();}
  @override
  void dispose(){for(final c in endings){c.dispose();}finalEnding.dispose();super.dispose();}
  Future<void> load() async {
    try {
      final response=await widget.api.get(path);
      if(response is! Map || response['steps'] is! List) throw StateError('invalid response');
      final steps=(response['steps'] as List).whereType<Map>().toList();
      final saved=<int,String>{for(final step in steps) if(step['stepNo'] is int) step['stepNo'] as int: '${step['ending'] ?? ''}'};
      final configured=(response['configuredSteps'] as num?)?.toInt() ?? 0;
      final maxSaved=saved.keys.fold<int>(0,math.max);
      if(!mounted)return;
      setState(() {first=response['firstLine']=='POSITION'?'POSITION':'ENDING';second=first=='ENDING'?'POSITION':'ENDING';finalEnding.text='${response['finalEnding'] ?? ''}';requiredSteps=configured.clamp(0,100);for(var i=1;i<=math.max(2,math.max(requiredSteps,maxSaved)).clamp(0,100);i++){endings.add(TextEditingController(text:saved[i]??''));}loading=false;});
    } catch (_) {if(mounted)setState((){loading=false;error='โหลดคำลงท้ายไม่สำเร็จ กรุณาลองใหม่';});}
  }
  Future<void> save() async {
    setState(()=>saving=true);
    try {
      await widget.api.put(path,body:{'firstLine':first,'secondLine':second,'finalEnding':finalEnding.text.trim(),'steps':[for(var i=0;i<endings.length;i++) {'stepNo':i+1,'ending':endings[i].text.trim()}]});
      if(!mounted)return;
      Navigator.pop(context,true);
    } catch (_) {if(mounted){showTimedSnackBar(context,message:'บันทึกคำลงท้ายไม่สำเร็จ กรุณาลองใหม่',error:true);setState(()=>saving=false);}}
  }
  @override
  Widget build(BuildContext context){
    final tokens=businessCardOcrUi(context);
    final primary=tokens.primaryColor;
    final enabled=widget.canManage && !saving;
    Widget order(String label,String value,void Function(String) change)=>DropdownButtonFormField<String>(
      initialValue:value,isExpanded:true,style:TextStyle(fontSize:LaooTypography.comboBox,color:Theme.of(context).colorScheme.onSurface),decoration:ocrInput(context,label),
      items:const [DropdownMenuItem(value:'ENDING',child:Text('คำลงท้าย')),DropdownMenuItem(value:'POSITION',child:Text('ตำแหน่งงาน'))],
      onChanged:enabled?(v){if(v!=null)setState(()=>change(v));}:null,
    );
    return AlertDialog(
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(4)),
      title:Column(mainAxisSize:MainAxisSize.min,children:[
        Row(children:[Icon(Icons.edit_outlined,color:primary),const SizedBox(width:10),const Expanded(child:Text('กำหนดคำลงท้าย',style:LaooTypography.popupTitleStyle))]),
        const SizedBox(height:12),
        const Divider(height:1,thickness:.6),
      ]),
      content:DefaultTextStyle.merge(style:const TextStyle(fontSize:LaooTypography.body,height:LaooTypography.bodyLineHeight),child:SizedBox(width:760,child:loading?const Center(child:CircularProgressIndicator()):error!=null?Text(error!):SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        Text('ประเภทเอกสาร: ${widget.menuName} — ใช้ร่วมกันทุกคน'),const SizedBox(height:16),
        LayoutBuilder(builder:(context,c){final width=c.maxWidth>=600?(c.maxWidth-12)/2:c.maxWidth;return Wrap(spacing:12,runSpacing:12,children:[
          SizedBox(width:width,child:order('แสดงข้อมูลใต้ชื่อ — ลำดับที่ 1',first,(v){first=v;second=v=='ENDING'?'POSITION':'ENDING';})),
          SizedBox(width:width,child:order('แสดงข้อมูลใต้ชื่อ — ลำดับที่ 2',second,(v){second=v;first=v=='ENDING'?'POSITION':'ENDING';})),
        ]);}),
        const SizedBox(height:20),const Text('ลำดับการอนุมัติ',style:TextStyle(fontSize:LaooTypography.sectionTitle,fontWeight:FontWeight.bold)),
        const Text('คำลงท้ายใช้ร่วมกันตามประเภทเอกสาร ชื่อผู้อนุมัติจริงขึ้นอยู่กับเจ้าของเอกสาร'),const SizedBox(height:8),
        for(var i=0;i<endings.length;i++) Padding(padding:const EdgeInsets.only(bottom:10),child:Row(children:[
          SizedBox(width:110,child:Text('ลำดับที่ ${i+1}')),
          Expanded(child:TextField(controller:endings[i],enabled:enabled,style:tokens.inputStyle,maxLength:200,decoration:ocrInput(context,'คำลงท้าย').copyWith(hintText:'เช่น ผู้รับทราบ',hintStyle:const TextStyle(fontSize:LaooTypography.inputHint),counterText:''),onChanged:(_)=>setState((){}))),
          if(enabled && i==endings.length-1 && endings.length>math.max(2,requiredSteps)) IconButton(tooltip:'ลบลำดับสุดท้าย',onPressed:(){final c=endings.removeLast();setState((){});c.dispose();},icon:const Icon(Icons.delete_outline)),
        ])),
        if(enabled && endings.length<100) TextButton.icon(style:TextButton.styleFrom(textStyle:tokens.buttonStyle),onPressed:()=>setState(()=>endings.add(TextEditingController())),icon:const Icon(Icons.add),label:const Text('เพิ่มลำดับ')),
        const SizedBox(height:8),
        TextField(controller:finalEnding,enabled:enabled,style:tokens.inputStyle,maxLength:200,decoration:ocrInput(context,'คำลงท้ายลำดับสุดท้าย').copyWith(hintText:'เช่น ผู้อนุมัติ',hintStyle:const TextStyle(fontSize:LaooTypography.inputHint),counterText:''),onChanged:(_)=>setState((){})),
        const Padding(padding:EdgeInsets.only(top:8,bottom:12),child:Text('ใช้กับผู้อนุมัติคนสุดท้าย หากเว้นว่างใช้คำลงท้ายตามลำดับ',style:TextStyle(fontSize:LaooTypography.bodySmall))),
        const Divider(),const SizedBox(height:12),const Text('ตัวอย่างข้อมูลใต้ชื่อ',style:TextStyle(fontSize:LaooTypography.sectionTitle,fontWeight:FontWeight.bold)),
        Wrap(spacing:12,runSpacing:12,children:[for(var i=0;i<endings.length;i++) Container(width:190,padding:const EdgeInsets.all(12),decoration:BoxDecoration(border:Border.all(color:Colors.black12),borderRadius:BorderRadius.circular(4)),child:Column(children:[Text('ตัวอย่างผู้อนุมัติ ${i+1}',style:const TextStyle(fontWeight:FontWeight.bold)),for(final line in [first,second]) Text(line=='POSITION'?'ตำแหน่งงาน':i==endings.length-1 && finalEnding.text.trim().isNotEmpty?finalEnding.text.trim():endings[i].text.trim().isEmpty?'—':endings[i].text.trim())]))]),
      ])))),
      actions:[Column(crossAxisAlignment:CrossAxisAlignment.stretch,mainAxisSize:MainAxisSize.min,children:[
        const Divider(height:1,thickness:.6),
        const SizedBox(height:12),
        Wrap(alignment:WrapAlignment.end,spacing:8,runSpacing:8,children:[OutlinedButton(style:OutlinedButton.styleFrom(textStyle:tokens.buttonStyle),onPressed:saving?null:()=>Navigator.pop(context),child:const Text('ยกเลิก')),if(widget.canManage && !loading && error==null) FilledButton(onPressed:saving?null:save,style:FilledButton.styleFrom(backgroundColor:primary,foregroundColor:Colors.white,textStyle:tokens.buttonStyle),child:const Text('บันทึก'))]),
      ])],
    );
  }
}
