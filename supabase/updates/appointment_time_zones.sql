-- Apply before shipping the app with saved appointment time zones. No records are deleted.
begin;
alter table ff_private.workspaces drop constraint workspaces_minimum_sync_protocol_check;
alter table ff_private.workspaces add constraint workspaces_minimum_sync_protocol_check check (minimum_sync_protocol in (1,2,3,4));
alter table ff_private.commits drop constraint commits_protocol_version_check;
alter table ff_private.commits add constraint commits_protocol_version_check check (protocol_version in (1,2,3,4));

create or replace function ff_private.kind_schema(p_kind text) returns jsonb
language sql immutable set search_path = '' as $$
  select '{"businessProfile":{"name":"string","phone":"string?","email":"string?","address":"string?","defaultInvoiceNote":"string?","defaultAppointmentDurationMinutes":"integer?","defaultInvoiceDueDays":"integer?","nextInvoiceNumber":"integer","currencyCode":"string"},"client":{"name":"string","phone":"string?","email":"string?","notes":"string?"},"barn":{"name":"string","address":"string?","contactNotes":"string?"},"service":{"name":"string","defaultAmountMinorUnits":"integer","currencyCode":"string","isArchived":"boolean"},"horse":{"name":"string","safetyNotes":"string?","appointmentIntervalWeeks":"integer","client":"uuid:client","currentBarn":"uuid:barn","defaultService":"uuid:service?"},"appointment":{"startDate":"date","timeZoneIdentifier":"string?","notes":"string?","expectedDurationMinutes":"integer?","barn":"uuid:barn"},"appointmentHorse":{"appointment":"uuid:appointment","horse":"uuid:horse","plannedService":"uuid:service?"},"visit":{"startedAt":"date","completedAt":"date?","serviceLocationNameSnapshot":"string","serviceLocationAddressSnapshot":"string?","appointment":"uuid:appointment?","barn":"uuid:barn"},"visitHorse":{"outcomeRawValue":"string","workNotes":"string?","visit":"uuid:visit","horse":"uuid:horse"},"photograph":{"createdAt":"date","pixelWidth":"integer","pixelHeight":"integer","byteCount":"integer","visitHorse":"uuid:visitHorse"},"workItem":{"billingHoldID":"uuid?","serviceNameSnapshot":"string","amountMinorUnits":"integer","currencyCode":"string","service":"uuid:service?","visitHorse":"uuid:visitHorse"},"invoice":{"number":"integer","invoiceDate":"date","dueDate":"date?","note":"string?","statusRawValue":"string","clientNameSnapshot":"string","clientPhoneSnapshot":"string?","clientEmailSnapshot":"string?","businessNameSnapshot":"string","businessPhoneSnapshot":"string?","businessEmailSnapshot":"string?","businessAddressSnapshot":"string?","currencyCode":"string","client":"uuid:client?"},"invoiceVisit":{"visitDateSnapshot":"date","serviceLocationNameSnapshot":"string","serviceLocationAddressSnapshot":"string?","invoice":"uuid:invoice","sourceVisit":"uuid:visit?"},"invoiceLineItem":{"horseNameSnapshot":"string","serviceNameSnapshot":"string","amountMinorUnits":"integer","currencyCode":"string","invoiceVisit":"uuid:invoiceVisit","sourceWorkItem":"uuid:workItem?"},"payment":{"amountMinorUnits":"integer","currencyCode":"string","receivedAt":"date","methodRawValue":"string","sourceRawValue":"string","otherDescription":"string?","reference":"string?","note":"string?","invoice":"uuid:invoice"}}'::jsonb -> p_kind
$$;

