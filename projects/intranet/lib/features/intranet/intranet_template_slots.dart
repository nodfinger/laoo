const templateOneRegions = {
  'NEWS': '#plus-news-hero',
  'ACTIVITY': '#section-gallery > div:first-of-type',
  'LOGIN': '#headerLoginBtn',
};

String templateOneStyle(Set<String> visible) {
  final hidden = templateOneRegions.entries
      .where((entry) => !visible.contains(entry.key))
      .map((entry) => '${entry.value}{display:none!important}')
      .join();
  return '<style>html{zoom:0.8}$hidden</style>';
}

// Used in both sandboxed documents so selection and presentation resolve the same node.
const templateSlotScript = r'''
const slotHints = {
  NEWS: ['#highlight, #news', /ข่าว|ไฮไลท์|news/i],
  ACTIVITY: ['#activities, #gallery, #section-gallery', /ภาพกิจกรรม|กิจกรรม|activity\s+gallery|activit/i],
  DOCUMENT: ['#documents', /เอกสาร|documents/i],
  WELCOME: ['#people', /พนักงานใหม่|สมาชิกใหม่|new employee/i],
  VIDEO: ['#videos', /คลิป|วิดีโอ|video/i],
  HOLIDAYS: ['#holidays', /วันหยุด|holidays/i],
  BIRTHDAY: ['#birthdays', /วันเกิด|birthday/i],
  SERVICES: ['#services', /บริการอื่น|services/i],
  ANNOUNCEMENT: ['#announcements', /ประกาศ|announcements/i]
};
function regionFor(type) {
  const named = document.querySelector('[data-intranet-section="'+type+'"]');
  if (named) return named;
  const contractNames = {NEWS:'news',ANNOUNCEMENT:'announcements',DOCUMENT:'documents',ACTIVITY:'activities',HOLIDAYS:'holidays',SERVICES:'services',VIDEO:'videos',BIRTHDAY:'birthdays',WELCOME:'newEmployees'};
  const contractName = contractNames[type];
  if (contractName) {
    const marked = Array.from(document.querySelectorAll('[data-section-id],[data-region]')).find(el =>
      el.getAttribute('data-section-id') === contractName || el.getAttribute('data-region') === contractName);
    if (marked) return marked;
  }
  if (type === 'LOGIN') return document.querySelector('[data-intranet-login],[data-action="auth.login"]') || Array.from(document.querySelectorAll('button,a,input[type="button"],input[type="submit"]')).find(el => /เข้าสู่ระบบ|เข้าใช้งาน|ล็อกอิน|login|log in|sign in/i.test([el.textContent,el.getAttribute('aria-label'),el.getAttribute('title'),el.getAttribute('value')].join(' ')));
  const hint = slotHints[type];
  if (!hint) return null;
  const byId = document.querySelector(hint[0]);
  if (byId) return byId;
  const headings = Array.from(document.querySelectorAll('section h1,section h2,section h3,article h1,article h2,article h3'));
  let heading = headings.find(el => hint[1].test(el.textContent));
  if (!heading) {
    const fallback = type === 'SERVICES' ? /ระบบหลัก|บริการต่าง\s*ๆ|บริการต่างๆ/ : type === 'DOCUMENT' ? /นโยบายบริษัท/ : type === 'NEWS' ? /\bnews\b/i : null;
    if (fallback) heading = headings.find(el => fallback.test(el.textContent));
    if (!heading && fallback) {
      const link = Array.from(document.querySelectorAll('nav a,header a')).find(el => fallback.test(el.textContent));
      const href = link?.getAttribute('href');
      if (href && href.startsWith('#')) {
        const target = document.getElementById(href.slice(1));
        if (target) return target;
      }
    }
  }
  if (!heading) return null;
  const section = heading.closest('section,article');
  let region = heading.parentElement;
  while (region !== section && region.parentElement.querySelectorAll('h1,h2').length === 1) region = region.parentElement;
  return region;
}
function defaultSlot(type) {
  const region = regionFor(type);
  return type === 'NEWS' && region ? region.querySelector('img') || region : region;
}
''';
