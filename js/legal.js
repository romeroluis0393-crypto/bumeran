// Texto base de privacidad. Es una plantilla orientativa: cada negocio debe
// revisarla y puede cambiarla en su panel. Las líneas con "## " son títulos.
import { t } from './i18n.js';

export const PRIVACY = {
  es: `## Quién es el responsable de tus datos
{responsable}, con CIF/NIF {cif}, titular de {negocio}. Contacto: {email}.

## Qué datos guardamos
Tu nombre, tu teléfono móvil, el idioma, y las fechas de tus sellos y recompensas en {negocio}. Si aceptas recibir ofertas, también cuándo lo aceptaste, qué texto aceptaste, cuándo te das de baja y cuándo te escribimos.

## Para qué los usamos
Para gestionar tu tarjeta de fidelidad y que puedas recuperarla si cambias de móvil. La base legal es la prestación del servicio que nos pides al crear la tarjeta.
Solo si lo aceptas aparte, para enviarte ofertas de {negocio} por WhatsApp. La base legal es tu consentimiento.

## Darte de baja de las ofertas
Puedes hacerlo cuando quieras con el interruptor de tu tarjeta, con el enlace incluido en cada mensaje o escribiendo a {email}. Tu tarjeta seguirá funcionando igual.

## Cuánto tiempo los guardamos
Mientras tengas la tarjeta, o hasta que nos pidas eliminarla.

## Quién más puede verlos
No vendemos tus datos. Los tratan por cuenta nuestra los proveedores técnicos del servicio: Bumerán (programa de fidelidad) y Supabase (base de datos). Los mensajes se envían con WhatsApp. Otros negocios que usan Bumerán no pueden ver tu actividad en {negocio}.

## Tus derechos
Puedes pedir el acceso, la rectificación, la supresión, la limitación, la oposición o la portabilidad de tus datos escribiendo a {email}. También puedes reclamar ante la Agencia Española de Protección de Datos (www.aepd.es).`,

  en: `## Who is responsible for your data
{responsable}, tax ID {cif}, owner of {negocio}. Contact: {email}.

## What we store
Your name, mobile number, language, and the dates of your stamps and rewards at {negocio}. If you agree to receive offers, also when you agreed, the text you agreed to, when you opt out and when we messaged you.

## What we use it for
To run your loyalty card and let you recover it if you change phone. The legal basis is providing the service you ask for when you create the card.
Only if you agree separately, to send you offers from {negocio} on WhatsApp. The legal basis is your consent.

## Opting out of offers
You can opt out at any time with the switch on your card, the link in every message, or by writing to {email}. Your card will keep working as usual.

## How long we keep it
For as long as you have the card, or until you ask us to delete it.

## Who else can see it
We do not sell your data. The technical providers of the service process it on our behalf: Bumerán (loyalty programme) and Supabase (database). Messages are sent with WhatsApp. Other businesses using Bumerán cannot see your activity at {negocio}.

## Your rights
You can request access, rectification, erasure, restriction, objection or portability of your data by writing to {email}. You can also complain to the Spanish Data Protection Agency (www.aepd.es).`,
};

// info: respuesta de get_privacy
export function fillPrivacy(text, info) {
  const values = {
    responsable: info.legal_name, cif: info.legal_tax_id, email: info.legal_email, negocio: info.business.name,
  };
  return text.replace(/\{(responsable|cif|email|negocio)\}/g, (_, key) => values[key] || t('privacy_missing'));
}
