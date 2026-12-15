-- ============================================================
-- Bumerán · 04 · Dar acceso al panel al dueño de un negocio
-- ANTES: Authentication > Users > Add user > Create new user
--        (email + contraseña, con "Auto Confirm User" marcado).
-- Cambia abajo el email y el slug (p. ej. peluqueria-demo) y pulsa Run.
-- Debe devolver 1 fila. Si no devuelve ninguna, el email o el slug no
-- coinciden (o ese usuario ya tenía acceso).
-- ============================================================
with nuevo as (
  insert into public.business_users (user_id, business_id)
  select u.id, b.id
    from auth.users u cross join public.businesses b
   where lower(u.email) = lower('EMAIL_DEL_DUEÑO')
     and b.slug = 'SLUG_DEL_NEGOCIO'
  on conflict do nothing
  returning user_id, business_id
)
select u.email, b.name from nuevo n
  join auth.users u on u.id = n.user_id
  join public.businesses b on b.id = n.business_id;
