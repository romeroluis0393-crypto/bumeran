// Piezas visuales comunes a la tarjeta del cliente y a la vista previa del panel.
import { logoUrl } from './api.js';
import { el } from './dom.js';
import { t, lang } from './i18n.js';
import { wordmark } from './logo.js';

export const BRAND = 'Bumerán';

// Logo del negocio o, si no hay, monograma provisional con su inicial.
export function logoOrMonogram(business) {
  return business.logo_path
    ? el('img', { className: 'logo', src: logoUrl(business.logo_path), alt: business.name })
    : monogram(business);
}

export function monogram(business) {
  const node = el('div', { className: `mono ${business.theme.monogram_style}` },
    el('span', {}, [...business.name][0].toUpperCase()));
  node.setAttribute('aria-hidden', 'true');
  return node;
}

export const brandNodes = business => [
  el('div', {}, logoOrMonogram(business)),
  el('h1', {}, business.name),
  ...(business.tagline ? [el('p', { className: 'tagline' }, business.tagline)] : []),
];

// Cabecera de la plataforma, para las pantallas sin negocio.
export const platformNodes = (root, subtitle) => [
  el('img', { className: 'platform-icon', src: `${root}img/bumeran.svg`, alt: '' }),
  el('h1', {}, BRAND),
  ...(subtitle ? [el('p', { className: 'tagline' }, subtitle)] : []),
];

// fresh: cuántos de los últimos sellos acaban de añadirse
export const stampNodes = (n, total, fresh = 0) => Array.from({ length: total }, (_, i) =>
  el('div', { className: `stamp${i < n ? ' full' : ''}${i < n && i >= n - fresh ? ' fresh' : ''}` }));

// Pie "con bumerán", todo en el color del negocio
export const poweredNodes = () => [el('span', {}, t('powered_by')), wordmark()];

// Frases con la recompensa. Si sigue siendo la genérica ("Recompensa"), se usa
// otra frase para no decir "Recompensa: Recompensa".
export function rewardText(key, business) {
  const reward = business[`reward_${lang}`];
  const generic = reward === t('reward_default');
  return t(generic ? `${key}_generic` : key, { reward, total: business.stamps_required });
}

// Tarjeta de ejemplo para el editor de tema.
export function previewNodes(business) {
  const total = business.stamps_required;
  const n = Math.ceil(total * 0.6);
  return [
    el('div', { className: 'brand' }, ...brandNodes(business)),
    el('div', { className: 'panel card' },
      ...(business.theme.card_trim === 'zigzag' ? [el('div', { className: 'zigzag' })] : []),
      el('div', { className: 'watermark' }, monogram(business)),
      el('p', { className: 'hello' }, t('hello', { name: 'Ana' })),
      el('p', { className: 'count' }, `${n}/${total}`),
      el('div', { className: 'stamps' }, ...stampNodes(n, total)),
      el('p', { className: 'reward' }, rewardText('reward_next', business)),
      el('span', { className: 'btn' }, t('add_stamp')),
      el('span', { className: 'btn btn-link' }, t('save_button'))),
    ...(business.show_powered_by ? [el('p', { className: 'powered' }, ...poweredNodes())] : []),
  ];
}
