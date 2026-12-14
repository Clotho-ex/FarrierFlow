-- Desired client-sharing state. Install after solo_sync.sql and deletion_worker.sql.
-- Clients have no direct access to the business-backup tables.
begin;
create schema ff_shared_private;
revoke all on schema ff_shared_private from public, anon, authenticated, service_role;
grant usage on schema ff_shared_private to anon, authenticated, service_role;
-- Enable only after the reviewed schema AND shared-photo deletion worker are deployed.
create table ff_shared_private.deployment_state (
  id boolean primary key default true check(id),
  ready boolean not null default false
);
insert into ff_shared_private.deployment_state(id,ready) values(true,false);
alter table ff_shared_private.deployment_state enable row level security;

create table ff_shared_private.connections (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references ff_private.workspaces(id) on delete cascade,
  client_id uuid not null,
  client_user_id uuid references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  revoked_at timestamptz
);
create unique index ff_shared_one_recipient on ff_shared_private.connections(workspace_id,client_id) where revoked_at is null;
create index ff_shared_recipient on ff_shared_private.connections(client_user_id) where revoked_at is null;
create table ff_shared_private.horse_grants (
  connection_id uuid not null references ff_shared_private.connections(id) on delete cascade,
  horse_id uuid not null,
  revoked_at timestamptz,
  primary key(connection_id,horse_id)
);
create table ff_shared_private.invitations (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null unique references ff_shared_private.connections(id) on delete cascade,
  secret_hash text not null check(secret_hash ~ '^[a-f0-9]{64}$'),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now()+interval '7 days',
  consumed_at timestamptz,
  check(expires_at>created_at)
);
create table ff_shared_private.claim_attempts (
  account_id uuid primary key references auth.users(id) on delete cascade,
  window_started timestamptz not null,
  attempts integer not null check(attempts between 1 and 1000000)
);
alter table ff_shared_private.connections enable row level security;
alter table ff_shared_private.horse_grants enable row level security;
alter table ff_shared_private.invitations enable row level security;
alter table ff_shared_private.claim_attempts enable row level security;
revoke all on all tables in schema ff_shared_private from public, anon, authenticated, service_role;

create function ff_shared_private.account_active(p_user uuid) returns boolean
language sql volatile security definer set search_path='' as $$
  select p_user is not null and exists(select 1 from auth.users where id=p_user and not is_anonymous)
    and not exists(select 1 from ff_private.workspaces where owner_id=p_user and deleting)
$$;
create function ff_shared_private.actor() returns uuid
language sql volatile security definer set search_path='' as $$
  select ff_private.actor() where ff_shared_private.account_active(ff_private.actor())
    and exists(select 1 from ff_shared_private.deployment_state where ready)
$$;
create function ff_shared_private.is_owner(p_workspace uuid) returns boolean
language sql volatile security definer set search_path='' as $$
  select exists(select 1 from ff_private.workspaces w join ff_private.memberships m on m.workspace_id=w.id
    where w.id=p_workspace and w.owner_id=ff_shared_private.actor() and not w.deleting
      and m.user_id=w.owner_id and m.role='owner' and m.revoked_at is null)
