// Animación de la portada, adaptada de la original de Carla: un bumerán sale volando entre
// ondas NFC, hace un bucle y vuelve para posarse como la tilde de "bumerán".
import { ACCENT, WORD, WORD_WIDTH, boomerang, svg } from './logo.js';

export const DURATION = 3500;
const SIZE = 0.8;                       // tamaño del nombre dentro del dibujo
const BASE = 26;                        // línea base del nombre
const START = -22;                      // altura de la que sale el bumerán
const REST = Math.PI;                   // en reposo, con el codo arriba
const LEFT = -WORD_WIDTH * SIZE / 2;
const TARGET = { x: LEFT + ACCENT.x * SIZE, y: BASE + ACCENT.y * SIZE, scale: ACCENT.scale * SIZE };

const clamp = x => Math.max(0, Math.min(1, x));
const between = (time, from, to) => (time - from) / (to - from);
const out = x => 1 - (1 - clamp(x)) ** 3;
const inOut = x => (clamp(x) < 0.5 ? 4 * clamp(x) ** 3 : 1 - (2 - 2 * clamp(x)) ** 3 / 2);
const back = x => 1 + 2.2 * (clamp(x) - 1) ** 3 + 1.2 * (clamp(x) - 1) ** 2;

// Dónde está el bumerán en cada momento
function pose(time) {
  if (time < 1050) { // aparece y coge impulso
    const w = inOut(between(time, 750, 1050));
    return { x: -18 * w, y: START + 6 * w, turn: REST - 0.3 - 0.6 * w, depth: 0, thickness: 1,
      scale: Math.max(0.001, back(between(time, 150, 750))), stretch: 0.08 * w };
  }
  if (time < 2650) { // bucle: se aleja y vuelve
    const f = inOut(between(time, 1050, 2650)), angle = 2 * Math.PI * f, depth = (1 - Math.cos(angle)) / 2;
    return { x: -18 * (1 - f) + 150 * Math.sin(angle), y: START + 6 * (1 - f) - 88 * depth - 18 * Math.sin(angle),
      turn: REST - 0.9 + 6 * Math.PI * f, depth, thickness: 1, scale: 1 - 0.6 * depth, stretch: 0.08 * (1 - clamp(f * 8)) };
  }
  const c = between(time, 2650, 3250), e = out(c); // se posa como tilde
  return { x: TARGET.x * e, y: START + (TARGET.y - START) * e, turn: REST - 0.9 + (ACCENT.turn - REST + 0.9) * back(c),
    depth: 0, thickness: 1 + (ACCENT.thickness - 1) * e, scale: 1 + (TARGET.scale - 1) * e, stretch: 0 };
}

const place = ({ x, y, turn, scale, stretch }) => `translate(${x.toFixed(1)} ${y.toFixed(1)}) rotate(${(turn * 180 / Math.PI).toFixed(1)}) scale(${(scale * (1 + stretch)).toFixed(3)} ${(scale * (1 - stretch)).toFixed(3)})`;
const set = (node, values) => { for (const name in values) node.setAttribute(name, values[name]); };

export function createHero(stage) {
  const many = (tag, n, props) => Array.from({ length: n }, () => svg(tag, { opacity: 0, ...props }));
  const flying = boomerang();
  const rings = many('circle', 3, { class: 'ring', cy: START });
  const ghosts = many('path', 7, { class: 'tilde', d: flying });
  const sparks = many('line', 10, { class: 'spark' });
  const shadow = svg('ellipse', { class: 'shadow', cy: 74, ry: 6 });
  const word = svg('path', { class: 'ink', d: WORD });
  const body = svg('path', { class: 'ink' });
  stage.replaceChildren(...rings, shadow, ...ghosts, ...sparks, word, body);

  function draw(time) {
    const now = pose(time), appear = clamp(between(time, 150, 500));
    rings.forEach((ring, i) => {
      const r = between(time, i * 220, i * 220 + 1100);
      set(ring, { r: (20 + out(r) * 170).toFixed(1), opacity: r > 0 && r < 1 ? ((1 - r) * 0.45).toFixed(2) : 0 });
    });
    ghosts.forEach((ghost, i) => {
      const then = time - (i + 1) * 50;
      const visible = then > 1150 && then < 2650 && time < 2950;
      set(ghost, visible ? { transform: place(pose(then)), opacity: (0.42 - i * 0.055).toFixed(2) } : { opacity: 0 });
    });
    const landed = between(time, 2650, 3250);
    set(body, { d: now.thickness === 1 ? flying : boomerang(now.thickness), transform: place(now), opacity: appear });
    body.style.fill = landed >= 1 ? 'var(--accent)' : landed > 0.35 ? `color-mix(in srgb, var(--accent) ${Math.round(clamp(between(landed, 0.35, 0.9)) * 100)}%, var(--primary))` : '';
    set(shadow, { cx: now.x.toFixed(1), rx: (55 * now.scale * (1 - now.depth * 0.3)).toFixed(1),
      opacity: (appear * (1 - now.depth * 0.7) * (1 - out(between(time, 2650, 3050)))).toFixed(2) });
    const burst = between(time, 2980, 3450);
    sparks.forEach((spark, i) => {
      const angle = i / sparks.length * 2 * Math.PI, from = 20 + 26 * out(burst), to = from + 10 * (1 - clamp(burst));
      set(spark, { x1: TARGET.x + Math.cos(angle) * from, y1: TARGET.y + Math.sin(angle) * from,
        x2: TARGET.x + Math.cos(angle) * to, y2: TARGET.y + Math.sin(angle) * to, opacity: burst > 0 && burst < 1 ? 1 - burst : 0 });
    });
    const name = out(between(time, 2450, 3000));
    set(word, { opacity: name.toFixed(2), transform: `translate(${LEFT} ${(BASE + 14 * (1 - name)).toFixed(1)}) scale(${SIZE})` });
  }

  let frame;
  function play(onEnd) {
    cancelAnimationFrame(frame);
    let time = 0, last;
    const tick = now => {
      time += Math.min(50, now - (last ?? now)); // en un móvil lento va más despacio, pero no salta
      last = now;
      draw(Math.min(time, DURATION));
      if (time < DURATION) frame = requestAnimationFrame(tick);
      else onEnd?.();
    };
    frame = requestAnimationFrame(tick);
  }
  return { draw, play, finish: () => draw(DURATION) };
}
