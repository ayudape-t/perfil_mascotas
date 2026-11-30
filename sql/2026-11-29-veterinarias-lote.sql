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
