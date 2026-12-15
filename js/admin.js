import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';
import { configured, cardUrl, logoUrl } from './api.js';
import { $, el } from './dom.js';
import { t, lang, formatDate, initLang } from './i18n.js';
import { BRAND, logoOrMonogram, platformNodes, previewNodes } from './view.js';
import { TITLE_FONTS, BODY_FONTS, STAMP_ICONS, applyTheme, contrast } from './theme.js';
import { PRIVACY } from './legal.js';
import { iconPath, drawIcon } from './icon.js';

// A partir de cuántos PIN fallidos en 24 h se muestra el aviso.
const PIN_ALERT_FROM = 15;
const LOGO_TYPES = { 'image/png': 'png', 'image/jpeg': 'jpg', 'image/webp': 'webp' };

const db = configured ? window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY) : null;
let businesses = [];
let currentId = null;
let data = null;
let inactive = [];           // clientes a los que se puede escribir; los enviados llevan message_id
let status = 'loading';
let iconBusy = false;

async function call(name, args) {
  const { data: result, error } = await db.rpc(name, args);
  if (error) throw error;
  return result;
}

// ---------- Sesión ----------

async function start() {
  if (!configured) { status = 'not_configured'; return render(); }
  const { data: { session } } = await db.auth.getSession();
  if (session) await open();
  else showLogin();
}

function showLogin() {
  businesses = [];
  data = currentId = status = null;
  render();
}

async function open() {
  status = 'loading';
  render();
  try {
    businesses = await call('admin_my_businesses');
    if (!businesses.length) { status = 'no_access'; return; }
    currentId = businesses[0].id;
    $('business').replaceChildren(...businesses.map(b => el('option', { value: b.id }, b.name)));
    await loadBusiness();
    fillForms();
    updateAppIcon();
  } catch (error) {
    console.error(error);
    status = 'network';
  } finally {
    render();
  }
}

async function loadBusiness() {
  const id = currentId;
  const [overview, people] = await Promise.all([
    call('admin_overview', { p_business_id: id }), call('admin_inactive', { p_business_id: id })]);
  if (id !== currentId) return; // se cambió de negocio mientras cargaba
  data = overview;
  inactive = people;
  status = null;
}

// Los formularios solo se rellenan al abrir un negocio y tras guardar el propio
// formulario: así cambiar el PIN no borra un tema a medio editar.
function fillForms() {
  fillSettings();
  fillTheme();
  fillCampaign();
  fillLegal();
}

function fillCampaign() {
  const s = data.settings;
  $('c-inactive').value = s.inactive_days;
  $('c-gap').value = s.message_gap_days;
  $('c-message-es').value = s.message_es;
  $('c-message-en').value = s.message_en;
}

function fillLegal() {
  const s = data.settings;
  $('l-name').value = s.legal_name ?? '';
  $('l-tax').value = s.legal_tax_id ?? '';
  $('l-email').value = s.legal_email ?? '';
  $('l-privacy-es').value = s.privacy_es ?? PRIVACY.es;
  $('l-privacy-en').value = s.privacy_en ?? PRIVACY.en;
}

function fillSettings() {
  const s = data.settings;
  $('s-required').value = s.stamps_required;
  $('s-cooldown').value = s.stamp_cooldown_min;
  $('s-max').value = s.max_stamps_per_visit;
  $('s-pin-days').value = s.pin_reminder_days;
  $('s-reward-es').value = s.reward_es;
  $('s-reward-en').value = s.reward_en;
}

function fillTheme() {
  const { theme, tagline } = data.settings;
  for (const name of COLORS) {
    $(`t-${name}`).value = theme[`color_${name}`].toLowerCase();
    $(`t-${name}-hex`).value = theme[`color_${name}`].toUpperCase();
  }
  $('t-font-title').value = theme.font_title;
  $('t-font-body').value = theme.font_body;
  $('t-trim').value = theme.card_trim;
  $('t-icon').value = theme.stamp_icon;
  $('t-monogram').value = theme.monogram_style;
  $('t-tagline').value = tagline ?? '';
}

