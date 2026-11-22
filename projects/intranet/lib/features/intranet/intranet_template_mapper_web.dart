// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'intranet_template_slots.dart';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

class IntranetTemplateMapper extends StatefulWidget {
  const IntranetTemplateMapper({super.key, required this.html, required this.sections, required this.bindings, required this.visibleSections, required this.onChanged, required this.onVisibilityChanged});
  final String html;
  final Map<String, String> sections, bindings;
  final Set<String> visibleSections;
  final ValueChanged<Map<String, String>> onChanged;
  final ValueChanged<Set<String>> onVisibilityChanged;
  @override
  State<IntranetTemplateMapper> createState() => _IntranetTemplateMapperState();
}

class _IntranetTemplateMapperState extends State<IntranetTemplateMapper> {
  static int _sequence = 0;
  late final String _viewType;
  late final html.IFrameElement _frame;
  late final StreamSubscription<html.MessageEvent> _messages;
  late Set<String> _knownVisible;
  late Map<String, String> _knownBindings;

  String _json(Object value) => jsonEncode(value).replaceAll('<', r'\u003c');

  @override
  void initState() {
    super.initState();
    _knownVisible = Set<String>.from(widget.visibleSections);
    _knownBindings = Map.of(widget.bindings);
    _viewType = 'intranet-template-mapper-${_sequence++}';
    const policy = "default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' data:; style-src 'unsafe-inline' data:; img-src data: blob:; font-src data:; media-src data: blob:; connect-src 'none'; form-action 'none'; base-uri 'none'";
    final script = '''
<script>
(()=>{
$templateSlotScript
const sections=${_json(widget.sections)}, bindings=${_json(widget.bindings)}, visible=new Set(${_json(widget.visibleSections.toList())});
const panel=document.createElement('intranet-mapper-panel'); panel.id='intranet-mapper-panel';
Object.assign(panel.style,{position:'sticky',top:'0',zIndex:'2147483647',background:'#fff',borderBottom:'2px solid #16805f',padding:'8px',display:'flex',gap:'8px',flexWrap:'wrap',font:'14px sans-serif'});
const markerLayer=document.createElement('intranet-mapper-markers');
Object.assign(markerLayer.style,{position:'fixed',inset:'0',zIndex:'2147483646',pointerEvents:'none',overflow:'hidden'});
let selected=null;
const help=document.createElement('span');help.textContent='ลากชื่อข้อมูลไปวาง หรือเลือกชื่อแล้วกดพื้นที่';panel.appendChild(help);
const groups={};let showMapped=false;
const toggle=document.createElement('button');toggle.type='button';toggle.textContent='แก้ไขตำแหน่งที่กำหนดแล้ว';Object.assign(toggle.style,{padding:'6px',cursor:'pointer'});toggle.addEventListener('click',()=>{showMapped=!showMapped;toggle.textContent=showMapped?'ซ่อนตำแหน่งที่กำหนดแล้ว':'แก้ไขตำแหน่งที่กำหนดแล้ว';refreshGroups()});panel.appendChild(toggle);
function refreshGroups(){for(const [key,group] of Object.entries(groups)){group.style.display=visible.has(key)?'':'none'}}
let highlighted=null, oldOutline='';
function highlight(el){if(!el||panel.contains(el)||el===document.body||el===highlighted)return;if(highlighted)highlighted.style.outline=oldOutline;highlighted=el;oldOutline=el.style.outline;el.style.outline='3px dashed #16805f'}
function clearHighlight(){if(highlighted)highlighted.style.outline=oldOutline;highlighted=null}
function selector(el){const parts=[];while(el&&el.localName&&el.localName!=='html'){let i=1,p=el.previousElementSibling;while(p){if(p.localName===el.localName)i++;p=p.previousElementSibling;}parts.unshift(el.localName+':nth-of-type('+i+')');el=el.parentElement;}return 'html>'+parts.join('>');}
function refreshMarkers(){markerLayer.replaceChildren();for(const [key,path] of Object.entries(bindings)){if(!visible.has(key))continue;let target;try{target=document.querySelector(path)}catch(_){continue}if(!target)continue;const rect=target.getBoundingClientRect();if(rect.bottom<0||rect.right<0||rect.top>innerHeight||rect.left>innerWidth)continue;const marker=document.createElement('span');marker.textContent='⚑ '+(sections[key]||key);Object.assign(marker.style,{position:'absolute',left:Math.max(0,rect.left)+'px',top:Math.max(0,rect.top)+'px',background:'#087858',color:'#fff',padding:'4px 8px',borderRadius:'4px',font:'bold 14px sans-serif',boxShadow:'0 1px 4px #0006'});markerLayer.appendChild(marker)}}
function choose(key,element){if(!key||!element||element===document.body||panel.contains(element))return;clearHighlight();const path=selector(element);if(path.length>500)return;for(const k of Object.keys(bindings)){if(k!==key&&(bindings[k]===path||bindings[k].startsWith(path+'>')||path.startsWith(bindings[k]+'>'))){delete bindings[k];visible.delete(k);if(groups[k])groups[k].querySelector('input').checked=false;}}bindings[key]=path;visible.add(key);if(groups[key])groups[key].querySelector('input').checked=true;selected=null;help.textContent='กำหนดตำแหน่ง '+sections[key]+' แล้ว';refreshGroups();refreshMarkers();window.parent.postMessage(JSON.stringify({kind:'intranet-template-binding-and-visibility',bindings,visible:[...visible]}), '*');}
for(const [key,label] of Object.entries(sections)){const group=document.createElement('label'), check=document.createElement('input'), b=document.createElement('button');groups[key]=group;check.type='checkbox';check.style.display='none';check.checked=visible.has(key);check.setAttribute('aria-label','แสดง '+label);check.addEventListener('change',()=>{if(check.checked)visible.add(key);else visible.delete(key);refreshMarkers();window.parent.postMessage(JSON.stringify({kind:'intranet-template-visibility',visible:[...visible]}),'*')});b.type='button';b.textContent=label;b.draggable=true;Object.assign(b.style,{padding:'6px',cursor:'grab'});b.addEventListener('dragstart',e=>{selected=key;e.dataTransfer.setData('text/plain',key)});b.addEventListener('click',()=>{selected=key;help.textContent='เลือกพื้นที่สำหรับ '+label});group.append(check,b);panel.appendChild(group)}
function assignDefaultFor(key){
    const check=groups[key]?.querySelector('input');
    if(!check || !check.checked || bindings[key])return;
    const el=defaultSlot(key);
    if(!el)return;
    const path=selector(el);
    if(Object.values(bindings).some(p=>p===path||p.startsWith(path+'>')||path.startsWith(p+'>')))return;
    choose(key,el);
}
for(const [key,group] of Object.entries(groups)){
  const check=group.querySelector('input');
  check.addEventListener('change',()=>assignDefaultFor(key));
  assignDefaultFor(key);
}
refreshGroups();
window.addEventListener('message',event=>{
  if (event.source!==window.parent || typeof event.data!=='string') return;
  let value; try { value=JSON.parse(event.data); } catch (_) { return; }
  if (value.kind!=='intranet-mapper-set-visibility' || !Array.isArray(value.visible)) return;
  if (value.bindings) {
    for (const key of Object.keys(bindings)) delete bindings[key];
    Object.assign(bindings,value.bindings);
  }
  visible.clear(); for (const key of value.visible) if (sections[key]) visible.add(key);
  for (const [key,group] of Object.entries(groups)) group.querySelector('input').checked=visible.has(key);
  for (const key of [...visible]) assignDefaultFor(key);
  refreshGroups(); refreshMarkers();
});
document.body.prepend(panel);
document.body.appendChild(markerLayer);
refreshMarkers();window.addEventListener('scroll',refreshMarkers,true);window.addEventListener('resize',refreshMarkers);window.addEventListener('load',refreshMarkers,true);
document.addEventListener('dragover',e=>{if(selected&&!panel.contains(e.target)){e.preventDefault();highlight(e.target)}},true);
document.addEventListener('pointermove',e=>{if(selected&&!panel.contains(e.target))highlight(e.target)},true);
document.addEventListener('drop',e=>{if(selected&&!panel.contains(e.target)){e.preventDefault();e.stopPropagation();choose(selected,e.target)}},true);
document.addEventListener('click',e=>{if(panel.contains(e.target))return;if(selected){e.preventDefault();e.stopImmediatePropagation();choose(selected,e.target)}else if(e.target.closest('a,button'))e.preventDefault()},true);
})();
</script>''';
    _frame = html.IFrameElement()
      ..setAttribute('sandbox', 'allow-scripts')
      ..srcdoc = '<meta http-equiv="Content-Security-Policy" content="$policy">${widget.html}$script'
      ..style.width = '100%'
      ..style.height = '100%'
      ..style.border = '0';
    ui_web.platformViewRegistry.registerViewFactory(_viewType, (_) => _frame);
    _messages = html.window.onMessage.listen((event) {
      final source = JSObject.fromInteropObject(event).getProperty<JSAny?>('source'.toJS);
      final frameWindow = JSObject.fromInteropObject(_frame).getProperty<JSAny?>('contentWindow'.toJS);
      if (!(source?.strictEquals(frameWindow).toDart ?? false) || event.data is! String) return;
      try {
        final value = jsonDecode(event.data as String);
        if (value is! Map) return;
        if (value['kind'] == 'intranet-template-binding-and-visibility' && value['visible'] is List && value['bindings'] is Map) {
          final selected = (value['visible'] as List).whereType<String>().where(widget.sections.containsKey).toSet();
          final mapped = <String, String>{};
          for (final entry in (value['bindings'] as Map).entries) {
            if (entry.key is String && entry.value is String && widget.sections.containsKey(entry.key) && (entry.value as String).length <= 500) mapped[entry.key as String] = entry.value as String;
          }
          _knownVisible = selected;
          _knownBindings = mapped;
          widget.onChanged(mapped);
          widget.onVisibilityChanged(selected);
          return;
        }
        if (value['kind'] == 'intranet-template-visibility' && value['visible'] is List) {
          final selected = (value['visible'] as List).whereType<String>().where(widget.sections.containsKey).toSet();
          _knownVisible = selected;
          widget.onVisibilityChanged(selected);
          return;
        }
        if (value['kind'] != 'intranet-template-binding' || value['bindings'] is! Map) return;
        final mapped = <String, String>{};
        for (final entry in (value['bindings'] as Map).entries) {
          if (entry.key is String && entry.value is String && widget.sections.containsKey(entry.key) && (entry.value as String).length <= 500) mapped[entry.key as String] = entry.value as String;
        }
        _knownBindings = mapped;
        widget.onChanged(mapped);
      } on FormatException { return; }
    });
  }
  @override
  void didUpdateWidget(covariant IntranetTemplateMapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (setEquals(_knownVisible, widget.visibleSections) && mapEquals(_knownBindings, widget.bindings)) return;
    _knownVisible = Set<String>.from(widget.visibleSections);
    _knownBindings = Map.of(widget.bindings);
    _frame.contentWindow?.postMessage(jsonEncode({
      'kind': 'intranet-mapper-set-visibility',
      'visible': widget.visibleSections.toList(),
      'bindings': widget.bindings,
    }), '*');
  }

  @override
  void dispose() { _messages.cancel(); _frame.src = 'about:blank'; super.dispose(); }
  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
