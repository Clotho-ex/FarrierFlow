-- Disposable metadata only, always rolled back. No Apple or Storage request.
begin;
create function pg_temp.ff_manual_expect(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAIL: %', label; end if; end $$;
select pg_temp.ff_manual_expect(to_regprocedure('public.ff_queue_deletion_manual(uuid,uuid,uuid,uuid,text)') is not null, 'manual deletion installed');
select pg_temp.ff_manual_expect(not has_function_privilege('authenticated','public.ff_queue_deletion_manual(uuid,uuid,uuid,uuid,text)','execute'), 'app cannot bypass owner verification');
create temporary table ff_manual_fixture as select gen_random_uuid() account_id, gen_random_uuid() session_id,
  gen_random_uuid() workspace_id, gen_random_uuid() operation_id, null::uuid lease_id, repeat('c',64) receipt_hash;
grant select,update on ff_manual_fixture to service_role;
insert into auth.users(id,aud,role,created_at,updated_at)
select account_id,'authenticated','authenticated',now(),now() from ff_manual_fixture;
insert into auth.sessions(id,user_id,created_at,updated_at)
select session_id,account_id,now(),now() from ff_manual_fixture;
insert into ff_private.workspaces(id,owner_id) select workspace_id,account_id from ff_manual_fixture;
insert into ff_private.memberships(workspace_id,user_id,role) select workspace_id,account_id,'owner' from ff_manual_fixture;
set local role service_role;
do $$ declare f record; begin
  select * into f from ff_manual_fixture;
  begin perform public.ff_queue_deletion_manual(f.account_id,gen_random_uuid(),f.workspace_id,f.operation_id,f.receipt_hash);
    raise exception 'FAIL: revoked session queued'; exception when insufficient_privilege then null; end;
  begin perform public.ff_queue_deletion(f.account_id,f.session_id,f.workspace_id,f.operation_id,f.receipt_hash,null);
    raise exception 'FAIL: native request accepted missing token'; exception when invalid_parameter_value then null; end;
  perform public.ff_queue_deletion_manual(f.account_id,f.session_id,f.workspace_id,f.operation_id,f.receipt_hash);
  update ff_manual_fixture set lease_id=(public.ff_claim_deletions(1)->0->>'leaseID')::uuid;
  select * into f from ff_manual_fixture;
  perform public.ff_deletion_phase(f.operation_id,f.lease_id,'photos');
  perform public.ff_deletion_phase(f.operation_id,f.lease_id,'records');
  perform pg_temp.ff_manual_expect((public.ff_deletion_phase(f.operation_id,f.lease_id,'ready')->>'manualAppleRevocation')::boolean, 'manual revocation durable');
  begin perform public.ff_finish_deletion(f.operation_id,f.lease_id);
    raise exception 'FAIL: finished while Auth exists'; exception when check_violation then null; end;
end $$;
reset role;
select pg_temp.ff_manual_expect(exists(select 1 from ff_private.deletion_jobs where id=(select operation_id from ff_manual_fixture)
  and manual_apple_revocation and not apple_revoked and encrypted_apple_token is null), 'manual cleanup never claims Apple revoked');
delete from auth.users where id=(select account_id from ff_manual_fixture);
set local role service_role;
select public.ff_finish_deletion(operation_id,lease_id) from ff_manual_fixture;
select pg_temp.ff_manual_expect(public.ff_deletion_status(receipt_hash)=jsonb_build_object('state','complete','jobID',operation_id), 'manual cloud deletion completes') from ff_manual_fixture;
reset role;
rollback;
select 'PASS: manual Apple revocation deletion contract; all changes rolled back' as result;
