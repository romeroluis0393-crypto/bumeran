-- ============================================================
-- Bumerán · 05 · Actualización de una base de datos que YA está en uso
-- Pegar ENTERO en Supabase > SQL Editor y pulsar Run.
-- Conserva todos los datos: negocios, clientes, sellos, canjes y consentimientos.
-- Todo va en una transacción: si algo falla, no cambia nada. Se puede repetir.
-- En una instalación nueva NO hace falta: 01_schema.sql ya lo incluye.
-- ============================================================
begin;

-- ---------- Columnas nuevas ---------------------------------

alter table public.businesses
  add column if not exists max_stamps_per_visit int not null default 3 check (max_stamps_per_visit between 1 and 10),
  add column if not exists pin_reminder_days int not null default 7 check (pin_reminder_days between 1 and 365),
  add column if not exists offers_mode text not null default 'consent' check (offers_mode in ('consent', 'existing_customer')),
  add column if not exists app_icon_path text,
  add column if not exists pin_changed_at timestamptz;

-- No se sabe cuándo se cambió el PIN actual: se cuenta desde el alta del negocio.
update public.businesses set pin_changed_at = created_at where pin_changed_at is null;
alter table public.businesses alter column pin_changed_at set default now(),
                              alter column pin_changed_at set not null;

-- Los sellos de una misma visita comparten visit_id. Cada sello anterior es una visita.
alter table public.stamps add column if not exists visit_id uuid not null default gen_random_uuid();

alter table public.cards add column if not exists code text
  check (code ~ '^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$');

-- ---------- Funciones que cambian de parámetros --------------

drop function if exists private.grant_offers(public.businesses, uuid, text);
drop function if exists public.join_business(text, text, text, text, boolean, text);
drop function if exists public.add_stamp(text, uuid, text, text);
drop function if exists public.admin_update_settings(uuid, int, int, text, text);

-- ---------- Funciones internas ------------------------------

