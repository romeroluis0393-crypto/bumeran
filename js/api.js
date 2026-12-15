import { BASE_URL, SUPABASE_URL, SUPABASE_ANON_KEY } from './config.js';

export const configured = !SUPABASE_URL.includes('TU-PROYECTO') && SUPABASE_ANON_KEY !== 'TU-ANON-KEY';

// Llama a una función RPC. Lanza un error si no hay conexión o el servidor falla;
// los errores de negocio (PIN incorrecto, etc.) llegan como { ok: false, error }.
export async function rpc(name, args) {
  const res = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${name}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', apikey: SUPABASE_ANON_KEY },
    body: JSON.stringify(args),
    cache: 'no-store',
  });
  if (!res.ok) throw new Error(`${name}: HTTP ${res.status}`);
  return res.json();
}

export const logoUrl = path =>
  `${SUPABASE_URL}/storage/v1/object/public/logos/${path.split('/').map(encodeURIComponent).join('/')}`;

// Dirección pública de la tarjeta de un negocio (la que se graba en la pegatina NFC).
export const cardUrl = slug => `${BASE_URL}?n=${encodeURIComponent(slug)}`;
