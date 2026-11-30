-- Placas entregadas por veterinarias y lista «Les toca» (diseño 2026-11-29).
-- Solo agrega: columnas que aceptan vacío, una tabla y funciones nuevas o ampliadas con la misma firma.
-- No toca guardar_mascota: el permiso a la clínica se da con dueno_aceptar_clinica_placa justo después de activar.

alter table public.placas
  add column if not exists vet_id uuid references public.veterinarias(id) on delete set null,
  add column if not exists asignada_en timestamptz;

alter table public.vet_pacientes
  add column if not exists origen text not null default 'pedido' check (origen in ('pedido', 'placa'));

-- Nombre de la clínica que entregó la placa, solo mientras la placa espera activarse (para mostrar la casilla)
create or replace function public.placa_clinica(p_id text)
returns text language sql stable security definer set search_path to ''
as $$
  select v.nombre from public.placas pl join public.veterinarias v on v.id = pl.vet_id
  where pl.id = p_id and not pl.activada and v.estado = 'aprobada';
$$;
revoke all on function public.placa_clinica(text) from public, anon, authenticated;
grant execute on function public.placa_clinica(text) to anon, authenticated;

-- Soporte asigna (o quita, con p_vet null) placas todavía sin activar a una clínica aprobada
create or replace function public.soporte_asignar_placas(p_ids text[], p_vet uuid)
returns jsonb language plpgsql security definer set search_path to ''
as $$
declare v_n int;
begin
  if public.soporte_admin_actual() is null then return jsonb_build_object('estado', 'sin_permiso'); end if;
  if p_vet is not null and not exists (select 1 from public.veterinarias where id = p_vet and estado = 'aprobada') then
    return jsonb_build_object('estado', 'clinica_invalida');
  end if;
  update public.placas set vet_id = p_vet, asignada_en = case when p_vet is null then null else now() end
  where not activada and upper(id) in (select upper(trim(x)) from unnest(coalesce(p_ids, '{}'::text[])) x);
  get diagnostics v_n = row_count;
  perform public.soporte_registrar(case when p_vet is null then 'quitar_asignacion' else 'asignar_placas' end, null,
    v_n || ' placa(s)' || coalesce(' a ' || (select nombre from public.veterinarias where id = p_vet), '')
    || ': ' || array_to_string(p_ids, ', '));
  return jsonb_build_object('estado', 'ok', 'asignadas', v_n);
end $$;
revoke all on function public.soporte_asignar_placas(text[], uuid) from public, anon, authenticated;
grant execute on function public.soporte_asignar_placas(text[], uuid) to authenticated;

-- El dueño, con la sesión que recibe al activar, da acceso a la clínica que le entregó la placa
create or replace function public.dueno_aceptar_clinica_placa(p_id text, p_sesion text)
returns jsonb language plpgsql security definer set search_path to ''
as $$
declare v_estado text := public.chequear_pin(p_id, p_sesion); v_vet uuid; v_nombre text;
begin
  if v_estado <> 'ok' then return jsonb_build_object('estado', v_estado); end if;
  select v.id, v.nombre into v_vet, v_nombre
    from public.placas pl join public.veterinarias v on v.id = pl.vet_id
    where pl.id = p_id and v.estado = 'aprobada';
  if v_vet is null then return jsonb_build_object('estado', 'sin_clinica'); end if;
  -- estado 'activa': el trigger trg_notificar_vinculo_vet solo avisa los pedidos 'pendiente'
  insert into public.vet_pacientes (vet_id, pet_id, estado, origen, pedida_en, respondida_en, notificada)
  values (v_vet, p_id, 'activa', 'placa', now(), now(), true)
  on conflict (vet_id, pet_id) do update set estado = 'activa', origen = 'placa', respondida_en = now(), notificada = true;
  return jsonb_build_object('estado', 'ok', 'clinica', v_nombre);
end $$;
revoke all on function public.dueno_aceptar_clinica_placa(text, text) from public, anon, authenticated;
grant execute on function public.dueno_aceptar_clinica_placa(text, text) to anon, authenticated;

-- Inventario de soporte: igual que antes, más la clínica asignada
create or replace function public.soporte_placas()
returns jsonb language plpgsql security definer set search_path to ''
as $function$
begin
if public.soporte_admin_actual() is null then return jsonb_build_object('estado', 'sin_permiso'); end if;
perform public.soporte_registrar('ver_inventario');
return jsonb_build_object('estado', 'ok', 'placas', coalesce((
select jsonb_agg(jsonb_build_object(
'id', coalesce(pl.id, p.id),
'estado', case when pl.id is null then 'antigua' when p.id is not null then 'activa' else 'sin_activar' end,
'creada_en', pl.creada_en, 'activada_en', pl.activada_en,
'pet', p.pet, 'owner', p.owner, 'perdida', coalesce(p.is_lost, false),
'telegram', exists (select 1 from public.avisos a where a.pet_id = coalesce(pl.id, p.id) and a.telegram_chat_id is not null),
'codigo', case when p.id is null then (select c.codigo from public.soporte_codigos c where c.placa = pl.id) end,
'nota', (select n.nota from public.soporte_notas n where n.placa = coalesce(pl.id, p.id)),
'clinica', (select v.nombre from public.veterinarias v where v.id = pl.vet_id))
order by (pl.id is null), pl.creada_en desc nulls last, coalesce(pl.id, p.id))
from public.placas pl full join public.pets p on p.id = pl.id), '[]'::jsonb));
end $function$;

