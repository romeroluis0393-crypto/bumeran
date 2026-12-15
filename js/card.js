import { rpc, configured, cardUrl } from './api.js';
import { $, el, store } from './dom.js';
import { BRAND, brandNodes, platformNodes, stampNodes, poweredNodes, monogram, rewardText } from './view.js';
import { applyTheme } from './theme.js';
import { fillPrefixes, prefixOf, prettyPhone } from './phone.js';
import { t, lang, formatDate, initLang } from './i18n.js';
import { setupInstall, canSuggest } from './install.js';
import { renderLanding } from './landing.js';

const CARD_LINK = /^#c=([0-9a-f-]{36})\.([0-9a-f]{64})$/;
const UNSUBSCRIBE_LINK = /^#baja=([0-9a-f-]{36})$/;
const slug = new URLSearchParams(location.search).get('n');
const CARD_KEY = `bumeran.card.${slug}`;   // una credencial por negocio
const THEME_KEY = `bumeran.theme.${slug}`;

let me = readSaved();      // { id, token } de la tarjeta de este móvil en este negocio
let business = null;       // datos públicos del negocio
let card = null;           // última respuesta del servidor con la tarjeta
let clockOffset = 0;       // reloj del servidor - reloj del móvil
let status = 'loading';    // clave del mensaje a pantalla completa, o null
let notice = null;         // función que devuelve el aviso de la tarjeta o del registro
let recovering = false;    // el formulario está en modo "Ya tengo tarjeta"
let unsubscribe = null;    // { token, done, failed } si se abrió un enlace de baja
let freshStamps = 0;        // sellos recién añadidos, para animarlos
let wakeTimer;

function readSaved() {
  try {
    const saved = JSON.parse(store.get(CARD_KEY));
    return saved?.id && saved?.token ? saved : null;
  } catch { return null; }
}

function remember(id, token) {
  me = { id, token };
  store.set(CARD_KEY, JSON.stringify(me));
}

function forget() {
  me = card = null;
  store.remove(CARD_KEY);
}

const credentials = who => ({ p_business_slug: slug, p_card_id: who.id, p_card_token: who.token });

function setBusiness(data) {
  business = data;
  applyTheme(document.documentElement, business.theme);
  store.set(THEME_KEY, JSON.stringify(business.theme));
  setupInstall(business, () => (me ? cardHash() : ''));
}

// Al volver, pinta con el último tema conocido para que no parpadee el genérico.
function applySavedTheme() {
  try {
    const theme = JSON.parse(store.get(THEME_KEY));
    if (theme) applyTheme(document.documentElement, theme);
  } catch { store.remove(THEME_KEY); }
}

function setCard(data) {
  card = data;
  setBusiness(data.business);
  clockOffset = Date.parse(data.server_now) - Date.now();
}

// ---------- Carga ----------

async function load() {
  status = 'loading';
  render();
  try {
    if (!configured) { status = 'not_configured'; return; }
    await openLink();
    if (!card && me) await refresh();
    if (!card && status === 'loading') {
      const found = await rpc('get_business', { p_business_slug: slug });
      if (!found) { status = 'unknown_business'; return; }
      setBusiness(found);
    }
    if (status === 'loading') status = null;
  } catch (error) {
    console.error(error);
    status = 'network';
  } finally {
    render();
  }
}

async function refresh() {
  const data = await rpc('get_card', { ...credentials(me), p_lang: lang });
  if (data.ok) setCard(data);
  else if (data.error === 'unknown_business') status = 'unknown_business';
  else { // recuperada en otro móvil, o eliminada
    forget();
    notice = () => t('card_moved');
  }
}

