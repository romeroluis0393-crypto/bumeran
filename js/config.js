// Dirección pública de la web, acabada en "/". Es el ÚNICO sitio donde se define.
export const BASE_URL = 'https://bumeran.eu/';

// Supabase > Project Settings > API Keys (y Data API para la URL).
// Estos dos valores son públicos por diseño: pueden estar en GitHub.
// NUNCA pongas aquí la clave "service_role" ni una "secret key" (sb_secret_...).
export const SUPABASE_URL = 'https://umtuvrqoptmgcqtzoxag.supabase.co';
export const SUPABASE_ANON_KEY = 'sb_publishable_2JWxokDP1-ZNJ5-9ddHVGQ_C4aSKm47';   // "anon public" o "publishable key"

// Contacto de la portada. Si dejas uno vacío, su botón no aparece.

export const CONTACT_EMAIL = 'romeroluis0393@gmail.com';
export const CONTACT_PHONE = '+34 675 434 044';   // WhatsApp, con prefijo: '+61 448 676 561'
// Aviso legal de la portada. Está oculto mientras todo esté vacío.
export const LEGAL_NAME = '';      // nombre y apellidos, o empresa
export const LEGAL_TAX_ID = '';    // NIF
export const LEGAL_ADDRESS = '';   // domicilio
export const LEGAL_EMAIL = '';