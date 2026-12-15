-- ============================================================
-- Bumerán · 03 · Comprobaciones (opcional, recomendado)
-- Crea dos negocios y clientes ficticios, prueba la lógica y lo deshace TODO.
-- Solo necesita 01 (o 05 en una base ya en uso) y se puede repetir cuando quieras: no toca negocios reales.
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
  leo jsonb; mia jsonb; v_codes text[];
  -- Teléfonos que no puede tener nadie: así no chocan con clientes reales
  ph_ana text := '+999000000001'; ph_eva text := '+999000000002'; ph_tom text := '+999000000003';
  ph_leo text := '+999000000004'; ph_mia text := '+999000000005';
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
    and (select stamp_cooldown_min = 720 and max_stamps_per_visit = 3 and pin_reminder_days = 7 and offers_mode = 'consent' and inactive_days = 30 and message_gap_days = 30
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
  assert has_function_privilege('anon', 'public.join_business(text,text,text,text,boolean,text,integer,text)', 'execute'), 'FALLO: anon no puede registrarse';
  assert has_function_privilege('anon', 'public.add_stamp(text,uuid,text,text,integer)', 'execute')
     and has_function_privilege('anon', 'public.get_manifest(text,text)', 'execute'), 'FALLO: anon no puede sellar o instalar';
  assert not has_schema_privilege('anon', 'private', 'usage'), 'FALLO: anon entra en private';
  assert (select count(*) = 1 from pg_proc where proname = 'add_stamp' and pronamespace = 'public'::regnamespace)
     and (select count(*) = 1 from pg_proc where proname = 'join_business' and pronamespace = 'public'::regnamespace), 'FALLO: queda una versión antigua de una función';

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

  assert ana->>'code' ~ '^[23456789ABCDEFGHJKMNPQRSTUVWXYZ]{6}$', 'FALLO: código de tarjeta';
  select array_agg(private.new_card_code(a)) into v_codes from generate_series(1, 500);
  assert (select bool_and(x ~ '^[2-9A-HJKMNP-Z]{6}$') from unnest(v_codes) x), 'FALLO: código con caracteres ambiguos';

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
  assert pg_temp.fails(format('update public.cards set code = ''ABC10O'' where id = %L', ana->>'card_id'), '23514'), 'FALLO: la tabla admite códigos ambiguos';

  -- ===== Sellos y canje =====
  assert public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'error' = 'too_soon', 'FALLO: no respeta el tiempo entre sellos';
  assert public.redeem_reward('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'error' = 'not_enough_stamps', 'FALLO: canje sin sellos';
  for i in 2..10 loop
    update public.stamps set created_at = created_at - interval '13 hours' where card_id = (ana->>'card_id')::uuid;
    r := public.add_stamp('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234');
    assert r->>'stamps' is not distinct from i::text, format('FALLO: sello %s -> %s', i, r);
  end loop;
  assert public.redeem_reward('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '0000')->>'error' = 'wrong_pin', 'FALLO: canje con PIN incorrecto';
  assert public.redeem_reward('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', '1234')->>'stamps' = '0', 'FALLO: canje';

  -- ===== Varios sellos por visita =====
  assert public.join_business('prueba-a', 'Leo', ph_leo, '1234', false, 'es', 4)->>'error' = 'invalid_count'
     and public.join_business('prueba-a', 'Leo', ph_leo, '1234', false, 'es', 0)->>'error' = 'invalid_count'
     and public.join_business('prueba-a', 'Leo', ph_leo, '1234', false, 'es', null)->>'error' = 'invalid_count', 'FALLO: registro con un número de sellos no permitido';
  leo := public.join_business('prueba-a', 'Leo', ph_leo, '1234', false, 'es', 2);
  assert leo->>'stamps' = '2' and leo->>'max_count' = '3'
     and (select count(distinct visit_id) = 1 from public.stamps where card_id = (leo->>'card_id')::uuid), 'FALLO: registro con 2 sellos';
  -- La espera cuenta por visita: justo después no entra ni uno más
  assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234', 1)->>'error' = 'too_soon', 'FALLO: la espera no cuenta por visita';
  update public.stamps set created_at = created_at - interval '13 hours' where card_id = (leo->>'card_id')::uuid;
  foreach i in array array[0, -1, 4, 100] loop
    assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234', i)->>'error' = 'invalid_count', format('FALLO: acepta %s sellos', i);
  end loop;
  assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234', null)->>'error' = 'invalid_count', 'FALLO: acepta sellos null';
  assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '0000', 3)->>'error' = 'wrong_pin', 'FALLO: varios sellos con PIN incorrecto';
  -- 2 + 3 + 3 + 3 = 11: los sobrantes se guardan y con el premio pendiente se sigue sumando
  for i in 1..3 loop
    r := public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234', 3);
    assert r->>'stamps' = (2 + 3 * i)::text, format('FALLO: visita de 3 sellos -> %s', r);
    update public.stamps set created_at = created_at - interval '13 hours' where card_id = (leo->>'card_id')::uuid;
  end loop;
  assert (r->>'reward_ready')::boolean, 'FALLO: recompensa con sellos de sobra';
  r := public.redeem_reward('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234');
  assert r->>'stamps' = '1' and not (r->>'reward_ready')::boolean, 'FALLO: el canje no conserva los sellos sobrantes';
  assert (select stamps_used = 10 from public.redemptions where card_id = (leo->>'card_id')::uuid)
     and (select count(*) = 10 from public.stamps where card_id = (leo->>'card_id')::uuid and redemption_id is not null), 'FALLO: el canje no gasta exactamente 10';
  assert (select max(created_at) filter (where redemption_id is not null) <= min(created_at) filter (where redemption_id is null)
            from public.stamps where card_id = (leo->>'card_id')::uuid), 'FALLO: el canje no gasta los más antiguos';
  -- Tope: dos tarjetas llenas (20). 1 + 3*6 = 19; solo cabe uno más
  for i in 1..6 loop
    r := public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234', 3);
    update public.stamps set created_at = created_at - interval '13 hours' where card_id = (leo->>'card_id')::uuid;
  end loop;
  assert r->>'stamps' = '19' and r->>'max_count' = '1', 'FALLO: tope de sellos acumulados';
  assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234', 2)->>'error' = 'stamp_limit', 'FALLO: supera el doble de los necesarios';
  assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234')->>'stamps' = '20', 'FALLO: no llega al doble';
  update public.stamps set created_at = created_at - interval '13 hours' where card_id = (leo->>'card_id')::uuid;
  assert public.add_stamp('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234')->>'error' = 'stamp_limit', 'FALLO: acepta el sello 21';
  -- Dos premios seguidos
  r := public.redeem_reward('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234');
  assert r->>'stamps' = '10' and (r->>'reward_ready')::boolean, 'FALLO: segundo premio';
  r := public.redeem_reward('prueba-a', (leo->>'card_id')::uuid, leo->>'card_token', '1234');
  assert r->>'stamps' = '0', 'FALLO: canjear el segundo premio';
  -- Estadísticas: 11 visitas de Leo y 10 de Ana; 30 sellos y 10
  perform pg_temp.login(own_a);
  r := public.admin_overview(a);
  assert (select count(distinct visit_id) = 11 and count(*) = 30 from public.stamps where card_id = (leo->>'card_id')::uuid), 'FALLO: visitas de Leo';
  assert r->>'visits_30d' = '21' and r->>'stamps_30d' = '40' and r->>'new_30d' = '2' and r->>'returning_30d' = '2'
     and (select sum((d->>'new_customers')::int + (d->>'return_visits')::int) = 21 and sum((d->>'stamps')::int) = 40
            from jsonb_array_elements(r->'per_day') d), format('FALLO: visitas y sellos %s', r - 'settings' - 'customers');
  assert (select x->>'visits' = '11' and x->>'code' = leo->>'code' from jsonb_array_elements(r->'customers') x where x->>'name' = 'Leo'), 'FALLO: ficha con visitas y código';
  -- Máximo configurable, de 1 a 10
  perform public.admin_update_settings(a, 10, 720, 'x', 'x', 10, 30);
  assert public.get_business('prueba-a')->>'max_count_new' = '10' and (select pin_reminder_days = 30 from public.businesses where id = a), 'FALLO: ajustes nuevos';
  perform public.admin_update_settings(a, 10, 720, 'x', 'x');
  assert (select max_stamps_per_visit = 10 and pin_reminder_days = 30 from public.businesses where id = a), 'FALLO: el panel antiguo pisa los ajustes nuevos';
  assert pg_temp.fails(format('select public.admin_update_settings(%L, 10, 720, ''x'', ''x'', 11, 7)', a), '23514')
     and pg_temp.fails(format('select public.admin_update_settings(%L, 10, 720, ''x'', ''x'', 0, 7)', a), '23514')
     and pg_temp.fails(format('select public.admin_update_settings(%L, 10, 720, ''x'', ''x'', 3, 0)', a), '23514'), 'FALLO: ajustes fuera de rango';
  perform public.admin_update_settings(a, 2, 720, 'Recompensa', 'Reward', 10, 7);
  assert public.get_business('prueba-a')->>'max_count_new' = '4', 'FALLO: el registro supera el doble de los necesarios';
  perform public.admin_update_settings(a, 10, 720, 'Recompensa', 'Reward', 3, 7);
  perform public.admin_delete_customer(a, (leo->>'card_id')::uuid);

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

  -- ===== Recordatorio de cambio de PIN =====
  assert r->>'pin_age_days' = '0', 'FALLO: cambiar el PIN no guarda la fecha';
  update public.businesses set pin_changed_at = now() - interval '8 days' where id = a;
  assert public.admin_overview(a)->>'pin_age_days' = '8' and public.admin_overview(a)->'settings'->>'pin_reminder_days' = '7', 'FALLO: días sin cambiar el PIN';
  assert pg_temp.fails(format('select public.admin_set_pin(%L, ''1234'')', a), 'same_pin')
     and public.admin_overview(a)->>'pin_age_days' = '8', 'FALLO: repetir el PIN apaga el aviso';
  perform public.admin_set_pin(a, '5678');
  perform public.admin_set_pin(a, '1234');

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
  assert (select count(*) = 1 and bool_and(text_version = 'v2-en' and accepted_text like '%Prueba A%')
            from public.offer_consents where card_id = (eva->>'card_id')::uuid), 'FALLO: registro del consentimiento';
  -- Ana consiente solo en B
  r := public.set_offers('prueba-b', (ana_b->>'card_id')::uuid, ana_b->>'card_token', true, 'es');
  assert not (public.get_card('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'offers')::boolean, 'FALLO: el consentimiento pasa a otro negocio';
  tom := public.join_business('prueba-a', 'Tom', ph_tom, '1234', true, 'es');
  assert (tom->>'offers')::boolean, 'FALLO: consentimiento en el registro';

  -- ===== Modo "existing_customer" (art. 21.2 LSSI) =====
  update public.businesses set offers_mode = 'existing_customer' where id = a;
  assert pg_temp.fails(format('update public.businesses set offers_mode = ''x'' where id = %L', a), '23514'), 'FALLO: modo de ofertas no válido';
  r := public.get_business('prueba-a')->'offers';
  assert r->>'mode' = 'existing_customer' and r->>'notice_es' like 'Prueba A te enviará%similares%', 'FALLO: aviso del 21.2';
  assert public.get_business('prueba-b')->'offers'->>'mode' = 'consent', 'FALLO: el modo pasa a otro negocio';
  -- No apunta a quien ya era cliente
  assert not (public.get_card('prueba-a', (ana->>'card_id')::uuid, ana->>'card_token', 'es')->>'offers')::boolean, 'FALLO: apunta a un cliente anterior';
  -- Se niega
  mia := public.join_business('prueba-a', 'Mia', ph_mia, '1234', false, 'es', 1, 'existing_customer');
  assert not (mia->>'offers')::boolean and not exists (select 1 from public.offer_consents where card_id = (mia->>'card_id')::uuid), 'FALLO: apunta a quien se niega';
  -- Recupera su tarjeta sin marcar la casilla: sigue sin ofertas
  mia := public.join_business('prueba-a', 'Mia', ph_mia, '1234', true, 'es', 1, 'existing_customer');
  assert (mia->>'recovered')::boolean and not (mia->>'offers')::boolean, 'FALLO: recuperar la tarjeta apunta a las ofertas';
  perform public.admin_delete_customer(a, (mia->>'card_id')::uuid);
  -- Vio el texto del otro modo: no se le apunta
  mia := public.join_business('prueba-a', 'Mia', ph_mia, '1234', true, 'es', 1, 'consent');
  assert (mia->>'ok')::boolean and not (mia->>'offers')::boolean, 'FALLO: apunta con un texto que no vio';
  perform public.admin_delete_customer(a, (mia->>'card_id')::uuid);
  -- No se niega: queda la base legal y el texto mostrado
  mia := public.join_business('prueba-a', 'Mia', ph_mia, '1234', true, 'es', 1, 'existing_customer');
  assert (mia->>'offers')::boolean and (select count(*) = 1 and bool_and(text_version = 'lssi-21.2-v1-es'
            and accepted_text like 'Prueba A te enviará%marca esta casilla.%No quiero recibir ofertas')
            from public.offer_consents where card_id = (mia->>'card_id')::uuid), 'FALLO: registro del 21.2';
  -- El interruptor da de baja, y volver a activarlo es consentimiento expreso
  r := public.set_offers('prueba-a', (mia->>'card_id')::uuid, mia->>'card_token', false, 'es');
  assert not (r->>'offers')::boolean, 'FALLO: baja en modo 21.2';
  r := public.set_offers('prueba-a', (mia->>'card_id')::uuid, mia->>'card_token', true, 'es');
  assert (select text_version = 'v2-es' from public.offer_consents where card_id = (mia->>'card_id')::uuid and revoked_at is null), 'FALLO: reactivar no es consentimiento expreso';
  perform public.admin_delete_customer(a, (mia->>'card_id')::uuid);
  update public.businesses set offers_mode = 'consent' where id = a;

  -- ===== App en la pantalla de inicio =====
  r := public.get_manifest('prueba-a', 'https://ejemplo.test/');
  assert r->>'name' = 'Prueba A' and r->>'start_url' = 'https://ejemplo.test/?n=prueba-a' and r->>'id' <> public.get_manifest('prueba-b', 'https://ejemplo.test/')->>'id'
     and r->'icons'->0->>'src' = 'https://ejemplo.test/img/app/icon-512.png', 'FALLO: manifest';
  assert public.get_manifest('no-existe', 'x') is null, 'FALLO: manifest de un negocio que no existe';
  perform public.admin_set_app_icon(a, a || '/app-abc123.png');
  assert public.get_manifest('prueba-a', 'x')->'icons'->0->>'src' = '/storage/v1/object/public/logos/' || a || '/app-abc123.png', 'FALLO: icono de la app';
  assert pg_temp.fails(format('select public.admin_set_app_icon(%L, %L)', a, b || '/app-abc123.png'), 'invalid_path')
     and pg_temp.fails(format('select public.admin_set_app_icon(%L, %L)', a, a || '/../x.png'), 'invalid_path'), 'FALLO: icono fuera de su carpeta';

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
    format('public.admin_set_app_icon(%L, ''x'')', b),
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