// Los enlaces personales llevan la clave tras la almohadilla, que no se envía al
// servidor web. Se quita de la barra para no compartirla por accidente.
async function openLink() {
  const off = location.hash.match(UNSUBSCRIBE_LINK);
  if (off) unsubscribe = { token: off[1], done: false, failed: null };
  const match = location.hash.match(CARD_LINK);
  if (match) {
    const linked = { id: match[1], token: match[2] };
    const data = await rpc('get_card', { ...credentials(linked), p_lang: lang });
    if (data.error === 'unknown_business') status = 'unknown_business';
    else if (!data.ok) {
      // La app guardada en un iPhone siempre arranca con su enlace original, que caduca si
      // la tarjeta se recupera: si aquí ya hay una credencial más nueva, se usa esa.
      if (me?.id !== linked.id) notice = () => t('bad_link');
    }
    else if (!me || me.id === linked.id || confirm(t('replace_card', { name: data.name }))) {
      remember(linked.id, linked.token);
      setCard(data);
    }
  }
  if (off || match) history.replaceState(null, '', location.pathname + location.search);
}

// ---------- Pintar ----------

function render() {
  document.title = `${business ? business.name : BRAND} · ${t('page_title')}`;
  $('status').textContent = status ? t(status) : '';
  $('retry').hidden = status !== 'network';
  $('home-link').hidden = status !== 'unknown_business';

  // Mientras carga no se enseña ninguna marca, para no cambiarla medio segundo después.
  $('brand').replaceChildren(...(business ? brandNodes(business) : status === 'loading' ? [] : platformNodes('')));
  $('powered').hidden = Boolean(status || !business.show_powered_by);
  $('powered').replaceChildren(...poweredNodes());
  for (const link of document.querySelectorAll('[data-privacy]')) link.href = `privacidad/?n=${encodeURIComponent(slug)}`;

  const view = status ? null : unsubscribe ? 'unsubscribe' : card ? 'card' : 'register';
  for (const id of ['unsubscribe', 'card', 'register']) $(id).hidden = id !== view;
  $('extras').hidden = view !== 'card';
  $('install').hidden = view !== 'card' || !canSuggest();
  if (view === 'unsubscribe') renderUnsubscribe();
  if (view === 'register') renderRegister();
  if (view === 'card') renderCard();
}

function renderRegister() {
  $('register-title').textContent = t(recovering ? 'recover_title' : 'register_title');
  $('register-intro').textContent = t(recovering ? 'recover_intro' : 'register_intro');
  $('name').hidden = $('name-label').hidden = recovering;
  $('offers-field').hidden = recovering || !business.offers.enabled;
  // "consent": la casilla acepta. "existing_customer": se avisa y la casilla sirve para negarse.
  const optOut = business.offers.mode === 'existing_customer';
  $('offers-notice').hidden = !optOut;
  $('offers-notice').textContent = business.offers[`notice_${lang}`];
  $('offers-text').textContent = business.offers[`${optOut ? 'refuse' : 'text'}_${lang}`];
  $('register-mode').textContent = t(recovering ? 'register_switch' : 'recover_switch');
  $('register-error').textContent = notice ? notice() : '';
}

function renderCard() {
  const total = business.stamps_required;
  const n = Math.min(card.stamps, total);
  $('zigzag').hidden = business.theme.card_trim !== 'zigzag';
  $('watermark').replaceChildren(monogram(business));
  $('hello').textContent = t('hello', { name: card.name });
  $('count').textContent = `${n}/${total}`;

  $('stamps').setAttribute('aria-label', t('stamps_label', { n, total }));
  $('stamps').replaceChildren(...stampNodes(n, total, Math.max(0, freshStamps - (card.stamps - n))));
  freshStamps = 0;
  playStamps();
  $('surplus').textContent = card.stamps > total ? t('surplus', { n: card.stamps - total }) : '';
  $('code').textContent = card.code;

  $('reward').classList.toggle('ready', card.reward_ready);
  $('reward').textContent = rewardText(card.reward_ready ? 'reward_ready' : 'reward_next', business);
  $('notice').textContent = notice ? notice() : '';

  // Con la recompensa lista se canjea, pero también se puede seguir sumando.
  // Espera entre visitas, calculada con la hora del servidor
  const next = card.next_stamp_at ? Date.parse(card.next_stamp_at) - clockOffset : 0;
  const waitMs = card.max_count ? next - Date.now() : 0;
  $('action').textContent = t(card.reward_ready ? 'redeem' : 'add_stamp');
  $('action').disabled = !card.reward_ready && waitMs > 0;
  $('action-more').hidden = !card.reward_ready || !card.max_count;
  $('action-more').disabled = waitMs > 0;
  $('wait').textContent = waitMs > 0
    ? t('next_stamp', { when: formatDate(next, { weekday: 'long', hour: '2-digit', minute: '2-digit' }) })
    : '';
  clearTimeout(wakeTimer);
  if (waitMs > 0) wakeTimer = setTimeout(render, waitMs + 500);

  // Siempre se puede apagar, aunque el negocio ya no pueda pedir consentimientos.
  $('switch-field').hidden = !(business.offers.enabled || card.offers);
  $('switch').checked = card.offers;
  $('switch-text').textContent = business.offers[`text_${lang}`];
}