create or replace function ff_private.validate_fields(p_kind text, p_fields jsonb) returns void
language plpgsql set search_path = '' as $$
declare spec jsonb; key text; rule text; value jsonb; scalar text; optional boolean;
begin
  spec := ff_private.kind_schema(p_kind);
  if p_kind = 'appointment' and not (p_fields ? 'timeZoneIdentifier') then
    spec := spec - 'timeZoneIdentifier';
  end if;
  if p_kind = 'appointmentHorse' and not (p_fields ? 'plannedService') then
    spec := spec - 'plannedService';
  end if;
  if p_kind = 'workItem' and not (p_fields ? 'billingHoldID') then
    spec := spec - 'billingHoldID';
  end if;
  if spec is null or jsonb_typeof(p_fields) is distinct from 'object'
     or (select array_agg(k order by k) from jsonb_object_keys(spec) k)
       is distinct from (select array_agg(k order by k) from jsonb_object_keys(p_fields) k) then
    raise exception 'Invalid record fields' using errcode = '22023';
  end if;
  for key, rule in select * from jsonb_each_text(spec) loop
    value := p_fields->key;
    optional := right(rule, 1) = '?';
    rule := rtrim(rule, '?');
    if optional and value = 'null'::jsonb then continue; end if;
    scalar := p_fields->>key;
    if rule = 'string' then
      if jsonb_typeof(value) is distinct from 'string' or octet_length(scalar) > 65536 then
        raise exception 'Invalid text field' using errcode = '22023';
      end if;
    elsif rule = 'boolean' then
      if jsonb_typeof(value) is distinct from 'boolean' then
        raise exception 'Invalid boolean field' using errcode = '22023';
      end if;
    elsif rule = 'integer' then
      if jsonb_typeof(value) is distinct from 'number' or scalar !~ '^-?[0-9]+$'
         or scalar::numeric not between -9223372036854775808 and 9223372036854775807 then
        raise exception 'Invalid integer field' using errcode = '22023';
      end if;
    elsif rule = 'date' then
      if jsonb_typeof(value) is distinct from 'string'
         or scalar !~ '^-?[0-9]+([.][0-9]+)?([eE][+-]?[0-9]+)?$'
         or abs(scalar::numeric) > 1000000000000 then
        raise exception 'Invalid date field' using errcode = '22023';
      end if;
    elsif rule = 'uuid' then
      if jsonb_typeof(value) is distinct from 'string'
         or scalar !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then
        raise exception 'Invalid opaque identity' using errcode = '22023';
      end if;
    elsif left(rule, 5) = 'uuid:' then
      if jsonb_typeof(value) is distinct from 'string'
         or scalar !~ '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$' then
        raise exception 'Invalid relationship identity' using errcode = '22023';
      end if;
    else raise exception 'Unknown field type' using errcode = '22023';
    end if;
    if key in ('name','clientNameSnapshot','businessNameSnapshot','serviceNameSnapshot',
               'horseNameSnapshot','serviceLocationNameSnapshot') and btrim(scalar) = '' then
      raise exception 'Required name is empty' using errcode = '22023';
    end if;
    if key = 'timeZoneIdentifier' and not exists (select 1 from pg_timezone_names where name = scalar) then
      raise exception 'Invalid appointment time zone' using errcode = '22023';
    end if;
    if key = 'currencyCode' and scalar not in ('USD','TRY','GBP','EUR','CAD','AUD','NZD','ZAR') then
      raise exception 'Unsupported currency' using errcode = '22023';
    end if;
    if key in ('amountMinorUnits','defaultAmountMinorUnits') and scalar::bigint < 0 then
      raise exception 'Negative amount' using errcode = '22023';
    end if;
  end loop;
end $$;

create or replace function ff_private.sync_push_versioned(p_batch jsonb, p_protocol integer) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare actor uuid; workspace uuid; device uuid; operation uuid; fingerprint text;
        w ff_private.workspaces%rowtype; receipt ff_private.commits%rowtype;
        old ff_private.records%rowtype; mutation jsonb; record_value jsonb;
        fields_value jsonb; record_id uuid; record_kind text; expected bigint;
        next_revision bigint; normalized jsonb := '[]'::jsonb;
        new_line_ids uuid[] := '{}'; constraint_name text; has_holds boolean;
