// Tema visual de cada negocio. Los colores base y los derivados por defecto
// (identidad de Bumerán) están en css/base.css; aquí se sobrescriben.

// Listas cerradas: las mismas que las restricciones de sql/01_schema.sql.
export const TITLE_FONTS = ['Cinzel', 'Cormorant Garamond', 'DM Serif Display', 'Fraunces',
  'Josefin Sans', 'Marcellus', 'Montserrat', 'Outfit', 'Playfair Display'];
export const BODY_FONTS = ['EB Garamond', 'Karla', 'Lato', 'Manrope', 'Marcellus', 'Marcellus SC',
  'Montserrat', 'Nunito Sans', 'Work Sans'];
// Cada uno es un archivo de img/icons/ y tiene su nombre en js/i18n.js (icon_...).
export const STAMP_ICONS = ['cup', 'scissors', 'polish', 'comb', 'star', 'heart', 'leaf', 'bolt'];

const SANS = new Set(['Josefin Sans', 'Karla', 'Lato', 'Manrope', 'Montserrat', 'Nunito Sans', 'Outfit', 'Work Sans']);
// Grosores que se piden a Google Fonts; las que no están aquí solo tienen el normal o basta con él.
const WEIGHTS = {
  'Cinzel': '600;700', 'Cormorant Garamond': '600;700', 'Fraunces': '600;700',
  'Josefin Sans': '600;700', 'Montserrat': '400;600;700', 'Outfit': '600;700', 'Playfair Display': '600;700',
};

const stack = font => `'${font}', ${SANS.has(font) ? 'system-ui, sans-serif' : 'Georgia, serif'}`;
// Para PIN, cifras y errores: las versalitas se leen peor, así que se usa la versión normal.
const plainFont = font => (font === 'Marcellus SC' ? 'Marcellus' : font);

function loadFonts(theme) {
  const families = [...new Set([theme.font_title, plainFont(theme.font_body), theme.font_body])]
    .map(font => `family=${font.replaceAll(' ', '+')}${WEIGHTS[font] ? `:wght@${WEIGHTS[font]}` : ''}`);
  const href = `https://fonts.googleapis.com/css2?${families.join('&')}&display=swap`;
  if ([...document.styleSheets].some(sheet => sheet.href === href)
    || document.querySelector(`link[href="${href}"]`)) return;
  document.head.append(Object.assign(document.createElement('link'), { rel: 'stylesheet', href }));
}

const channels = hex => [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16));
const alpha = (hex, opacity) => `rgb(${channels(hex).join(' ')} / ${opacity})`;
const darken = (hex, amount) => `rgb(${channels(hex).map(c => Math.round(c * amount)).join(' ')})`;

// Contraste WCAG entre dos colores (1 a 21).
export function contrast(a, b) {
  const [light, dark] = [a, b].map(hex => {
    const [r, g, bl] = channels(hex).map(c => {
      const v = c / 255;
      return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4;
    });
    return 0.2126 * r + 0.7152 * g + 0.0722 * bl;
  }).sort((x, y) => y - x);
  return (light + 0.05) / (dark + 0.05);
}

function variables(theme) {
  const { color_primary: primary, color_secondary: secondary } = theme;
  return {
    '--bg': theme.color_bg,
    '--surface': theme.color_surface,
    '--primary': primary,
    '--secondary': secondary,
    '--text': theme.color_text,
    '--on-primary': contrast('#FFFFFF', primary) >= 3 ? '#fff' : '#1c1c1c',
    '--primary-press': darken(primary, 0.807),
    '--backdrop': alpha(primary, 0.55),
    '--line': alpha(secondary, 0.5),
    '--line-soft': alpha(secondary, 0.4),
    '--highlight': alpha(secondary, 0.25),
    '--title': stack(theme.font_title),
    '--body': theme.font_body === 'Marcellus SC' ? `'Marcellus SC', ${stack('Marcellus')}` : stack(theme.font_body),
    '--plain': stack(plainFont(theme.font_body)),
    '--stamp-icon': `url("${new URL(`../img/icons/${theme.stamp_icon}.svg`, import.meta.url)}")`,
    '--zigzag': `url("data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' width='12' height='8'%3E%3Cpath d='M0 6l6-4 6 4' fill='none' stroke='%23${primary.slice(1)}' stroke-width='2'/%3E%3C/svg%3E")`,
  };
}

// Pinta un elemento (la página entera o una vista previa) con un tema.
// Sin tema, vuelve al de Bumerán.
export function applyTheme(node, theme) {
  if (theme) {
    for (const [name, value] of Object.entries(variables(theme))) node.style.setProperty(name, value);
    loadFonts(theme);
  } else node.removeAttribute('style');
  if (node === document.documentElement) {
    document.querySelector('meta[name="theme-color"]').content = getComputedStyle(node).getPropertyValue('--bg').trim();
  }
}