// Los sellos nuevos caen uno tras otro con un pequeño rebote (css/card.css). En total, menos
// de 1 segundo aunque sean 10; al tocar la pantalla se ven ya todos puestos.
const STAMP_MS = 420;
let stampsTimer;

function playStamps() {
  clearTimeout(stampsTimer);
  const fresh = [...document.querySelectorAll('#stamps .fresh')];
  if (!fresh.length) return;
  if (matchMedia('(prefers-reduced-motion: reduce)').matches) { settleStamps(); return; }
  const gap = Math.min(110, 480 / fresh.length);
  fresh.forEach((stamp, i) => stamp.style.setProperty('--delay', `${Math.round(i * gap)}ms`));
  stampsTimer = setTimeout(settleStamps, (fresh.length - 1) * gap + STAMP_MS);
}

function settleStamps() {
  clearTimeout(stampsTimer);
  for (const stamp of document.querySelectorAll('#stamps .fresh')) stamp.classList.remove('fresh');
}
document.addEventListener('pointerdown', settleStamps, true);

function renderUnsubscribe() {
  const { done, failed } = unsubscribe;
  $('unsub-text').textContent = t(failed ?? (done ? 'unsub_done' : 'unsub_text'), { business: business.name });
  $('unsub-confirm').hidden = done || failed === 'unsub_invalid';
}

// ---------- Registro y recuperación ----------

$('register-mode').onclick = () => {
  recovering = !recovering;
  notice = null;
  render();
};

$('register').onsubmit = async event => {
  event.preventDefault();
  const button = event.submitter ?? event.target.querySelector('[type=submit]');
  const name = $('name').value.trim();
  notice = null;
  if (!recovering && !name) {
    notice = () => t('invalid_name');
    render();
    $('name').focus();
    return;
  }
  button.disabled = true;
  try {
    const phone = await rpc('normalize_phone', { p_prefix: prefixOf($('prefix')), p_number: $('phone').value });
    if (!phone) {
      notice = () => t('invalid_phone');
      $('phone').focus();
    } else if (recovering) openPin('recover', { p_phone: phone });
    else {
      const { enabled, mode } = business.offers;
      openPin('join', {
        p_phone: phone, p_name: name, p_lang: lang, p_offers_mode: mode,
        p_offers: enabled && $('offers').checked === (mode === 'consent'),
      });
    }
  } catch (error) {
    console.error(error);
    notice = () => t('network');
  } finally {
    button.disabled = false;
    render();
  }
};

// ---------- PIN ----------

const stampsAdded = n => t(n === 1 ? 'stamp_added' : 'stamps_added', { n });
// Cada acción: función RPC, título del teclado y aviso al terminar bien.
const ACTIONS = {
  join: { rpc: 'join_business', title: 'register_submit', done: data => (data.recovered ? t('card_recovered') : stampsAdded(data.count)) },
  recover: { rpc: 'recover_card', title: 'recover_title', done: () => t('card_recovered') },
  stamp: { rpc: 'add_stamp', title: 'add_stamp', done: data => stampsAdded(data.count) },
  redeem: { rpc: 'redeem_reward', title: 'redeem', done: () => rewardText('redeemed', business) },
};
const pin = { action: 'stamp', args: {}, count: 1, max: 1, digits: '', busy: false, ended: false, error: null };
const withoutCard = () => pin.action === 'join' || pin.action === 'recover';
const givesStamps = () => pin.action === 'join' || pin.action === 'stamp';

