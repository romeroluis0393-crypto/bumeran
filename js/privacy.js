import { rpc, configured } from './api.js';
import { $, el } from './dom.js';
import { t, lang, initLang } from './i18n.js';
import { BRAND, brandNodes, platformNodes } from './view.js';
import { applyTheme } from './theme.js';
import { PRIVACY, fillPrivacy } from './legal.js';

const slug = new URLSearchParams(location.search).get('n');
let info = null;
let status = 'loading';

function render() {
  document.title = `${info ? info.business.name : BRAND} · ${t('privacy')}`;
  $('status').textContent = status ? t(status) : '';
  $('brand').replaceChildren(...(info ? brandNodes(info.business) : status === 'loading' ? [] : platformNodes('../')));
  $('content').hidden = $('back').hidden = !info;
  if (!info) return;
  $('back').href = `../?n=${encodeURIComponent(slug)}`;
  const text = fillPrivacy(info[`privacy_${lang}`] ?? PRIVACY[lang], info);
  $('content').replaceChildren(...text.split('\n').filter(line => line.trim()).map(line =>
    line.startsWith('## ') ? el('h2', {}, line.slice(3)) : el('p', {}, line)));
}

initLang($('lang'), '../', render);
render();
try {
  if (!configured) status = 'not_configured';
  else {
    info = slug && await rpc('get_privacy', { p_business_slug: slug });
    status = info ? null : 'unknown_business';
    if (info) applyTheme(document.documentElement, info.business.theme);
  }
} catch (error) {
  console.error(error);
  status = 'network';
}
render();
