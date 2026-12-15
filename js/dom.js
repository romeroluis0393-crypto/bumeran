export const $ = id => document.getElementById(id);

// Crea un elemento. El texto va siempre como texto, nunca como HTML:
// los nombres los escriben los clientes y no son de fiar.
export function el(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children);
  return node;
}

// Código corto para distinguir a dos clientes con el mismo nombre. No da acceso a nada.
export const cardCode = id => id.slice(0, 6).toUpperCase();

// localStorage puede estar bloqueado (navegación privada, ajustes del navegador).
export const store = {
  get(key) { try { return localStorage.getItem(key); } catch { return null; } },
  set(key, value) { try { localStorage.setItem(key, value); } catch { /* solo en memoria */ } },
  remove(key) { try { localStorage.removeItem(key); } catch { /* nada que borrar */ } },
};