begin
  if p_protocol is null or p_protocol not in (1,2,3,4) then
    raise exception 'FF_PROTOCOL_UPGRADE_REQUIRED' using errcode = 'P0001';
  end if;
  if jsonb_typeof(p_batch) is distinct from 'object' or octet_length(p_batch::text) > 10485760
     or jsonb_typeof(p_batch->'mutations') is distinct from 'array'
     or jsonb_array_length(p_batch->'mutations') not between 1 and 10000 then
    raise exception 'Invalid batch size' using errcode = '22023';
  end if;
  workspace := (p_batch->>'workspaceID')::uuid;
  device := (p_batch->>'deviceID')::uuid;
  operation := (p_batch->>'operationID')::uuid;
  if workspace is null or device is null or operation is null then
    raise exception 'Missing batch identity' using errcode = '22023';
  end if;
  perform ff_private.require_access(workspace);
  select * into w from ff_private.workspaces where id = workspace for update;
  perform ff_private.require_access(workspace);
  actor := ff_private.actor();
  if not exists(select 1 from ff_private.devices d where d.workspace_id = workspace
                and d.id = device and d.user_id = actor) then
    raise exception 'Unregistered device' using errcode = '42501';
  end if;
  fingerprint := encode(sha256(convert_to(p_batch::text, 'UTF8')), 'hex');
  select * into receipt from ff_private.commits
    where workspace_id = workspace and operation_id = operation;
  if found then
    if receipt.request_hash <> fingerprint or receipt.protocol_version <> p_protocol then
      raise exception 'Operation identity reused' using errcode = '22023';
    end if;
    return jsonb_build_object('operationID', operation, 'revision', receipt.revision);
  end if;
  if p_protocol < w.minimum_sync_protocol then
    raise exception 'FF_PROTOCOL_UPGRADE_REQUIRED' using errcode = 'P0001';
  end if;
  if (select count(distinct value->>'id') from jsonb_array_elements(p_batch->'mutations'))
     <> jsonb_array_length(p_batch->'mutations') then
    raise exception 'Duplicate mutation identity' using errcode = '22023';
  end if;
  next_revision := w.revision + 1;
  perform ff_private.validate_history_deletions(workspace, p_batch->'mutations');
  perform ff_private.validate_history_changes(workspace, p_batch->'mutations', p_protocol);
  for mutation in select value from jsonb_array_elements(p_batch->'mutations') loop
    record_id := (mutation->>'id')::uuid;
    record_kind := mutation->>'kind';
    if p_protocol < 4 and record_kind = 'appointment' and mutation->'record'->'fields' ? 'timeZoneIdentifier' then
      raise exception 'FF_PROTOCOL_UPGRADE_REQUIRED' using errcode = 'P0001';
    end if;
    expected := (mutation->>'expectedRevision')::bigint;
    record_value := mutation->'record';
    if record_id is null or record_kind is null or expected is null or expected < 0 then
      raise exception 'Invalid mutation' using errcode = '22023';
    end if;
    select * into old from ff_private.records where workspace_id = workspace and id = record_id;
    if coalesce(old.revision, 0) <> expected then
      raise exception 'Record revision conflict' using errcode = '40001';
    end if;
    if old.id is not null and old.kind <> record_kind then
      raise exception 'Record kind changed' using errcode = '23514';
    end if;
    fields_value := null;
    if record_value is not null and record_value <> 'null'::jsonb then
      if (record_value->>'id')::uuid is distinct from record_id
         or record_value->>'kind' is distinct from record_kind then
        raise exception 'Record identity mismatch' using errcode = '22023';
      end if;
      fields_value := record_value->'fields';
      if record_kind = 'appointmentHorse' and old.fields->>'plannedService' is not null
         and not (fields_value ? 'plannedService') then
        raise exception 'FF_PROTOCOL_UPGRADE_REQUIRED' using errcode = 'P0001';
      end if;
      perform ff_private.validate_fields(record_kind, fields_value);
      if old.id is not null and old.fields is null then
        raise exception 'Deleted identity cannot be resurrected' using errcode = '23514';
      end if;
    end if;
    if record_kind = 'workItem' and fields_value is not null then
      if fields_value->>'billingHoldID' is not null and p_protocol < 2 then
        raise exception 'FF_PROTOCOL_UPGRADE_REQUIRED' using errcode = 'P0001';
      end if;

    end if;
    if record_kind = 'invoiceLineItem' and old.id is null and fields_value is not null then
      new_line_ids := array_append(new_line_ids, record_id);
    end if;

    if old.fields is not null and fields_value is null
       and record_kind = 'businessProfile' then
      raise exception 'Historical record cannot be deleted' using errcode = '23514';
    end if;
    if record_kind = 'invoice' and old.id is null and (
      device is distinct from w.invoicing_device_id or
      (p_batch->>'invoicingGeneration')::bigint is distinct from w.invoicing_generation
    ) then
      raise exception 'Designated invoicing device required' using errcode = '42501';
    end if;
    insert into ff_private.records(workspace_id, id, kind, fields, revision)
      values(workspace, record_id, record_kind, fields_value, next_revision)
      on conflict (workspace_id, id) do update
        set fields = excluded.fields, revision = excluded.revision;
    normalized := normalized || jsonb_build_array(jsonb_build_object(
      'id', record_id, 'kind', record_kind, 'expectedRevision', expected,
      'record', case when fields_value is null then null else
        jsonb_build_object('id', record_id, 'kind', record_kind, 'fields', fields_value) end));
  end loop;
  if exists (
    select 1 from ff_private.records l join ff_private.records source
      on source.workspace_id = l.workspace_id and source.id = (l.fields->>'sourceWorkItem')::uuid
    where l.workspace_id = workspace and l.id = any(new_line_ids)
      and source.fields->>'billingHoldID' is not null
  ) then raise exception 'FF_ALREADY_BILLED' using errcode = 'P0001'; end if;
  perform ff_private.validate_graph(workspace);
  select exists(select 1 from ff_private.records where workspace_id = workspace
    and kind = 'workItem' and fields->>'billingHoldID' is not null) into has_holds;
  update ff_private.workspaces set revision = next_revision,
    minimum_sync_protocol = greatest(minimum_sync_protocol, case when p_protocol >= 3 then p_protocol when has_holds then 2 else 1 end)
    where id = workspace;
  insert into ff_private.commits(workspace_id, revision, operation_id, request_hash, mutations, protocol_version)
    values(workspace, next_revision, operation, fingerprint, normalized, p_protocol);
  perform realtime.send(jsonb_build_object('revision', next_revision),
    'changed', 'ff-workspace:' || workspace::text, true);
  return jsonb_build_object('operationID', operation, 'revision', next_revision);