$$;
create function ff_shared_private.require_owner(p_workspace uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if not ff_shared_private.is_owner(p_workspace) then
    raise exception 'Sharing owner access denied' using errcode='42501';
  end if;
end $$;
create function ff_shared_private.can_read_connection(p_connection uuid) returns boolean
language sql volatile security definer set search_path='' as $$
  select exists(select 1 from ff_shared_private.connections c join ff_private.workspaces w on w.id=c.workspace_id
    where c.id=p_connection and c.revoked_at is null and not w.deleting
      and (ff_shared_private.is_owner(w.id) or (c.client_user_id=ff_shared_private.actor()
        and ff_shared_private.account_active(w.owner_id))))
$$;
create function ff_shared_private.can_read_horse(p_connection uuid,p_horse uuid) returns boolean
language sql volatile security definer set search_path='' as $$
  select ff_shared_private.can_read_connection(p_connection) and exists(
    select 1 from ff_shared_private.connections c
    join ff_shared_private.horse_grants g on g.connection_id=c.id and g.revoked_at is null
    join ff_private.records h on h.workspace_id=c.workspace_id and h.id=g.horse_id and h.kind='horse' and h.fields is not null
    join ff_private.records owner on owner.workspace_id=c.workspace_id and owner.id=c.client_id and owner.kind='client' and owner.fields is not null
    where c.id=p_connection and g.horse_id=p_horse and h.fields->>'client'=c.client_id::text)
$$;
create function ff_shared_private.connection_json(p_connection uuid) returns jsonb
language sql volatile security definer set search_path='' as $$
  select jsonb_build_object('id',c.id,'clientID',c.client_id,
    'status',case when c.revoked_at is not null then 'revoked'
      when c.client_user_id is not null then 'connected' when i.expires_at<=now() then 'expired' else 'pending' end,
    'createdAt',extract(epoch from c.created_at),'expiresAt',extract(epoch from i.expires_at),
    'horseIDs',coalesce((select jsonb_agg(g.horse_id order by g.horse_id) from ff_shared_private.horse_grants g
      where g.connection_id=c.id and g.revoked_at is null),'[]'::jsonb))
  from ff_shared_private.connections c left join ff_shared_private.invitations i on i.connection_id=c.id
  where c.id=p_connection
$$;
create function ff_shared_private.owner_connections(p_workspace uuid,p_client uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  perform ff_shared_private.require_owner(p_workspace);
  select coalesce(jsonb_agg(ff_shared_private.connection_json(c.id) order by c.created_at desc,c.id),'[]'::jsonb)
    into result from (select * from ff_shared_private.connections where workspace_id=p_workspace and client_id=p_client
      order by created_at desc,id limit 50) c;
  return result;
end $$;
create function ff_shared_private.invite(p_workspace uuid,p_client uuid,p_horses uuid[]) returns jsonb
language plpgsql security definer set search_path='' as $$
declare connection uuid; invite_id uuid; secret text; expires timestamptz;
begin
  perform ff_shared_private.require_owner(p_workspace);
  perform 1 from ff_private.workspaces where id=p_workspace for update;
  perform ff_shared_private.require_owner(p_workspace);
  if p_client is null or p_horses is null or cardinality(p_horses) not between 1 and 50
    or array_position(p_horses,null) is not null
    or cardinality(p_horses)<>(select count(distinct id) from unnest(p_horses) id)
    or not exists(select 1 from ff_private.records where workspace_id=p_workspace and id=p_client and kind='client' and fields is not null)
    or exists(select 1 from unnest(p_horses) as chosen(horse_id) where not exists(select 1 from ff_private.records h
      where h.workspace_id=p_workspace and h.id=chosen.horse_id and h.kind='horse' and h.fields->>'client'=p_client::text)) then
    raise exception 'Choose current horses belonging to this client' using errcode='22023';
  end if;
  if exists(select 1 from ff_shared_private.connections where workspace_id=p_workspace and client_id=p_client
    and revoked_at is null and client_user_id is not null) then
    raise exception 'Revoke the existing connection before inviting another account' using errcode='23514';
  end if;
  update ff_shared_private.connections set revoked_at=now() where workspace_id=p_workspace and client_id=p_client and revoked_at is null;
  insert into ff_shared_private.connections(workspace_id,client_id) values(p_workspace,p_client) returning id into connection;
  insert into ff_shared_private.horse_grants(connection_id,horse_id) select connection,id from unnest(p_horses) id;
  -- Two independent v4 UUIDs provide244 random bits; only their digest persists.
  secret:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
  insert into ff_shared_private.invitations(connection_id,secret_hash)
    values(connection,encode(sha256(convert_to(secret,'UTF8')),'hex')) returning id,expires_at into invite_id,expires;
  return jsonb_build_object('connectionID',connection,'code','FF-'||invite_id::text||'.'||secret,
    'expiresAt',extract(epoch from expires));
end $$;
create function ff_shared_private.claim(p_code text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid; attempt integer; invitation ff_shared_private.invitations%rowtype;
  connection ff_shared_private.connections%rowtype; code text; verified boolean:=false;
begin
  actor:=ff_shared_private.actor();
  if actor is null then raise exception 'Live account required' using errcode='42501'; end if;
  if p_code is not null and octet_length(p_code)<=128 then code:=lower(btrim(p_code)); end if;
  if code is not null and code ~ '^ff-[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}[.][a-f0-9]{64}$' then
    select * into invitation from ff_shared_private.invitations where id=substring(code from 4 for 36)::uuid;
    if found and invitation.secret_hash=encode(sha256(convert_to(split_part(code,'.',2),'UTF8')),'hex') then
      select * into connection from ff_shared_private.connections where id=invitation.connection_id;
      -- Match invite/revoke/publication ordering before deciding whether this is still pending.
      perform 1 from ff_private.workspaces where id=connection.workspace_id for update;
      select * into connection from ff_shared_private.connections where id=invitation.connection_id for update;
      select * into invitation from ff_shared_private.invitations where id=invitation.id for update;
      verified:=connection.id is not null and connection.revoked_at is null
        and invitation.secret_hash=encode(sha256(convert_to(split_part(code,'.',2),'UTF8')),'hex')
        and exists(select 1 from ff_private.workspaces w where w.id=connection.workspace_id and not w.deleting
          and w.owner_id<>actor and ff_shared_private.account_active(w.owner_id));
      -- This proves an already accepted identity; it cannot create or restore any grant.
      if verified and invitation.consumed_at is not null and connection.client_user_id=actor then
        return jsonb_build_object('status','joined','connectionID',connection.id);
      end if;
    end if;
  end if;
  insert into ff_shared_private.claim_attempts(account_id,window_started,attempts) values(actor,now(),1)
    on conflict(account_id) do update set
      attempts=case when ff_shared_private.claim_attempts.window_started<=now()-interval '10 minutes' then 1
        else least(ff_shared_private.claim_attempts.attempts+1,1000000) end,
      window_started=case when ff_shared_private.claim_attempts.window_started<=now()-interval '10 minutes' then now()
        else ff_shared_private.claim_attempts.window_started end
    returning attempts into attempt;
  if attempt>10 then return jsonb_build_object('status','rateLimited'); end if;
  if not verified or invitation.consumed_at is not null or invitation.expires_at<=now() then
    return jsonb_build_object('status','invalid'); end if;
  if not exists(select 1 from ff_shared_private.horse_grants g join ff_private.records h
    on h.workspace_id=connection.workspace_id and h.id=g.horse_id and h.kind='horse' and h.fields->>'client'=connection.client_id::text
    where g.connection_id=connection.id and g.revoked_at is null) then return jsonb_build_object('status','invalid'); end if;
  update ff_shared_private.connections set client_user_id=actor where id=connection.id;
  update ff_shared_private.invitations set consumed_at=now() where id=invitation.id;
  return jsonb_build_object('status','joined','connectionID',connection.id);
end $$;
create function ff_shared_private.revoke(p_connection uuid) returns void
language plpgsql security definer set search_path='' as $$
declare workspace uuid;
begin
  select workspace_id into workspace from ff_shared_private.connections where id=p_connection;
  perform ff_shared_private.require_owner(workspace);
  perform 1 from ff_private.workspaces where id=workspace for update;
  perform ff_shared_private.require_owner(workspace);
  update ff_shared_private.connections set revoked_at=coalesce(revoked_at,now()) where id=p_connection;
end $$;
create function ff_shared_private.leave_connection(p_connection uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
  if ff_shared_private.actor() is null then raise exception 'Live account required' using errcode='42501'; end if;
  update ff_shared_private.connections set revoked_at=coalesce(revoked_at,now())
    where id=p_connection and client_user_id=ff_shared_private.actor();
  if not found then raise exception 'Connection access denied' using errcode='42501'; end if;
end $$;

create function ff_shared_private.revoke_changed_horse() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if new.kind='horse' then
    update ff_shared_private.horse_grants g set revoked_at=now()
      from ff_shared_private.connections c where c.id=g.connection_id and c.workspace_id=new.workspace_id
        and g.horse_id=new.id and g.revoked_at is null
        and (new.fields is null or new.fields->>'client' is distinct from c.client_id::text);
  elsif new.kind='photograph' then
    update ff_shared_private.assets a set revoked_at=now() from ff_shared_private.revisions r,ff_shared_private.connections c
      where r.id=a.revision_id and c.id=r.connection_id and c.workspace_id=new.workspace_id and a.source_photo_id=new.id
        and a.revoked_at is null and (new.fields is null or not exists(select 1 from ff_private.records member
          where member.workspace_id=c.workspace_id and member.id::text=new.fields->>'visitHorse' and member.kind='visitHorse'
            and member.fields->>'visit'=r.visit_id::text and member.fields->>'horse'=a.horse_id::text));
  elsif new.kind='visit' and new.fields->>'completedAt' is null then
    update ff_shared_private.revisions r set status='retired' from ff_shared_private.connections c
      where c.id=r.connection_id and c.workspace_id=new.workspace_id and r.visit_id=new.id and r.status='published';
    update ff_shared_private.publications p set current_revision_id=null,version=version+1 from ff_shared_private.connections c
      where c.id=p.connection_id and c.workspace_id=new.workspace_id and p.visit_id=new.id and p.current_revision_id is not null;
  elsif new.kind='client' and new.fields is null then
    update ff_shared_private.connections set revoked_at=coalesce(revoked_at,now())
      where workspace_id=new.workspace_id and client_id=new.id;
  end if;
  return new;
end $$;
create trigger ff_share_revoke_ownership after update of fields on ff_private.records
  for each row execute function ff_shared_private.revoke_changed_horse();

create function ff_shared_private.upcoming(p_connection uuid,p_horse uuid) returns jsonb
language sql volatile security definer set search_path='' as $$
  select jsonb_build_object('appointmentID',a.id,'startDate',(a.fields->>'startDate')::numeric,
    'location',b.fields->>'name')
  from ff_shared_private.connections c
  join ff_private.records h on h.workspace_id=c.workspace_id and h.kind='appointmentHorse' and h.fields->>'horse'=p_horse::text
  join ff_private.records a on a.workspace_id=c.workspace_id and a.id=(h.fields->>'appointment')::uuid and a.kind='appointment' and a.fields is not null
  join ff_private.records b on b.workspace_id=c.workspace_id and b.id=(a.fields->>'barn')::uuid and b.kind='barn' and b.fields is not null
  where c.id=p_connection and ff_shared_private.can_read_horse(p_connection,p_horse)
    and (a.fields->>'startDate')::numeric>extract(epoch from now())
    and not exists(select 1 from ff_private.records v where v.workspace_id=c.workspace_id and v.kind='visit'
      and v.fields->>'appointment'=a.id::text and v.fields->'completedAt'<>'null'::jsonb)
  order by (a.fields->>'startDate')::numeric,a.id limit 1
$$;
create table ff_shared_private.publications (
  connection_id uuid not null references ff_shared_private.connections(id) on delete cascade,
  visit_id uuid not null,
  current_revision_id uuid,
  version bigint not null default 0 check(version>=0),
  primary key(connection_id,visit_id)
);
create table ff_shared_private.revisions (
  id uuid primary key default gen_random_uuid(),
  connection_id uuid not null references ff_shared_private.connections(id) on delete cascade,
  visit_id uuid not null,
  operation_id uuid not null,
  expected_version bigint not null check(expected_version>=0),
  request jsonb not null,
  request_hash text not null,
  snapshot jsonb not null,
  status text not null default 'staged' check(status in ('staged','published','retired','abandoned')),
  created_at timestamptz not null default now(),
  published_at timestamptz,
  unique(connection_id,operation_id)
);
alter table ff_shared_private.publications add foreign key(current_revision_id) references ff_shared_private.revisions(id) on delete set null;
create table ff_shared_private.assets (
  id uuid primary key,
  revision_id uuid not null references ff_shared_private.revisions(id) on delete cascade,
  source_photo_id uuid not null,
  horse_id uuid not null,
  revoked_at timestamptz,
  digest text not null check(digest ~ '^[a-f0-9]{64}$'),
  byte_count bigint not null check(byte_count between 1 and 8388608),
  pixel_width integer not null check(pixel_width between 1 and 2048),
  pixel_height integer not null check(pixel_height between 1 and 2048),
  unique(revision_id,source_photo_id)
);
alter table ff_shared_private.publications enable row level security;
alter table ff_shared_private.revisions enable row level security;
alter table ff_shared_private.assets enable row level security;
revoke all on ff_shared_private.publications,ff_shared_private.revisions,ff_shared_private.assets from public,anon,authenticated,service_role;

create function ff_shared_private.has_keys(p_value jsonb,p_keys text[]) returns boolean
language sql immutable set search_path='' as $$
  select jsonb_typeof(p_value)='object' and (select array_agg(k order by k) from jsonb_object_keys(p_value) k)
    =(select array_agg(k order by k) from unnest(p_keys) k)
$$;
create function ff_shared_private.is_uuid(p_value text) returns boolean language sql immutable set search_path='' as $$
  select p_value is not null and p_value ~* '^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$'
$$;
create function ff_shared_private.checked_record(p_workspace uuid,p_id uuid,p_kind text,p_revisions jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r ff_private.records%rowtype;
begin
  perform ff_shared_private.require_owner(p_workspace);
  select * into r from ff_private.records where workspace_id=p_workspace and id=p_id and kind=p_kind and fields is not null;
  if not found or p_revisions->>p_id::text is distinct from r.revision::text then
    raise exception 'Shared source changed; review the visit' using errcode='40001';
  end if;
  return r.fields;
end $$;
create function ff_shared_private.checked_next(p_connection uuid,p_horse uuid,p_next uuid,p_revisions jsonb) returns jsonb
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
create function ff_shared_private.stage_result(p_revision uuid) returns jsonb
language sql volatile security definer set search_path='' as $$
  select jsonb_build_object('revisionID',r.id,'expectedVersion',r.expected_version,'status',r.status,
    'assets',coalesce((select jsonb_agg(jsonb_build_object('photoID',a.source_photo_id,'id',a.id,
      'path',c.workspace_id::text||'/'||a.id::text||'.jpg','digest',a.digest,'byteCount',a.byte_count,
      'uploaded',exists(select 1 from storage.objects o where o.bucket_id='farrierflow-shared'
        and o.name=c.workspace_id::text||'/'||a.id::text||'.jpg'
        and case when o.metadata->>'size' ~ '^[0-9]{1,10}$' then (o.metadata->>'size')::bigint=a.byte_count else false end
        and o.metadata->>'mimetype'='image/jpeg')) order by a.id)
      from ff_shared_private.assets a where a.revision_id=r.id),'[]'::jsonb))
    from ff_shared_private.revisions r join ff_shared_private.connections c on c.id=r.connection_id where r.id=p_revision
$$;
create function ff_shared_private.stage(p_input jsonb) returns jsonb
language plpgsql security definer set search_path='' as $$
declare c ff_shared_private.connections%rowtype; slot ff_shared_private.publications%rowtype; previous ff_shared_private.revisions%rowtype;
  revision uuid:=gen_random_uuid(); operation uuid; visit uuid; expected jsonb; pair record; v jsonb; b jsonb; client_fields jsonb;
  option jsonb; horse uuid; horse_fields jsonb; member uuid; member_fields jsonb; work record; services jsonb;
  photos jsonb; photo jsonb; photo_id uuid; photo_fields jsonb; asset uuid; all_horses jsonb:='[]'::jsonb;
  next_id uuid; next_booking jsonb; payload jsonb; digest text; photo_count integer:=0; seen uuid[]:='{}';
begin
  if not ff_shared_private.has_keys(p_input,array['connectionID','visitID','operationID','expectedRevisions','expectedPublicationVersion','includesNextAppointment','horses'])
    or octet_length(p_input::text)>4194304 or not ff_shared_private.is_uuid(p_input->>'connectionID')
    or not ff_shared_private.is_uuid(p_input->>'visitID') or not ff_shared_private.is_uuid(p_input->>'operationID')
    or jsonb_typeof(p_input->'expectedPublicationVersion')<>'number' or coalesce(p_input->>'expectedPublicationVersion','') !~ '^(0|[1-9][0-9]{0,18})$'
    or jsonb_typeof(p_input->'expectedRevisions')<>'object' or jsonb_typeof(p_input->'includesNextAppointment')<>'boolean'
    or jsonb_typeof(p_input->'horses')<>'array' or jsonb_array_length(p_input->'horses') not between 1 and 50 then
    raise exception 'Invalid reviewed summary' using errcode='22023';
  end if;
  select * into c from ff_shared_private.connections where id=(p_input->>'connectionID')::uuid;
  perform ff_shared_private.require_owner(c.workspace_id);
  perform 1 from ff_private.workspaces where id=c.workspace_id for update;
  select * into c from ff_shared_private.connections where id=c.id for update;
  perform ff_shared_private.require_owner(c.workspace_id);
  if c.revoked_at is not null or c.client_user_id is null or not ff_shared_private.account_active(c.client_user_id) then
    raise exception 'Connected client required' using errcode='42501'; end if;
  operation:=(p_input->>'operationID')::uuid;visit:=(p_input->>'visitID')::uuid;
  digest:=encode(sha256(convert_to(p_input::text,'UTF8')),'hex');
  select * into previous from ff_shared_private.revisions where connection_id=c.id and operation_id=operation;
  if found then
    if previous.request_hash<>digest then raise exception 'Publication identity reused' using errcode='22023'; end if;
    return ff_shared_private.stage_result(previous.id);
  end if;
  if (select count(*) from ff_shared_private.revisions r join ff_shared_private.connections owner on owner.id=r.connection_id
    where owner.workspace_id=c.workspace_id and r.status='staged' and r.created_at>now()-interval '1 day')>=100 then
    raise exception 'Finish or discard earlier publications first' using errcode='54000'; end if;
  if (select count(*) from jsonb_object_keys(p_input->'expectedRevisions'))>5000 then
    raise exception 'Summary source is too large' using errcode='54000'; end if;
  if exists(select 1 from jsonb_each(p_input->'expectedRevisions') e where not ff_shared_private.is_uuid(e.key)
    or jsonb_typeof(e.value)<>'number' or e.value::text !~ '^[1-9][0-9]{0,18}$') then
    raise exception 'Invalid source revisions' using errcode='22023'; end if;
  select coalesce(jsonb_object_agg(lower(key),value),'{}'::jsonb) into expected from jsonb_each(p_input->'expectedRevisions');
  if (select count(*) from jsonb_object_keys(expected))<>(select count(*) from jsonb_object_keys(p_input->'expectedRevisions')) then
    raise exception 'Duplicate source identities' using errcode='22023'; end if;
  for pair in select key,value from jsonb_each(expected) loop
    if not exists(select 1 from ff_private.records r where r.workspace_id=c.workspace_id and r.id=pair.key::uuid
      and r.fields is not null and r.revision::text=pair.value::text) then
      raise exception 'Source changed; sync and review the visit' using errcode='40001'; end if;
  end loop;
  v:=ff_shared_private.checked_record(c.workspace_id,visit,'visit',expected);
  if v->>'completedAt' is null then raise exception 'Completed visit required' using errcode='22023'; end if;
  client_fields:=ff_shared_private.checked_record(c.workspace_id,c.client_id,'client',expected);
  if (select count(*) from ff_private.records r where r.workspace_id=c.workspace_id and r.kind='businessProfile' and r.fields is not null)>1 then
    raise exception 'Business identity unavailable' using errcode='22023'; end if;
  select ff_shared_private.checked_record(c.workspace_id,r.id,'businessProfile',expected) into b
    from ff_private.records r where r.workspace_id=c.workspace_id and r.kind='businessProfile' and r.fields is not null;
  insert into ff_shared_private.publications(connection_id,visit_id) values(c.id,visit) on conflict do nothing;
  select * into slot from ff_shared_private.publications where connection_id=c.id and visit_id=visit for update;
  if slot.version<>(p_input->>'expectedPublicationVersion')::bigint then
    raise exception 'Shared version changed since review' using errcode='40001'; end if;
  insert into ff_shared_private.revisions(id,connection_id,visit_id,operation_id,expected_version,request,request_hash,snapshot)
    values(revision,c.id,visit,operation,slot.version,jsonb_set(p_input,'{expectedRevisions}',expected),digest,'{}');
  for option in select value from jsonb_array_elements(p_input->'horses') loop
    if not ff_shared_private.has_keys(option,array['horseID','note','photos','nextAppointmentID'])
      or not ff_shared_private.is_uuid(option->>'horseID')
      or not (option->'note'='null'::jsonb or (jsonb_typeof(option->'note')='string' and length(btrim(option->>'note'))>0 and octet_length(option->>'note')<=65536))
      or jsonb_typeof(option->'photos')<>'array'
      or not (option->'nextAppointmentID'='null'::jsonb or ff_shared_private.is_uuid(option->>'nextAppointmentID')) then
      raise exception 'Invalid selected content' using errcode='22023'; end if;
    horse:=(option->>'horseID')::uuid;
    if horse=any(seen) or not ff_shared_private.can_read_horse(c.id,horse) then
      raise exception 'Horse access denied' using errcode='42501'; end if;
    seen:=array_append(seen,horse);
    horse_fields:=ff_shared_private.checked_record(c.workspace_id,horse,'horse',expected);
    select r.id into member from ff_private.records r where r.workspace_id=c.workspace_id and r.kind='visitHorse'
      and r.fields->>'visit'=visit::text and r.fields->>'horse'=horse::text;
    member_fields:=ff_shared_private.checked_record(c.workspace_id,member,'visitHorse',expected);
    if member_fields->>'outcomeRawValue' not in ('serviced','notServiced') then raise exception 'Resolved work required' using errcode='22023'; end if;
    services:='[]'::jsonb;
    for work in select r.id,r.fields from ff_private.records r where r.workspace_id=c.workspace_id and r.kind='workItem'
      and r.fields->>'visitHorse'=member::text order by r.fields->>'serviceNameSnapshot',r.id loop
      perform ff_shared_private.checked_record(c.workspace_id,work.id,'workItem',expected);
      services:=services||jsonb_build_array(work.fields->>'serviceNameSnapshot');
    end loop;
    if member_fields->>'outcomeRawValue'='notServiced' and services<>'[]'::jsonb then
      raise exception 'Unserviced horse has performed work' using errcode='22023'; end if;
    photos:='[]'::jsonb;
    for photo in select value from jsonb_array_elements(option->'photos') loop
      photo_count:=photo_count+1;
      if photo_count>100 or not ff_shared_private.has_keys(photo,array['photoID','digest','byteCount','pixelWidth','pixelHeight'])
        or not ff_shared_private.is_uuid(photo->>'photoID') or coalesce(photo->>'digest','') !~ '^[a-f0-9]{64}$'
        or jsonb_typeof(photo->'byteCount')<>'number' or coalesce(photo->>'byteCount','') !~ '^[0-9]{1,7}$'
        or jsonb_typeof(photo->'pixelWidth')<>'number' or coalesce(photo->>'pixelWidth','') !~ '^[0-9]{1,4}$'
        or jsonb_typeof(photo->'pixelHeight')<>'number' or coalesce(photo->>'pixelHeight','') !~ '^[0-9]{1,4}$' then
        raise exception 'Invalid selected photograph' using errcode='22023'; end if;
      photo_id:=(photo->>'photoID')::uuid;
      photo_fields:=ff_shared_private.checked_record(c.workspace_id,photo_id,'photograph',expected);
      if photo_fields->>'visitHorse' is distinct from member::text then raise exception 'Photograph access denied' using errcode='42501'; end if;
      asset:=gen_random_uuid();
      insert into ff_shared_private.assets(id,revision_id,source_photo_id,horse_id,digest,byte_count,pixel_width,pixel_height)
        values(asset,revision,photo_id,horse,photo->>'digest',(photo->>'byteCount')::bigint,(photo->>'pixelWidth')::integer,(photo->>'pixelHeight')::integer);
      photos:=photos||jsonb_build_array(jsonb_build_object('id',asset,'path',c.workspace_id::text||'/'||asset::text||'.jpg',
        'digest',photo->>'digest','byteCount',(photo->>'byteCount')::bigint,'pixelWidth',(photo->>'pixelWidth')::integer,
        'pixelHeight',(photo->>'pixelHeight')::integer,'createdAt',(photo_fields->>'createdAt')::numeric));
    end loop;
    next_id:=nullif(option->>'nextAppointmentID','')::uuid;next_booking:=null;
    if (p_input->>'includesNextAppointment')::boolean then next_booking:=ff_shared_private.checked_next(c.id,horse,next_id,expected);
    elsif next_id is not null then raise exception 'Unexpected follow-up selection' using errcode='22023'; end if;
    all_horses:=all_horses||jsonb_build_array(jsonb_build_object('horseID',horse,'name',horse_fields->>'name',
      'wasServiced',member_fields->>'outcomeRawValue'='serviced','services',services,'note',option->'note','photos',photos,
      'includesNextAppointment',(p_input->>'includesNextAppointment')::boolean,'nextAppointment',next_booking));
  end loop;
  payload:=jsonb_build_object('businessName',b->>'name','clientName',client_fields->>'name',
    'startedAt',(v->>'startedAt')::numeric,'location',v->>'serviceLocationNameSnapshot','horses',all_horses);
  if octet_length(payload::text)>4194304 then raise exception 'Summary is too large' using errcode='54000'; end if;
  update ff_shared_private.revisions set snapshot=payload where id=revision;
  return ff_shared_private.stage_result(revision);
end $$;
create function ff_shared_private.verify_revision(p_revision uuid) returns void
language plpgsql security definer set search_path='' as $$
declare r ff_shared_private.revisions%rowtype; c ff_shared_private.connections%rowtype; pair record;
  option jsonb; member uuid; work record;
begin
  select * into r from ff_shared_private.revisions where id=p_revision;
  select * into c from ff_shared_private.connections where id=r.connection_id;
  perform ff_shared_private.require_owner(c.workspace_id);
  for pair in select key,value from jsonb_each(r.request->'expectedRevisions') loop
    if not exists(select 1 from ff_private.records source where source.workspace_id=c.workspace_id and source.id=pair.key::uuid
      and source.fields is not null and source.revision::text=pair.value::text) then
      raise exception 'Source changed; review the visit' using errcode='40001'; end if;
  end loop;
  for option in select value from jsonb_array_elements(r.request->'horses') loop
    if not ff_shared_private.can_read_horse(c.id,(option->>'horseID')::uuid) then raise exception 'Horse access revoked' using errcode='42501'; end if;
    select source.id into member from ff_private.records source where source.workspace_id=c.workspace_id and source.kind='visitHorse'
      and source.fields->>'visit'=r.visit_id::text and source.fields->>'horse'=lower(option->>'horseID');
    perform ff_shared_private.checked_record(c.workspace_id,member,'visitHorse',r.request->'expectedRevisions');
    -- A newly added work row must not silently enter an already reviewed snapshot.
    for work in select source.id from ff_private.records source where source.workspace_id=c.workspace_id and source.kind='workItem'
      and source.fields->>'visitHorse'=member::text loop
      perform ff_shared_private.checked_record(c.workspace_id,work.id,'workItem',r.request->'expectedRevisions');
    end loop;
    if (r.request->>'includesNextAppointment')::boolean then
      perform ff_shared_private.checked_next(c.id,(option->>'horseID')::uuid,(option->>'nextAppointmentID')::uuid,r.request->'expectedRevisions');
    end if;
  end loop;
end $$;
create function ff_shared_private.finalize(p_revision uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r ff_shared_private.revisions%rowtype; c ff_shared_private.connections%rowtype; slot ff_shared_private.publications%rowtype;
begin
  select * into r from ff_shared_private.revisions where id=p_revision;
  select * into c from ff_shared_private.connections where id=r.connection_id;
  perform ff_shared_private.require_owner(c.workspace_id);
  perform 1 from ff_private.workspaces where id=c.workspace_id for update;
  select * into c from ff_shared_private.connections where id=c.id for update;
  perform ff_shared_private.require_owner(c.workspace_id);
  if c.revoked_at is not null or not ff_shared_private.account_active(c.client_user_id) then
    raise exception 'Client access revoked' using errcode='42501'; end if;
  select * into r from ff_shared_private.revisions where id=p_revision for update;
  select * into slot from ff_shared_private.publications where connection_id=c.id and visit_id=r.visit_id for update;
  if r.status='published' and slot.current_revision_id=r.id then
    return jsonb_build_object('revisionID',r.id,'version',slot.version,'publishedAt',extract(epoch from r.published_at)); end if;
  if r.status<>'staged' or r.created_at<=now()-interval '1 day' or slot.version<>r.expected_version then
    raise exception 'Publication changed; review the current visit' using errcode='40001'; end if;
  perform ff_shared_private.verify_revision(r.id);
  if exists(select 1 from ff_shared_private.assets a where a.revision_id=r.id and not exists(
    select 1 from storage.objects o where o.bucket_id='farrierflow-shared' and o.name=c.workspace_id::text||'/'||a.id::text||'.jpg'
      and case when o.metadata->>'size' ~ '^[0-9]{1,10}$' then (o.metadata->>'size')::bigint=a.byte_count else false end
      and o.metadata->>'mimetype'='image/jpeg')) then
    raise exception 'Upload every selected photo before publishing' using errcode='23514'; end if;
  update ff_shared_private.revisions set status='retired' where id=slot.current_revision_id;
  update ff_shared_private.revisions set status='published',published_at=now() where id=r.id;
  update ff_shared_private.publications set current_revision_id=r.id,version=version+1 where connection_id=c.id and visit_id=r.visit_id returning * into slot;
  return jsonb_build_object('revisionID',r.id,'version',slot.version,'publishedAt',extract(epoch from now()));
end $$;
create function ff_shared_private.abandon(p_revision uuid) returns void
language plpgsql security definer set search_path='' as $$
declare workspace uuid;
begin
  select c.workspace_id into workspace from ff_shared_private.revisions r join ff_shared_private.connections c on c.id=r.connection_id where r.id=p_revision;
  perform ff_shared_private.require_owner(workspace);
  update ff_shared_private.revisions set status='abandoned' where id=p_revision and status='staged';
end $$;
create function ff_shared_private.unpublish(p_connection uuid,p_visit uuid,p_version bigint) returns void
language plpgsql security definer set search_path='' as $$
declare workspace uuid; slot ff_shared_private.publications%rowtype;
begin
  select workspace_id into workspace from ff_shared_private.connections where id=p_connection;
  perform ff_shared_private.require_owner(workspace);
  perform 1 from ff_private.workspaces where id=workspace for update;
  perform ff_shared_private.require_owner(workspace);
  select * into slot from ff_shared_private.publications where connection_id=p_connection and visit_id=p_visit for update;
  if not found or slot.version is distinct from p_version then raise exception 'Publication changed' using errcode='40001'; end if;
  update ff_shared_private.revisions set status='retired' where id=slot.current_revision_id;
  update ff_shared_private.publications set current_revision_id=null,version=version+1 where connection_id=p_connection and visit_id=p_visit;
end $$;

create function ff_shared_private.asset_live(p_asset uuid) returns boolean
language sql volatile security definer set search_path='' as $$
  select exists(select 1 from ff_shared_private.assets a join ff_shared_private.revisions r on r.id=a.revision_id
    join ff_shared_private.publications p on p.connection_id=r.connection_id and p.visit_id=r.visit_id and p.current_revision_id=r.id
    join ff_shared_private.connections c on c.id=r.connection_id
    join ff_private.records photo on photo.workspace_id=c.workspace_id and photo.id=a.source_photo_id and photo.kind='photograph' and photo.fields is not null
    join ff_private.records member on member.workspace_id=c.workspace_id and member.id=(photo.fields->>'visitHorse')::uuid and member.kind='visitHorse'
      and member.fields->>'visit'=r.visit_id::text and member.fields->>'horse'=a.horse_id::text
    join ff_private.records visit on visit.workspace_id=c.workspace_id and visit.id=r.visit_id and visit.kind='visit' and visit.fields->>'completedAt' is not null
    where a.id=p_asset and a.revoked_at is null and r.status='published' and c.client_user_id is not null and ff_shared_private.account_active(c.client_user_id)
      and ff_shared_private.can_read_horse(c.id,a.horse_id))
$$;
create function ff_shared_private.photo_allowed(p_name text,p_action text) returns boolean
language plpgsql security definer set search_path='' as $$
declare workspace uuid; asset uuid; r ff_shared_private.revisions%rowtype; c ff_shared_private.connections%rowtype;
begin
  if p_name is null or p_name !~ '^[a-f0-9-]{36}/[a-f0-9-]{36}[.]jpg$'
    or not ff_shared_private.is_uuid(split_part(p_name,'/',1))
    or not ff_shared_private.is_uuid(split_part(split_part(p_name,'/',2),'.',1)) then return false; end if;
  workspace:=split_part(p_name,'/',1)::uuid;asset:=split_part(split_part(p_name,'/',2),'.',1)::uuid;
  if p_action='read' and ff_shared_private.is_owner(workspace) then return true; end if;
  if p_action='delete' then
    if not ff_shared_private.is_owner(workspace) then return false; end if;
    perform 1 from ff_private.workspaces where id=workspace for share;
    if not ff_shared_private.is_owner(workspace) then return false; end if;
    select revision.* into r from ff_shared_private.assets a join ff_shared_private.revisions revision on revision.id=a.revision_id
      join ff_shared_private.connections connection on connection.id=revision.connection_id
      where a.id=asset and connection.workspace_id=workspace;
    if not found then return true; end if; -- A path under this workspace with no manifest is an orphan.
    return r.status in ('retired','abandoned') or (r.status='staged' and r.created_at<=now()-interval '1 day')
      or (r.status='published' and not ff_shared_private.asset_live(asset));
  end if;
  select revision.* into r from ff_shared_private.assets a join ff_shared_private.revisions revision on revision.id=a.revision_id
    join ff_shared_private.connections connection on connection.id=revision.connection_id
    where a.id=asset and connection.workspace_id=workspace;
  if not found then return false; end if;
  select * into c from ff_shared_private.connections where id=r.connection_id;
  if p_action='read' then return c.client_user_id=ff_shared_private.actor() and ff_shared_private.asset_live(asset); end if;
  if p_action='write' then
    -- Serialize a late upload against finalize, revocation, and cloud deletion.
    perform 1 from ff_private.workspaces where id=workspace for share;
    -- Re-read after the lock; a concurrent finalize/revoke may have committed while waiting.
    select revision.* into r from ff_shared_private.assets a join ff_shared_private.revisions revision on revision.id=a.revision_id
      where a.id=asset and a.revoked_at is null;
    if not found then return false; end if;
    select * into c from ff_shared_private.connections where id=r.connection_id;
    return ff_shared_private.is_owner(workspace) and c.revoked_at is null and ff_shared_private.account_active(c.client_user_id)
      and r.status='staged' and r.created_at>now()-interval '1 day'
      and ff_shared_private.can_read_horse(c.id,(select horse_id from ff_shared_private.assets where id=asset));
  end if;
  return false;
end $$;
create function ff_shared_private.visible_snapshot(p_revision uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare r ff_shared_private.revisions%rowtype; c ff_shared_private.connections%rowtype;
  option jsonb; horses jsonb:='[]'::jsonb; photos jsonb;
begin
  select revision.* into r from ff_shared_private.revisions revision join ff_shared_private.publications p
    on p.connection_id=revision.connection_id and p.visit_id=revision.visit_id and p.current_revision_id=revision.id
    where revision.id=p_revision and revision.status='published';
  if not found then return null; end if;
  select * into c from ff_shared_private.connections where id=r.connection_id;
  if not ff_shared_private.can_read_connection(c.id) or not exists(select 1 from ff_private.records v
    where v.workspace_id=c.workspace_id and v.id=r.visit_id and v.kind='visit' and v.fields->>'completedAt' is not null) then return null; end if;
  for option in select value from jsonb_array_elements(r.snapshot->'horses') loop
    if ff_shared_private.can_read_horse(c.id,(option->>'horseID')::uuid) then
      select coalesce(jsonb_agg(value order by ordinality),'[]'::jsonb) into photos
        from jsonb_array_elements(option->'photos') with ordinality where ff_shared_private.asset_live((value->>'id')::uuid);
      horses:=horses||jsonb_build_array(jsonb_set(option,'{photos}',photos));
    end if;
  end loop;
  if horses='[]'::jsonb then return null; end if;
  return jsonb_set(r.snapshot,'{horses}',horses)||jsonb_build_object('connectionID',c.id,'visitID',r.visit_id,
    'revisionID',r.id,'version',(select version from ff_shared_private.publications where connection_id=c.id and visit_id=r.visit_id),
    'sharedAt',extract(epoch from r.published_at));
end $$;
create function ff_shared_private.shared_summaries(p_actor uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare row record; snapshot jsonb; result jsonb:='[]'::jsonb;
begin
  if p_actor is distinct from ff_shared_private.actor() then raise exception 'Client account required' using errcode='42501'; end if;
  for row in select r.id from ff_shared_private.publications p join ff_shared_private.revisions r on r.id=p.current_revision_id
    join ff_shared_private.connections c on c.id=p.connection_id where c.client_user_id=p_actor and ff_shared_private.can_read_connection(c.id)
    order by (r.snapshot->>'startedAt')::numeric desc,r.visit_id desc limit 20 loop
    snapshot:=ff_shared_private.visible_snapshot(row.id);
    if snapshot is not null then
      if octet_length((result||jsonb_build_array(snapshot))::text)>8388608 then exit; end if;
      result:=result||jsonb_build_array(snapshot);
    end if;
  end loop;
  return result;
end $$;
create function ff_shared_private.history(p_connection uuid,p_horse uuid,p_before numeric,p_before_visit uuid,p_limit integer) returns jsonb
language plpgsql security definer set search_path='' as $$
declare row record; snapshot jsonb; result jsonb:='[]'::jsonb; more boolean:=false; last_date numeric; last_visit uuid;
begin
  if not ff_shared_private.can_read_horse(p_connection,p_horse)
    or not exists(select 1 from ff_shared_private.connections where id=p_connection and client_user_id=ff_shared_private.actor()) then
    raise exception 'Shared horse access denied' using errcode='42501'; end if;
  if p_limit is null or p_limit not between 1 and 20 or (p_before is null)<>(p_before_visit is null)
    or (p_before is not null and (p_before::text in ('NaN','Infinity','-Infinity') or abs(p_before)>1000000000000)) then
    raise exception 'Invalid history page' using errcode='22023'; end if;
  for row in select r.id,r.visit_id,(r.snapshot->>'startedAt')::numeric as visit_date from ff_shared_private.publications p
    join ff_shared_private.revisions r on r.id=p.current_revision_id where p.connection_id=p_connection
      and r.snapshot->'horses' @> jsonb_build_array(jsonb_build_object('horseID',p_horse))
      and (p_before is null or ((r.snapshot->>'startedAt')::numeric,r.visit_id)<(p_before,p_before_visit))
    order by (r.snapshot->>'startedAt')::numeric desc,r.visit_id desc limit p_limit+1 loop
    snapshot:=ff_shared_private.visible_snapshot(row.id);
    if snapshot is not null then
      if jsonb_array_length(result)>=p_limit or octet_length((result||jsonb_build_array(snapshot))::text)>8388608 then more:=true;exit;end if;
      result:=result||jsonb_build_array(snapshot);last_date:=row.visit_date;last_visit:=row.visit_id;
    end if;
  end loop;
  return jsonb_build_object('summaries',result,'hasMore',more,'nextBefore',last_date::text,'nextBeforeVisitID',last_visit);
end $$;
create function ff_shared_private.owner_publication_state(p_connection uuid,p_visit uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare workspace uuid;
begin
  select workspace_id into workspace from ff_shared_private.connections where id=p_connection;
  perform ff_shared_private.require_owner(workspace);
  return jsonb_build_object('version',coalesce((select version from ff_shared_private.publications
    where connection_id=p_connection and visit_id=p_visit),0));
end $$;
create function ff_shared_private.owner_publications(p_connection uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare workspace uuid; result jsonb;
begin
  select workspace_id into workspace from ff_shared_private.connections where id=p_connection;
  perform ff_shared_private.require_owner(workspace);
  select coalesce(jsonb_agg(jsonb_build_object('visitID',p.visit_id,'version',p.version,'revisionID',r.id,
    'startedAt',(r.snapshot->>'startedAt')::numeric,'horseNames',(select jsonb_agg(value->>'name') from jsonb_array_elements(r.snapshot->'horses'))) order by (r.snapshot->>'startedAt')::numeric desc),'[]'::jsonb)
    into result from ff_shared_private.publications p join ff_shared_private.revisions r on r.id=p.current_revision_id where p.connection_id=p_connection;
  return result;
end $$;
create function ff_shared_private.cleanup(p_workspace uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare result jsonb;
begin
  perform ff_shared_private.require_owner(p_workspace);
  select coalesce(jsonb_agg(name order by name),'[]'::jsonb) into result from (
    select o.name from storage.objects o left join ff_shared_private.assets a on o.name=p_workspace::text||'/'||a.id::text||'.jpg'
    left join ff_shared_private.revisions r on r.id=a.revision_id
    where o.bucket_id='farrierflow-shared' and split_part(o.name,'/',1)=p_workspace::text
      and (a.id is null or r.status in ('retired','abandoned') or (r.status='staged' and r.created_at<=now()-interval '1 day')
        or (r.status='published' and not ff_shared_private.asset_live(a.id))) order by o.name limit 100) paths;
  return result;
end $$;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
  values('farrierflow-shared','farrierflow-shared',false,8388608,array['image/jpeg']);
create policy ff_shared_photo_read on storage.objects for select to authenticated
  using(bucket_id='farrierflow-shared' and ff_shared_private.photo_allowed(name,'read'));
create policy ff_shared_photo_insert on storage.objects for insert to authenticated
  with check(bucket_id='farrierflow-shared' and ff_shared_private.photo_allowed(name,'write'));
create policy ff_shared_photo_delete on storage.objects for delete to authenticated
  using(bucket_id='farrierflow-shared' and ff_shared_private.photo_allowed(name,'delete'));

create function ff_shared_private.client_feed() returns jsonb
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

create function ff_shared_private.client_summary(p_connection uuid,p_visit uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare actor uuid:=ff_shared_private.actor(); revision uuid;
begin
  if actor is null then raise exception 'Active client required' using errcode='42501'; end if;
  if not exists(select 1 from ff_shared_private.connections c where c.id=p_connection and c.client_user_id=actor)
    or not ff_shared_private.can_read_connection(p_connection) then return null; end if;
  select current_revision_id into revision from ff_shared_private.publications where connection_id=p_connection and visit_id=p_visit;
  return ff_shared_private.visible_snapshot(revision);
end $$;
create function ff_shared_private.deployment_capabilities() returns jsonb language sql stable security definer set search_path='' as $$
  select jsonb_build_object('protocolVersion',1,'invitationLifetimeDays',7,'ready',
    exists(select 1 from ff_shared_private.deployment_state where ready),'deletionCleanupVersion',1)
$$;
create function ff_shared_private.deletion_photos(p_job uuid,p_lease uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare job ff_private.deletion_jobs%rowtype; result jsonb;
begin
  job:=ff_private.require_deletion_job(p_job,p_lease);
  select coalesce(jsonb_agg(name order by name),'[]'::jsonb) into result from (
    select name from storage.objects where bucket_id='farrierflow-shared'
      and lower(split_part(name,'/',1))=job.workspace_id::text order by name limit 200) paths;
  return result;
end $$;
create function ff_shared_private.deletion_ready(p_job uuid,p_lease uuid) returns jsonb
language plpgsql security definer set search_path='' as $$
declare job ff_private.deletion_jobs%rowtype; result jsonb;
begin
  job:=ff_private.require_deletion_job(p_job,p_lease);
  result:=ff_private.deletion_phase(p_job,p_lease,'ready');
  if exists(select 1 from storage.objects where bucket_id='farrierflow-shared'
    and lower(split_part(name,'/',1))=job.workspace_id::text) then
    raise exception 'Shared photo cleanup not ready' using errcode='23514'; end if;
  return result;
end $$;
create function ff_shared_private.deletion_guard() returns trigger
language plpgsql security definer set search_path='' as $$
begin
  if tg_table_name='workspaces' then
    if exists(select 1 from storage.objects where bucket_id='farrierflow-shared'
      and lower(split_part(name,'/',1))=old.id::text) then
      raise exception 'Shared photo cleanup not complete' using errcode='23514'; end if;
    return old;
  end if;
  if (new.photos_removed and not old.photos_removed) or (new.records_removed and not old.records_removed) then
    if exists(select 1 from storage.objects where bucket_id='farrierflow-shared'
      and lower(split_part(name,'/',1))=new.workspace_id::text) then
      raise exception 'Shared photo cleanup not confirmed' using errcode='23514'; end if;
  end if;
  if new.records_removed and not old.records_removed then
    delete from ff_shared_private.connections where workspace_id=new.workspace_id or client_user_id=new.user_id;
    delete from ff_shared_private.claim_attempts where account_id=new.user_id;
  end if;
  return new;
end $$;
create trigger ff_shared_deletion_phase before update on ff_private.deletion_jobs
  for each row execute function ff_shared_private.deletion_guard();
create trigger ff_shared_workspace_delete before delete on ff_private.workspaces
  for each row execute function ff_shared_private.deletion_guard();
create function public.ff_shared_deletion_ready(p_job uuid,p_lease uuid) returns jsonb
language sql security invoker set search_path='' as $$ select ff_shared_private.deletion_ready(p_job,p_lease) $$;
create function public.ff_shared_deletion_photos(p_job uuid,p_lease uuid) returns jsonb
language sql security invoker set search_path='' as $$ select ff_shared_private.deletion_photos(p_job,p_lease) $$;

create function public.ff_sharing_capabilities() returns jsonb language sql stable security invoker set search_path='' as $$
  select ff_shared_private.deployment_capabilities()
$$;
create function public.ff_share_connections(p_workspace uuid,p_client uuid) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.owner_connections(p_workspace,p_client) $$;
create function public.ff_share_invite(p_workspace uuid,p_client uuid,p_horses uuid[]) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.invite(p_workspace,p_client,p_horses) $$;
create function public.ff_share_revoke(p_connection uuid) returns void language sql security invoker set search_path='' as $$ select ff_shared_private.revoke(p_connection) $$;
create function public.ff_client_claim(p_code text) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.claim(p_code) $$;
create function public.ff_client_feed() returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.client_feed() $$;
create function public.ff_client_leave(p_connection uuid) returns void language sql security invoker set search_path='' as $$ select ff_shared_private.leave_connection(p_connection) $$;

create function public.ff_share_stage(p_input jsonb) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.stage(p_input) $$;
create function public.ff_share_finalize(p_revision uuid) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.finalize(p_revision) $$;
create function public.ff_share_abandon(p_revision uuid) returns void language sql security invoker set search_path='' as $$ select ff_shared_private.abandon(p_revision) $$;
create function public.ff_share_unpublish(p_connection uuid,p_visit uuid,p_version bigint) returns void language sql security invoker set search_path='' as $$ select ff_shared_private.unpublish(p_connection,p_visit,p_version) $$;
create function public.ff_share_publications(p_connection uuid) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.owner_publications(p_connection) $$;
create function public.ff_share_cleanup(p_workspace uuid) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.cleanup(p_workspace) $$;
create function public.ff_client_history(p_connection uuid,p_horse uuid,p_before numeric,p_before_visit uuid,p_limit integer) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.history(p_connection,p_horse,p_before,p_before_visit,p_limit) $$;

create function public.ff_share_publication_state(p_connection uuid,p_visit uuid) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.owner_publication_state(p_connection,p_visit) $$;
revoke all on function public.ff_share_publication_state(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.ff_share_publication_state(uuid,uuid) to authenticated;
create function public.ff_client_summary(p_connection uuid,p_visit uuid) returns jsonb language sql security invoker set search_path='' as $$ select ff_shared_private.client_summary(p_connection,p_visit) $$;
revoke all on function public.ff_client_summary(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.ff_client_summary(uuid,uuid) to authenticated;
revoke all on all functions in schema ff_shared_private from public,anon,authenticated,service_role;
grant execute on function ff_shared_private.owner_connections(uuid,uuid),ff_shared_private.invite(uuid,uuid,uuid[]),
  ff_shared_private.revoke(uuid),ff_shared_private.claim(text),ff_shared_private.client_feed(),ff_shared_private.leave_connection(uuid) to authenticated;
revoke all on function public.ff_sharing_capabilities(),public.ff_share_connections(uuid,uuid),public.ff_share_invite(uuid,uuid,uuid[]),
  public.ff_share_revoke(uuid),public.ff_client_claim(text),public.ff_client_feed(),public.ff_client_leave(uuid) from public,anon,authenticated,service_role;
grant execute on function public.ff_sharing_capabilities() to anon,authenticated;
grant execute on function public.ff_share_connections(uuid,uuid),public.ff_share_invite(uuid,uuid,uuid[]),public.ff_share_revoke(uuid),
  public.ff_client_claim(text),public.ff_client_feed(),public.ff_client_leave(uuid) to authenticated;
grant execute on function ff_shared_private.stage(jsonb),ff_shared_private.finalize(uuid),ff_shared_private.abandon(uuid),
  ff_shared_private.unpublish(uuid,uuid,bigint),ff_shared_private.owner_publications(uuid),ff_shared_private.owner_publication_state(uuid,uuid),ff_shared_private.cleanup(uuid),
  ff_shared_private.history(uuid,uuid,numeric,uuid,integer),ff_shared_private.client_summary(uuid,uuid),ff_shared_private.photo_allowed(text,text) to authenticated;
revoke all on function public.ff_share_stage(jsonb),public.ff_share_finalize(uuid),public.ff_share_abandon(uuid),public.ff_share_unpublish(uuid,uuid,bigint),
  public.ff_share_publications(uuid),public.ff_share_cleanup(uuid),public.ff_client_history(uuid,uuid,numeric,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.ff_share_stage(jsonb),public.ff_share_finalize(uuid),public.ff_share_abandon(uuid),public.ff_share_unpublish(uuid,uuid,bigint),
  public.ff_share_publications(uuid),public.ff_share_cleanup(uuid),public.ff_client_history(uuid,uuid,numeric,uuid,integer) to authenticated;
grant execute on function ff_shared_private.deployment_capabilities() to anon,authenticated;
revoke all on function public.ff_shared_deletion_ready(uuid,uuid),public.ff_shared_deletion_photos(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function ff_shared_private.deletion_ready(uuid,uuid),public.ff_shared_deletion_ready(uuid,uuid),ff_shared_private.deletion_photos(uuid,uuid),public.ff_shared_deletion_photos(uuid,uuid) to service_role;
commit;
