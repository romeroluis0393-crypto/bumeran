// Selector de prefijo. La validación y el formato final los hace el servidor
// (normalize_phone); quien no encuentre su país puede escribir el número con +.
import { el } from './dom.js';
import { lang } from './i18n.js';

const COUNTRIES = {
  ES: 34, GB: 44, DE: 49, FR: 33, IT: 39, PT: 351, NL: 31, BE: 32, IE: 353, SE: 46, NO: 47, DK: 45,
  FI: 358, IS: 354, CH: 41, AT: 43, LU: 352, PL: 48, CZ: 420, SK: 421, HU: 36, RO: 40, BG: 359,
  GR: 30, HR: 385, SI: 386, RS: 381, LT: 370, LV: 371, EE: 372, UA: 380, RU: 7, TR: 90, MA: 212,
  DZ: 213, TN: 216, SN: 221, NG: 234, US: 1, CA: 1, MX: 52, AR: 54, BR: 55, CL: 56, CO: 57, VE: 58,
  PE: 51, EC: 593, BO: 591, PY: 595, UY: 598, CU: 53, DO: 1, HN: 504, NI: 505, GT: 502, SV: 503,
  CR: 506, PA: 507, CN: 86, IN: 91, PK: 92, BD: 880, PH: 63, JP: 81, KR: 82, AU: 61, NZ: 64,
  IL: 972, AE: 971, SA: 966, EG: 20, ZA: 27, GI: 350, AD: 376, MT: 356, CY: 357,
};

// España primero; el resto, por orden alfabético en el idioma elegido.
export function fillPrefixes(select) {
  const chosen = select.value || 'ES';
  const names = new Intl.DisplayNames([lang], { type: 'region' });
  const rest = Object.keys(COUNTRIES).filter(code => code !== 'ES')
    .sort((a, b) => names.of(a).localeCompare(names.of(b), lang));
  select.replaceChildren(...['ES', ...rest].map(code =>
    el('option', { value: code }, `+${COUNTRIES[code]} ${names.of(code)}`)));
  select.value = chosen;
}

export const prefixOf = select => `+${COUNTRIES[select.value]}`;

// +34612345678 -> +34 612 345 678, para poder revisarlo de un vistazo.
export function prettyPhone(phone) {
  const code = Object.values(COUNTRIES).map(String).sort((a, b) => b.length - a.length)
    .find(prefix => phone.startsWith(`+${prefix}`)) ?? '';
  const rest = phone.slice(1 + code.length).replace(/(\d{3})(?=\d{2})/g, '$1 ');
  return `+${code} ${rest}`;
}