exception when unique_violation then
  get stacked diagnostics constraint_name = CONSTRAINT_NAME;
  if constraint_name = 'ff_invoice_number' then
    raise exception 'FF_INVOICE_NUMBER_COLLISION' using errcode = 'P0001';
  elsif constraint_name = 'ff_single_billing' then
    raise exception 'FF_ALREADY_BILLED' using errcode = 'P0001';
  else raise;
  end if;
end $$;

create or replace function ff_private.sync_pull_versioned(p_workspace uuid, p_cursor bigint, p_limit integer, p_protocol integer) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare w ff_private.workspaces%rowtype; transactions jsonb; last_cursor bigint;
begin
  perform ff_private.require_access(p_workspace);
  select * into w from ff_private.workspaces where id = p_workspace for share;
  perform ff_private.require_access(p_workspace);
  if p_protocol is null or p_protocol not in (1,2,3,4) or p_protocol < w.minimum_sync_protocol then
    raise exception 'FF_PROTOCOL_UPGRADE_REQUIRED' using errcode = 'P0001';
  end if;
  if p_cursor is null or p_cursor < 0 or p_cursor > w.revision
     or p_limit is null or p_limit not between 1 and 50 then
    raise exception 'Invalid pull cursor' using errcode = '22023';
  end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'workspaceID', p_workspace, 'revision', revision, 'mutations', case when p_protocol = 1
      then ff_private.legacy_mutations(mutations) else mutations end
  ) order by revision), '[]'::jsonb), coalesce(max(revision), p_cursor)
    into transactions, last_cursor from (
      select revision, mutations from ff_private.commits where workspace_id = p_workspace
        and revision > p_cursor order by revision limit p_limit
    ) page;
  return jsonb_build_object('workspaceID', p_workspace, 'cursor', last_cursor,
    'hasMore', last_cursor < w.revision, 'transactions', transactions,
    'invoicingDeviceID', w.invoicing_device_id, 'invoicingGeneration', w.invoicing_generation);