$('login').onsubmit = async event => {
  event.preventDefault();
  const button = event.target.querySelector('button');
  button.disabled = true;
  $('login-error').textContent = '';
  const { error } = await db.auth.signInWithPassword({ email: $('email').value.trim(), password: $('password').value });
  button.disabled = false;
  if (error) {
    $('login-error').textContent = t(error.status === 400 ? 'login_failed' : 'network');
    return;
  }
  $('password').value = '';
  await open();
};

$('logout').onclick = async () => {
  await db.auth.signOut({ scope: 'local' });
  showLogin();
};

$('business').onchange = async event => {
  currentId = event.target.value;
  for (const id of ['pin-notice', 'inactive-notice', 'campaign-notice', 'customers-notice', 'theme-notice', 'settings-notice', 'logo-notice', 'legal-notice']) $(id).textContent = '';
  $('customers-search').value = '';
  try {
    await loadBusiness();
    fillForms();
    updateAppIcon();
  } catch (error) { console.error(error); data = null; status = 'network'; }
  render();
};

// ---------- Pintar ----------

function render() {
  document.title = `${data ? data.settings.name : t('admin_title')} · ${BRAND}`;
  applyTheme(document.documentElement, data?.settings.theme);
  $('status').textContent = status ? t(status) : '';
  $('login').hidden = Boolean(status || data);
  $('dash').hidden = !data;
  $('logout').hidden = !(data || status === 'no_access' || status === 'network');
  $('business').hidden = businesses.length < 2;
  $('brand').replaceChildren(...(data
    ? [logoOrMonogram(data.settings), el('h1', {}, data.settings.name)]
    : platformNodes('../', t('admin_title'))));
  if (!data) return;

  const failures = data.pin_failures_24h;
  $('alert').hidden = !(data.locked_now || failures >= PIN_ALERT_FROM);
  $('alert-title').textContent = t(data.locked_now ? 'alert_locked_title' : 'alert_title', { n: failures });
  $('alert-text').textContent = t(data.locked_now ? 'alert_locked' : 'alert_text', { n: failures });
  $('pin-failures').textContent = t('pin_failures', { n: failures });

  $('pin-reminder').hidden = data.pin_age_days <= data.settings.pin_reminder_days;
  $('pin-reminder-text').textContent = t('pin_reminder', { n: data.pin_age_days });

  const days = lastDays();
  $('tiles').replaceChildren(...[
    [days.at(-1).total, 'tile_visits_today'],
    [days.at(-1).stamps, 'tile_stamps_today'],
    [data.visits_30d, 'tile_visits'],
    [data.stamps_30d, 'tile_stamps'],
    [data.new_30d, 'tile_new'],
    [data.returning_30d, 'tile_back'],
    [data.redemptions_30d, 'tile_redeemed'],
  ].map(([value, key]) => el('div', { className: 'tile' }, el('b', {}, value), el('span', {}, t(key)))));

  renderChart(days);
  renderInactive();
  renderCampaignPreview();
  renderCustomers();
  $('legal-missing').textContent = data.settings.offers.enabled ? '' : t('legal_missing');
  $('offers-mode').textContent = t(`offers_mode_${data.settings.offers.mode}`);
  $('legal-link').href = `../privacidad/?n=${encodeURIComponent(data.settings.slug)}`;
  $('logo-preview').replaceChildren(logoOrMonogram(data.settings));
  $('logo-remove').hidden = !data.settings.logo_path;
  $('app-icon').hidden = !data.settings.app_icon_path;
  if (data.settings.app_icon_path) $('app-icon-img').src = logoUrl(data.settings.app_icon_path);
  renderPreview();
}

// ---------- Editor de tema ----------

const COLORS = ['bg', 'surface', 'primary', 'secondary', 'text'];

