-- ============================================================
-- Bumerán · 03 · Comprobaciones (opcional, recomendado)
-- Crea dos negocios y clientes ficticios, prueba la lógica y lo deshace TODO.
-- Solo necesita 01 y se puede repetir cuando quieras: no toca negocios reales.
--   Todo bien  -> "Success. No rows returned"
--   Algo falla -> error en rojo que empieza por "FALLO:"
-- ============================================================
begin;

-- Ayudas temporales: desaparecen con el rollback del final.
create function pg_temp.login(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated')::text, true)
$$;
-- true si la orden falla con ese mensaje o código
create function pg_temp.fails(p_sql text, p_error text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then return p_error in (sqlerrm, sqlstate);
end $$;

do $$
declare
  a uuid; b uuid; own_a uuid := gen_random_uuid(); own_b uuid := gen_random_uuid();
  ana jsonb; eva jsonb; tom jsonb; ana_b jsonb; r jsonb; v_before jsonb; m jsonb;
  i int; v_name text; v_role text; v_denied boolean; v_unsub uuid;
  -- Teléfonos que no puede tener nadie: así no chocan con clientes reales
  ph_ana text := '+999000000001'; ph_eva text := '+999000000002'; ph_tom text := '+999000000003';
  theme text := $q$select public.admin_update_theme(%L, %L, '#ffffff', '#445566', '#778899', '#000000', %L, 'Lato', 'zigzag', 'wreath', %L, '  Mi lema ')$q$;
begin
  insert into public.businesses (slug, name, pin_hash)
  values ('prueba-a', 'Prueba A', extensions.crypt('1234', extensions.gen_salt('bf'))) returning id into a;
  insert into public.businesses (slug, name, pin_hash, legal_name, legal_tax_id, legal_email)
  values ('prueba-b', 'Prueba B', extensions.crypt('4321', extensions.gen_salt('bf')), 'B SL', 'B1', 'b@example.com') returning id into b;
  insert into auth.users (id, email) values (own_a, 'prueba-a@example.invalid'), (own_b, 'prueba-b@example.invalid');
  insert into public.business_users (user_id, business_id) values (own_a, a), (own_b, b);

  -- ===== Valores por defecto =====
  r := public.get_business('prueba-a');
  assert (r->>'stamps_required')::int = 10 and (r->>'show_powered_by')::boolean and r->>'reward_es' = 'Recompensa'
    and r->'theme'->>'color_primary' = '#20242B' and r->'theme'->>'stamp_icon' = 'star'
    and (select stamp_cooldown_min = 720 and inactive_days = 30 and message_gap_days = 30
           from public.businesses where id = a), 'FALLO: valores por defecto';
  assert not r ? 'pin_hash' and not public.get_privacy('prueba-a') ? 'pin_hash', 'FALLO: hash del PIN visible';

  -- ===== Acceso directo y permisos =====
  for v_name in select relname from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r'
      and relname in ('businesses','customers','cards','stamps','redemptions','offer_consents','offer_messages','business_users','pin_failures') loop
    assert (select relrowsecurity from pg_class where oid = format('public.%I', v_name)::regclass), format('FALLO: %s sin RLS', v_name);
    foreach v_role in array array['anon','authenticated'] loop
      v_denied := false;
      begin
        execute format('set local role %I', v_role);
        execute format('select 1 from public.%I limit 1', v_name);
      exception when insufficient_privilege then v_denied := true;
      end;
      reset role;
      assert v_denied, format('FALLO: %s puede leer %s', v_role, v_name);
    end loop;
  end loop;
  assert not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace
    and proname like 'admin\_%' and has_function_privilege('anon', oid, 'execute')), 'FALLO: anon usa funciones del panel';
  assert has_function_privilege('anon', 'public.join_business(text,text,text,text,boolean,text)', 'execute'), 'FALLO: anon no puede registrarse';
  assert not has_schema_privilege('anon', 'private', 'usage'), 'FALLO: anon entra en private';

  -- ===== Formato del teléfono =====
  assert public.normalize_phone('+34', '612 34 56 78') = '+34612345678', 'FALLO: móvil español';
  assert public.normalize_phone('+34', '+34 612-345-678') = '+34612345678', 'FALLO: prefijo repetido';
  assert public.normalize_phone('+34', '0044 7911 123456') = '+447911123456', 'FALLO: prefijo con 00';
  assert public.normalize_phone('+44', '07911 123456') = '+447911123456', 'FALLO: 0 inicial británico';
  assert public.normalize_phone('+44', '+44 (0)7911 123456') = '+447911123456', 'FALLO: (0) británico';
  assert public.normalize_phone('+34', '952 123 456') is null, 'FALLO: acepta un fijo español';
  assert public.normalize_phone('+34', '61234') is null and public.normalize_phone('+34', 'hola') is null
    and public.normalize_phone('+34', null) is null, 'FALLO: acepta un teléfono no válido';

  -- ===== Registro =====
  assert public.join_business('prueba-a', '  ', ph_ana, '1234', false, 'es')->>'error' = 'invalid_name', 'FALLO: nombre vacío';
  assert public.join_business('prueba-a', 'Ana', '123', '1234', false, 'es')->>'error' = 'invalid_phone', 'FALLO: teléfono no válido';
  assert public.join_business('prueba-a', 'Ana', ph_ana, '0000', false, 'es')->>'error' = 'wrong_pin', 'FALLO: registro con PIN incorrecto';
  assert not exists (select 1 from public.customers where phone = ph_ana), 'FALLO: guarda el teléfono sin PIN correcto';
  ana := public.join_business('prueba-a', 'Ana', ph_ana, '1234', false, 'es');
  assert ana->>'stamps' = '1' and not (ana->>'recovered')::boolean and not (ana->>'offers')::boolean, 'FALLO: registro';

  -- ===== Teléfono duplicado =====
  -- Antes del PIN correcto, un teléfono con tarjeta y otro sin ella responden igual
  assert public.join_business('prueba-a', 'X', ph_ana, '0000', false, 'es')
       = public.join_business('prueba-a', 'X', ph_eva, '0000', false, 'es'), 'FALLO: el registro revela si un teléfono existe';
  assert public.recover_card('prueba-a', ph_ana, '0000')
       = public.recover_card('prueba-a', ph_eva, '0000'), 'FALLO: la recuperación revela si un teléfono existe';
  r := public.join_business('prueba-a', 'Otro nombre', ph_ana, '1234', false, 'es');
  assert (r->>'recovered')::boolean and r->>'card_id' = ana->>'card_id' and r->>'name' = 'Ana' and r->>'stamps' = '1',
    'FALLO: un teléfono repetido no recupera la tarjeta';
  assert (select count(*) = 1 from public.customers where phone = ph_ana)
     and (select count(*) = 1 from public.cards where business_id = a), 'FALLO: crea un duplicado';

  -- ===== Recuperación con PIN =====
  assert public.get_card('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'error' = 'invalid_card', 'FALLO: la credencial antigua sigue valiendo';
  ana := public.recover_card('prueba-a', ph_ana, '1234');
  assert (ana->>'ok')::boolean and ana->>'stamps' = '1', 'FALLO: recuperar con PIN';
  assert public.get_card('prueba-a', (r->>'card_id')::uuid, r->>'card_token', 'es')->>'error' = 'invalid_card', 'FALLO: recuperar no cambia la credencial';
  assert public.recover_card('prueba-a', ph_eva, '1234')->>'error' = 'no_card', 'FALLO: recupera una tarjeta inexistente';

  -- ===== Una credencial por negocio =====
  assert public.recover_card('prueba-b', ph_ana, '1234')->>'error' = 'wrong_pin', 'FALLO: el PIN de un negocio vale en otro';
  assert public.recover_card('prueba-b', ph_ana, '4321')->>'error' = 'no_card', 'FALLO: un negocio recupera la tarjeta de otro';
  ana_b := public.join_business('prueba-b', 'Ana en B', ph_ana, '4321', false, 'es');
  assert not (ana_b->>'recovered')::boolean and ana_b->>'stamps' = '1' and ana_b->>'card_id' <> ana->>'card_id', 'FALLO: tarjeta independiente';
  assert (select count(*) = 1 from public.customers where phone = ph_ana), 'FALLO: un teléfono = un cliente';
  assert public.get_card('prueba-a', (ana_b->>'card_id')::uuid, ana_b->>'card_token', 'es')->>'error' = 'invalid_card'
     and public.get_card('prueba-b', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'error' = 'invalid_card', 'FALLO: una credencial abre la tarjeta de otro negocio';
  assert public.get_card('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'name' = 'Ana', 'FALLO: el nombre pasa de un negocio a otro';
  assert pg_temp.fails(format('insert into public.stamps (card_id, business_id) values (%L, %L)', ana->>'card_id', b), '23503'), 'FALLO: la tabla admite sellos de otro negocio';

  -- ===== Sellos y canje =====
  assert public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'error' = 'too_soon', 'FALLO: no respeta el tiempo entre sellos';
  assert public.redeem_reward('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'error' = 'not_enough_stamps', 'FALLO: canje sin sellos';
  for i in 2..10 loop
    update public.stamps set created_at = created_at - interval '13 hours' where card_id = (ana->>'card_id')::uuid;
    r := public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234');
    assert r->>'stamps' is not distinct from i::text, format('FALLO: sello %s -> %s', i, r);
  end loop;
  assert public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'error' = 'reward_pending', 'FALLO: tarjeta completa acepta sellos';
  assert public.redeem_reward('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '0000')->>'error' = 'wrong_pin', 'FALLO: canje con PIN incorrecto';
  assert public.redeem_reward('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'stamps' = '0', 'FALLO: canje';

  -- ===== Bloqueos por PIN =====
  update public.stamps set created_at = created_at - interval '13 hours' where card_id = (ana->>'card_id')::uuid;
  for i in 1..5 loop
    assert public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '0000')->>'error' = 'wrong_pin', 'FALLO: PIN incorrecto';
  end loop;
  assert public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'error' = 'pin_locked', 'FALLO: no bloquea la tarjeta tras 5 fallos';

  perform pg_temp.login(own_a);
  delete from public.pin_failures where business_id = a;
  insert into public.pin_failures (business_id) select a from generate_series(1, 39);
  assert not (public.admin_overview(a)->>'locked_now')::boolean, 'FALLO: bloquea antes de 40';
  insert into public.pin_failures (business_id) values (a);
  assert public.join_business('prueba-a', 'Eva', ph_eva, '1234', false, 'es')->>'error' = 'business_locked'
     and public.recover_card('prueba-a', ph_ana, '1234')->>'error' = 'business_locked', 'FALLO: no bloquea a los 40 por hora';
  assert public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'stamps' = '1', 'FALLO: el bloqueo afecta a clientes habituales';
  r := public.admin_overview(a);
  assert r->>'pin_failures_24h' = '40' and (r->>'locked_now')::boolean, 'FALLO: aviso del tope por hora';
  perform public.admin_set_pin(a, '5678');
  assert not (public.admin_overview(a)->>'locked_now')::boolean, 'FALLO: cambiar el PIN no levanta el tope por hora';

  -- Tope diario: 100 fallos repartidos, con menos de 40 en la última hora
  insert into public.pin_failures (business_id, created_at) select a, now() - interval '5 hours' from generate_series(1, 99);
  assert not (public.admin_overview(a)->>'locked_now')::boolean, 'FALLO: bloquea antes de 100';
  insert into public.pin_failures (business_id) values (a);
  assert (public.admin_overview(a)->>'locked_now')::boolean, 'FALLO: el panel no avisa del tope diario';
  assert public.join_business('prueba-a', 'Eva', ph_eva, '5678', false, 'es')->>'error' = 'business_locked', 'FALLO: no bloquea a los 100 por día';
  perform public.admin_set_pin(a, '1234');
  r := public.admin_overview(a);
  assert not (r->>'locked_now')::boolean and r->>'pin_failures_24h' = '0', 'FALLO: cambiar el PIN no levanta el tope diario';
  assert public.join_business('prueba-a', 'Eva', ph_eva, '5678', false, 'es')->>'error' = 'wrong_pin', 'FALLO: el PIN viejo sigue valiendo';

  -- ===== Consentimiento por negocio =====
  -- A no tiene datos legales: no puede recoger consentimientos
  eva := public.join_business('prueba-a', 'Eva', ph_eva, '1234', true, 'en');
  assert (eva->>'ok')::boolean and not (eva->>'offers')::boolean, 'FALLO: consentimiento sin datos del responsable';
  assert pg_temp.fails(format('select public.admin_update_legal(%L, ''A SL'', ''A1'', ''no-es-email'', null, null)', a), '23514'), 'FALLO: acepta un email no válido';
  perform public.admin_update_legal(a, 'A SL', 'A1', 'a@example.com', ' ', null);
  assert public.get_privacy('prueba-a')->>'legal_name' = 'A SL' and public.get_privacy('prueba-a')->>'privacy_es' is null, 'FALLO: datos legales';
  r := public.set_offers('prueba-a', (eva->>'card_id')::uuid, eva->>'card_token', true, 'en');
  assert (r->>'offers')::boolean, 'FALLO: activar ofertas';
  r := public.set_offers('prueba-a', (eva->>'card_id')::uuid, eva->>'card_token', true, 'en');
  assert (select count(*) = 1 and bool_and(text_version = 'v1-en' and accepted_text like '%Prueba A%')
            from public.offer_consents where card_id = (eva->>'card_id')::uuid), 'FALLO: registro del consentimiento';
  -- Ana consiente solo en B
  r := public.set_offers('prueba-b', (ana_b->>'card_id')::uuid, ana_b->>'card_token', true, 'es');
  assert not (public.get_card('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'offers')::boolean, 'FALLO: el consentimiento pasa a otro negocio';
  tom := public.join_business('prueba-a', 'Tom', ph_tom, '1234', true, 'es');
  assert (tom->>'offers')::boolean, 'FALLO: consentimiento en el registro';

  -- ===== Quién ve los teléfonos =====
  r := public.admin_overview(a);
  assert (select count(*) = 1 from jsonb_array_elements(r->'customers') x where x->>'name' = 'Eva' and x->>'phone' = ph_eva), 'FALLO: no ve el teléfono con consentimiento';
  assert (select count(*) = 1 from jsonb_array_elements(r->'customers') x where x->>'name' = 'Ana' and x->>'phone' is null), 'FALLO: ve el teléfono sin consentimiento';
  assert position(ph_ana in r::text) = 0 and position('Ana en B' in r::text) = 0, 'FALLO: ve datos de otro negocio';
  assert jsonb_array_length(r->'customers') = 3 and r->>'customers_total' = '3', 'FALLO: clientes del panel';
  perform pg_temp.login(own_b);
  r := public.admin_overview(b);
  assert jsonb_array_length(r->'customers') = 1 and r->'customers'->0->>'phone' = ph_ana
     and r->'customers'->0->>'stamps' = '1' and r->'customers'->0->>'redemptions' = '0' and r->>'redemptions_30d' = '0', 'FALLO: la ficha del cliente mezcla negocios';
  assert position(ph_eva in r::text) = 0 and position('Eva' in r::text) = 0, 'FALLO: ve clientes de otro negocio';

  -- ===== Baja de ofertas =====
  perform pg_temp.login(own_a);
  r := public.set_offers('prueba-a', (eva->>'card_id')::uuid, eva->>'card_token', false, 'en');
  assert not (r->>'offers')::boolean and position(ph_eva in public.admin_overview(a)::text) = 0, 'FALLO: tras la baja se sigue viendo el teléfono';
  r := public.set_offers('prueba-a', (eva->>'card_id')::uuid, eva->>'card_token', true, 'es');
  assert (select count(*) = 2 and count(revoked_at) = 1 from public.offer_consents where card_id = (eva->>'card_id')::uuid), 'FALLO: historial de altas y bajas';

  -- ===== Clientes inactivos y WhatsApp =====
  assert public.admin_inactive(a) = '[]'::jsonb, 'FALLO: lista como inactivo a quien acaba de venir';
  update public.stamps set created_at = now() - interval '31 days' where card_id in ((eva->>'card_id')::uuid, (tom->>'card_id')::uuid);
  update public.stamps set created_at = now() - interval '90 days' where business_id = a and card_id = (ana->>'card_id')::uuid;
  update public.redemptions set created_at = now() - interval '90 days' where card_id = (ana->>'card_id')::uuid;
  r := public.admin_inactive(a);
  assert jsonb_array_length(r) = 2 and position('Ana' in r::text) = 0, 'FALLO: lista de inactivos (Ana no ha dado consentimiento)';
  perform public.admin_update_campaign(a, 40, 30, 'Hola {nombre}', 'Hi {nombre}');
  assert public.admin_inactive(a) = '[]'::jsonb, 'FALLO: no respeta los días de inactividad';
  perform public.admin_update_campaign(a, 30, 10, 'Hola {nombre}', 'Hi {nombre}');

  m := public.admin_prepare_message(a, (eva->>'card_id')::uuid);
  assert (m->>'ok')::boolean and m->>'phone' = ph_eva and m->>'lang' = 'en' and m->>'message' = 'Hi {nombre}', 'FALLO: preparar WhatsApp';
  assert jsonb_array_length(public.admin_inactive(a)) = 1, 'FALLO: muestra a quien ya se ha escrito';
  assert public.admin_prepare_message(a, (eva->>'card_id')::uuid)->>'error' = 'not_eligible', 'FALLO: permite escribir dos veces';
  perform public.admin_undo_message(a, (m->>'message_id')::bigint);
  assert jsonb_array_length(public.admin_inactive(a)) = 2, 'FALLO: "No lo he enviado"';
  m := public.admin_prepare_message(a, (eva->>'card_id')::uuid);
  update public.offer_messages set created_at = now() - interval '11 days' where id = (m->>'message_id')::bigint;
  assert jsonb_array_length(public.admin_inactive(a)) = 2, 'FALLO: no vuelve a la lista pasado el plazo';

  -- Un canje también cuenta como visita
  insert into public.redemptions (card_id, business_id, stamps_used, reward_text) values ((tom->>'card_id')::uuid, a, 1, 'x');
  assert jsonb_array_length(public.admin_inactive(a)) = 1, 'FALLO: el canje no cuenta como visita';
  delete from public.redemptions where card_id = (tom->>'card_id')::uuid;

  -- Baja con el enlace del WhatsApp, y baja desde el panel
  v_unsub := (m->>'unsubscribe_token')::uuid;
  assert (public.unsubscribe_offers(v_unsub)->>'ok')::boolean, 'FALLO: enlace de baja';
  assert (public.unsubscribe_offers(v_unsub)->>'ok')::boolean, 'FALLO: repetir la baja da error';
  assert not (public.unsubscribe_offers(gen_random_uuid())->>'ok')::boolean, 'FALLO: enlace de baja falso';
  assert public.admin_prepare_message(a, (eva->>'card_id')::uuid)->>'error' = 'not_eligible', 'FALLO: permite escribir tras la baja';
  perform public.admin_revoke_offers(a, (tom->>'card_id')::uuid);
  assert public.admin_inactive(a) = '[]'::jsonb, 'FALLO: baja desde el panel';

  -- ===== Tema =====
  execute format(theme, a, '#112233', 'Fraunces', 'comb');
  r := public.get_business('prueba-a');
  assert r->'theme'->>'color_bg' = '#112233' and r->'theme'->>'stamp_icon' = 'comb' and r->>'tagline' = 'Mi lema'
    and r->'theme'->>'monogram_style' = 'wreath' and (r->>'show_powered_by')::boolean, 'FALLO: guardar el tema';
  assert pg_temp.fails(format(theme, a, 'red;} body{x:url(//e)', 'Fraunces', 'comb'), '23514'), 'FALLO: acepta un color no válido';
  assert pg_temp.fails(format(theme, a, '#112233', 'Comic Sans MS', 'comb'), '23514'), 'FALLO: acepta una fuente fuera de la lista';
  assert pg_temp.fails(format(theme, a, '#112233', 'Fraunces', '../x'), '23514'), 'FALLO: acepta un icono fuera de la lista';
  update public.businesses set show_powered_by = false where id = a;
  execute format(theme, a, '#112233', 'Fraunces', 'comb');
  assert not (public.get_business('prueba-a')->>'show_powered_by')::boolean, 'FALLO: el panel cambia el pie';

  -- ===== Nadie actúa sobre un negocio ajeno (sesión: dueño de A) =====
  foreach v_name in array array[
    format('public.admin_overview(%L)', b), format('public.admin_inactive(%L)', b),
    format('public.admin_set_pin(%L, ''9999'')', b), format('public.admin_set_logo(%L, null)', b),
    format('public.admin_update_settings(%L, 5, 0, ''x'', ''x'')', b),
    format('public.admin_update_legal(%L, ''x'', ''x'', ''x@x.xx'', null, null)', b),
    format('public.admin_update_campaign(%L, 1, 1, ''x'', ''x'')', b),
    format('public.admin_prepare_message(%L, %L)', b, ana_b->>'card_id'),
    format('public.admin_undo_message(%L, 1)', b),
    format('public.admin_revoke_offers(%L, %L)', b, ana_b->>'card_id'),
    format('public.admin_delete_customer(%L, %L)', b, ana_b->>'card_id'),
    -- su propio negocio, pero con la tarjeta de otro
    format('public.admin_revoke_offers(%L, %L)', a, ana_b->>'card_id'),
    format('public.admin_delete_customer(%L, %L)', a, ana_b->>'card_id')] loop
    assert pg_temp.fails('select ' || v_name, 'forbidden'), format('FALLO: actúa sobre un negocio ajeno con %s', v_name);
  end loop;
  assert pg_temp.fails(format(theme, b, '#112233', 'Fraunces', 'comb'), 'forbidden'), 'FALLO: cambia el tema de un negocio ajeno';
  assert public.admin_prepare_message(a, (ana_b->>'card_id')::uuid)->>'error' = 'not_eligible', 'FALLO: escribe al cliente de otro negocio';
  assert jsonb_array_length(public.admin_my_businesses()) = 1, 'FALLO: la lista incluye negocios ajenos';

  -- ===== Eliminar cliente =====
  perform pg_temp.login(own_b);
  v_before := public.admin_overview(b);
  perform pg_temp.login(own_a);
  insert into public.pin_failures (business_id, card_id) values (a, (ana->>'card_id')::uuid);
  perform public.admin_delete_customer(a, (ana->>'card_id')::uuid);
  assert not exists (select 1 from public.cards where id = (ana->>'card_id')::uuid)
     and not exists (select 1 from public.stamps where card_id = (ana->>'card_id')::uuid)
     and not exists (select 1 from public.redemptions where card_id = (ana->>'card_id')::uuid)
     and not exists (select 1 from public.pin_failures where card_id = (ana->>'card_id')::uuid), 'FALLO: quedan datos tras eliminar';
  assert exists (select 1 from public.customers where phone = ph_ana), 'FALLO: borra el teléfono de quien tiene tarjeta en otro negocio';
  assert public.get_card('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'error' = 'invalid_card', 'FALLO: la tarjeta eliminada sigue abriéndose';
  -- Eva tiene consentimientos y mensajes, y ninguna otra tarjeta
  perform public.admin_delete_customer(a, (eva->>'card_id')::uuid);
  assert not exists (select 1 from public.offer_consents where card_id = (eva->>'card_id')::uuid)
     and not exists (select 1 from public.offer_messages where card_id = (eva->>'card_id')::uuid), 'FALLO: quedan consentimientos o mensajes';
  assert not exists (select 1 from public.customers where phone = ph_eva), 'FALLO: queda el teléfono sin ninguna tarjeta';
  assert pg_temp.fails(format('select public.admin_delete_customer(%L, %L)', a, eva->>'card_id'), 'forbidden'), 'FALLO: eliminar dos veces';
  -- En B no ha cambiado nada, y al eliminarla allí desaparece el teléfono
  perform pg_temp.login(own_b);
  assert public.admin_overview(b) = v_before, 'FALLO: eliminar en un negocio afecta a otro';
  perform public.admin_delete_customer(b, (ana_b->>'card_id')::uuid);
  assert not exists (select 1 from public.customers where phone = ph_ana), 'FALLO: queda el teléfono tras la última tarjeta';
  -- Puede volver a registrarse desde cero
  r := public.join_business('prueba-b', 'Ana', ph_ana, '4321', false, 'es');
  assert not (r->>'recovered')::boolean and r->>'stamps' = '1', 'FALLO: volver a registrarse tras eliminar';
end $$;

rollback;
