-- Synthetic saved-time-zone sync checks; every record rolls back.
begin;
create function pg_temp.time_zone_mutation(id uuid, kind text, revision bigint, fields jsonb)
returns jsonb language sql as $$
  select jsonb_build_object('id', id, 'kind', kind, 'expectedRevision', revision,
    'record', jsonb_build_object('id', id, 'kind', kind, 'fields', fields))
$$;
create temporary table appointment_time_zone_ids as select
  gen_random_uuid() owner_id, gen_random_uuid() session_id, gen_random_uuid() device_id;
insert into auth.users(id, aud, role, email, email_confirmed_at, created_at, updated_at)
select owner_id, 'authenticated', 'authenticated', owner_id::text || '@example.invalid', now(), now(), now()
from appointment_time_zone_ids;
insert into auth.sessions(id, user_id, created_at, updated_at)
select session_id, owner_id, now(), now() from appointment_time_zone_ids;
select set_config('request.jwt.claims', jsonb_build_object(
  'sub', owner_id, 'role', 'authenticated', 'session_id', session_id)::text, true)
from appointment_time_zone_ids;
grant select on appointment_time_zone_ids to authenticated;
set local role authenticated;
do $$
declare device uuid; workspace uuid; client uuid := gen_random_uuid(); barn uuid := gen_random_uuid();
  service uuid := gen_random_uuid(); horse uuid := gen_random_uuid(); appointment uuid := gen_random_uuid();
  member uuid := gen_random_uuid(); fields jsonb; mutations jsonb; batch jsonb; receipt jsonb; revision bigint;
begin
  select device_id into device from appointment_time_zone_ids;
  workspace := (public.ff_sync_bootstrap(device)->>'workspaceID')::uuid;
  fields := jsonb_build_object('appointment', appointment, 'horse', horse, 'plannedService', service);
  mutations := jsonb_build_array(
    pg_temp.time_zone_mutation(client, 'client', 0, jsonb_build_object('name', 'Pat', 'phone', null, 'email', null, 'notes', null)),
    pg_temp.time_zone_mutation(barn, 'barn', 0, jsonb_build_object('name', 'Stable', 'address', null, 'contactNotes', null)),
    pg_temp.time_zone_mutation(service, 'service', 0, jsonb_build_object('name', 'Trim', 'defaultAmountMinorUnits', 5000, 'currencyCode', 'USD', 'isArchived', false)),
    pg_temp.time_zone_mutation(horse, 'horse', 0, jsonb_build_object('name', 'Milo', 'safetyNotes', null, 'appointmentIntervalWeeks', 6, 'client', client, 'currentBarn', barn, 'defaultService', null)),
    pg_temp.time_zone_mutation(appointment, 'appointment', 0, jsonb_build_object('startDate', '100.0', 'notes', null, 'expectedDurationMinutes', null, 'timeZoneIdentifier', 'America/New_York', 'barn', barn)),
    pg_temp.time_zone_mutation(member, 'appointmentHorse', 0, fields));
  batch := jsonb_build_object('operationID', gen_random_uuid(), 'workspaceID', workspace,
    'deviceID', device, 'invoicingGeneration', 1, 'mutations', mutations);
  receipt := public.ff_sync_push_v4(batch);
  revision := (receipt->>'revision')::bigint;
  if not exists(select 1 from jsonb_array_elements(
      public.ff_sync_pull_v4(workspace, 0, 50)->'transactions'->0->'mutations') m
      where m->>'id' = member::text and m->'record'->'fields'->>'plannedService' = service::text) then
    raise exception 'FAIL: appointment service did not round trip';
  end if;
  if not exists(select 1 from jsonb_array_elements(
      public.ff_sync_pull_v4(workspace, 0, 50)->'transactions'->0->'mutations') m
      where m->>'id' = appointment::text and m->'record'->'fields'->>'timeZoneIdentifier' = 'America/New_York') then
    raise exception 'FAIL: saved appointment time zone did not round trip';
  end if;
  if public.ff_sync_push_v4(batch) <> receipt then raise exception 'FAIL: exact pending operation did not replay'; end if;
  begin
    perform public.ff_sync_pull_v3(workspace, 0, 50);
    raise exception 'FAIL: older client read records it cannot represent';
  exception when raise_exception then
    if sqlerrm <> 'FF_PROTOCOL_UPGRADE_REQUIRED' then raise; end if;
  end;
  batch := jsonb_set(batch, '{operationID}', to_jsonb(gen_random_uuid()));
  batch := jsonb_set(batch, '{mutations}', jsonb_build_array(
    pg_temp.time_zone_mutation(appointment, 'appointment', revision,
      jsonb_build_object('startDate','100.0','notes',null,'expectedDurationMinutes',null,'barn',barn,'timeZoneIdentifier','Invalid/Zone'))));
  begin
    perform public.ff_sync_push_v4(batch);
    raise exception 'FAIL: invalid time zone was accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.ff_sync_push_v3(batch);
    raise exception 'FAIL: older client rewrote a time-zone workspace';
  exception when raise_exception then
    if sqlerrm <> 'FF_PROTOCOL_UPGRADE_REQUIRED' then raise; end if;
  end;
end $$;
reset role;
rollback;
select 'PASS: appointment time zones, retry, legacy fence and invalid-zone validation'::text as result;