end $$;

create or replace function ff_private.sync_push_v4(p_batch jsonb) returns jsonb
language sql security definer set search_path = '' as $$
  select ff_private.sync_push_versioned(p_batch, 4)
$$;

create or replace function ff_private.sync_pull_v4(p_workspace uuid, p_cursor bigint, p_limit integer) returns jsonb
language sql security definer set search_path = '' as $$
  select ff_private.sync_pull_versioned(p_workspace, p_cursor, p_limit, 4)
$$;

create or replace function public.ff_sync_push_v4(p_batch jsonb) returns jsonb
language sql security invoker set search_path = '' as $$
  select ff_private.sync_push_v4(p_batch)
$$;

create or replace function public.ff_sync_pull_v4(p_workspace uuid, p_cursor bigint, p_limit integer) returns jsonb
language sql security invoker set search_path = '' as $$
  select ff_private.sync_pull_v4(p_workspace, p_cursor, p_limit)
$$;
revoke all on function public.ff_sync_push_v4(jsonb), public.ff_sync_pull_v4(uuid,bigint,integer),
  ff_private.sync_push_v4(jsonb), ff_private.sync_pull_v4(uuid,bigint,integer) from public, anon, authenticated;
grant execute on function public.ff_sync_push_v4(jsonb), public.ff_sync_pull_v4(uuid,bigint,integer),
  ff_private.sync_push_v4(jsonb), ff_private.sync_pull_v4(uuid,bigint,integer) to authenticated;

-- Existing sharing installations keep their permissions and receive the same projections.
-- Fresh sharing deployments already include these definitions in client_sharing.sql.
do $upgrade_sharing$
begin
  if to_regnamespace('ff_shared_private') is not null then
    if to_regprocedure('ff_shared_private.checked_next(uuid,uuid,uuid,jsonb)') is not null then
      execute $checked_next$
