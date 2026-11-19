// Used in both sandboxed documents so selection and presentation resolve the same node.
const templateSlotScript = r'''
const slotHints = {
  NEWS: ['#highlight, #news', /ข่าว|ไฮไลท์|news/i],
  ACTIVITY: ['#activities', /กิจกรรม|activit/i],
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
  if (type === 'LOGIN') return Array.from(document.querySelectorAll('header button,header a,nav a')).find(el => /เข้าสู่ระบบ|login|sign in/i.test(el.textContent));
  const hint = slotHints[type];
  if (!hint) return null;
  const byId = document.querySelector(hint[0]);
  if (byId) return byId;
  const heading = Array.from(document.querySelectorAll('section h1,section h2,article h2')).find(el => hint[1].test(el.textContent));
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
