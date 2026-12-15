-- ============================================================
-- Bumerán · 02 · Primeros negocios, ambos con PIN 1234
--   brista:          primer cliente, con su propio tema
--   peluqueria-demo: ejemplo con el tema por defecto y datos legales ficticios
-- Se puede ejecutar más de una vez: no pisa un negocio que ya exista.
-- ============================================================
insert into public.businesses (slug, name, pin_hash, tagline, reward_es, reward_en,
  color_bg, color_surface, color_primary, color_secondary, color_text,
  font_title, font_body, card_trim, monogram_style, stamp_icon)
values ('brista', 'Brista', extensions.crypt('1234', extensions.gen_salt('bf')),
  'Coffee · Kitchen · Vibes', 'Café gratis', 'Free coffee',
  '#E3E4DE', '#EDEFE9', '#48553C', '#A3AA9C', '#616E57',
  'Cinzel', 'Marcellus SC', 'zigzag', 'wreath', 'cup')
on conflict (slug) do nothing;

insert into public.businesses (slug, name, pin_hash, stamp_icon, legal_name, legal_tax_id, legal_email)
values ('peluqueria-demo', 'Peluquería Demo', extensions.crypt('1234', extensions.gen_salt('bf')),
  'scissors', 'Peluquería Demo, S. L. (ficticia)', 'B00000000', 'demo@example.com')
on conflict (slug) do nothing;

select slug, name, stamps_required, stamp_icon, color_primary, font_title
  from public.businesses order by slug;