-- Código corto de la tarjeta, sin caracteres que se confundan (0/O, 1/I/L).
-- Solo sirve para distinguir clientes: no da acceso a nada.
create or replace function private.new_card_code(p_business uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_code text; v_letters constant text := '23456789ABCDEFGHJKMNPQRSTUVWXYZ';
begin
  loop
    select string_agg(substr(v_letters, 1 + get_byte(r.bytes, i) % 31, 1), '')
      into v_code from (select extensions.gen_random_bytes(6) as bytes) r, generate_series(0, 5) i;
    exit when not exists (select 1 from public.cards where business_id = p_business and code = v_code);
  end loop;
  return v_code;
end $$;

-- Sellos que se pueden dar ahora: ni más que el máximo por visita ni más de dos
-- tarjetas llenas acumuladas.
create or replace function private.max_count(b public.businesses, p_active bigint) returns int
language sql immutable set search_path = '' as $$
  select greatest(0, least(b.max_stamps_per_visit, b.stamps_required * 2 - p_active))::int
$$;

-- Texto de la casilla o interruptor para ACEPTAR ofertas. Si lo cambias, sube la
-- versión en grant_offers.
create or replace function private.offers_text(b public.businesses, p_lang text) returns text
language sql immutable set search_path = '' as $$
  select case when p_lang = 'en'
    then 'Tell me about offers and treats from ' || b.name || ' on WhatsApp. I can opt out at any time.'
    else 'Avísame de ofertas y regalos de ' || b.name || ' por WhatsApp. Puedo darme de baja cuando quiera.' end
$$;

-- Modo "existing_customer" (art. 21.2 LSSI): aviso del registro y casilla para NEGARSE.
-- Si los cambias, sube la versión en grant_offers.
create or replace function private.offers_notice(b public.businesses, p_lang text) returns text
language sql immutable set search_path = '' as $$
  select case when p_lang = 'en'
    then b.name || ' will send you offers on WhatsApp for products or services similar to those you have already bought there. If you do not want to receive them, tick this box.'
    else b.name || ' te enviará por WhatsApp ofertas de productos o servicios similares a los que ya has contratado allí. Si no quieres recibirlas, marca esta casilla.' end
$$;

create or replace function private.offers_refuse(p_lang text) returns text
language sql immutable set search_path = '' as $$
  select case when p_lang = 'en' then 'I do not want to receive offers' else 'No quiero recibir ofertas' end
$$;

-- Apunta a un cliente a las ofertas con el texto exacto que se le ha mostrado.
-- p_mode indica la base legal: 'consent' o 'existing_customer' (21.2 LSSI).
create or replace function private.grant_offers(b public.businesses, p_card uuid, p_lang text, p_mode text) returns void
language sql security definer set search_path = '' as $$
  insert into public.offer_consents (card_id, business_id, text_version, accepted_text)
  select p_card, b.id,
         case when p_mode = 'existing_customer' then 'lssi-21.2-v1-' else 'v2-' end || p_lang,
         case when p_mode = 'existing_customer'
              then private.offers_notice(b, p_lang) || ' [ ] ' || private.offers_refuse(p_lang)
              else private.offers_text(b, p_lang) end
   where private.offers_enabled(b)
  on conflict (card_id) where revoked_at is null do nothing
$$;

-- Datos públicos del negocio (nunca el hash del PIN).
create or replace function private.business_json(b public.businesses) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('slug', b.slug, 'name', b.name, 'tagline', b.tagline,
    'logo_path', b.logo_path, 'app_icon_path', b.app_icon_path, 'stamps_required', b.stamps_required,
    'max_count_new', private.max_count(b, 0),
    'reward_es', b.reward_es, 'reward_en', b.reward_en,
    'show_powered_by', b.show_powered_by,
    'offers', jsonb_build_object('enabled', private.offers_enabled(b), 'mode', b.offers_mode,
      'text_es', private.offers_text(b, 'es'), 'text_en', private.offers_text(b, 'en'),
      'notice_es', private.offers_notice(b, 'es'), 'notice_en', private.offers_notice(b, 'en'),
      'refuse_es', private.offers_refuse('es'), 'refuse_en', private.offers_refuse('en')),
    'theme', jsonb_build_object(
      'color_bg', b.color_bg, 'color_surface', b.color_surface, 'color_primary', b.color_primary,
      'color_secondary', b.color_secondary, 'color_text', b.color_text,
      'font_title', b.font_title, 'font_body', b.font_body, 'card_trim', b.card_trim,
      'monogram_style', b.monogram_style, 'stamp_icon', b.stamp_icon))
$$;

create or replace function private.card_json(b public.businesses, p_card uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('ok', true,
    'name', (select name from public.cards where id = p_card),
    'code', (select code from public.cards where id = p_card),
    'business', private.business_json(b),
    'stamps', count(*) filter (where redemption_id is null),
    'max_count', private.max_count(b, count(*) filter (where redemption_id is null)),
    'reward_ready', count(*) filter (where redemption_id is null) >= b.stamps_required,
    'next_stamp_at', max(created_at) + make_interval(mins => b.stamp_cooldown_min),
    'offers', exists (select 1 from public.offer_consents where card_id = p_card and revoked_at is null),
    'server_now', now())
  from public.stamps where card_id = p_card
$$;

-- ---------- RPC del cliente ----------------------------------

-- Manifest para instalar la tarjeta como app, con el nombre y el icono del negocio.
-- p_base es la dirección de la web que lo pide. El icono del negocio está en este servidor.
create or replace function public.get_manifest(p_business_slug text, p_base text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', p_base || '?n=' || b.slug, 'start_url', p_base || '?n=' || b.slug,
    'scope', p_base, 'name', b.name, 'short_name', b.name, 'lang', 'es', 'display', 'standalone',
    'background_color', b.color_bg, 'theme_color', b.color_bg,
    'icons', (select jsonb_agg(jsonb_build_object('src', i.src, 'type', 'image/png', 'sizes', '512x512', 'purpose', p))
                from (select case when b.app_icon_path is null then p_base || 'img/app/icon-512.png'
                                  else '/storage/v1/object/public/logos/' || b.app_icon_path end as src) i,
                     unnest(array['any', 'maskable']) p))
  from public.businesses b where b.slug = p_business_slug and b.active
$$;

-- Registro con el PIN del personal. Teléfono nuevo en este negocio: crea la tarjeta
-- con los sellos de su primera visita. Teléfono con tarjeta: la recupera, sin sellos.
-- Hasta que el PIN es correcto, la respuesta es la misma en ambos casos.
-- p_offers: el cliente recibirá ofertas. p_offers_mode: qué texto vio; si el negocio ha
-- cambiado de modo mientras tanto, no se le apunta.
create or replace function public.join_business(p_business_slug text, p_name text, p_phone text,
  p_pin text, p_offers boolean, p_lang text, p_count int default 1, p_offers_mode text default 'consent')
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; v_phone text := private.to_e164(null, p_phone);
        v_name text := btrim(p_name); v_lang text := private.clean_lang(p_lang);
        v_token text := encode(extensions.gen_random_bytes(32), 'hex');
        v_visit uuid := gen_random_uuid();
        v_err text; v_customer uuid; v_card uuid; v_recovered boolean;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  if v_name is null or char_length(v_name) not between 1 and 40 then
    return jsonb_build_object('ok', false, 'error', 'invalid_name'); end if;
  if v_phone is null then return jsonb_build_object('ok', false, 'error', 'invalid_phone'); end if;
  if p_count is null or p_count not between 1 and private.max_count(b, 0) then
    return jsonb_build_object('ok', false, 'error', 'invalid_count'); end if;

  v_err := private.check_pin(b, null, p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;

  -- El "do update" no cambia nada: devuelve la fila existente y la bloquea.
  insert into public.customers (phone) values (v_phone)
  on conflict (phone) do update set phone = excluded.phone returning id into v_customer;

  update public.cards set token_hash = private.hash_token(v_token)
   where business_id = b.id and customer_id = v_customer returning id into v_card;
  v_recovered := found;
  if not v_recovered then
    insert into public.cards (business_id, customer_id, name, lang, token_hash, code)
    values (b.id, v_customer, v_name, v_lang, private.hash_token(v_token), private.new_card_code(b.id))
    returning id into v_card;
    insert into public.stamps (card_id, business_id, visit_id)
    select v_card, b.id, v_visit from generate_series(1, p_count);
  end if;
  -- Sin consentimiento expreso solo se apunta a clientes nuevos: quien recupera su
  -- tarjeta pudo haberse dado de baja.
  if p_offers and p_offers_mode = b.offers_mode and (b.offers_mode = 'consent' or not v_recovered) then
    perform private.grant_offers(b, v_card, v_lang, b.offers_mode);
  end if;

  return private.card_json(b, v_card)
    || jsonb_build_object('card_id', v_card, 'card_token', v_token, 'recovered', v_recovered);
end $$;

-- Una visita: uno o varios sellos. El tiempo de espera cuenta desde la última visita.
create or replace function public.add_stamp(p_business_slug text, p_card_id uuid, p_card_token text,
  p_pin text, p_count int default 1)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; c public.cards; v_count bigint; v_last timestamptz; v_err text;
        v_visit uuid := gen_random_uuid();
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  c := private.auth_card(b.id, p_card_id, p_card_token);
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'invalid_card'); end if;

  select count(*) filter (where redemption_id is null), max(created_at)
    into v_count, v_last from public.stamps where card_id = c.id;
  if p_count is null or p_count not between 1 and b.max_stamps_per_visit then
    return jsonb_build_object('ok', false, 'error', 'invalid_count'); end if;
  if p_count > private.max_count(b, v_count) then
    return jsonb_build_object('ok', false, 'error', 'stamp_limit'); end if;
  if v_last > now() - make_interval(mins => b.stamp_cooldown_min) then
    return jsonb_build_object('ok', false, 'error', 'too_soon'); end if;

  v_err := private.check_pin(b, c.id, p_pin);
  if v_err is not null then return jsonb_build_object('ok', false, 'error', v_err); end if;

  insert into public.stamps (card_id, business_id, visit_id)
  select c.id, b.id, v_visit from generate_series(1, p_count);
  return private.card_json(b, c.id);
end $$;

-- Gasta exactamente stamps_required sellos, los más antiguos. El resto sigue activo.
create or replace function public.redeem_reward(p_business_slug text, p_card_id uuid, p_card_token text, p_pin text)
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
  values (c.id, b.id, b.stamps_required, b.reward_es) returning id into v_red;
  update public.stamps set redemption_id = v_red where id in (
    select id from public.stamps where card_id = c.id and redemption_id is null
     order by created_at, id limit b.stamps_required);
  return private.card_json(b, c.id);
end $$;

-- Interruptor de ofertas de la tarjeta. Activarlo es siempre un consentimiento expreso.
create or replace function public.set_offers(p_business_slug text, p_card_id uuid, p_card_token text,
                                  p_enabled boolean, p_lang text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare b public.businesses; c public.cards;
begin
  select * into b from public.businesses where slug = p_business_slug and active;
  if not found then return jsonb_build_object('ok', false, 'error', 'unknown_business'); end if;
  c := private.auth_card(b.id, p_card_id, p_card_token);
  if c.id is null then return jsonb_build_object('ok', false, 'error', 'invalid_card'); end if;
  if p_enabled then perform private.grant_offers(b, c.id, private.clean_lang(p_lang), 'consent');
  else perform private.revoke_offers(c.id);
  end if;
  return private.card_json(b, c.id);
end $$;

-- ---------- RPC del panel ------------------------------------

-- El teléfono solo aparece en clientes que reciben ofertas de este negocio.
create or replace function public.admin_overview(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
        v_today date := (now() at time zone b.timezone)::date; v_from date := v_today - 29; v_stats jsonb;
begin
  -- Una visita puede tener varios sellos. is_first = primera visita (cliente nuevo)
  with visits as (
    select card_id, count(*) as stamps, (min(created_at) at time zone b.timezone)::date as day,
           row_number() over (partition by card_id order by min(created_at), min(id)) = 1 as is_first
      from public.stamps where business_id = b.id group by card_id, visit_id
  ), recent as (
    select * from visits where day >= v_from
  ), days as (
    select day, count(*) filter (where is_first)     as new_customers,
                count(*) filter (where not is_first) as return_visits,
                sum(stamps) as stamps
      from recent group by day
  )
  select jsonb_build_object(
    'visits_30d',    (select count(*) from recent),
    'stamps_30d',    (select coalesce(sum(stamps), 0) from recent),
    'new_30d',       (select count(distinct card_id) from recent where is_first),
    'returning_30d', (select count(distinct card_id) from recent where not is_first),
    'per_day',       (select coalesce(jsonb_agg(d order by d.day), '[]') from days d))
    into v_stats;

  return v_stats || jsonb_build_object(
    'settings', private.business_json(b) || jsonb_build_object(
      'stamp_cooldown_min', b.stamp_cooldown_min, 'max_stamps_per_visit', b.max_stamps_per_visit,
      'pin_reminder_days', b.pin_reminder_days,
      'legal_name', b.legal_name, 'legal_tax_id', b.legal_tax_id, 'legal_email', b.legal_email,
      'privacy_es', b.privacy_es, 'privacy_en', b.privacy_en,
      'inactive_days', b.inactive_days, 'message_gap_days', b.message_gap_days,
      'message_es', b.message_es, 'message_en', b.message_en),
    'today', v_today,
    'pin_age_days', v_today - (b.pin_changed_at at time zone b.timezone)::date,
    'pin_failures_24h', (select count(*) from public.pin_failures
       where business_id = b.id and created_at > now() - interval '24 hours'),
    'locked_now', private.business_locked(b.id),
    'customers_total', (select count(*) from public.cards where business_id = b.id),
    'redemptions_30d', (select count(*) from public.redemptions
       where business_id = b.id and (created_at at time zone b.timezone)::date >= v_from),
    'customers', (select coalesce(jsonb_agg(t order by t.last_visit desc nulls last), '[]') from (
       select c.id as card_id, c.code, c.name, o.id is not null as offers,
              case when o.id is not null and s.last_stamp is not null then u.phone end as phone,
              greatest(s.last_stamp, r.last_redemption) as last_visit,
              s.active as stamps, s.visits, r.total as redemptions
         from public.cards c
         join public.customers u on u.id = c.customer_id
         left join public.offer_consents o on o.card_id = c.id and o.revoked_at is null
         cross join lateral (select max(created_at) as last_stamp, count(distinct visit_id) as visits,
                                    count(*) filter (where redemption_id is null) as active
                               from public.stamps where card_id = c.id) s
         cross join lateral (select max(created_at) as last_redemption, count(*) as total
                               from public.redemptions where card_id = c.id) r
        where c.business_id = b.id
        order by last_visit desc nulls last limit 2000) t));
end $$;

-- Cambiar el PIN borra los fallos anteriores (eran contra el PIN viejo): levanta
-- el tope por hora y el diario, y apaga los avisos del panel. Repetir el actual no vale.
create or replace function public.admin_set_pin(p_business_id uuid, p_new_pin text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  if p_new_pin is null or p_new_pin !~ '^[0-9]{4}$' then raise exception 'invalid_pin'; end if;
  if extensions.crypt(p_new_pin, b.pin_hash) = b.pin_hash then raise exception 'same_pin'; end if;
  update public.businesses set pin_changed_at = now(),
         pin_hash = extensions.crypt(p_new_pin, extensions.gen_salt('bf'))
   where id = b.id;
  delete from public.pin_failures where business_id = b.id;
end $$;

-- Los dos últimos, si son null, se quedan como estaban.
create or replace function public.admin_update_settings(p_business_id uuid, p_stamps_required int,
  p_cooldown_min int, p_reward_es text, p_reward_en text,
  p_max_stamps_per_visit int default null, p_pin_reminder_days int default null)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  update public.businesses set
    stamps_required = p_stamps_required, stamp_cooldown_min = p_cooldown_min,
    reward_es = btrim(p_reward_es), reward_en = btrim(p_reward_en),
    max_stamps_per_visit = coalesce(p_max_stamps_per_visit, max_stamps_per_visit),
    pin_reminder_days = coalesce(p_pin_reminder_days, pin_reminder_days)
  where id = b.id;
end $$;

-- Icono de la app: lo genera el panel con el logo o, si no hay, con el icono del sello.
create or replace function public.admin_set_app_icon(p_business_id uuid, p_path text)
returns void language plpgsql security definer set search_path = '' as $$
declare b public.businesses := private.my_business(p_business_id);
begin
  if p_path is null or p_path !~ ('^' || b.id::text || '/app-[0-9a-z]{1,40}\.png$') then
    raise exception 'invalid_path'; end if;
  update public.businesses set app_icon_path = p_path where id = b.id;
end $$;

-- ---------- Código nuevo para las tarjetas que ya existen ----

do $$
declare v record;
begin
  for v in select id, business_id from public.cards where code is null loop
    update public.cards set code = private.new_card_code(v.business_id) where id = v.id;
  end loop;
end $$;
alter table public.cards alter column code set not null;
create unique index if not exists cards_business_code on public.cards (business_id, code);

-- ---------- Permisos -----------------------------------------

revoke execute on function private.new_card_code, private.max_count, private.offers_text,
  private.offers_notice, private.offers_refuse, private.grant_offers
  from public, anon, authenticated;
revoke execute on function public.get_manifest, public.join_business, public.add_stamp,
  public.admin_update_settings, public.admin_set_app_icon
  from public, anon, authenticated;
grant execute on function public.get_manifest, public.join_business, public.add_stamp to anon, authenticated;
grant execute on function public.admin_update_settings, public.admin_set_app_icon to authenticated;

commit;

-- Que la API vea las funciones nuevas al momento.
notify pgrst, 'reload schema';

-- Resumen: una fila por negocio. "sin_codigo" debe ser 0.
select b.slug, b.offers_mode, b.max_stamps_per_visit, b.pin_reminder_days,
       (select count(*) from public.cards c where c.business_id = b.id) as tarjetas,
       (select count(*) from public.stamps s where s.business_id = b.id) as sellos,
       (select count(*) from public.redemptions r where r.business_id = b.id) as canjes,
       (select count(*) from public.cards c where c.business_id = b.id and c.code is null) as sin_codigo
  from public.businesses b order by b.slug;
