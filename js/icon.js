// Icono de la app de cada negocio: 512×512, con su logo o, si no tiene, con el icono de su
// sello. Se dibuja en el panel del dueño y se guarda junto al logo.
import { logoUrl } from './api.js';
import { contrast } from './theme.js';

const SIZE = 512;
const SAFE = SIZE * 0.78;   // Android recorta en círculo: todo lo importante va dentro

// El nombre del archivo resume lo que se ha dibujado: si cambia, toca redibujar.
export async function iconPath(id, { logo_path: logo, theme }) {
  const source = JSON.stringify(['v1', ...(logo
    ? [logo, theme.color_surface] : [theme.stamp_icon, theme.color_primary])]);
  const hash = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(source));
  return `${id}/app-${[...new Uint8Array(hash)].slice(0, 8).map(b => b.toString(16).padStart(2, '0')).join('')}.png`;
}

async function load(src) {
  const image = new Image();
  image.crossOrigin = 'anonymous';
  image.src = src;
  await image.decode();
  return image;
}

function canvas() {
  const node = document.createElement('canvas');
  node.width = node.height = SIZE;
  return [node, node.getContext('2d')];
}

// Centra la imagen de modo que su diagonal quepa en el círculo seguro.
function place(context, image, width, height) {
  const scale = SAFE / Math.hypot(width, height);
  context.drawImage(image, (SIZE - width * scale) / 2, (SIZE - height * scale) / 2, width * scale, height * scale);
}

// Si el logo trae su propio fondo liso, se extiende a todo el icono.
function logoBackground(image) {
  const [, context] = canvas();
  context.drawImage(image, 0, 0, SIZE, SIZE);
  const corners = [[2, 2], [SIZE - 3, 2], [2, SIZE - 3], [SIZE - 3, SIZE - 3]]
    .map(([x, y]) => [...context.getImageData(x, y, 1, 1).data]);
  const [first] = corners;
  const flat = corners.every(corner => corner[3] === 255 && corner.every((value, i) => Math.abs(value - first[i]) < 12));
  return flat ? `rgb(${first.slice(0, 3).join(' ')})` : null;
}

export async function drawIcon({ logo_path: logo, theme }) {
  const [node, context] = canvas();
  if (logo) {
    const image = await load(logoUrl(logo));
    context.fillStyle = logoBackground(image) ?? theme.color_surface;
    context.fillRect(0, 0, SIZE, SIZE);
    place(context, image, image.naturalWidth, image.naturalHeight);
  } else {
    const svg = await (await fetch(new URL(`../img/icons/${theme.stamp_icon}.svg`, import.meta.url))).text();
    const icon = await load(`data:image/svg+xml,${encodeURIComponent(svg.replace('<svg ', `<svg width="${SIZE}" height="${SIZE}" `))}`);
    const [shape, ink] = canvas();
    place(ink, icon, SIZE, SIZE);
    ink.globalCompositeOperation = 'source-in';
    ink.fillStyle = contrast('#FFFFFF', theme.color_primary) >= 3 ? '#fff' : '#1c1c1c';
    ink.fillRect(0, 0, SIZE, SIZE);
    context.fillStyle = theme.color_primary;
    context.fillRect(0, 0, SIZE, SIZE);
    context.drawImage(shape, 0, 0);
  }
  return new Promise((resolve, reject) =>
    node.toBlob(blob => (blob ? resolve(blob) : reject(new Error('icon'))), 'image/png'));
}
