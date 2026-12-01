// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:async';
import 'intranet_template_slots.dart';
import 'dart:convert';
import 'dart:html' as html;
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;
import 'package:flutter/widgets.dart';

class IntranetTemplateRuntime extends StatefulWidget {
  const IntranetTemplateRuntime({super.key, required this.html, required this.data, required this.bindings, required this.visible, required this.onAction});
  final String html;
  final Map<String, dynamic> data;
  final Map<String, String> bindings;
  final Set<String> visible;
  final Future<void> Function(String, Object?) onAction;
  @override
  State<IntranetTemplateRuntime> createState() => _IntranetTemplateRuntimeState();
}

class _IntranetTemplateRuntimeState extends State<IntranetTemplateRuntime> {
  static int _sequence=0;
  late final String _viewType;
  late final html.IFrameElement _frame;
  late final StreamSubscription<html.MessageEvent> _messages;
  final Map<html.Element, String> _disabledPointerEvents = {};
  void _setTemplateInteractive(bool interactive) {
    if (interactive) {
      for (final entry in _disabledPointerEvents.entries) {
        entry.key.style.pointerEvents = entry.value;
      }
      _disabledPointerEvents.clear();
      return;
    }
    html.Element? element = _frame;
    while (element != null) {
      if (element.localName == 'body' || element.localName == 'html' ||
          element.localName == 'flt-glass-pane') break;
      _disabledPointerEvents[element] = element.style.pointerEvents;
      element.style.pointerEvents = 'none';
      if (element.localName == 'flt-platform-view') break;
      final parent = element.parentNode;
      element = parent is html.Element ? parent : null;
    }
  }
  String _json(Object value) => jsonEncode(value).replaceAll('<', r'\u003c').replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');
  @override
  void initState() {
    super.initState();
    _viewType='intranet-template-runtime-${_sequence++}';
    const policy="default-src 'none'; script-src 'unsafe-inline' 'unsafe-eval' data:; style-src 'unsafe-inline' data:; img-src data: blob:; font-src data:; media-src data: blob: http: https:; connect-src 'none'; form-action 'none'; base-uri 'none'";
    final script='''
<script>(()=>{
$templateSlotScript
const data=${_json(widget.data)}, bindings=${_json(widget.bindings)}, visible=new Set(${_json(widget.visible.toList())});
// Template-specific behaviour belongs here, keyed by the configured slot.
const templateSlot = Number(data.templateSlot) || 0;
if (templateSlot > 0) document.documentElement.dataset.intranetTemplateSlot = String(templateSlot);
const fixedRegions=${_json(templateOneRegions)};
const sources={NEWS:'news',ANNOUNCEMENT:'announcements',DOCUMENT:'documents',ACTIVITY:'activities',HOLIDAYS:'holidays',SERVICES:'services',VIDEO:'videos',BIRTHDAY:'celebrations',WELCOME:'celebrations'};
const branding=data.templateBrand || {};
function setLogo(element,value,isFooter) {
  if (!element || !value || typeof value!=='string') return;
  const format=value.startsWith('/9j/')?'jpeg':value.startsWith('UklGR')?'webp':'png';
  const img=element.tagName==='IMG' ? element : document.createElement('img');
  img.src='data:image/'+format+';base64,'+value;
  img.alt='';
  img.style.cssText='display:block;width:auto;height:auto;max-width:none;max-height:none;object-fit:initial';
  img.style.setProperty('border','none','important');
  img.style.setProperty('box-shadow','none','important');
  const width=Number(isFooter ? branding.footerLogoWidth : branding.logoWidth), height=Number(isFooter ? branding.footerLogoHeight : branding.logoHeight);
  if (width>=1 && width<=1000) img.style.width=width+'px';
  if (height>=1 && height<=1000) img.style.height=height+'px';
  if (width || height) img.style.objectFit='contain';
  if (img !== element) {
    element.replaceChildren(img);
    element.style.background='transparent';
    element.style.width='auto';
    element.style.height='auto';
    element.style.setProperty('border','none','important');
    element.style.setProperty('box-shadow','none','important');
    element.style.setProperty('padding','0','important');
  }
}
if (templateSlot !== 1) for (const zone of document.querySelectorAll('header,footer')) {
  let name=zone.querySelector('[data-intranet-brand-name]');
  if (!name) name=Array.from(zone.querySelectorAll('span,div')).find(el =>
    el.textContent.trim().replace(/[ ]+/g,'').toUpperCase()==='PORTALOS' &&
    !Array.from(el.children).some(child=>child.textContent.trim().replace(/[ ]+/g,'').toUpperCase()==='PORTALOS'));
  let logo=zone.querySelector('[data-intranet-brand-logo]');
  if (!logo && name && zone.tagName==='HEADER') logo=name.previousElementSibling;
  if (!logo && name) {
    logo=document.createElement('span');
    logo.style.cssText='display:inline-flex;align-items:center;justify-content:center;vertical-align:middle';
    name.before(logo);
  }
  if (branding.logoBase64) {
    setLogo(logo,branding.logoBase64,zone.tagName==='FOOTER');
    if (name && name !== logo) name.style.display='none';
  } else {
    if (logo) { logo.textContent=Array.from(String(branding.text || '').trim())[0]?.toLocaleUpperCase() || ''; logo.style.cssText+=';display:inline-flex;align-items:center;justify-content:center;min-width:40px;min-height:40px'; }
    if (name && name !== logo) name.style.display='none';
  }
  if (zone.tagName==='FOOTER') {
    const footerText=zone.querySelector('[data-intranet-footer-text]') || zone.querySelector('p');
    if (footerText) { const value=String(branding.footerText || '').trim(); footerText.textContent=value; footerText.style.display=value?'':'none'; }
  }
}
// Reuse the template's footer buttons while replacing its sample social links.
if (templateSlot !== 1) for (const footer of document.querySelectorAll('footer')) {
  const anchors=Array.from(footer.querySelectorAll('a'));
  const findSocial=kind=>anchors.find(a=> {
    const hint=(a.outerHTML+' '+(a.getAttribute('aria-label') || '')).toLowerCase();
    if (kind==='website') return /data-intranet-social=["']website|ph-globe|fa-globe|language|website/.test(hint);
    return hint.includes(kind);
  });
  const existing={facebook:findSocial('facebook'),youtube:findSocial('youtube'),website:findSocial('website')};
  const example=existing.facebook || existing.youtube || existing.website;
  const links=[['facebook',branding.facebookUrl,'f','Facebook'],['youtube',branding.youtubeUrl,'▶','YouTube'],['website',branding.websiteUrl,'🌐','Website']];
  for (const [kind,raw,icon,label] of links) {
    let value=String(raw || '').trim();
    if (/^www[.]/i.test(value)) value='https://'+value;
    let url=null;
    try { const parsed=new URL(value); if (['http:','https:'].includes(parsed.protocol) && parsed.hostname) url=parsed.href; } catch (_) {}
    let anchor=existing[kind];
    if (!url) { if (anchor) anchor.style.display='none'; continue; }
    if (!anchor) {
      anchor=example ? example.cloneNode(false) : document.createElement('a');
      if (!example) anchor.style.cssText='display:inline-flex;align-items:center;justify-content:center;padding:10px;margin:4px;border:1px solid currentColor;border-radius:8px';
      (example?.parentElement || footer).appendChild(anchor);
    }
    anchor.style.removeProperty('display');
    anchor.href=url; anchor.target='_blank'; anchor.rel='noopener noreferrer';
    anchor.setAttribute('aria-label',label); anchor.title=label;
    anchor.textContent=icon;
  }
}
function text(parent,value,tag='div'){if(value===undefined||value===null||value==='')return;const el=document.createElement(tag);el.textContent=String(value);parent.appendChild(el)}
function image(parent,value){if(!value||typeof value!=='string')return;const type=value.startsWith('/9j/')?'jpeg':value.startsWith('UklGR')?'webp':'png';const img=document.createElement('img');img.src='data:image/'+type+';base64,'+value;img.alt='';img.style.cssText='max-width:100%;height:auto;object-fit:contain';parent.appendChild(img)}
function action(parent,type,label){const b=document.createElement('button');b.type='button';b.textContent=label;b.style.cssText='padding:8px 12px;margin-top:8px;border:1px solid currentColor;border-radius:4px;cursor:pointer';b.onclick=()=>window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:type}),'*');parent.appendChild(b)}
function newsLink(item) {
  let value=String(item?.sourceUrl || '').trim();
  if (/^www[.]/i.test(value)) value='https://'+value;
  try {
    const url=new URL(value);
    return ['http:','https:'].includes(url.protocol) && url.hostname ? url.href : null;
  } catch (_) { return null; }
}
function appendNewsLink(parent,item) {
  const url=newsLink(item);
  if (!url) return;
  const link=document.createElement('a');
  link.href=url;
  link.target='_blank';
  link.rel='noopener noreferrer';
  link.textContent='Link';
  link.style.cssText='display:inline-block;padding:8px 12px;margin:8px;border:1px solid currentColor;border-radius:4px';
  parent.appendChild(link);
}
function openActivity(element,item) {
  element.addEventListener('click',event=>{
    event.preventDefault();
    event.stopImmediatePropagation();
    window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:'ACTIVITY',itemId:item.id}),'*');
  },true);
}
function updateAlbumCount(card,item) {
  if (!card) return;
  const badge=card.querySelector('[data-intranet-album-count]') ||
    Array.from(card.querySelectorAll('span,div,small')).find(el =>
      el.children.length===0 && /^[0-9]+[ ]*(ภาพ|photos?)/i.test(el.textContent.trim()));
  if (badge) badge.textContent=String(Math.max(0,Number(item.albumCount) || 0))+' ภาพ';
}
const targets = new Map();
for (const type of visible) {
  if (templateSlot === 1) {
    const el=fixedRegions[type] && document.querySelector(fixedRegions[type]);
    if (el) targets.set(type,el);
    continue;
  }
  let el;
  try { if (!el && bindings[type]) el = document.querySelector(bindings[type]); } catch (_) {}
  el = el || defaultSlot(type);
  if (el) targets.set(type, el);
}
if (!data.birthdayPopup && (templateSlot !== 1 || visible.has('LOGIN'))) {
  let login=templateSlot === 1 ? document.querySelector('#headerLoginBtn') : regionFor('LOGIN') || targets.get('LOGIN');
  if (!login && templateSlot !== 1) {
    let header=document.querySelector('header,nav');
    if (!header) {
      header=document.createElement('header');
      header.style.cssText='display:flex;justify-content:flex-end;padding:12px 16px';
      document.body.prepend(header);
    }
    login=document.createElement('button'); login.type='button'; login.textContent='เข้าสู่ระบบ';
    const example=header.querySelector('button,a') || document.querySelector('button');
    if (example) login.className=example.className;
    else login.style.cssText='padding:8px 16px;cursor:pointer';
    header.appendChild(login);
  }
  if (login) {
    targets.set('LOGIN',login);
    login.style.removeProperty('display');
    login.addEventListener('click',event=>{
      event.preventDefault(); event.stopImmediatePropagation();
      window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:'LOGIN'}),'*');
    },true);
  }
}
if (data.birthdayPopup) {
  for (const element of document.querySelectorAll('header,footer,nav')) element.style.setProperty('display','none','important');
  document.body.style.margin='0';
  const selected=targets.get('BIRTHDAY');
  const section=selected?.closest('section');
  if (section) section.style.setProperty('padding','12px','important');
}
const navigationLabels = {
  NEWS:'ข่าวสาร', ANNOUNCEMENT:'ประกาศ', DOCUMENT:'เอกสาร',
  ACTIVITY:'กิจกรรม', HOLIDAYS:'วันหยุด', SERVICES:'บริการอื่น',
  VIDEO:'คลิป', BIRTHDAY:'วันเกิด', WELCOME:'พนักงานใหม่'
};
const navigationTargets = new Map();
for (const [type, target] of targets) {
  if (!navigationLabels[type]) continue;
  navigationTargets.set(type, target.matches('img,video') ? target.parentElement : target);
}
const nav = document.querySelector('header nav, body > nav, nav');
if (nav && templateSlot !== 1) {
  const oldLinks = Array.from(nav.querySelectorAll('a[href^="#"]')).filter(
    link => !/เข้าสู่ระบบ|เข้าใช้งาน|login|sign in|โหมดมืด|โหมดสว่าง|dark mode|light mode|theme/i.test(
      [link.textContent,link.id,link.getAttribute('aria-label'),link.getAttribute('onclick')].join(' ')));
  if (oldLinks.length) {
    const example = oldLinks[0];
    const fragment = document.createDocumentFragment();
    for (const [type, target] of navigationTargets) {
      const link = example.cloneNode(false);
      link.removeAttribute('id');
      link.setAttribute('href', '#intranet-' + type.toLowerCase());
      link.textContent = navigationLabels[type];
      link.addEventListener('click', event => {
        event.preventDefault();
        let offset = 0;
        for (let bar=nav; bar; bar=bar.parentElement) {
          if (['fixed','sticky'].includes(getComputedStyle(bar).position)) {
            offset=Math.max(offset,bar.getBoundingClientRect().height);
          }
        }
        target.style.scrollMarginTop = offset + 'px';
        target.scrollIntoView({block:'start'});
      });
      fragment.appendChild(link);
    }
    example.before(fragment);
    oldLinks.forEach(link=>link.remove());
  }
}
function hideUnused(el) {
  if (!el || [...targets.values()].some(target => el.contains(target) || target.contains(el))) return;
  el.style.setProperty('display','none','important');
}
for (const type of (templateSlot === 1 ? Object.keys(fixedRegions) : [...Object.keys(slotHints),'LOGIN'])) {
  if (type==='LOGIN' && targets.has('LOGIN')) continue;
  if (visible.has(type)) continue;
  hideUnused(templateSlot === 1 ? document.querySelector(fixedRegions[type]) : regionFor(type));
  if (templateSlot !== 1 && bindings[type]) hideUnused(document.querySelector(bindings[type]));
}
if (templateSlot !== 1) for (const section of document.querySelectorAll('main section,body section')) hideUnused(section);
for (const link of document.querySelectorAll('a[href^="#"]')) {
  let id = link.hash.slice(1);
  if (!id) continue;
  try { id = decodeURIComponent(id); } catch (_) {}
  const destination = () => document.getElementById(id);
  if (destination() && !destination().getClientRects().length) { hideUnused(link); continue; }
  link.addEventListener('click', event => {
    const section = destination();
    if (!section) return;
    event.preventDefault();
    let offset = 0;
    for (let bar = link.parentElement; bar; bar = bar.parentElement) {
      if (['fixed','sticky'].includes(getComputedStyle(bar).position)) {
        offset = Math.max(offset, bar.getBoundingClientRect().height);
      }
    }
    section.style.scrollMarginTop = offset + 'px';
    section.scrollIntoView({block:'start'});
  });
}
function fillMedia(slot,item,type) {
  if (type === 'VIDEO') return videoCover(slot,item);
  const video = type === 'VIDEO';
  const media = document.createElement(video ? 'video' : 'img');
  // Keep the template's classes, dimensions and fragment IDs on the replacement.
  for (const attr of ['id','class','style','width','height']) {
    if (slot.hasAttribute(attr)) media.setAttribute(attr,slot.getAttribute(attr));
  }
  media.style.setProperty('object-fit','contain','important');
  if (type === 'ACTIVITY') {
    media.style.setProperty('filter','none','important');
    media.style.setProperty('opacity','1','important');
  }
  media.style.maxWidth='100%';
  if (getComputedStyle(slot.parentElement).aspectRatio !== 'auto') {
    media.style.width='100%';
    media.style.height='100%';
  }
  if (video) {
    media.controls=true;
    media.preload='metadata';
    media.playsInline=true;
    if (item.videoUrl) {
      try { const url=new URL(item.videoUrl,document.baseURI);
        if (['http:','https:'].includes(url.protocol)) media.src=url.href;
      } catch (_) {}
    }
    for (const overlay of slot.parentElement.children) {
      if (overlay !== slot && getComputedStyle(overlay).position==='absolute' &&
          overlay.querySelector('[class*="play"]')) overlay.style.display='none';
    }
  } else {
    media.alt=item.title || '';
    const value=item.imageBase64;
    if (value) media.src='data:image/'+(value.startsWith('/9j/')?'jpeg':value.startsWith('UklGR')?'webp':'png')+';base64,'+value;
  }
  slot.replaceWith(media);
  return media;
}
function videoCover(slot, item, onPlay) {
  const box=document.createElement('div');
  for (const attr of ['id','class','style','width','height']) if (slot.hasAttribute(attr)) box.setAttribute(attr,slot.getAttribute(attr));
  box.style.cssText += ';position:relative;width:100%;height:100%;min-height:180px;background:white;display:flex;align-items:center;justify-content:center;overflow:hidden;cursor:pointer';
  if (item.imageBase64) {
    const img=document.createElement('img');
    img.src='data:image/'+(item.imageBase64.startsWith('/9j/')?'jpeg':'png')+';base64,'+item.imageBase64;
    img.alt=item.title || ''; img.style.cssText='width:100%;height:100%;object-fit:contain'; box.appendChild(img);
  } else {
    const fallback=document.createElement('div'); fallback.style.cssText='text-align:center;color:#222';
    const name=document.createElement('div'); name.textContent=item.title || '';
    const missing=document.createElement('div'); missing.textContent='??????????'; fallback.append(name,missing); box.appendChild(fallback);
  }
  const play=document.createElement('button'); play.type='button'; play.textContent='?'; play.setAttribute('aria-label','????????');
  play.style.cssText='position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);border:0;border-radius:50%;padding:14px;background:#087d5a;color:white;cursor:pointer'; box.appendChild(play);
  box.addEventListener('click',()=>{
    if (onPlay) onPlay();
    if (item.videoUrl) {
      const video=document.createElement('video'); video.controls=true; video.playsInline=true; video.src=item.videoUrl;
      video.style.cssText='width:100%;height:100%;object-fit:contain;background:black'; box.replaceChildren(video); video.play().catch(()=>{});
    } else if (item.sourceUrl) {
      try { const u=new URL(item.sourceUrl); if (['http:','https:'].includes(u.protocol)) window.open(u.href,'_blank','noopener'); } catch (_) {}
    }
  });
  slot.replaceWith(box); return box;
}
function renderVideoSlider(target, items) {
  let slot=target.matches('img,video') ? target : target.querySelector('img,video');
  if (!items.length) { if (slot) slot.style.visibility='hidden'; return true; }
  if (!slot) { slot=document.createElement('div'); target.appendChild(slot); }
  const region=slot.closest('section,article') || target;
  const card=slot.parentElement?.parentElement;
  const title=region.querySelector('[data-intranet-video-title]') || card?.querySelector('[class*="bg-black"] span, header span');
  const prototype=slot.cloneNode(true); let current=slot, index=0, timer;
  const controls=document.createElement('div'); controls.style.cssText='display:flex;justify-content:center;gap:8px;margin:10px';
  const host=slot.parentElement; host.insertAdjacentElement('afterend',controls);
  function show() {
    clearTimeout(timer); const item=items[index];
    const fresh=prototype.cloneNode(true); current.replaceWith(fresh);
    current=videoCover(fresh,item,()=>clearTimeout(timer));
    if (title) title.textContent=item.title || '';
    controls.replaceChildren();
    items.forEach((_,i)=>{const button=document.createElement('button'); button.type='button'; button.textContent=String(i+1); button.setAttribute('aria-label','???? '+(i+1)); button.style.cssText='width:48px;height:48px;border:2px solid black;border-radius:12px;background:white;color:black;cursor:pointer'+(i===index?';font-weight:bold':''); button.onclick=()=>{index=i;show()}; controls.appendChild(button)});
    if (items.length>1) timer=setTimeout(()=>{index=(index+1)%items.length;show()},Math.max(1,Math.min(300,Number(item.sliderSeconds)||5))*1000);
  }
  show(); return true;
}
function renderMediaRegion(target,items,type) {
  const selector='img,video';
  if (target.matches(selector)) {
    if (items.length) {
      const prototype=target.cloneNode(true);
      const parent=target.parentElement;
      const firstMedia=fillMedia(target,items[0],type);
      if(type==='ACTIVITY') {
        openActivity(firstMedia,items[0]);
        let card=firstMedia.parentElement;
        while(card && !card.matches('section,body') && !card.querySelector('button')) card=card.parentElement;
        const button=card && !card.matches('section,body') ? card.querySelector('button') : null;
        updateAlbumCount(card && !card.matches('section,body') ? card : firstMedia.parentElement,items[0]);
        if(button) openActivity(button,items[0]);
      }
      for (const item of items.slice(1)) {
        const slot=prototype.cloneNode(true);
        slot.removeAttribute('id');
        parent.appendChild(slot);
        const media=fillMedia(slot,item,type);
        if(type==='ACTIVITY') openActivity(media,item);
      }
    }
    else target.hidden=true;
    return true;
  }
  const slots=[...target.querySelectorAll(selector)];
  if (!slots.length) {
    if (!items.length || !target.matches('div,figure,article,section')) return false;
    const frame=document.createElement(type==='VIDEO'?'video':'img');
    frame.style.cssText='display:block;width:100%;height:100%;max-height:100%';
    target.replaceChildren(frame);
    fillMedia(frame,items[0],type);
    if(items.length>1) action(target,type,'เพิ่มเติม');
    return true;
  }
  let card=slots[0];
  while (card.parentElement && card.parentElement!==target &&
         card.parentElement.querySelectorAll(selector).length===1 &&
         !card.matches('article,li,[data-intranet-item]') &&
         !card.querySelector('h3,h4')) card=card.parentElement;
  const prototype=card.cloneNode(true);
  const parent=card.parentElement;
  const cards=[...parent.children].filter(el=>el.tagName===card.tagName &&
      (el.matches(selector)||el.querySelector(selector)));
  items.forEach((item,index)=>{
    const entry=cards[index] || prototype.cloneNode(true);
    if (!cards[index]) {
      entry.removeAttribute('id');
      entry.querySelectorAll('[id]').forEach(el=>el.removeAttribute('id'));
      parent.appendChild(entry);
    }
    const title=entry.querySelector('h3,h4');
    if(title) title.textContent=item.title || '';
    const body=entry.querySelector('p');
    if(body) body.textContent=item.summary || item.body || '';
    const button=entry.querySelector('button');
    if(type==='ACTIVITY') updateAlbumCount(entry,item);
    if(button && type==='ACTIVITY') openActivity(button,item);
    else if(button) button.onclick=()=>window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:type}),'*');
    fillMedia(entry.matches(selector)?entry:entry.querySelector(selector),item,type);
  });
  for (const unused of cards.slice(items.length)) unused.remove();
  return true;
}
let birthdayPopupCard=null;
function showTemplateItems(target, items, type) {
  if (type === 'BIRTHDAY') {
    let scope = target;
    while (scope && !scope.matches('body')) {
      for (const button of scope.querySelectorAll('button,a')) {
        if (/ส่งคำอวยพร|send.*wish/i.test(button.textContent)) button.remove();
      }
      const caption = Array.from(scope.querySelectorAll('[data-intranet-birthday-caption], .inline-block'))
        .find(el => el.hasAttribute('data-intranet-birthday-caption') || /happy[ ]+birthday/i.test(el.textContent));
      const heading = Array.from(scope.querySelectorAll('h1,h2,h3'))
        .find(el => /สุขสันต์วันเกิดเดือนนี้/i.test(el.textContent));
      if (caption && heading) {
        caption.textContent = 'สุขสันต์วันเกิดเดือนนี้';
        heading.style.display = 'none';
        break;
      }
      if (scope.matches('section')) break;
      scope = scope.parentElement;
    }
  }
  if (type === 'HOLIDAYS') {
    let scope = target;
    while (scope && !scope.matches('body')) {
      const caption = Array.from(scope.querySelectorAll('[data-intranet-holiday-caption], .inline-block'))
        .find(el => el.hasAttribute('data-intranet-holiday-caption') || /company[ ]+holidays/i.test(el.textContent));
      const heading = Array.from(scope.querySelectorAll('h1,h2,h3'))
        .find(el => /วันหยุดประจำปี|annual holidays/i.test(el.textContent));
      if (caption && heading) {
        const nodes=Array.from(caption.childNodes).filter(node=>node.nodeType===Node.TEXT_NODE && /company[ ]+holidays/i.test(node.textContent));
        if (nodes.length) nodes.forEach(node=>node.textContent=node.textContent.replace(/company[ ]+holidays/i,'วันหยุดประจำปี'));
        else { const label=document.createElement('span'); label.textContent='วันหยุดประจำปี'; caption.appendChild(label); }
        heading.style.display = 'none';
        break;
      }
      if (scope.matches('section')) break;
      scope = scope.parentElement;
    }
  }
  const selector = type === 'HOLIDAYS' ? 'ul' : '[class*="grid"]';
  let list = target.matches(selector) ? target : target.querySelector(selector);
  if (!list) list = target.closest(selector);
  if (!list) return false;
  if (type === 'BIRTHDAY' && data.birthdayPopup) {
    birthdayPopupCard=list.closest('[class~="bg-primary"], [data-intranet-birthday-card]') || list.parentElement;
    list.style.setProperty('display','grid','important');
    list.style.setProperty('grid-template-columns','repeat(4,minmax(0,1fr))','important');
    list.style.setProperty('gap','8px','important');
    const css=document.createElement('style');
    css.textContent='@media(max-width:600px){[data-intranet-birthday-popup-grid]{grid-template-columns:repeat(2,minmax(0,1fr))!important}}';
    document.head.appendChild(css); list.setAttribute('data-intranet-birthday-popup-grid','');
  }
  const original = Array.from(list.children);
  const examples = type === 'HOLIDAYS'
    ? original.filter(el => el.matches('li'))
    : original.filter(el => el.querySelector('img'));
  if (!examples.length) return false;
  const prototype = examples[0].cloneNode(true);
  const extra = original.filter(el => !examples.includes(el));
  const marker = document.createComment('intranet-items');
  list.insertBefore(marker, examples[0]);
  examples.forEach(el => el.remove());
  for (const item of items) {
    const entry = prototype.cloneNode(true);
    entry.removeAttribute('id');
    entry.querySelectorAll('[id]').forEach(el => el.removeAttribute('id'));
    if (type === 'HOLIDAYS') {
      const fields = entry.querySelectorAll('div div');
      if (fields[0]) fields[0].textContent = item.name || '';
      if (fields[1]) {
        const date = String(item.date || '').split('-');
        const parsed = date.length === 3 ? new Date(Date.UTC(Number(date[0]),Number(date[1])-1,Number(date[2]))) : null;
        const weekday = parsed && !Number.isNaN(parsed.getTime()) ? ['อาทิตย์','จันทร์','อังคาร','พุธ','พฤหัสบดี','ศุกร์','เสาร์'][parsed.getUTCDay()]+' ' : '';
        fields[1].textContent = weekday + (date.length === 3 ? date.reverse().join('/') : item.date || '');
      }
      Array.from(entry.children).slice(1).forEach(el => el.remove());
    } else {
      if (type === 'BIRTHDAY') { entry.style.height='auto'; entry.style.minHeight='0'; if (data.birthdayPopup) { entry.style.padding='10px'; entry.style.fontSize='14px'; } }
      const name = entry.querySelector('h3,h4,.font-bold');
      if (name) name.textContent = (item.templateName || item.name || item.code || '') + (type === 'BIRTHDAY' && (item.templateNickname || item.nickname) ? ' ('+(item.templateNickname || item.nickname)+')' : '');
      const details = entry.querySelector('p,.text-xs,.text-sm');
      if (type === 'WELCOME') {
        const parts=String(item.eventDate || '').split('-');
        const date=parts.length===3 ? parts.reverse().join('/') : '';
        if (details) details.textContent = 'วันที่เริ่มงาน' + (date ? ' ' + date : ' -');
        let badge=Array.from(entry.children).find(el => el.matches('div') && el !== name &&
          !el.querySelector('img') && (el.classList.contains('bg-black') || el.hasAttribute('data-intranet-organization')));
        if (!badge) {
          badge=document.createElement('div');
          badge.style.cssText='display:inline-block;background:#000;color:#fff;padding:4px 8px;border-radius:4px';
          entry.appendChild(badge);
        }
        if (badge) {
          badge.textContent = item.templateDivision || item.templateDepartment || item.division || item.department || '-';
          const row=document.createElement('div');
          const position=badge.cloneNode(false);
          position.removeAttribute('id');
          position.textContent=item.templatePosition || item.position || '-';
          row.appendChild(position);
          badge.insertAdjacentElement('afterend',row);
        }
      } else if (details) details.textContent = item.templateDivision || item.templateDepartment || item.division || item.department || '-';
      const imageSlot = entry.querySelector('img');
      const photo = item.cardDisplayMode === 'MANUAL' ? item.manualPhotoData : item.photoData;
      if (imageSlot && photo) {
        const avatar=fillMedia(imageSlot, {imageBase64: photo, title: item.name}, type);
        if (type === 'BIRTHDAY') avatar.style.cssText += ';display:block;width:80px;height:80px;max-width:80px;max-height:80px;object-fit:contain;margin:0 auto 8px';
      } else if (imageSlot) { imageSlot.removeAttribute('src'); imageSlot.alt = ''; imageSlot.style.visibility='hidden'; }
      if (type === 'WELCOME' && !(item.allowLike || item.allowMessage || item.allowImage)) {
        for (const button of entry.querySelectorAll('button,a')) if (/ส่งข้อความต้อนรับ|welcome message/i.test(button.textContent)) button.remove();
      }
      if ((type === 'BIRTHDAY' || type === 'WELCOME') && (item.allowLike || item.allowMessage || item.allowImage)) {
        let button=type === 'WELCOME' ? Array.from(entry.querySelectorAll('button,a')).find(el=>/ส่งข้อความต้อนรับ|welcome message/i.test(el.textContent)) : null;
        if (!button) { button=document.createElement('button'); button.type='button'; entry.appendChild(button); }
        button.textContent=type === 'WELCOME' ? 'ส่งข้อความต้อนรับ' : 'ส่งคำอวยพร';
        button.style.cssText='display:block;margin:8px auto 0;padding:6px 12px;border:1px solid currentColor;border-radius:6px;cursor:pointer';
        button.addEventListener('click',event=>{event.preventDefault();event.stopImmediatePropagation();window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:type === 'WELCOME' ? 'WELCOME_GREETING' : 'BIRTHDAY_GREETING',itemId:{companyId:item.companyId,employeeId:item.employeeId,eventDate:item.eventDate}}),'*')},true);
      }
      if (type !== 'WELCOME') entry.addEventListener('click', () => window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:type}),'*'));
    }
    list.insertBefore(entry, marker);
  }
  marker.remove();
  for (const el of extra) {
    if (type === 'BIRTHDAY' && data.birthdayPopup) { el.remove(); continue; }
    el.addEventListener('click', () => window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:type}),'*'));
  }
  return true;
}
function showTemplateServices(target,items) {
  let list=target.matches('[class*="grid"]') ? target : target.querySelector('[class*="grid"]');
  if (!list) list=target.closest('[class*="grid"]');
  if (!list && target.matches('a')) list=target.parentElement;
  if (!list) return false;
  const cards=Array.from(list.children).filter(el=>el.matches('a,button') || el.querySelector('a'));
  if (!cards.length) return false;
  const prototypes=cards.map(card=>card.cloneNode(true));
  const marker=document.createComment('intranet-services'); list.insertBefore(marker,cards[0]); cards.forEach(card=>card.remove());
  items.forEach((item,index)=>{
    const card=prototypes[index % prototypes.length].cloneNode(true);
    card.removeAttribute('id'); card.querySelectorAll('[id]').forEach(el=>el.removeAttribute('id'));
    const label=card.querySelector('[data-intranet-service-name],h3,h4,span,p') || card;
    label.textContent=item.name || '';
    const anchor=card.matches('a') ? card : card.querySelector('a');
    let raw=String(item.link || '').trim(); if (/^www[.]/i.test(raw)) raw='https://'+raw;
    let href=null; try { const url=new URL(raw); if (['http:','https:'].includes(url.protocol) && url.hostname) href=url.href; } catch (_) {}
    if (anchor) { if (href) { anchor.href=href; anchor.target='_blank'; anchor.rel='noopener noreferrer'; } else { anchor.removeAttribute('href'); anchor.setAttribute('aria-disabled','true'); } }
    list.insertBefore(card,marker);
  });
  marker.remove(); return true;
}
for(const [type,target] of targets){
 let items=Array.isArray(data[sources[type]])?data[sources[type]]:[];
 if (templateSlot === 1 && type === 'ACTIVITY') {
   const grid=target.querySelector(':scope > .grid');
   const sample=grid?.querySelector('button');
   if (!sample || !sample.querySelector('img')) continue;
   const albums=items.map(item=>{
     const card=sample.cloneNode(true);
     card.removeAttribute('onclick');
     fillMedia(card.querySelector('img'),item,type);
     const title=card.querySelector('p'), count=card.querySelector('span');
     if (title) title.textContent=item.title || '';
     if (count) count.textContent=String(Number(item.albumCount)||0)+' รูป';
     openActivity(card,item);
     return card;
   });
   grid.replaceChildren(...albums);
   const all=target.querySelector('button');
   if (all && !grid.contains(all)) {
     all.removeAttribute('onclick');
     all.onclick=()=>window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:'ACTIVITY'}),'*');
   }
   continue;
 }
 if (templateSlot === 1 && type === 'NEWS') {
   const slides=Array.from(target.querySelectorAll('.hero-slide'));
   if (!slides.length || !items.length) continue;
   const prototype=slides[0].cloneNode(true), parent=slides[0].parentElement;
   const marker=document.createComment('news-slides');
   parent.insertBefore(marker,slides[0]);
   slides.forEach(slide=>slide.remove());
   const rendered=items.map(item=>{
     const slide=prototype.cloneNode(true);
     slide.classList.remove('hero-slide');
     const image=slide.querySelector('img'), title=slide.querySelector('h1,h2,h3'), description=slide.querySelector('p');
     if (image && item.imageBase64) {
       const format=item.imageBase64.startsWith('/9j/')?'jpeg':item.imageBase64.startsWith('UklGR')?'webp':'png';
       image.src='data:image/'+format+';base64,'+item.imageBase64;
       image.removeAttribute('onerror');
       image.alt=item.title || '';
     }
     if (title) title.textContent=item.title || '';
     if (description) description.textContent=item.summary || item.body || '';
     parent.insertBefore(slide,marker);
     return slide;
   });
   marker.remove();
   const dots=Array.from(target.querySelectorAll('.hero-dot'));
   const dotParent=dots[0]?.parentElement;
   if (dotParent) {
     const dotPrototype=dots[0].cloneNode(true);
     dotParent.replaceChildren();
     items.forEach((_,i)=>{
       const dot=dotPrototype.cloneNode(true);
       dot.removeAttribute('onclick');
       dot.setAttribute('aria-label','ข่าวที่ '+(i+1));
       dot.addEventListener('click',event=>{event.preventDefault();event.stopImmediatePropagation();show(i);schedule();},true);
       dotParent.appendChild(dot);
     });
   }
   let index=0, timer;
   function show(next) {
     index=(next+rendered.length)%rendered.length;
     rendered.forEach((slide,i)=>{
       slide.classList.toggle('opacity-100',i===index);
       slide.classList.toggle('opacity-0',i!==index);
       slide.classList.toggle('pointer-events-none',i!==index);
     });
     Array.from(dotParent?.children || []).forEach((dot,i)=>{
       dot.setAttribute('aria-pressed',String(i===index));
       dot.classList.toggle('bg-white',i===index);
       dot.classList.toggle('bg-white/40',i!==index);
     });
   }
   function schedule() {
     clearTimeout(timer);
     if (rendered.length>1) timer=setTimeout(()=>{show(index+1);schedule();},Math.max(1,Math.min(300,Number(items[index].sliderSeconds)||5))*1000);
   }
   for (const button of target.querySelectorAll('[onclick*="prevHeroSlide"],[onclick*="nextHeroSlide"]')) {
     const delta=button.getAttribute('onclick').includes('prevHeroSlide')?-1:1;
     button.removeAttribute('onclick');
     button.addEventListener('click',event=>{event.preventDefault();event.stopImmediatePropagation();show(index+delta);schedule();},true);
   }
   show(0); schedule();
   continue;
 }
 if(type==='BIRTHDAY'||type==='WELCOME')items=items.filter(x=>x.type===type);
 if(type==='BIRTHDAY') {
   const now=new Date();
   const today=(now.getMonth()+1)*100+now.getDate();
   const day=item=>{const parts=String(item.eventDate || '').split('-');return parts.length===3 ? Number(parts[1])*100+Number(parts[2]) : 0;};
   items.sort((a,b)=>{const x=day(a),y=day(b);return (x>=today?0:1)-(y>=today?0:1) || x-y;});
 }
 if(type==='VIDEO') {
   const counts=new Map();
   items=items.filter(item=>{
     const company=item.companyId;
     const count=counts.get(company)||0;
     counts.set(company,count+1);
     return count < Math.max(1,Number(item.displayLimit)||3);
   });
 }
 if (!items.length && type!=='LOGIN') {
   let area=target.closest('section,article') || target;
   if ([...targets.entries()].some(([other,el])=>other!==type && area.contains(el))) area=target;
   area.style.setProperty('display','none','important');
   continue;
 }
 const tag=target.tagName.toLowerCase();
 if(type==='LOGIN'&&(tag==='button'||tag==='a'||tag==='input')){continue}
 if(type==='LOGIN'){target.replaceChildren();action(target,type,'เข้าสู่ระบบ');continue}
 const first=items[0];
 if (type==='NEWS') {
   const region=target.closest('section,article') || target;
   const caption=region.querySelector('[data-intranet-news-caption], .inline-block.rounded-full');
   if (caption) caption.textContent='ข่าวสาร';
   const address=Array.from(region.querySelectorAll('[data-intranet-news-address], div, span'))
     .find(el => el.hasAttribute('data-intranet-news-address') ||
       (el.children.length===0 && el.textContent.trim().toLowerCase()==='portal.company.com/news'));
   if (address) address.textContent='ข่าวสาร';
 }
 if (['BIRTHDAY','WELCOME','HOLIDAYS'].includes(type) && showTemplateItems(target,items,type)) continue;
 if (type==='SERVICES' && showTemplateServices(target,items)) continue;
 if (type==='VIDEO') {
   const region=target.closest('section,article') || target;
   const more=Array.from(region.querySelectorAll('button,a')).find(el =>
     /ดู(วิดีโอ|วีดีโอ|คลิป).*(ทั้งหมด|อื่น)|view all videos/i.test(el.textContent));
   if (more) more.addEventListener('click', event => {
     event.preventDefault();
     event.stopImmediatePropagation();
     window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:'VIDEO'}),'*');
   }, true);
   const cardItems=items.filter(item=>item.displayMode==='CARD');
   const sliderItems=items.filter(item=>item.displayMode!=='CARD');
   if (cardItems.length && !sliderItems.length && renderMediaRegion(target,cardItems,type)) continue;
   if (cardItems.length && sliderItems.length) {
     const container=target.matches('img,video') ? target.parentElement : target;
     renderVideoSlider(target,sliderItems);
     const cardList=document.createElement('div');
     cardList.style.cssText='display:flex;flex-wrap:wrap;gap:12px';
     for (const item of cardItems) {
       const card=document.createElement('div');
       card.style.cssText='flex:1 1 240px;max-width:100%';
       const slot=document.createElement('video');
       slot.style.cssText='width:100%;aspect-ratio:16/9';
       card.appendChild(slot);
       fillMedia(slot,item,'VIDEO');
       text(card,item.title,'strong');
       cardList.appendChild(card);
     }
     container.appendChild(cardList);
     continue;
   }
   if (renderVideoSlider(target,sliderItems.length ? sliderItems : items)) continue;
 }
 if (type==='ACTIVITY') {
   let region=target;
   let gallery=null;
   while (region && region !== document.body && !gallery) {
     gallery=Array.from(region.querySelectorAll('button,a')).find(el =>
       /แกล.*ทั้งหมด|gallery.*all|all.*gallery/i.test(el.textContent));
     region=region.parentElement;
   }
   if (gallery) gallery.addEventListener('click',event=>{
     event.preventDefault();
     event.stopImmediatePropagation();
     window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:'ACTIVITY'}),'*');
   },true);
   if (renderMediaRegion(target,items,type)) continue;
 }
 if (type === 'NEWS' && tag === 'img') {
   const region = target.closest('section,article');
   let index = 0;
   let newsTimer;
   const templateControl = region && Array.from(region.querySelectorAll('button')).find(
     button => /toggleSlide/i.test(button.getAttribute('onclick') || '') ||
       button.querySelector('[class*="arrow-left"],[class*="arrow-right"]'));
   const controlGroup = templateControl?.parentElement;
   const detailButton = region && Array.from(region.querySelectorAll('button,a')).find(
     button => /อ่านเพิ่ม|อ่านรายละเอียด|รายละเอียดเพิ่มเติม|read more/i.test(button.textContent));
   if (detailButton) detailButton.addEventListener('click',event=>{
     event.preventDefault();
     event.stopImmediatePropagation();
     const item=items[index];
     if (!item || !String(item.body || item.summary || '').trim()) return;
     window.parent.postMessage(JSON.stringify({kind:'intranet-template-action',section:'NEWS',itemId:item.id}),'*');
   },true);
   const numberButtons = [];
   if (controlGroup) {
     const example=templateControl.cloneNode(false);
     example.removeAttribute('onclick');
     example.removeAttribute('id');
     controlGroup.replaceChildren();
     items.forEach((_,i)=>{
       const button=example.cloneNode(false);
       button.type='button';
       button.textContent=String(i+1);
       button.setAttribute('aria-label','ข่าวที่ '+(i+1));
       button.addEventListener('click',event=>{
         event.preventDefault();
         event.stopImmediatePropagation();
         index=i;
         renderNews();
         scheduleNews();
       },true);
       controlGroup.appendChild(button);
       numberButtons.push(button);
     });
   }
   let newsAnchor;
   if (region) {
     newsAnchor=document.createElement('a');
     newsAnchor.textContent='Link';
     newsAnchor.target='_blank';
     newsAnchor.rel='noopener noreferrer';
     newsAnchor.style.cssText='display:inline-block;padding:8px 12px;margin:8px;border:1px solid currentColor;border-radius:4px';
     const existingButton=region.querySelector('button');
     if (existingButton) existingButton.insertAdjacentElement('afterend',newsAnchor);
     else region.appendChild(newsAnchor);
   }
   target.addEventListener('click',()=>{
     const url=newsLink(items[index]);
     if(url) window.open(url,'_blank','noopener,noreferrer');
   });
   function renderNews() {
     const item = items[index] || {};
     if(detailButton) {
       const enabled=!!String(item.body || item.summary || '').trim();
       if ('disabled' in detailButton) detailButton.disabled=!enabled;
       detailButton.setAttribute('aria-disabled',String(!enabled));
       detailButton.style.opacity=enabled?'':'0.45';
       detailButton.style.cursor=enabled?'pointer':'not-allowed';
     }
     numberButtons.forEach((button,i)=>button.setAttribute('aria-pressed',String(i===index)));
     const url=newsLink(item);
     target.style.cursor=url?'pointer':'';
     if(newsAnchor) {
       newsAnchor.style.display=url?'inline-block':'none';
       if(url) newsAnchor.href=url;
       else newsAnchor.removeAttribute('href');
     }
     target.alt = item.title || '';
     if (item.imageBase64) {
       const format = item.imageBase64.startsWith('/9j/') ? 'jpeg' : item.imageBase64.startsWith('UklGR') ? 'webp' : 'png';
       target.src = 'data:image/'+format+';base64,'+item.imageBase64;
     } else target.removeAttribute('src');
     if (region) {
       for (const title of region.querySelectorAll('h1')) title.textContent = item.title || '';
       for (const description of region.querySelectorAll('p')) description.textContent = item.summary || item.body || '';
     }
   }
   function scheduleNews() {
     clearTimeout(newsTimer);
     if (items.length < 2) return;
     const seconds=Math.max(1,Math.min(300,Number(items[index].sliderSeconds)||5));
     newsTimer=setTimeout(()=>{
       index=(index+1)%items.length;
       renderNews();
       scheduleNews();
     },seconds*1000);
   }
   renderNews();
   scheduleNews();
   continue;
 }
 if(tag==='img'){const value=first&&(first.imageBase64||first.manualPhotoData||first.photoData);if(value){const format=value.startsWith('/9j/')?'jpeg':value.startsWith('UklGR')?'webp':'png';target.src='data:image/'+format+';base64,'+value}else target.removeAttribute('src');continue}
 if(['h1','h2','h3','h4','p','span','strong'].includes(tag)){target.textContent=first?(first.title||first.name||first.code||''):'ยังไม่มีข้อมูล';continue}
 target.replaceChildren();
 if(type==='NEWS'&&items.length>1){
   const frame=document.createElement('div'), controls=document.createElement('div');target.append(frame,controls);let index=0;
   function show(){frame.replaceChildren();const item=items[index];image(frame,item.imageBase64);text(frame,item.title,'strong');text(frame,item.summary||item.body);appendNewsLink(frame,item);action(frame,type,'ดูเพิ่มเติม');controls.replaceChildren();items.forEach((_,i)=>{const b=document.createElement('button');b.type='button';b.setAttribute('aria-label','ข่าว '+(i+1));b.textContent=i===index?'━':'─';b.style.cssText='padding:4px;cursor:pointer';b.onclick=()=>{index=i;show()};controls.appendChild(b)})}
   show();const seconds=Math.max(1,Math.min(300,Number(items[0].sliderSeconds)||5));setInterval(()=>{index=(index+1)%items.length;show()},seconds*1000);continue;
 }
 for(const item of items){const row=document.createElement('div');row.style.cssText='padding:10px 0;border-bottom:1px solid rgba(128,128,128,.35)';
 if(type==='NEWS'||type==='ACTIVITY')image(row,item.imageBase64);
 if(type==='NEWS')appendNewsLink(row,item);
 if(type==='BIRTHDAY'||type==='WELCOME')image(row,item.manualPhotoData||item.photoData);
 text(row,item.title||item.name||item.code,'strong');
 if(type==='HOLIDAYS')text(row,[item.date,item.branch].filter(Boolean).join(' · '));
 else if(type==='BIRTHDAY'||type==='WELCOME'){text(row,item.nickname);text(row,item.department);text(row,item.eventDate)}
 else text(row,item.summary||item.body);
 if(type==='VIDEO'&&item.videoUrl){try{const u=new URL(item.videoUrl,window.location.href);if(u.protocol==='http:'||u.protocol==='https:'){const v=document.createElement('video');v.controls=true;v.preload='metadata';v.src=u.href;v.style.maxWidth='100%';row.appendChild(v)}}catch(_){}}
 target.appendChild(row)}
 if(items.length===0)text(target,'ยังไม่มีข้อมูล');
 if(items.length>0)action(target,type,'ดูเพิ่มเติม');
}
if (data.birthdayPopup && birthdayPopupCard) {
  birthdayPopupCard.style.setProperty('width','100%','important');
  birthdayPopupCard.style.setProperty('max-width','none','important');
  birthdayPopupCard.style.setProperty('box-sizing','border-box','important');
  birthdayPopupCard.style.setProperty('margin','0','important');
  document.body.replaceChildren(birthdayPopupCard);
  document.body.style.cssText='margin:0;padding:12px;box-sizing:border-box;background:white';
}
})();</script>''';
    final style = widget.data['templateSlot'] == 1
        ? templateOneStyle(widget.visible)
        : '';
    _frame=html.IFrameElement()
      ..setAttribute('sandbox','allow-scripts allow-popups allow-popups-to-escape-sandbox')
      ..srcdoc='<meta http-equiv="Content-Security-Policy" content="$policy">${widget.html}$style$script'
      ..style.width='100%'
      ..style.height='100%'
      ..style.border='0';
    ui_web.platformViewRegistry.registerViewFactory(_viewType,(_)=>_frame);
    _messages=html.window.onMessage.listen((event) async {
      final source = JSObject.fromInteropObject(event).getProperty<JSAny?>('source'.toJS);
      final frameWindow = JSObject.fromInteropObject(_frame).getProperty<JSAny?>('contentWindow'.toJS);
      if(!(source?.strictEquals(frameWindow).toDart ?? false) || event.data is! String)return;
      try {
        final value=jsonDecode(event.data as String);
        if(value is Map && value['kind']=='intranet-template-action' && value['section'] is String &&
            (widget.visible.contains(value['section']) ||
             (value['section'] == 'BIRTHDAY_GREETING' && widget.visible.contains('BIRTHDAY')) ||
             (value['section'] == 'WELCOME_GREETING' && widget.visible.contains('WELCOME')) ||
             (value['section'] == 'LOGIN' && !widget.data.containsKey('birthdayPopup')))) {
          if (_disabledPointerEvents.isNotEmpty) return;
          _setTemplateInteractive(false);
          try {
            await widget.onAction(value['section'] as String, value['itemId']);
          } finally {
            _setTemplateInteractive(true);
          }
        }
      } on FormatException {return;}
    });
  }
  @override
  void dispose(){_setTemplateInteractive(true);_messages.cancel();_frame.src='about:blank';super.dispose();}
  @override
  Widget build(BuildContext context)=>HtmlElementView(viewType:_viewType);
}
