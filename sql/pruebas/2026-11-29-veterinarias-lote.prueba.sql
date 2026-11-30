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

-- ===== Tarea 2: «Les toca» y «Avisado» (PRUEBA-1 tiene acceso activo, PRUEBA-2 no) =====
select set_config('request.jwt.claims', json_build_object('sub',
  (select user_id from public.veterinarias where estado = 'aprobada' order by creada_en limit 1),
  'role', 'authenticated')::text, true);

do $prueba$
declare
  hoy date := (now() at time zone 'America/Lima')::date;
  items jsonb; r jsonb; f date;
begin
  update public.pets set next_vaccine = to_char(hoy + 3, 'YYYY-MM-DD'), vaccine_every = null,
    next_deworming = 'no es fecha', phone = '987 654 321' where id = 'PRUEBA-1';
  insert into public.medical_records (pet_id, vet_name, visit_date, reason, next_due_date) values
    ('PRUEBA-1', 'Prueba', hoy - 30, 'Baño', hoy - 2), ('PRUEBA-1', 'Prueba', hoy - 30, 'Control', hoy + 20);

  -- solo los ítems de PRUEBA-1: la clínica de prueba puede tener otros pacientes reales
  items := (select coalesce(jsonb_agg(e.v order by e.n), '[]'::jsonb) from jsonb_array_elements(public.vet_les_toca()->'items') with ordinality e(v, n) where e.v->>'pet_id' = 'PRUEBA-1');
  assert jsonb_array_length(items) = 2, 'vacuna en 3 días y baño vencido hace 2: ' || items::text;
  assert items->0->>'tipo' = 'cita' and items->0->>'motivo' = 'Baño', 'ordenado por fecha, primero el baño: ' || items::text;
  assert items->1->>'tipo' = 'vacuna' and (items->1->>'fecha')::date = hoy + 3, 'la vacuna en 3 días: ' || items::text;
  assert not exists (select 1 from jsonb_array_elements(items) e where e->>'tipo' = 'desparasitacion'),
    'una fecha que no es fecha no aparece ni rompe la lista';
  assert items->0->>'phone' = '51987654321', 'teléfono listo para WhatsApp: ' || items::text;

  r := public.vet_marcar_avisado('PRUEBA-1', 'vacuna', hoy + 3);
  assert r->>'estado' = 'ok', 'marcar avisado: ' || r::text;
  r := public.vet_marcar_avisado('PRUEBA-1', 'vacuna', hoy + 3);
  assert r->>'estado' = 'ok', 'marcar avisado por segunda vez: ' || r::text;
  assert (select count(*) from public.vet_avisos where pet_id = 'PRUEBA-1') = 1, 'una sola fila de avisado';
  assert exists (select 1 from jsonb_array_elements((select coalesce(jsonb_agg(e.v order by e.n), '[]'::jsonb) from jsonb_array_elements(public.vet_les_toca()->'items') with ordinality e(v, n) where e.v->>'pet_id' = 'PRUEBA-1')) e
    where e->>'tipo' = 'vacuna' and e->>'avisado_en' is not null), 'la vacuna figura como avisada';

  r := public.vet_marcar_avisado('PRUEBA-2', 'vacuna', hoy);
  assert r->>'estado' = 'sin_permiso', 'sin acceso no se marca: ' || r::text;

  -- Vacuna que se repite cada mes, con la fecha guardada hace 40 días
  update public.pets set next_vaccine = to_char(hoy - 40, 'YYYY-MM-DD'), vaccine_every = 1 where id = 'PRUEBA-1';
  f := public.siguiente_ocurrencia(hoy - 40, 1, null, hoy - 31);
  assert exists (select 1 from jsonb_array_elements((select coalesce(jsonb_agg(e.v order by e.n), '[]'::jsonb) from jsonb_array_elements(public.vet_les_toca()->'items') with ordinality e(v, n) where e.v->>'pet_id' = 'PRUEBA-1')) e
    where e->>'tipo' = 'vacuna' and (e->>'fecha')::date = f) = (f between hoy - 30 and hoy + 7),
    'vacuna que se repite usa la siguiente fecha';

  update public.vet_pacientes set estado = 'revocada' where pet_id = 'PRUEBA-1';
  assert jsonb_array_length((select coalesce(jsonb_agg(e.v order by e.n), '[]'::jsonb) from jsonb_array_elements(public.vet_les_toca()->'items') with ordinality e(v, n) where e.v->>'pet_id' = 'PRUEBA-1')) = 0, 'si el dueño quita el acceso, desaparece de la lista';
end $prueba$;