-- Clínicas de soporte: igual que antes, más cuántas placas tiene asignadas y cuántas se activaron
create or replace function public.soporte_veterinarias()
returns jsonb language plpgsql security definer set search_path to ''
as $function$
begin
if public.soporte_admin_actual() is null then return jsonb_build_object('estado', 'sin_permiso'); end if;
return jsonb_build_object('estado', 'ok', 'veterinarias', coalesce((
select jsonb_agg(jsonb_build_object('id', ve.id, 'nombre', ve.nombre, 'documento', ve.documento, 'telefono', ve.telefono,
'direccion', ve.direccion, 'estado', ve.estado, 'creada_en', ve.creada_en, 'correo', u.email,
'pacientes', (select count(*) from public.vet_pacientes vp where vp.vet_id = ve.id and vp.estado = 'activa'),
'placas_asignadas', (select count(*) from public.placas pl where pl.vet_id = ve.id),
'placas_activadas', (select count(*) from public.placas pl where pl.vet_id = ve.id and pl.activada))
order by (ve.estado = 'pendiente') desc, ve.creada_en desc)
from public.veterinarias ve join auth.users u on u.id = ve.user_id), '[]'::jsonb));
end $function$;

-- ===== «Les toca»: a quién le toca vacuna, desparasitación o cita, y quién ya fue avisado =====
create table if not exists public.vet_avisos (
  id uuid primary key default gen_random_uuid(),
  vet_id uuid not null references public.veterinarias(id) on delete cascade,
  pet_id text not null references public.pets(id) on delete cascade,
  tipo text not null check (tipo in ('vacuna', 'desparasitacion', 'cita')),
  para_fecha date not null,
  avisado_en timestamptz not null default now(),
  unique (vet_id, pet_id, tipo, para_fecha)
);
alter table public.vet_avisos enable row level security;
revoke all on table public.vet_avisos from anon, authenticated;

-- Ventana: hoy − 30 a hoy + 7 (hora de Lima). Las fechas que se repiten siguen la lógica de reservar_recordatorios.
create or replace function public.vet_les_toca()
returns jsonb language plpgsql stable security definer set search_path to ''
as $$
declare v uuid := public.vet_actual(); v_hoy date := (now() at time zone 'America/Lima')::date;
begin
  if v is null then return jsonb_build_object('estado', 'sin_permiso'); end if;
  return jsonb_build_object('estado', 'ok', 'items', coalesce((
    select jsonb_agg(jsonb_build_object('pet_id', t.pid, 'pet', p.pet, 'photo', p.photo, 'owner', p.owner,
        'phone', public.normalizar_telefono(p.phone, true), 'tipo', t.tipo, 'motivo', t.motivo, 'fecha', t.fecha,
        'avisado_en', (select a.avisado_en from public.vet_avisos a
          where a.vet_id = v and a.pet_id = t.pid and a.tipo = t.tipo and a.para_fecha = t.fecha))
      order by t.fecha, p.pet)
    from (
      select c.pid, c.tipo, null::text as motivo,
        case when c.e is not null and c.f < v_hoy - 30
          then public.siguiente_ocurrencia(c.f, c.e, c.d, v_hoy - 31) else c.f end as fecha
      from (
        select p.id as pid, 'vacuna' as tipo, public.fecha_segura(p.next_vaccine) as f, p.vaccine_every as e, p.vaccine_day as d
          from public.pets p
        union all
        select p.id, 'desparasitacion', public.fecha_segura(p.next_deworming), p.deworming_every, p.deworming_day
          from public.pets p
      ) c
      where c.pid in (select vp.pet_id from public.vet_pacientes vp where vp.vet_id = v and vp.estado = 'activa')
      union all
      select r.pet_id, 'cita', coalesce(r.reason, 'Atención veterinaria'), r.next_due_date
      from public.medical_records r
      where r.eliminado_en is null and r.proxima_hecha_en is null
        and r.pet_id in (select vp.pet_id from public.vet_pacientes vp where vp.vet_id = v and vp.estado = 'activa')
    ) t join public.pets p on p.id = t.pid
    where t.fecha between v_hoy - 30 and v_hoy + 7), '[]'::jsonb));
end $$;
revoke all on function public.vet_les_toca() from public, anon, authenticated;
grant execute on function public.vet_les_toca() to authenticated;

-- La clínica marca que ya avisó (idempotente: dos personas pueden tocar el mismo botón)
create or replace function public.vet_marcar_avisado(p_pet text, p_tipo text, p_fecha date)
returns jsonb language plpgsql security definer set search_path to ''
as $$
declare v uuid := public.vet_actual();
begin
  if v is null or not exists (select 1 from public.vet_pacientes where vet_id = v and pet_id = p_pet and estado = 'activa') then
    return jsonb_build_object('estado', 'sin_permiso');
  end if;
  if coalesce(p_tipo, '') not in ('vacuna', 'desparasitacion', 'cita') or p_fecha is null then
    return jsonb_build_object('estado', 'datos_invalidos');
  end if;
  insert into public.vet_avisos (vet_id, pet_id, tipo, para_fecha) values (v, p_pet, p_tipo, p_fecha) on conflict do nothing;
  return jsonb_build_object('estado', 'ok');
end $$;
revoke all on function public.vet_marcar_avisado(text, text, date) from public, anon, authenticated;
grant execute on function public.vet_marcar_avisado(text, text, date) to authenticated;
