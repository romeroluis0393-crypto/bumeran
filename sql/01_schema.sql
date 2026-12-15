-- ============================================================
-- Bumerán · 01 · Tablas, seguridad y funciones
-- Pegar ENTERO en Supabase > SQL Editor y pulsar Run (una sola vez).
-- Si algo falla no queda nada a medias: todo va en una transacción.
-- ============================================================
begin;

create extension if not exists pgcrypto with schema extensions;
create schema if not exists private;

-- ---------- Tablas ------------------------------------------

create table public.businesses (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (slug ~ '^[a-z0-9-]{2,40}$'),
  name text not null check (char_length(name) between 1 and 40),
  pin_hash text not null,
  stamps_required int not null default 10 check (stamps_required between 1 and 30),
  stamp_cooldown_min int not null default 720 check (stamp_cooldown_min between 0 and 10080),
  reward_es text not null default 'Recompensa' check (char_length(reward_es) between 1 and 60),
  reward_en text not null default 'Reward' check (char_length(reward_en) between 1 and 60),
  logo_path text,

  -- Tema visual. Los colores y fuentes por defecto son la identidad de Bumerán;
  -- css/base.css (:root) debe tener los mismos.
  tagline text check (char_length(tagline) between 1 and 60),
  color_bg        text not null default '#F1F2F3' check (color_bg        ~ '^#[0-9A-Fa-f]{6}$'),
  color_surface   text not null default '#FFFFFF' check (color_surface   ~ '^#[0-9A-Fa-f]{6}$'),
  color_primary   text not null default '#20242B' check (color_primary   ~ '^#[0-9A-Fa-f]{6}$'),
  color_secondary text not null default '#A9AFB8' check (color_secondary ~ '^#[0-9A-Fa-f]{6}$'),
  color_text      text not null default '#555C66' check (color_text      ~ '^#[0-9A-Fa-f]{6}$'),
  -- Listas cerradas de Google Fonts: las mismas que en js/theme.js.
  font_title text not null default 'Outfit' check (font_title in
    ('Cinzel', 'Cormorant Garamond', 'DM Serif Display', 'Fraunces', 'Josefin Sans',
     'Marcellus', 'Montserrat', 'Outfit', 'Playfair Display')),
  font_body text not null default 'Manrope' check (font_body in
    ('EB Garamond', 'Karla', 'Lato', 'Manrope', 'Marcellus', 'Marcellus SC', 'Montserrat',
     'Nunito Sans', 'Work Sans')),
  card_trim text not null default 'none' check (card_trim in ('none', 'zigzag')),             -- franja superior
  monogram_style text not null default 'circle' check (monogram_style in ('circle', 'wreath')),
  -- Cada valor es un archivo de img/icons/ y está en la lista de js/theme.js.
  stamp_icon text not null default 'star' check (stamp_icon in
    ('cup', 'scissors', 'polish', 'comb', 'star', 'heart', 'leaf', 'bolt')),
  -- Pie "con Bumerán". Solo se cambia desde Supabase, no desde el panel.
  show_powered_by boolean not null default true,

  -- Responsable de los datos. Sin los tres no se puede pedir consentimiento para ofertas.
  legal_name   text check (char_length(legal_name) between 1 and 120),
  legal_tax_id text check (char_length(legal_tax_id) between 1 and 30),
  legal_email  text check (char_length(legal_email) <= 120 and legal_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  privacy_es text check (char_length(privacy_es) between 1 and 20000), -- null = texto base de js/legal.js
  privacy_en text check (char_length(privacy_en) between 1 and 20000),

  -- Recuperar clientes por WhatsApp
  inactive_days    int not null default 30 check (inactive_days between 1 and 365),
  message_gap_days int not null default 30 check (message_gap_days between 1 and 365),
  message_es text not null default 'Hola, {nombre}: hace tiempo que no te vemos por {negocio}. ¡Nos encantará verte pronto!'
    check (char_length(message_es) between 1 and 600),
  message_en text not null default 'Hi {nombre}, it has been a while since your last visit to {negocio}. We would love to see you soon!'
    check (char_length(message_en) between 1 and 600),

  timezone text not null default 'Europe/Madrid',
  active boolean not null default true,
  created_at timestamptz not null default now()
);

-- Un teléfono = un cliente. Aquí solo está el teléfono (E.164); el resto va en cards.
create table public.customers (
  id uuid primary key default gen_random_uuid(),
  phone text not null unique check (phone ~ '^\+[1-9][0-9]{7,14}$'),
  created_at timestamptz not null default now()
);

-- La tarjeta de un cliente en un negocio, con su propia credencial: la de un
-- negocio no abre la de otro.
create table public.cards (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses,
  customer_id uuid not null references public.customers,
  name text not null check (char_length(name) between 1 and 40),
  lang text not null default 'es' check (lang in ('es', 'en')),
  token_hash bytea not null,
  created_at timestamptz not null default now(),
  unique (business_id, customer_id),
  unique (id, business_id)
);

-- Las claves dobles (card_id, business_id) impiden que una fila mezcle negocios.
create table public.redemptions (
  id bigint generated always as identity primary key,
  card_id uuid not null,
  business_id uuid not null,
  stamps_used int not null,
  reward_text text not null,
  created_at timestamptz not null default now(),
  unique (id, card_id),
  foreign key (card_id, business_id) references public.cards (id, business_id) on delete cascade
);

create table public.stamps (
  id bigint generated always as identity primary key,
  card_id uuid not null,
  business_id uuid not null,
  redemption_id bigint, -- null = sello activo
  created_at timestamptz not null default now(),
  foreign key (card_id, business_id) references public.cards (id, business_id) on delete cascade,
  foreign key (redemption_id, card_id) references public.redemptions (id, card_id) on delete cascade
);

-- Consentimiento para ofertas. Cada alta es una fila nueva: queda el historial.
create table public.offer_consents (
  id bigint generated always as identity primary key,
  card_id uuid not null,
  business_id uuid not null,
  granted_at timestamptz not null default now(),
  revoked_at timestamptz,               -- null = activo
  text_version text not null,
  accepted_text text not null,          -- lo que leyó el cliente, tal cual
  unsubscribe_token uuid not null unique default gen_random_uuid(),
  foreign key (card_id, business_id) references public.cards (id, business_id) on delete cascade
);
create unique index on public.offer_consents (card_id) where revoked_at is null;

-- WhatsApp preparados desde el panel.
create table public.offer_messages (
  id bigint generated always as identity primary key,
  card_id uuid not null,
  business_id uuid not null,
  created_at timestamptz not null default now(),
  foreign key (card_id, business_id) references public.cards (id, business_id) on delete cascade
);

create table public.business_users (
  user_id uuid references auth.users on delete cascade,
  business_id uuid references public.businesses on delete cascade,
  primary key (user_id, business_id)
);

-- card_id null = intento al registrarse o recuperar una tarjeta.
create table public.pin_failures (
  id bigint generated always as identity primary key,
  business_id uuid not null references public.businesses on delete cascade,
  card_id uuid references public.cards on delete cascade,
  created_at timestamptz not null default now()
);

create index on public.cards (customer_id);
create index on public.stamps (card_id, created_at);
create index on public.stamps (business_id, created_at);
create index on public.redemptions (card_id);
create index on public.redemptions (business_id, created_at);
create index on public.offer_messages (card_id, created_at);
create index on public.pin_failures (business_id, created_at);

-- RLS activado y SIN políticas: acceso directo denegado para todos.
alter table public.businesses     enable row level security;
alter table public.customers      enable row level security;
alter table public.cards          enable row level security;
alter table public.redemptions    enable row level security;
alter table public.stamps         enable row level security;
alter table public.offer_consents enable row level security;
alter table public.offer_messages enable row level security;
alter table public.business_users enable row level security;
alter table public.pin_failures   enable row level security;

revoke all on public.businesses, public.customers, public.cards, public.redemptions, public.stamps,
  public.offer_consents, public.offer_messages, public.business_users, public.pin_failures
  from anon, authenticated;

-- ---------- Funciones internas (no accesibles desde la API) --

create function private.hash_token(p_token text) returns bytea
language sql immutable set search_path = '' as $$
  select sha256(convert_to(p_token, 'UTF8'))
$$;

-- Devuelve la tarjeta si la credencial es válida EN ESE negocio, y bloquea la
-- fila: dos peticiones a la vez no dan dos sellos.
create function private.auth_card(p_business uuid, p_card uuid, p_token text) returns public.cards
language sql security definer set search_path = '' as $$
  select c.* from public.cards c
   where c.id = p_card and c.business_id = p_business and c.token_hash = private.hash_token(p_token)
   for update
$$;

-- Teléfono en E.164, o null si no es válido. Admite espacios, 00 y prefijo escrito a mano.
create function private.to_e164(p_prefix text, p_number text) returns text
language plpgsql immutable set search_path = '' as $$
declare v text := regexp_replace(coalesce(p_number, ''), '[^0-9+]', '', 'g');
        v_prefix text := regexp_replace(coalesce(p_prefix, ''), '[^0-9]', '', 'g');
begin
  if v like '+%' then v := substr(v, 2);
  elsif v like '00%' then v := substr(v, 3);
  elsif v_prefix = '' then return null;
  -- El 0 inicial nacional no se marca desde fuera (en Italia sí forma parte del número)
  elsif v_prefix = '39' then v := v_prefix || v;
  else v := v_prefix || regexp_replace(v, '^0', '');
  end if;
  v := regexp_replace(v, '^440', '44'); -- +44 (0)7...
  if v !~ '^[1-9][0-9]{7,14}$' then return null; end if;
  if v like '34%' and v !~ '^34[67][0-9]{8}$' then return null; end if; -- móvil español
  return '+' || v;
end $$;

-- 40 fallos en una hora o 100 en un día: se paran registros, recuperaciones y
-- tarjetas sin sellos. Cambiar el PIN borra los fallos y levanta ambos topes.
create function private.business_locked(p_business uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select count(*) >= 100 or count(*) filter (where created_at > now() - interval '1 hour') >= 40
    from public.pin_failures
   where business_id = p_business and created_at > now() - interval '24 hours'
$$;

-- Devuelve null si el PIN es correcto; si no, un código de error.
-- No lanza excepciones: desharían también el registro del fallo.
-- p_card es null al registrarse o recuperar.
create function private.check_pin(b public.businesses, p_card uuid, p_pin text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_recent int; v_day int;
begin
  if p_card is not null then
    select count(*) filter (where created_at > now() - interval '10 minutes'), count(*)
      into v_recent, v_day from public.pin_failures
     where business_id = b.id and card_id = p_card and created_at > now() - interval '24 hours';
    if v_recent >= 5 or v_day >= 15 then return 'pin_locked'; end if;
  end if;

  if p_card is null or not exists (select 1 from public.stamps where card_id = p_card) then
    -- De uno en uno: lanzar muchos intentos a la vez no esquiva el tope.
    perform pg_advisory_xact_lock(hashtextextended(b.id::text, 0));
    if private.business_locked(b.id) then return 'business_locked'; end if;
  end if;

  if extensions.crypt(p_pin, b.pin_hash) = b.pin_hash then
    delete from public.pin_failures where business_id = b.id and card_id = p_card;
    return null;
  end if;
  insert into public.pin_failures (business_id, card_id) values (b.id, p_card);
  return 'wrong_pin';
end $$;

create function private.offers_enabled(b public.businesses) returns boolean
language sql immutable set search_path = '' as $$
  select b.legal_name is not null and b.legal_tax_id is not null and b.legal_email is not null
$$;

-- Texto de la casilla de ofertas. Si lo cambias, sube la versión en grant_offers.
create function private.offers_text(b public.businesses, p_lang text) returns text
language sql immutable set search_path = '' as $$
  select case when p_lang = 'en' then 'I want to receive offers from ' || b.name || ' on WhatsApp'
              else 'Quiero recibir ofertas de ' || b.name || ' por WhatsApp' end
$$;

create function private.grant_offers(b public.businesses, p_card uuid, p_lang text) returns void
language sql security definer set search_path = '' as $$
  insert into public.offer_consents (card_id, business_id, text_version, accepted_text)
  select p_card, b.id, 'v1-' || p_lang, private.offers_text(b, p_lang)
   where private.offers_enabled(b)
  on conflict (card_id) where revoked_at is null do nothing
$$;

create function private.revoke_offers(p_card uuid) returns void
language sql security definer set search_path = '' as $$
  update public.offer_consents set revoked_at = now() where card_id = p_card and revoked_at is null
$$;

create function private.clean_lang(p_lang text) returns text
language sql immutable set search_path = '' as $$
  select case when p_lang = 'en' then 'en' else 'es' end
$$;

-- Datos públicos del negocio (nunca el hash del PIN).
create function private.business_json(b public.businesses) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('slug', b.slug, 'name', b.name, 'tagline', b.tagline,
    'logo_path', b.logo_path, 'stamps_required', b.stamps_required,
    'reward_es', b.reward_es, 'reward_en', b.reward_en,
    'show_powered_by', b.show_powered_by,
    'offers', jsonb_build_object('enabled', private.offers_enabled(b),
      'text_es', private.offers_text(b, 'es'), 'text_en', private.offers_text(b, 'en')),
    'theme', jsonb_build_object(
      'color_bg', b.color_bg, 'color_surface', b.color_surface, 'color_primary', b.color_primary,
      'color_secondary', b.color_secondary, 'color_text', b.color_text,
      'font_title', b.font_title, 'font_body', b.font_body, 'card_trim', b.card_trim,
      'monogram_style', b.monogram_style, 'stamp_icon', b.stamp_icon))
$$;

create function private.card_json(b public.businesses, p_card uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true,
    'name', (select name from public.cards where id = p_card),
    'business', private.business_json(b),
    'stamps', count(*) filter (where redemption_id is null),
    'reward_ready', count(*) filter (where redemption_id is null) >= b.stamps_required,
    'next_stamp_at', max(created_at) + make_interval(mins => b.stamp_cooldown_min),
    'offers', exists (select 1 from public.offer_consents where card_id = p_card and revoked_at is null),
    'server_now', now())
  from public.stamps where card_id = p_card
$$;

create function private.my_business_ids() returns setof uuid
language sql stable security definer set search_path = '' as $$
  select business_id from public.business_users where user_id = auth.uid()
$$;

-- El negocio, si el usuario con sesión iniciada es su dueño; si no, error.
create function private.my_business(p_business_id uuid) returns public.businesses
language plpgsql stable security definer set search_path = '' as $$
declare b public.businesses;
begin
  select * into b from public.businesses
   where id = p_business_id and id in (select private.my_business_ids());
  if not found then raise exception 'forbidden'; end if;
  return b;
end $$;

-- Tarjetas a las que se puede escribir: consentimiento activo en ESE negocio, sin
-- visitas en inactive_days y sin mensaje en message_gap_days.
create function private.inactive_cards(b public.businesses)
returns table (card_id uuid, last_visit timestamptz)
language sql stable security definer set search_path = '' as $$
  select c.id, v.last_visit
    from public.cards c
    join public.offer_consents o on o.card_id = c.id and o.revoked_at is null
    cross join lateral (select greatest(
      (select max(created_at) from public.stamps where card_id = c.id),
      (select max(created_at) from public.redemptions where card_id = c.id)) as last_visit) v
   where c.business_id = b.id
     and v.last_visit < now() - make_interval(days => b.inactive_days)
     and not exists (select 1 from public.offer_messages m
                      where m.card_id = c.id
                        and m.created_at > now() - make_interval(days => b.message_gap_days))
$$;

-- ---------- RPC del cliente ----------------------------------

create function public.get_business(p_business_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select private.business_json(b) from public.businesses b
   where b.slug = p_business_slug and b.active
$$;

create function public.get_privacy(p_business_slug text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('business', private.business_json(b),
    'legal_name', b.legal_name, 'legal_tax_id', b.legal_tax_id, 'legal_email', b.legal_email,
    'privacy_es', b.privacy_es, 'privacy_en', b.privacy_en)
  from public.businesses b where b.slug = p_business_slug and b.active
$$;

-- Solo da formato: no consulta ninguna tabla ni dice si el teléfono existe.
create function public.normalize_phone(p_prefix text, p_number text) returns text
language sql immutable security definer set search_path = '' as $$
  select private.to_e164(p_prefix, p_number)
$$;

-- Registro con el PIN del personal. Teléfono nuevo en este negocio: crea la tarjeta
-- con su primer sello. Teléfono con tarjeta: la recupera, sin sello.
-- Hasta que el PIN es correcto, la respuesta es la misma en ambos casos.
create function public.join_business(p_business_slug text, p_name text, p_phone text,
                                     p_pin text, p_offers boolean, p_lang text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; v_phone text := private.to_e164(null, p_phone);
        v_name text := btrim(p_name); v_lang text := private.clean_lang(p_lang);
        v_token text := encode(extensions.gen_random_bytes(32), 'hex');
        v_err text; v_customer uuid; v_card uuid; v_recovered boolean;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  if v_name is null or char_length(v_name) not between 1 and 40 then
    return jsonb_build_object('ok', false, 'error', 'invalid_name'); end if;
  if v_phone is null then return jsonb_build_object('ok', false, 'error', 'invalid_phone'); end if;

  v_err := private.check_pin(b, null, p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;

  -- El "do update" no cambia nada: devuelve la fila existente y la bloquea.
  insert into public.customers (phone) values (v_phone)
  on conflict (phone) do update set phone = excluded.phone returning id into v_customer;

  update public.cards set token_hash = private.hash_token(v_token)
   where business_id = b.id and customer_id = v_customer returning id into v_card;
  v_recovered := found;
  if not v_recovered then
    insert into public.cards (business_id, customer_id, name, lang, token_hash)
    values (b.id, v_customer, v_name, v_lang, private.hash_token(v_token)) returning id into v_card;
    insert into public.stamps (card_id, business_id) values (v_card, b.id);
  end if;
  if p_offers then perform private.grant_offers(b, v_card, v_lang); end if;

  return private.card_json(b, v_card)
    || jsonb_build_object('card_id', v_card, 'card_token', v_token, 'recovered', v_recovered);
end $$;

-- Recuperar con teléfono + PIN. La credencial cambia: el móvil anterior y su
-- enlace dejan de valer.
create function public.recover_card(p_business_slug text, p_phone text, p_pin text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; v_phone text := private.to_e164(null, p_phone);
        v_token text := encode(extensions.gen_random_bytes(32), 'hex'); v_err text; v_card uuid;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  if v_phone is null then return jsonb_build_object('ok', false, 'error', 'invalid_phone'); end if;

  v_err := private.check_pin(b, null, p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;

  update public.cards c set token_hash = private.hash_token(v_token)
    from public.customers u
   where u.id = c.customer_id and u.phone = v_phone and c.business_id = b.id returning c.id into v_card;
  if not found then return jsonb_build_object('ok', false, 'error', 'no_card'); end if;
  return private.card_json(b, v_card)
    || jsonb_build_object('card_id', v_card, 'card_token', v_token, 'recovered', true);
end $$;

create function public.get_card(p_business_slug text, p_card_id uuid, p_card_token text, p_lang text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; c public.cards;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  c := private.auth_card(b.id, p_card_id, p_card_token);
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'invalid_card'); end if;
  -- El idioma elegido decide en cuál se le escribe por WhatsApp.
  update public.cards set lang = private.clean_lang(p_lang)
   where id = c.id and lang <> private.clean_lang(p_lang);
  return private.card_json(b, c.id);
end $$;

create function public.add_stamp(p_business_slug text, p_card_id uuid, p_card_token text, p_pin text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; c public.cards; v_count int; v_last timestamptz; v_err text;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  c := private.auth_card(b.id, p_card_id, p_card_token);
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'invalid_card'); end if;

  select count(*) filter (where redemption_id is null), max(created_at)
    into v_count, v_last from public.stamps where card_id = c.id;
  if v_count >= b.stamps_required then
    return jsonb_build_object('ok', false, 'error', 'reward_pending'); end if;
  if v_last > now() - make_interval(mins => b.stamp_cooldown_min) then
    return jsonb_build_object('ok', false, 'error', 'too_soon'); end if;

  v_err := private.check_pin(b, c.id, p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;

  insert into public.stamps (card_id, business_id) values (c.id, b.id);
  return private.card_json(b, c.id);
end $$;

create function public.redeem_reward(p_business_slug text, p_card_id uuid, p_card_token text, p_pin text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; c public.cards; v_count int; v_err text; v_red bigint;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  c := private.auth_card(b.id, p_card_id, p_card_token);
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'invalid_card'); end if;

  select count(*) into v_count from public.stamps where card_id = c.id and redemption_id is null;
  if v_count < b.stamps_required then
    return jsonb_build_object('ok', false, 'error', 'not_enough_stamps'); end if;

  v_err := private.check_pin(b, c.id, p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;

  insert into public.redemptions (card_id, business_id, stamps_used, reward_text)
  values (c.id, b.id, v_count, b.reward_es) returning id into v_red;
  update public.stamps set redemption_id = v_red where card_id = c.id and redemption_id is null;
  return private.card_json(b, c.id);
end $$;

-- Interruptor de ofertas de la tarjeta.
create function public.set_offers(p_business_slug text, p_card_id uuid, p_card_token text,
                                  p_enabled boolean, p_lang text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; c public.cards;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  c := private.auth_card(b.id, p_card_id, p_card_token);
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'invalid_card'); end if;
  if p_enabled then perform private.grant_offers(b, c.id, private.clean_lang(p_lang));
  else perform private.revoke_offers(c.id);
  end if;
  return private.card_json(b, c.id);
end $$;

-- Baja desde el enlace de un WhatsApp, sin tarjeta ni PIN. Solo sirve para darse de baja.
create function public.unsubscribe_offers(p_token uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare v_card uuid;
begin
  select card_id into v_card from public.offer_consents where unsubscribe_token = p_token;
  if found then perform private.revoke_offers(v_card); end if;
  return jsonb_build_object('ok', v_card is not null);
end $$;

-- ---------- RPC del panel ------------------------------------

create function public.admin_my_businesses() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]')
  from public.businesses where id in (select private.my_business_ids())
$$;

-- El teléfono solo aparece en clientes con consentimiento activo en este negocio.
create function public.admin_overview(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
        v_today date := (now() at time zone b.timezone)::date; v_from date := v_today - 29; v_stats jsonb;
begin
  -- is_first = primer sello de esa tarjeta (cliente nuevo)
  with visits as (
    select card_id, (created_at at time zone b.timezone)::date as day,
           row_number() over (partition by card_id order by created_at, id) = 1 as is_first
      from public.stamps where business_id = b.id
  ), recent as (
    select * from visits where day >= v_from
  ), days as (
    select day, count(*) filter (where is_first)     as new_customers,
                count(*) filter (where not is_first) as return_visits
      from recent group by day
  )
  select jsonb_build_object(
    'new_30d',       (select count(distinct card_id) from recent where is_first),
    'returning_30d', (select count(distinct card_id) from recent where not is_first),
    'per_day',       (select coalesce(jsonb_agg(d order by d.day), '[]') from days d))
    into v_stats;

  return v_stats || jsonb_build_object(
    'settings', private.business_json(b) || jsonb_build_object(
      'stamp_cooldown_min', b.stamp_cooldown_min,
      'legal_name', b.legal_name, 'legal_tax_id', b.legal_tax_id, 'legal_email', b.legal_email,
      'privacy_es', b.privacy_es, 'privacy_en', b.privacy_en,
      'inactive_days', b.inactive_days, 'message_gap_days', b.message_gap_days,
      'message_es', b.message_es, 'message_en', b.message_en),
    'today', v_today,
    'pin_failures_24h', (select count(*) from public.pin_failures
       where business_id = b.id and created_at > now() - interval '24 hours'),
    'locked_now', private.business_locked(b.id),
    'customers_total', (select count(*) from public.cards where business_id = b.id),
    'redemptions_30d', (select count(*) from public.redemptions
       where business_id = b.id and (created_at at time zone b.timezone)::date >= v_from),
    'customers', (select coalesce(jsonb_agg(t order by t.last_visit desc nulls last), '[]') from (
       select c.id as card_id, c.name, o.id is not null as offers,
              case when o.id is not null and s.last_stamp is not null then u.phone end as phone,
              greatest(s.last_stamp, r.last_redemption) as last_visit,
              s.active as stamps, r.total as redemptions
         from public.cards c
         join public.customers u on u.id = c.customer_id
         left join public.offer_consents o on o.card_id = c.id and o.revoked_at is null
         cross join lateral (select max(created_at) as last_stamp,
                                    count(*) filter (where redemption_id is null) as active
                               from public.stamps where card_id = c.id) s
         cross join lateral (select max(created_at) as last_redemption, count(*) as total
                               from public.redemptions where card_id = c.id) r
        where c.business_id = b.id
        order by 5 desc nulls last limit 2000) t));
end $$;

-- Cambiar el PIN borra los fallos anteriores (eran contra el PIN viejo): levanta
-- el tope por hora y el diario, y apaga el aviso del panel.
create function public.admin_set_pin(p_business_id uuid, p_new_pin text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  if p_new_pin is null or p_new_pin !~ '^[0-9]{4}$' then raise exception 'invalid_pin'; end if;
  update public.businesses set pin_hash = extensions.crypt(p_new_pin, extensions.gen_salt('bf'))
   where id = b.id;
  delete from public.pin_failures where business_id = b.id;
end $$;

create function public.admin_update_settings(p_business_id uuid, p_stamps_required int,
  p_cooldown_min int, p_reward_es text, p_reward_en text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  update public.businesses set
    stamps_required = p_stamps_required, stamp_cooldown_min = p_cooldown_min,
    reward_es = btrim(p_reward_es), reward_en = btrim(p_reward_en)
  where id = b.id;
end $$;

-- Los valores permitidos los validan las restricciones de la tabla.
create function public.admin_update_theme(p_business_id uuid,
  p_color_bg text, p_color_surface text, p_color_primary text, p_color_secondary text,
  p_color_text text, p_font_title text, p_font_body text, p_card_trim text,
  p_monogram_style text, p_stamp_icon text, p_tagline text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  update public.businesses set
    color_bg = p_color_bg, color_surface = p_color_surface, color_primary = p_color_primary,
    color_secondary = p_color_secondary, color_text = p_color_text,
    font_title = p_font_title, font_body = p_font_body, card_trim = p_card_trim,
    monogram_style = p_monogram_style, stamp_icon = p_stamp_icon,
    tagline = nullif(btrim(p_tagline), '')
  where id = b.id;
end $$;

create function public.admin_set_logo(p_business_id uuid, p_path text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  if p_path is not null and p_path not like p_business_id::text || '/%' then
    raise exception 'invalid_path'; end if;
  update public.businesses set logo_path = p_path where id = b.id;
end $$;

create function public.admin_update_legal(p_business_id uuid, p_legal_name text,
  p_legal_tax_id text, p_legal_email text, p_privacy_es text, p_privacy_en text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  update public.businesses set
    legal_name = nullif(btrim(p_legal_name), ''), legal_tax_id = nullif(btrim(p_legal_tax_id), ''),
    legal_email = nullif(btrim(p_legal_email), ''),
    privacy_es = nullif(btrim(p_privacy_es), ''), privacy_en = nullif(btrim(p_privacy_en), '')
  where id = b.id;
end $$;

create function public.admin_update_campaign(p_business_id uuid, p_inactive_days int,
  p_message_gap_days int, p_message_es text, p_message_en text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  update public.businesses set
    inactive_days = p_inactive_days, message_gap_days = p_message_gap_days,
    message_es = btrim(p_message_es), message_en = btrim(p_message_en)
  where id = b.id;
end $$;

create function public.admin_inactive(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  return (select coalesce(jsonb_agg(t order by t.last_visit), '[]') from (
    select c.id as card_id, c.name, i.last_visit
      from private.inactive_cards(b) i join public.cards c on c.id = i.card_id
     order by i.last_visit limit 500) t);
end $$;

-- Vuelve a comprobarlo todo en el momento del envío (el cliente pudo darse de baja
-- con el panel abierto), lo anota y devuelve los datos para abrir WhatsApp.
create function public.admin_prepare_message(p_business_id uuid, p_card_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id); v_id bigint;
begin
  perform 1 from public.cards where id = p_card_id and business_id = b.id for update;
  if not exists (select 1 from private.inactive_cards(b) where card_id = p_card_id) then
    return jsonb_build_object('ok', false, 'error', 'not_eligible'); end if;
  insert into public.offer_messages (card_id, business_id) values (p_card_id, b.id) returning id into v_id;
  return (select jsonb_build_object('ok', true, 'message_id', v_id, 'phone', u.phone, 'name', c.name,
                   'lang', c.lang, 'unsubscribe_token', o.unsubscribe_token,
                   'message', case when c.lang = 'en' then b.message_en else b.message_es end)
            from public.cards c
            join public.customers u on u.id = c.customer_id
            join public.offer_consents o on o.card_id = c.id and o.revoked_at is null
           where c.id = p_card_id);
end $$;

-- "No lo he enviado": el cliente vuelve a la lista.
create function public.admin_undo_message(p_business_id uuid, p_message_id bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  delete from public.offer_messages
   where id = p_message_id and business_id = b.id and created_at > now() - interval '24 hours';
end $$;

-- El negocio puede dar de baja a quien se lo pida; nunca de alta.
create function public.admin_revoke_offers(p_business_id uuid, p_card_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  perform 1 from public.cards where id = p_card_id and business_id = b.id;
  if not found then raise exception 'forbidden'; end if;
  perform private.revoke_offers(p_card_id);
end $$;

-- Derecho de supresión: borra la tarjeta de ESTE negocio y, en cascada, sus sellos,
-- canjes, consentimientos, mensajes y PIN fallidos. Si el cliente no tiene tarjeta
-- en ningún otro negocio, borra también su teléfono. No dice si la tiene.
create function public.admin_delete_customer(p_business_id uuid, p_card_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id); v_customer uuid;
begin
  select customer_id into v_customer from public.cards where id = p_card_id and business_id = b.id;
  if not found then raise exception 'forbidden'; end if;
  perform 1 from public.customers where id = v_customer for update; -- por si se registra a la vez en otro
  delete from public.cards where id = p_card_id;
  delete from public.customers u
   where u.id = v_customer and not exists (select 1 from public.cards where customer_id = u.id);
end $$;

-- ---------- Permisos -----------------------------------------

revoke execute on all functions in schema private from public, anon, authenticated;
revoke execute on function public.get_business, public.get_privacy, public.normalize_phone,
  public.join_business, public.recover_card, public.get_card, public.add_stamp, public.redeem_reward,
  public.set_offers, public.unsubscribe_offers,
  public.admin_my_businesses, public.admin_overview, public.admin_set_pin,
  public.admin_update_settings, public.admin_update_theme, public.admin_set_logo,
  public.admin_update_legal, public.admin_update_campaign, public.admin_inactive,
  public.admin_prepare_message, public.admin_undo_message, public.admin_revoke_offers,
  public.admin_delete_customer
  from public, anon, authenticated;

grant execute on function public.get_business, public.get_privacy, public.normalize_phone,
  public.join_business, public.recover_card, public.get_card, public.add_stamp, public.redeem_reward,
  public.set_offers, public.unsubscribe_offers to anon, authenticated;
grant execute on function public.admin_my_businesses, public.admin_overview, public.admin_set_pin,
  public.admin_update_settings, public.admin_update_theme, public.admin_set_logo,
  public.admin_update_legal, public.admin_update_campaign, public.admin_inactive,
  public.admin_prepare_message, public.admin_undo_message, public.admin_revoke_offers,
  public.admin_delete_customer to authenticated;

-- La política de los logos necesita llamar a esta función.
grant usage on schema private to authenticated;
grant execute on function private.my_business_ids to authenticated;

-- ---------- Logos (Storage) ----------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('logos', 'logos', true, 1048576, array['image/png','image/jpeg','image/webp']);

-- Cada dueño solo gestiona la carpeta de su negocio.
create policy "logos del negocio" on storage.objects for all to authenticated
using (bucket_id = 'logos' and (storage.foldername(name))[1]
       in (select id::text from private.my_business_ids() as id))
with check (bucket_id = 'logos' and (storage.foldername(name))[1]
       in (select id::text from private.my_business_ids() as id));

commit;

-- Que la API vea las funciones nuevas al momento.
notify pgrst, 'reload schema';
