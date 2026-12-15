// Añadir la tarjeta a la pantalla de inicio. Cada negocio se instala con su nombre, su
// icono y su dirección (?n=slug).
import { SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';
import { logoUrl } from './api.js';
import { $, store } from './dom.js';

// El iPhone hay que reconocerlo por su nombre: no hay otra forma de saber que una app
// guardada allí no comparte datos con Safari.
const IOS = /iPhone|iPad|iPod/.test(navigator.userAgent)
  || (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
const ANDROID = /Android/.test(navigator.userAgent);
const standalone = () => navigator.standalone === true || matchMedia('(display-mode: standalone)').matches;

let key = null;        // dónde se recuerda que se cerró la sugerencia
let cardHash = null;   // función que devuelve "#c=..." con la clave de la tarjeta
let prompt = null;     // instalación directa, cuando Android la ofrece

function link(rel, href) {
  const node = document.querySelector(`link[rel="${rel}"]`)
    ?? document.head.appendChild(Object.assign(document.createElement('link'), { rel }));
  if (node.href !== href) node.href = href;
}

// Prepara la página para que el móvil la guarde con los datos de este negocio.
export function setupInstall(business, getHash) {
  key = `bumeran.install.${business.slug}`;
  cardHash = getHash;
  document.querySelector('meta[name="apple-mobile-web-app-title"]').content = business.name;
  const base = new URL('.', location.href.split(/[?#]/)[0]).href;
  link('apple-touch-icon', business.app_icon_path ? logoUrl(business.app_icon_path) : `${base}img/app/apple-touch-icon.png`);
  // En iPhone no hay manifest a propósito: el icono guarda la dirección que se ve en ese
  // momento, con la clave de la tarjeta, y el manifest la sustituiría por otra sin ella.
  if (!IOS) {
    link('manifest', `${SUPABASE_URL}/rest/v1/rpc/get_manifest?${new URLSearchParams({
      p_business_slug: business.slug, p_base: base, apikey: SUPABASE_ANON_KEY })}`);
  }
}

export const canSuggest = () => (IOS || ANDROID) && !standalone() && !store.get(key);

function dismiss() {
  store.set(key, '1');
  $('install').hidden = true;
}

const showHash = hash => history.replaceState(null, '', location.pathname + location.search + hash);

$('install-dismiss').onclick = dismiss;
$('install-open').onclick = async () => {
  if (prompt) {
    const event = prompt;
    prompt = null; // solo se puede usar una vez
    event.prompt();
    if ((await event.userChoice).outcome === 'accepted') dismiss();
    return;
  }
  $('install-ios').hidden = !IOS;
  $('install-android').hidden = IOS;
  // Mientras se ven las instrucciones, la dirección lleva la clave para que el icono la guarde.
  if (IOS) showHash(cardHash());
  $('install-dialog').showModal();
};
$('install-close').onclick = () => $('install-dialog').close();
$('install-dialog').onclose = () => { if (IOS) showHash(''); };

addEventListener('beforeinstallprompt', event => {
  event.preventDefault();
  prompt = event;
});
addEventListener('appinstalled', dismiss);