$('pin-keys').append(...['1', '2', '3', '4', '5', '6', '7', '8', '9', '0', 'del'].map(key => {
  const button = el('button', { type: 'button', textContent: key === 'del' ? '⌫' : key });
  if (key === '0') button.className = 'zero';
  if (key === 'del') { button.className = 'del'; button.dataset.i18nLabel = 'pin_delete'; }
  button.onclick = () => pressKey(key);
  return button;
}));

function openPin(action, args = {}) {
  const max = action === 'join' ? business.max_count_new : action === 'stamp' ? card.max_count : 1;
  Object.assign(pin, { action, args, count: 1, max, digits: '', busy: false, ended: false, error: null });
  notice = null;
  render();
  renderPin();
  $('pin').showModal();
}

function renderPin() {
  $('pin-title').textContent = t(ACTIONS[pin.action].title);
  $('pin-phone-box').hidden = pin.ended || !pin.args.p_phone;
  $('pin-phone').textContent = pin.args.p_phone ? prettyPhone(pin.args.p_phone) : '';
  $('pin-count-box').hidden = pin.ended || pin.max < 2;
  $('pin-count').textContent = pin.count;
  $('pin-count-label').textContent = t(pin.count === 1 ? 'pin_count_one' : 'pin_count_many');
  $('pin-less').disabled = pin.busy || pin.count <= 1;
  $('pin-more').disabled = pin.busy || pin.count >= pin.max;
  $('pin-dots').hidden = $('pin-keys').hidden = pin.ended;
  $('pin-dots').setAttribute('aria-label', t('pin_entered', { n: pin.digits.length }));
  [...$('pin-dots').children].forEach((dot, i) => dot.classList.toggle('on', i < pin.digits.length));
  $('pin-keys').classList.toggle('busy', pin.busy);
  const key = pin.error === 'business_locked' && withoutCard() ? 'business_locked_join' : pin.error;
  $('pin-error').textContent = key ? t(key) : '';
  $('pin-close').textContent = t(pin.ended ? 'close' : 'cancel');
}

$('action').onclick = () => openPin(card.reward_ready ? 'redeem' : 'stamp');
$('action-more').onclick = () => openPin('stamp');

// El PIN se envía solo con la cuarta cifra: los sellos se eligen antes.
function changeCount(step) {
  pin.count = Math.min(pin.max, Math.max(1, pin.count + step));
  renderPin();
}
$('pin-less').onclick = () => changeCount(-1);
$('pin-more').onclick = () => changeCount(1);

function pressKey(key) {
  if (pin.busy || pin.ended) return;
  if (key === 'del') pin.digits = pin.digits.slice(0, -1);
  else if (pin.digits.length < 4) { pin.digits += key; pin.error = null; }
  if (pin.digits.length === 4) submitPin();
  else renderPin();
}

$('pin').onkeydown = event => {
  if (/^[0-9]$/.test(event.key)) pressKey(event.key);
  else if (event.key === 'Backspace') pressKey('del');
};
$('pin').oncancel = event => { if (pin.busy) event.preventDefault(); };
$('pin-close').onclick = () => { if (!pin.busy) $('pin').close(); };

