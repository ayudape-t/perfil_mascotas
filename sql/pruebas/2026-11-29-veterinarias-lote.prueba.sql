-- Prueba de sql/2026-11-29-veterinarias-lote.sql. Se corre así, en un solo envío:
--   begin; <migración>; <este archivo>; rollback;
-- Todo se deshace al final: no deja placas, mascotas ni accesos en la base.

insert into public.placas (id, codigo_hash, activada)
select 'PRUEBA-' || n, extensions.crypt('CLAVE1', extensions.gen_salt('bf')), false from generate_series(1, 4) n;

-- Sesión de soporte: soporte_admin_actual() pide aal2
select set_config('request.jwt.claims', json_build_object('sub', (select user_id from public.soporte_admins limit 1),
  'role', 'authenticated', 'aal', 'aal2')::text, true);

-- ===== Tarea 1: asignar placas y dar acceso al activar =====
do $prueba$
declare
  v1 uuid := (select id from public.veterinarias where estado = 'aprobada' order by creada_en limit 1);
  nombre1 text := (select nombre from public.veterinarias where id = v1);
  r jsonb; ses text;
begin
  assert v1 is not null, 'falta una clínica aprobada para la prueba';

  r := public.soporte_asignar_placas(array['prueba-1', 'PRUEBA-2', 'PRUEBA-3'], v1);
  assert r->>'asignadas' = '3', 'asignar 3 placas: ' || r::text;

  update public.veterinarias set estado = 'suspendida' where id = v1;
  r := public.soporte_asignar_placas(array['PRUEBA-4'], v1);
  assert r->>'estado' = 'clinica_invalida', 'una clínica suspendida no recibe placas: ' || r::text;
  update public.veterinarias set estado = 'aprobada' where id = v1;

  assert public.placa_clinica('PRUEBA-1') = nombre1, 'placa asignada ofrece la casilla con el nombre';
  assert public.placa_clinica('PRUEBA-4') is null, 'placa sin asignar no ofrece la casilla';

  -- Activar con permiso
  r := public.guardar_mascota('PRUEBA-1', '4826', '{"pet":"Toby","owner":"Rosa","phone":"987654321"}', 'CLAVE1');
  assert r->>'estado' = 'ok', 'activar PRUEBA-1: ' || r::text;
  ses := r->>'sesion';
  assert public.placa_clinica('PRUEBA-1') is null, 'placa activada ya no ofrece la casilla';
  r := public.dueno_aceptar_clinica_placa('PRUEBA-1', ses);
  assert r->>'estado' = 'ok', 'el dueño acepta a la clínica: ' || r::text;
  assert exists (select 1 from public.vet_pacientes where vet_id = v1 and pet_id = 'PRUEBA-1'
    and estado = 'activa' and origen = 'placa'), 'acceso activo de origen placa';

  r := public.dueno_aceptar_clinica_placa('PRUEBA-1', 'S' || repeat('x', 43));
  assert r->>'estado' = 'incorrecto', 'una sesión falsa no da acceso: ' || r::text;

  -- Activar sin permiso
  r := public.guardar_mascota('PRUEBA-2', '4826', '{"pet":"Mishi","owner":"Ana","phone":"987654322"}', 'CLAVE1');
  assert r->>'estado' = 'ok', 'activar PRUEBA-2: ' || r::text;
  assert not exists (select 1 from public.vet_pacientes where pet_id = 'PRUEBA-2'), 'sin la casilla no hay acceso';

  r := public.soporte_asignar_placas(array['PRUEBA-1'], null);
  assert r->>'asignadas' = '0', 'no se cambia la asignación de una placa activada: ' || r::text;

  -- Clínica suspendida al momento de activar
  r := public.guardar_mascota('PRUEBA-3', '4826', '{"pet":"Bobby","owner":"Luis","phone":"987654323"}', 'CLAVE1');
  ses := r->>'sesion';
  update public.veterinarias set estado = 'suspendida' where id = v1;
  r := public.dueno_aceptar_clinica_placa('PRUEBA-3', ses);
  assert r->>'estado' = 'sin_clinica', 'una clínica suspendida no recibe acceso: ' || r::text;
  assert not exists (select 1 from public.vet_pacientes where pet_id = 'PRUEBA-3'), 'sin fila para la suspendida';
  update public.veterinarias set estado = 'aprobada' where id = v1;

  -- Placa reiniciada por soporte: sigue asignada y se puede volver a dar acceso
  r := public.soporte_reiniciar_placa('PRUEBA-1', 'PRUEBA-1');
  assert r->>'estado' = 'ok', 'reiniciar PRUEBA-1: ' || r::text;
  assert public.placa_clinica('PRUEBA-1') = nombre1, 'sigue asignada después de reiniciar';
  r := public.guardar_mascota('PRUEBA-1', '4826', '{"pet":"Toby","owner":"Rosa","phone":"987654321"}',
    (select codigo from public.soporte_codigos where placa = 'PRUEBA-1'));
  assert r->>'estado' = 'ok', 'reactivar PRUEBA-1: ' || r::text;
  r := public.dueno_aceptar_clinica_placa('PRUEBA-1', r->>'sesion');
  assert exists (select 1 from public.vet_pacientes where vet_id = v1 and pet_id = 'PRUEBA-1'
    and estado = 'activa' and origen = 'placa'), 'acceso de nuevo después de reiniciar';

  -- Lo que ve soporte
  assert exists (select 1 from jsonb_array_elements(public.soporte_veterinarias()->'veterinarias') e
    where (e->>'id')::uuid = v1 and (e->>'placas_asignadas')::int >= 3 and (e->>'placas_activadas')::int >= 3),
    'conteo de placas asignadas y activadas por clínica';
  assert exists (select 1 from jsonb_array_elements(public.soporte_placas()->'placas') e
    where e->>'id' = 'PRUEBA-2' and e->>'clinica' = nombre1), 'el inventario muestra la clínica';
end $prueba$;
