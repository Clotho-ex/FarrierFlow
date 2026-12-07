-- Resolve account deletion without uploading any local business records.
begin;
create or replace function ff_private.deletion_owner(p_workspace uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid; subject text;
begin
  perform ff_private.require_access(p_workspace);
  actor := ff_private.actor();
  if not exists(select 1 from ff_private.workspaces where id = p_workspace and owner_id = actor)
     or (select count(*) from ff_private.memberships where workspace_id = p_workspace and revoked_at is null) <> 1 then
    raise exception 'Solo owner required' using errcode = '42501';
  end if;
  select identity_data->>'sub' into subject from auth.identities
    where user_id = actor and provider = 'apple';
  if subject is null or length(subject) not between 1 and 255 then
    raise exception 'Apple identity required' using errcode = '42501';
  end if;
  return jsonb_build_object('accountID', actor, 'sessionID', auth.jwt()->>'session_id', 'appleSubject', subject, 'workspaceID', p_workspace);
end $$;

create or replace function ff_private.deletion_context(p_device uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare actor uuid; workspace uuid;
begin
  actor := ff_private.actor();
  if actor is null or p_device is null then
    raise exception 'Live owner session required' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ff-owner:' || actor::text, 0));
  select id into workspace from ff_private.workspaces where owner_id = actor for update;
  if not found then
    insert into ff_private.workspaces(owner_id,invoicing_device_id) values(actor,p_device) returning id into workspace;
    insert into ff_private.memberships(workspace_id,user_id,role) values(workspace,actor,'owner');
  end if;
  return ff_private.deletion_owner(workspace);
end $$;

create or replace function public.ff_deletion_context(p_device uuid) returns jsonb language sql security invoker set search_path = '' as $$ select ff_private.deletion_context(p_device) $$;
revoke all on function ff_private.deletion_context(uuid), public.ff_deletion_context(uuid) from public,anon,authenticated,service_role;
grant execute on function ff_private.deletion_context(uuid), public.ff_deletion_context(uuid) to authenticated;
commit;
