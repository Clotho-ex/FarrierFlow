-- A new Apple account must be deletable before its first sync succeeds.
begin;
create function pg_temp.ff_unbound_expect(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAIL: %', label; end if; end $$;
create temporary table ff_unbound_fixture as select gen_random_uuid() account_id, gen_random_uuid() session_id, gen_random_uuid() device_id, null::uuid workspace_id;
grant select,update on ff_unbound_fixture to authenticated;
insert into auth.users(id,aud,role,created_at,updated_at)
select account_id,'authenticated','authenticated',now(),now() from ff_unbound_fixture;
insert into auth.sessions(id,user_id,created_at,updated_at)
select session_id,account_id,now(),now() from ff_unbound_fixture;
insert into auth.identities(id,user_id,provider_id,provider,identity_data,created_at,updated_at)
select gen_random_uuid(),account_id,account_id::text,'apple',jsonb_build_object('sub',account_id::text),now(),now() from ff_unbound_fixture;
select set_config('request.jwt.claims',jsonb_build_object('sub',account_id,'role','authenticated','session_id',session_id)::text,true) from ff_unbound_fixture;
set local role authenticated;
update ff_unbound_fixture set workspace_id=(public.ff_deletion_context(device_id)->>'workspaceID')::uuid;
select pg_temp.ff_unbound_expect(workspace_id is not null and public.ff_deletion_context(device_id)->>'workspaceID'=workspace_id::text, 'owner context works without bootstrap and is idempotent') from ff_unbound_fixture;
do $$ begin
  begin perform public.ff_deletion_owner(gen_random_uuid()); raise exception 'FAIL: foreign workspace accepted';
    exception when insufficient_privilege then null; end;
end $$;
reset role;
select pg_temp.ff_unbound_expect(not exists(select 1 from ff_private.devices where workspace_id=(select workspace_id from ff_unbound_fixture))
  and not exists(select 1 from ff_private.records where workspace_id=(select workspace_id from ff_unbound_fixture)), 'deletion context never syncs business records or registers devices');
delete from auth.sessions where id=(select session_id from ff_unbound_fixture);
set local role authenticated;
do $$ begin
  begin perform public.ff_deletion_context((select device_id from ff_unbound_fixture)); raise exception 'FAIL: expired session accepted';
    exception when insufficient_privilege then null; end;
end $$;
reset role;
rollback;
select 'PASS: deletion before bootstrap contract; all changes rolled back' as result;