create or replace function ff_shared_private.checked_next(p_connection uuid,p_horse uuid,p_next uuid,p_revisions jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c ff_shared_private.connections%rowtype; next_fields jsonb; barn jsonb; relation uuid; first_upcoming jsonb;
begin
  select * into c from ff_shared_private.connections where id=p_connection;
  perform ff_shared_private.require_owner(c.workspace_id);
  first_upcoming:=ff_shared_private.upcoming(p_connection,p_horse);
  if p_next is null then
    if first_upcoming is not null then raise exception 'Follow-up changed; review the visit' using errcode='40001'; end if;
    return null;
  end if;
  next_fields:=ff_shared_private.checked_record(c.workspace_id,p_next,'appointment',p_revisions);
  select id into relation from ff_private.records where workspace_id=c.workspace_id and kind='appointmentHorse'
    and fields->>'appointment'=p_next::text and fields->>'horse'=p_horse::text;
  if relation is null or first_upcoming is null or (next_fields->>'startDate')::numeric<>(first_upcoming->>'startDate')::numeric
    or exists(select 1 from ff_private.records v where v.workspace_id=c.workspace_id and v.kind='visit'
      and v.fields->>'appointment'=p_next::text and v.fields->>'completedAt' is not null) then
    raise exception 'Follow-up changed; review the visit' using errcode='40001';
  end if;
  perform ff_shared_private.checked_record(c.workspace_id,relation,'appointmentHorse',p_revisions);
  barn:=ff_shared_private.checked_record(c.workspace_id,(next_fields->>'barn')::uuid,'barn',p_revisions);
  return jsonb_build_object('appointmentID',p_next,'startDate',(next_fields->>'startDate')::numeric,'timeZoneIdentifier',next_fields->>'timeZoneIdentifier','location',barn->>'name');
end $$;
$checked_next$;
    end if;
    if to_regprocedure('ff_shared_private.client_feed()') is not null then
      execute $client_feed$
create or replace function ff_shared_private.client_feed() returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; connections jsonb; horses jsonb; appointments jsonb; summaries jsonb;
begin
  actor:=ff_shared_private.actor();
  if actor is null then raise exception 'Live client account required' using errcode='42501'; end if;
  if (select count(*) from ff_shared_private.connections where client_user_id=actor and revoked_at is null)>100 then
    raise exception 'Connection limit exceeded' using errcode='54000'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',c.id,'businessName',coalesce(b.fields->>'name','Farrier')) order by c.id),'[]'::jsonb)
    into connections from ff_shared_private.connections c
    left join ff_private.records b on b.workspace_id=c.workspace_id and b.kind='businessProfile' and b.fields is not null
    where c.client_user_id=actor and c.revoked_at is null and ff_shared_private.can_read_connection(c.id);
  summaries:=ff_shared_private.shared_summaries(actor);
  select coalesce(jsonb_agg(jsonb_build_object('connectionID',c.id,'horseID',h.id,'name',h.fields->>'name','summaryCount',
    (select count(*) from ff_shared_private.publications p join ff_shared_private.revisions r on r.id=p.current_revision_id
      where p.connection_id=c.id and r.snapshot->'horses' @> jsonb_build_array(jsonb_build_object('horseID',h.id))
        and ff_shared_private.visible_snapshot(r.id) is not null))
    order by h.fields->>'name',c.id,h.id),'[]'::jsonb) into horses
    from ff_shared_private.connections c join ff_shared_private.horse_grants g on g.connection_id=c.id
    join ff_private.records h on h.workspace_id=c.workspace_id and h.id=g.horse_id
    where c.client_user_id=actor and ff_shared_private.can_read_horse(c.id,h.id);
  select coalesce(jsonb_agg(jsonb_build_object('connectionID',c.id,'appointmentID',a.id,
    'startDate',(a.fields->>'startDate')::numeric,'timeZoneIdentifier',a.fields->>'timeZoneIdentifier','location',b.fields->>'name','horseIDs',shared.horses)
    order by (a.fields->>'startDate')::numeric,c.id,a.id),'[]'::jsonb) into appointments
    from ff_shared_private.connections c
    join ff_private.records a on a.workspace_id=c.workspace_id and a.kind='appointment' and a.fields is not null
    join ff_private.records b on b.workspace_id=c.workspace_id and b.id=(a.fields->>'barn')::uuid and b.kind='barn' and b.fields is not null
    cross join lateral(select jsonb_agg(ah.fields->>'horse' order by ah.fields->>'horse') as horses
      from ff_private.records ah where ah.workspace_id=c.workspace_id and ah.kind='appointmentHorse'
        and ah.fields->>'appointment'=a.id::text and ff_shared_private.can_read_horse(c.id,(ah.fields->>'horse')::uuid)) shared
    where c.client_user_id=actor and ff_shared_private.can_read_connection(c.id) and shared.horses is not null
      and (a.fields->>'startDate')::numeric>extract(epoch from now())
      and not exists(select 1 from ff_private.records v where v.workspace_id=c.workspace_id and v.kind='visit'
        and v.fields->>'appointment'=a.id::text and v.fields->'completedAt'<>'null'::jsonb);
  return jsonb_build_object('connections',connections,'horses',horses,'appointments',appointments,'summaries',summaries,
    'updatedAt',extract(epoch from clock_timestamp()));
end $$;
$client_feed$;
    end if;
  end if;
end $upgrade_sharing$;
commit;
