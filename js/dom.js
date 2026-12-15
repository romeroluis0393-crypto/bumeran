export const $ = id => document.getElementById(id);

// Crea un elemento. El texto va siempre como texto, nunca como HTML:
// los nombres los escriben los clientes y no son de fiar.
export function el(tag, props = {}, ...children) {
  const node = Object.assign(document.createElement(tag), props);
  node.append(...children);
  return node;
}

// localStorage puede estar bloqueado (navegación privada, ajustes del navegador).
export const store = {
  get(key) { try { return localStorage.getItem(key); } catch { return null; } },
  set(key, value) { try { localStorage.setItem(key, value); } catch { /* solo en memoria */ } },
  remove(key) { try { localStorage.removeItem(key); } catch { /* nada que borrar */ } },
};