$('theme-colors').replaceWith(...COLORS.flatMap(name => {
  const label = el('label', { htmlFor: `t-${name}-hex` });
  label.dataset.i18n = `theme_${name}`;
  const picker = el('input', { type: 'color', id: `t-${name}` });
  picker.dataset.i18nLabel = `theme_${name}`;
  const hex = el('input', { type: 'text', id: `t-${name}-hex`, pattern: '#[0-9A-Fa-f]{6}', maxLength: 7, required: true, placeholder: '#000000', autocomplete: 'off' });
  picker.oninput = () => { hex.value = picker.value.toUpperCase(); };
  hex.oninput = () => { if (/^#[0-9a-f]{6}$/i.test(hex.value)) picker.value = hex.value.toLowerCase(); };
  return [label, el('div', { className: 'color' }, picker, hex)];
}));
$('t-font-title').append(...TITLE_FONTS.map(font => el('option', { value: font }, font)));
$('t-font-body').append(...BODY_FONTS.map(font => el('option', { value: font }, font)));
$('t-icon').append(...STAMP_ICONS.map(icon => {
  const option = el('option', { value: icon });
  option.dataset.i18n = `icon_${icon}`;
  return option;
}));

function readTheme() {
  return {
    ...Object.fromEntries(COLORS.map(name => [`color_${name}`, $(`t-${name}`).value.toUpperCase()])),
    font_title: $('t-font-title').value,
    font_body: $('t-font-body').value,
    card_trim: $('t-trim').value,
    stamp_icon: $('t-icon').value,
    monogram_style: $('t-monogram').value,
  };
}

function renderPreview() {
  const theme = readTheme();
  const draft = { ...data.settings, theme, tagline: $('t-tagline').value.trim() };
  applyTheme($('preview'), theme);
  $('preview').replaceChildren(...previewNodes(draft));
  const legible = contrast(theme.color_text, theme.color_surface) >= 4.5
    && contrast(theme.color_primary, theme.color_surface) >= 4.5
    && contrast(theme.color_primary, theme.color_bg) >= 4.5;
  $('theme-contrast').textContent = legible ? '' : t('theme_contrast');
}

$('theme-form').oninput = () => { $('theme-notice').textContent = ''; renderPreview(); };
$('theme-form').onsubmit = event => {
  event.preventDefault();
  const theme = Object.fromEntries(Object.entries(readTheme()).map(([key, value]) => [`p_${key}`, value]));
  save('theme-notice', 'saved', () => call('admin_update_theme', {
    p_business_id: currentId,
    ...theme,
    p_tagline: $('t-tagline').value,
  }), fillTheme).then(updateAppIcon);
};

// Los 30 días seguidos, también los que no tienen visitas.
function lastDays() {
  const byDay = new Map(data.per_day.map(d => [d.day, d]));
  const today = Date.parse(`${data.today}T00:00:00Z`);
  return Array.from({ length: 30 }, (_, i) => {
    const day = new Date(today - (29 - i) * 864e5).toISOString().slice(0, 10);
    const { new_customers: fresh = 0, return_visits: back = 0, stamps = 0 } = byDay.get(day) ?? {};
    return { day, fresh, back, stamps, total: fresh + back };
  });
}

const shortDay = day => formatDate(day, { day: 'numeric', month: 'short', timeZone: 'UTC' });

function renderChart(days) {
  const peak = Math.max(...days.map(d => d.total));
  $('chart-data').replaceChildren(
    row('th', [t('col_day'), t('chart_new'), t('chart_back'), t('chart_total'), t('col_stamps')]),
    ...days.filter(d => d.total).reverse().map(d => row('td', [shortDay(d.day), d.fresh, d.back, d.total, d.stamps])));
  if (!peak) return $('chart').replaceChildren(t('chart_empty'));

  // Tope del eje: el primer valor "redondo" y par que cubre el máximo
  let top = 4;
  for (let unit = 1; top < peak; unit *= 10) top = [4, 10, 20, 40, 60, 80].map(n => n * unit).find(n => n >= peak) ?? top;

  const tip = el('div', { className: 'tip', hidden: true });
  const plot = el('div', { className: 'plot' },
    ...[top, top / 2].map(value => {
      const line = el('div', { className: 'grid' }, el('span', {}, value));
      line.style.bottom = `${value / top * 100}%`;
      return line;
    }));
  const columns = days.map((d, i) => {
    const column = el('div', { className: 'day' });
    for (const [value, name] of [[d.fresh, 'new'], [d.back, 'back']]) {
      if (!value) continue;
      const bar = el('i', { className: name });
      bar.style.height = `${value / top * 100}%`;
      column.append(bar);
    }
    if ((29 - i) % 7 === 0) column.append(el('em', {}, shortDay(d.day)));
    return column;
  });
  plot.append(...columns, tip);

  const show = event => {
    const box = plot.getBoundingClientRect();
    const i = Math.min(29, Math.max(0, Math.floor((event.clientX - box.left) / box.width * 30)));
    const d = days[i];
    columns.forEach((column, j) => column.classList.toggle('on', i === j));
    tip.replaceChildren(el('b', {}, shortDay(d.day)),
      el('span', {}, `${t('chart_new')}: ${d.fresh}`), el('span', {}, `${t('chart_back')}: ${d.back}`),
      el('span', {}, `${t('col_stamps')}: ${d.stamps}`));
    tip.hidden = false;
    tip.style.left = i < 15 ? `${(i + 1) / 30 * 100}%` : 'auto';
    tip.style.right = i < 15 ? 'auto' : `${(30 - i) / 30 * 100}%`;
  };
  plot.onpointermove = plot.onpointerdown = show;
  plot.onpointerleave = () => {
    tip.hidden = true;
    columns.forEach(column => column.classList.remove('on'));
  };
  $('chart').replaceChildren(plot);
}

function row(tag, cells, numericFrom = 1) {
  return el('tr', {}, ...cells.map((value, i) => el(tag, { className: i >= numericFrom ? 'num' : '' }, value)));
}

const visitDate = value => formatDate(value, { day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' });

function textButton(key, onclick) {
  return el('button', { type: 'button', className: 'btn-text', onclick }, t(key));
}

function renderCustomers() {
  const { customers, customers_total: total, settings } = data;
  const query = $('customers-search').value.trim().toLowerCase();
  const shown = customers.filter(c => !query || c.name.toLowerCase().includes(query)
    || c.code.toLowerCase().includes(query) || c.phone?.includes(query.replace(/\s/g, '')));
  const labels = [null, t('col_phone'), t('col_stamps'), t('col_visits'), t('col_visit'), t('col_redeemed'), null];
  $('customers').replaceChildren(
    ...(shown.length ? [row('th', [t('col_name'), t('col_phone'), t('col_stamps'), t('col_visits'), t('col_visit'), t('col_redeemed'), ''], 2)] : []),
    ...shown.map(c => row('td', [
      el('span', {}, c.name, el('span', { className: 'code' }, c.code)),
      el('span', { className: 'nowrap' }, c.phone ?? '—'),
      `${c.stamps}/${settings.stamps_required}`,
      c.visits,
      c.last_visit ? visitDate(c.last_visit) : '—',
      c.redemptions,
      el('div', { className: 'actions' },
        ...(c.offers ? [textButton('revoke', () => revokeOffers(c))] : []),
        textButton('delete', () => deleteCustomer(c))),
    ], 2)));
  for (const cell of $('customers').querySelectorAll('td')) {
    if (labels[cell.cellIndex]) cell.dataset.label = labels[cell.cellIndex];
  }
  $('customers-search').hidden = !customers.length;
  $('customers-note').textContent = [
    !customers.length ? t('customers_empty') : !shown.length ? t('customers_none')
      : t(`customers_phone_${settings.offers.mode}`),
    total > customers.length ? t('customers_limit', { n: customers.length, total }) : '',
  ].join(' ').trim();
}

$('customers-search').oninput = renderCustomers;

function revokeOffers(customer) {
  if (!confirm(t('revoke_confirm', { name: customer.name }))) return;
  save('customers-notice', 'revoke_done', () =>
    call('admin_revoke_offers', { p_business_id: currentId, p_card_id: customer.card_id }));
}

function deleteCustomer(customer) {
  if (!confirm(t('delete_confirm', { name: customer.name, code: customer.code }))) return;
  save('customers-notice', 'delete_done', () =>
    call('admin_delete_customer', { p_business_id: currentId, p_card_id: customer.card_id }));
}

// ---------- Clientes que hace tiempo que no vienen ----------

function renderInactive() {
  const s = data.settings;
  $('inactive-intro').textContent = t(inactive.length ? 'inactive_intro' : 'inactive_empty',
    { days: s.inactive_days, gap: s.message_gap_days });
  $('inactive').replaceChildren(...inactive.map(person => el('li', {},
    el('div', {}, el('b', {}, person.name), t('inactive_last', { date: formatDate(person.last_visit, { day: 'numeric', month: 'long', year: 'numeric' }) })),
    person.message_id
      ? el('div', {}, `${t('whatsapp_opened')} `, textButton('whatsapp_undo', () => undoMessage(person)))
      : el('button', { type: 'button', className: 'btn', onclick: () => sendWhatsapp(person) }, t('whatsapp_send')))));
}

// Una sola pasada: un nombre que contenga "{negocio}" no se vuelve a sustituir.
const fillMessage = (text, name) => text.replace(/\{(nombre|negocio)\}/g,
  (_, key) => (key === 'nombre' ? name : data.settings.name));

// La LSSI obliga a ofrecer la baja en cada mensaje: esta línea va siempre.
const withOptOut = (text, language, token) =>
  `${text}\n\n${t('opt_out', {}, language)} ${cardUrl(data.settings.slug)}#baja=${token}`;

async function sendWhatsapp(person) {
  $('inactive-notice').textContent = '';
  // La pestaña se abre ya, en el propio clic; si no, el navegador la bloquea.
  const tab = window.open('', '_blank');
  if (tab) tab.opener = null;
  try {
    const m = await call('admin_prepare_message', { p_business_id: currentId, p_card_id: person.card_id });
    if (!m.ok) {
      tab?.close();
      inactive = inactive.filter(other => other !== person);
      $('inactive-notice').textContent = t('whatsapp_not_eligible', { name: person.name });
    } else {
      const text = withOptOut(fillMessage(m.message, m.name), m.lang, m.unsubscribe_token);
      const url = `https://wa.me/${m.phone.slice(1)}?text=${encodeURIComponent(text)}`;
      person.message_id = m.message_id;
      if (tab) tab.location = url;
      else location.href = url;
    }
  } catch (error) {
    console.error(error);
    tab?.close();
    $('inactive-notice').textContent = t('network');
  }
  renderInactive();
}

async function undoMessage(person) {
  try {
    await call('admin_undo_message', { p_business_id: currentId, p_message_id: person.message_id });
    person.message_id = null;
  } catch (error) {
    console.error(error);
    $('inactive-notice').textContent = t('network');
  }
  renderInactive();
}

function renderCampaignPreview() {
  for (const language of ['es', 'en']) {
    $(`c-preview-${language}`).textContent = withOptOut(fillMessage($(`c-message-${language}`).value, 'Ana'), language, '…');
  }
}

$('campaign-form').oninput = renderCampaignPreview;
$('campaign-form').onsubmit = event => {
  event.preventDefault();
  save('campaign-notice', 'saved', () => call('admin_update_campaign', {
    p_business_id: currentId,
    p_inactive_days: Number($('c-inactive').value),
    p_message_gap_days: Number($('c-gap').value),
    p_message_es: $('c-message-es').value,
    p_message_en: $('c-message-en').value,
  }), fillCampaign);
};

// ---------- Datos legales ----------

$('legal-reset').onclick = () => {
  if (!confirm(t('legal_reset_confirm'))) return;
  $('l-privacy-es').value = PRIVACY.es;
  $('l-privacy-en').value = PRIVACY.en;
};
$('legal-form').onsubmit = event => {
  event.preventDefault();
  // El texto base sin cambios no se guarda: así recibe las mejoras futuras.
  const own = language => {
    const text = $(`l-privacy-${language}`).value.replace(/\r\n/g, '\n').trim();
    return text === PRIVACY[language] ? null : text;
  };
  save('legal-notice', 'saved', () => call('admin_update_legal', {
    p_business_id: currentId,
    p_legal_name: $('l-name').value,
    p_legal_tax_id: $('l-tax').value,
    p_legal_email: $('l-email').value,
    p_privacy_es: own('es'),
    p_privacy_en: own('en'),
  }), fillLegal);
};

// ---------- Guardar cambios ----------

// Ejecuta un cambio, recarga los datos y deja el resultado junto al formulario.
async function save(noticeId, successKey, change, refill = () => {}) {
  const controls = document.querySelectorAll('#dash button, #logo-file, #business');
  controls.forEach(control => { control.disabled = true; });
  $(noticeId).textContent = '';
  try {
    await change();
    $(noticeId).textContent = t(successKey);
    // Ya está guardado: si falla el refresco, no es un error para el dueño.
    await loadBusiness().then(refill).catch(error => console.error(error));
  } catch (error) {
    console.error(error);
    $(noticeId).textContent = t(error.message === 'same_pin' ? 'same_pin' : 'save_failed');
  } finally {
    controls.forEach(control => { control.disabled = false; });
    render();
  }
}

$('new-pin').oninput = event => {
  event.target.value = event.target.value.replace(/\D/g, '');
};
$('pin-form').onsubmit = event => {
  event.preventDefault();
  const pin = $('new-pin').value;
  if (!/^[0-9]{4}$/.test(pin)) { $('pin-notice').textContent = t('invalid_pin'); return; }
  save('pin-notice', 'pin_saved', async () => {
    await call('admin_set_pin', { p_business_id: currentId, p_new_pin: pin });
    $('new-pin').value = '';
  });
};

$('pin-reminder-go').onclick = () => {
  $('pin-form').scrollIntoView({ block: 'center' });
  $('new-pin').focus({ preventScroll: true });
};

$('settings').onsubmit = event => {
  event.preventDefault();
  const required = Number($('s-required').value);
  const previous = data.settings.stamps_required;
  const losing = data.customers.filter(c => c.stamps >= previous && c.stamps < required).length;
  if (losing && !confirm(t('confirm_raise', { old: previous, new: required, n: losing }))) return;
  save('settings-notice', 'saved', () => call('admin_update_settings', {
    p_business_id: currentId,
    p_stamps_required: required,
    p_cooldown_min: Number($('s-cooldown').value),
    p_reward_es: $('s-reward-es').value,
    p_reward_en: $('s-reward-en').value,
    p_max_stamps_per_visit: Number($('s-max').value),
    p_pin_reminder_days: Number($('s-pin-days').value),
  }), fillSettings);
};

async function setLogo(path) {
  const old = data.settings.logo_path;
  await call('admin_set_logo', { p_business_id: currentId, p_path: path });
  if (old) await db.storage.from('logos').remove([old]);
}

$('logo-file').onchange = event => {
  const file = event.target.files[0];
  event.target.value = '';
  if (!file) return;
  const extension = LOGO_TYPES[file.type];
  if (!extension || file.size > 1048576) { $('logo-notice').textContent = t('logo_bad'); return; }
  save('logo-notice', 'saved', async () => {
    const path = `${currentId}/${Date.now()}.${extension}`;
    const { error } = await db.storage.from('logos').upload(path, file, { contentType: file.type });
    if (error) throw error;
    await setLogo(path);
  }).then(updateAppIcon);
};
$('logo-remove').onclick = () => save('logo-notice', 'saved', () => setLogo(null)).then(updateAppIcon);

// ---------- Icono de la app ----------

// Si el logo o el tema han cambiado desde el último icono, dibuja y guarda uno nuevo.
// Va por detrás: si falla, el negocio conserva el que tenía.
async function updateAppIcon() {
  if (iconBusy || !data) return;
  const id = currentId;
  const { app_icon_path: old, ...settings } = data.settings;
  const path = await iconPath(id, settings);
  if (path === old) return;
  iconBusy = true;
  try {
    const { error } = await db.storage.from('logos')
      .upload(path, await drawIcon(settings), { contentType: 'image/png', upsert: true });
    if (error) throw error;
    await call('admin_set_app_icon', { p_business_id: id, p_path: path });
    if (old) await db.storage.from('logos').remove([old]);
    if (id === currentId && data) {
      data.settings.app_icon_path = path;
      render();
    }
  } catch (error) {
    console.error(error);
  } finally {
    iconBusy = false;
    // Se cambió de negocio o de tema mientras se dibujaba
    if (data && (id !== currentId || path !== await iconPath(currentId, data.settings))) updateAppIcon();
  }
}

// ---------- Arranque ----------

initLang($('lang'), '../', render);
render();
start();
