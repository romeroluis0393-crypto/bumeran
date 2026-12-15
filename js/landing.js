// Portada de Bumerán: la web sin ?n=. Los textos están en js/i18n.js y los datos de
// contacto y del aviso legal, en js/config.js.
import * as config from './config.js'; // así, si falta algún dato en config.js, la web no se rompe
import { $, el } from './dom.js';
import { t } from './i18n.js';
import { previewNodes } from './view.js';

const value = key => String(config[key] ?? '').trim();

export function renderLanding() {
  $('home-sample').replaceChildren(...previewNodes({
    name: t('home_sample'), stamps_required: 10, reward_es: 'Café gratis', reward_en: 'Free coffee',
    theme: { monogram_style: 'circle', card_trim: 'none' },
  }));

  // Cada botón aparece solo si su dato está relleno
  const phone = value('CONTACT_PHONE').replace(/\D/g, '');
  const email = value('CONTACT_EMAIL');
  $('home-whatsapp').hidden = !phone;
  $('home-whatsapp').href = `https://wa.me/${phone}?text=${encodeURIComponent(t('home_message'))}`;
  $('home-email').hidden = !email;
  $('home-email').href = `mailto:${email}?subject=${encodeURIComponent('Bumerán')}`;
  $('contacto').hidden = $('home-cta').hidden = !phone && !email;

  const legal = [['home_legal_name', 'LEGAL_NAME'], ['home_legal_tax', 'LEGAL_TAX_ID'],
    ['home_legal_address', 'LEGAL_ADDRESS'], ['home_legal_email', 'LEGAL_EMAIL']].filter(([, key]) => value(key));
  $('home-legal').hidden = !legal.length;
  $('home-legal-data').replaceChildren(...legal.flatMap(([label, key]) => [el('dt', {}, t(label)), el('dd', {}, value(key))]));
}