async function submitPin() {
  const { rpc: name, done } = ACTIONS[pin.action];
  const count = pin.count;
  pin.busy = true;
  renderPin();
  let data;
  try {
    data = await rpc(name, {
      ...(withoutCard() ? { p_business_slug: slug } : credentials(me)), ...pin.args,
      ...(givesStamps() ? { p_count: count } : {}), p_pin: pin.digits,
    });
  } catch (error) {
    console.error(error);
    data = { ok: false, error: 'network' };
  }
  pin.busy = false;
  pin.digits = '';

  if (data.ok) {
    if (withoutCard()) {
      remember(data.card_id, data.card_token);
      $('register').reset();
      fillPrefixes($('prefix'));
      recovering = false;
    }
    notice = () => done({ ...data, count });
    freshStamps = givesStamps() && !data.recovered ? count : 0;
    setCard(data);
    $('pin').close();
    render();
    return;
  }
  if (data.error === 'invalid_card' || data.error === 'unknown_business') {
    $('pin').close();
    card = null;
    return load();
  }
  pin.error = data.error;
  pin.ended = data.error !== 'wrong_pin';
  renderPin();
  // La tarjeta pudo cambiar (p. ej. el sello entró pero se cortó la conexión), o el
  // negocio sus ajustes mientras el cliente se registraba.
  if (pin.ended) (me ? refresh() : reloadBusiness()).then(render, () => {});
}

async function reloadBusiness() {
  const found = await rpc('get_business', { p_business_slug: slug });
  if (found) setBusiness(found);
}

// ---------- Ofertas ----------

$('switch').onchange = async event => {
  const enabled = event.target.checked;
  event.target.disabled = true;
  $('switch-error').textContent = '';
  try {
    const data = await rpc('set_offers', { ...credentials(me), p_enabled: enabled, p_lang: lang });
    if (data.ok) setCard(data);
    else await refresh();
  } catch (error) {
    console.error(error);
    $('switch-error').textContent = t('network');
  } finally {
    event.target.disabled = false;
    render(); // deja el interruptor como esté de verdad en el servidor
  }
};

$('unsub-confirm').onclick = async event => {
  event.target.disabled = true;
  try {
    const data = await rpc('unsubscribe_offers', { p_token: unsubscribe.token });
    unsubscribe.done = data.ok;
    unsubscribe.failed = data.ok ? null : 'unsub_invalid';
    if (card) card.offers = card.offers && !data.ok;
  } catch (error) {
    console.error(error);
    unsubscribe.failed = 'network';
  } finally {
    event.target.disabled = false;
    render();
  }
};
$('unsub-close').onclick = async () => {
  unsubscribe = null;
  if (me) await refresh().catch(error => console.error(error));
  render();
};

// ---------- Guardar mi tarjeta ----------

const cardHash = () => `#c=${me.id}.${me.token}`;
const recoveryLink = () => cardUrl(slug) + cardHash();

$('save').onclick = () => {
  $('save-link').value = recoveryLink();
  $('save-notice').textContent = '';
  $('save-share').hidden = !navigator.share;
  $('save-copy').classList.toggle('btn-secondary', Boolean(navigator.share));
  $('save-dialog').showModal();
};
$('save-close').onclick = () => $('save-dialog').close();
$('save-share').onclick = () =>
  navigator.share({ title: `${business.name} · ${t('save_button')}`, url: recoveryLink() }).catch(() => {});
$('save-copy').onclick = async () => {
  try {
    await navigator.clipboard.writeText(recoveryLink());
    $('save-notice').textContent = t('save_copied');
  } catch {
    $('save-link').select();
    $('save-notice').textContent = t('save_copy_manual');
  }
};

// ---------- Arranque ----------

function startCard() {
  applySavedTheme();
  initLang($('lang'), '', () => {
    fillPrefixes($('prefix'));
    render();
    renderPin();
    if (card) refresh().then(render, () => {}); // guarda el idioma en la tarjeta
  });
  fillPrefixes($('prefix'));
  $('retry').onclick = load;
  load();
}

function startLanding() {
  $('page').hidden = true;
  $('landing').hidden = false;
  initLang($('landing-lang'), '', renderLanding);
  renderLanding();
}

// Al volver a la pestaña la tarjeta puede estar anticuada.
document.addEventListener('visibilitychange', () => {
  if (document.visibilityState === 'visible' && card && !status && !$('pin').open) {
    notice = null;
    refresh().then(render, () => {});
  }
});
if (slug) startCard();
else startLanding();
