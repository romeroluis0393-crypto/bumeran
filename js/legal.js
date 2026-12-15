// Texto base de privacidad. Es una plantilla orientativa: cada negocio debe
// revisarla y puede cambiarla en su panel. Las líneas con "## " son títulos.
import { t } from './i18n.js';

export const PRIVACY = {
  es: `## Quién es el responsable de tus datos
{responsable}, con CIF/NIF {cif}, titular de {negocio}. Contacto: {email}.

## Qué datos guardamos
Tu nombre, tu teléfono móvil, el idioma, un código de tarjeta y las fechas de tus sellos y recompensas en {negocio}. Si recibes ofertas, también desde cuándo, qué texto te mostramos, cuándo te das de baja y cuándo te escribimos.

## Para qué los usamos
Para gestionar tu tarjeta de fidelidad y que puedas recuperarla si cambias de móvil. La base legal es la prestación del servicio que nos pides al crear la tarjeta.
También para enviarte ofertas de {negocio} por WhatsApp, solo en uno de estos dos casos:
Si las has aceptado, en el registro o con el interruptor de tu tarjeta. La base legal es tu consentimiento.
Si ya eres cliente, te avisamos de las ofertas al registrarte y no te negaste. En ese caso solo son de productos o servicios de {negocio} similares a los que ya has contratado. La base legal es nuestro interés legítimo en informar a nuestros clientes, como permite el artículo 21.2 de la Ley 34/2002 (LSSI).

## Darte de baja de las ofertas
En los dos casos puedes negarte cuando quieras, gratis, con el interruptor de tu tarjeta, con el enlace incluido en cada mensaje o escribiendo a {email}. Tu tarjeta seguirá funcionando igual.

## Cuánto tiempo los guardamos
Mientras tengas la tarjeta, o hasta que nos pidas eliminarla.

## Quién más puede verlos
No vendemos tus datos. Los tratan por cuenta nuestra los proveedores técnicos del servicio: Bumerán (programa de fidelidad) y Supabase (base de datos). Los mensajes se envían con WhatsApp. Otros negocios que usan Bumerán no pueden ver tu actividad en {negocio}.

## Tus derechos
Puedes pedir el acceso, la rectificación, la supresión, la limitación, la oposición o la portabilidad de tus datos escribiendo a {email}. También puedes reclamar ante la Agencia Española de Protección de Datos (www.aepd.es).`,

  en: `## Who is responsible for your data
{responsable}, tax ID {cif}, owner of {negocio}. Contact: {email}.

## What we store
Your name, mobile number, language, a card code, and the dates of your stamps and rewards at {negocio}. If you receive offers, also since when, the text we showed you, when you opt out and when we messaged you.

## What we use it for
To run your loyalty card and let you recover it if you change phone. The legal basis is providing the service you ask for when you create the card.
Also to send you offers from {negocio} on WhatsApp, only in one of these two cases:
If you agreed to them, when signing up or with the switch on your card. The legal basis is your consent.
If you are already a customer, we told you about the offers when you signed up and you did not refuse. In that case they are only for products or services from {negocio} similar to those you have already bought. The legal basis is our legitimate interest in keeping our customers informed, as allowed by article 21.2 of Spanish Law 34/2002 (LSSI).

## Opting out of offers
In both cases you can opt out at any time, free of charge, with the switch on your card, the link in every message, or by writing to {email}. Your card will keep working as usual.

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
