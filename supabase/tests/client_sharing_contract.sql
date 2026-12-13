-- Isolated native PostgreSQL contracts; synthetic data only, always rolled back.
begin;
create function pg_temp.ff_expect(ok boolean, label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAIL: %', label; end if; end $$;
select pg_temp.ff_expect(to_regprocedure('public.ff_sharing_capabilities()') is not null,
  'sharing capability RPC exists');
select pg_temp.ff_expect(to_regprocedure('public.ff_shared_deletion_photos(uuid,uuid)') is not null,'leased shared-photo deletion RPC exists');
select pg_temp.ff_expect(to_regprocedure('public.ff_share_stage(jsonb)') is not null,'reviewed publication staging exists');
select pg_temp.ff_expect(to_regprocedure('public.ff_client_feed()') is not null,
  'client feed RPC exists');
select pg_temp.ff_expect(to_regprocedure('public.ff_share_invite(uuid,uuid,uuid[])') is not null,
  'owner invitation RPC exists');
select pg_temp.ff_expect(not has_function_privilege('anon','public.ff_client_feed()','execute'),
  'anonymous feed access denied');
select pg_temp.ff_expect(not exists(select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
  where n.nspname='ff_shared_private' and c.relkind='r' and not c.relrowsecurity),
  'all sharing tables have RLS');
select pg_temp.ff_expect(not exists(select 1 from pg_proc p join pg_namespace n on n.oid=p.pronamespace
  where n.nspname='public' and (p.proname like 'ff_share%' or p.proname like 'ff_client%') and p.prosecdef),
  'public sharing wrappers never bypass authorization');

select pg_temp.ff_expect(not has_table_privilege('authenticated','ff_shared_private.connections','select,insert,update,delete'),
  'no direct client connection-table access');
create temporary table ff_share_test as select
  gen_random_uuid() owner_id,gen_random_uuid() client_user,gen_random_uuid() stranger_user,gen_random_uuid() other_owner,
  gen_random_uuid() owner_session,gen_random_uuid() client_session,gen_random_uuid() stranger_session,gen_random_uuid() other_session,
  gen_random_uuid() workspace,gen_random_uuid() client_a,gen_random_uuid() client_b,
  gen_random_uuid() horse_a,gen_random_uuid() horse_b,gen_random_uuid() barn,
  gen_random_uuid() appointment,null::jsonb invitation,null::jsonb result;
grant select,update on ff_share_test to authenticated;
insert into auth.users(id,is_anonymous) select owner_id,false from ff_share_test union all select client_user,false from ff_share_test
  union all select stranger_user,false from ff_share_test union all select other_owner,false from ff_share_test;
insert into auth.sessions(id,user_id) select owner_session,owner_id from ff_share_test union all select client_session,client_user from ff_share_test
  union all select stranger_session,stranger_user from ff_share_test union all select other_session,other_owner from ff_share_test;
insert into ff_private.workspaces(id,owner_id,revision) select workspace,owner_id,1 from ff_share_test;
insert into ff_private.memberships(workspace_id,user_id,role) select workspace,owner_id,'owner' from ff_share_test;
insert into ff_private.records(workspace_id,id,kind,revision,fields)
select workspace,gen_random_uuid(),'businessProfile',1,jsonb_build_object('name','Public Farrier') from ff_share_test union all
select workspace,client_a,'client',1,jsonb_build_object('name','CLIENT_PRIVATE','notes','CLIENT_SECRET') from ff_share_test union all
select workspace,client_b,'client',1,jsonb_build_object('name','Other Owner') from ff_share_test union all
select workspace,barn,'barn',1,jsonb_build_object('name','North Field','address','ADDRESS_SECRET','contactNotes','ARRIVAL_SECRET') from ff_share_test union all
select workspace,horse_a,'horse',1,jsonb_build_object('name','Milo','client',client_a,'safetyNotes','SAFETY_SECRET') from ff_share_test union all
select workspace,horse_b,'horse',1,jsonb_build_object('name','Willow','client',client_b,'safetyNotes','OTHER_SAFETY_SECRET') from ff_share_test union all
select workspace,appointment,'appointment',1,jsonb_build_object('startDate',(extract(epoch from now())+86400)::text,'barn',barn,'notes','APPT_SECRET') from ff_share_test union all
select workspace,gen_random_uuid(),'appointmentHorse',1,jsonb_build_object('appointment',appointment,'horse',horse_a) from ff_share_test union all
select workspace,gen_random_uuid(),'appointmentHorse',1,jsonb_build_object('appointment',appointment,'horse',horse_b) from ff_share_test;

select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_share_test;
set local role authenticated;
do $$declare f record; begin select * into f from ff_share_test;
  begin perform public.ff_share_invite(f.workspace,f.client_a,array[f.horse_b]);
    raise exception 'Cross-client invitation unexpectedly accepted'; exception when invalid_parameter_value then null; end;
end $$;
update ff_share_test set invitation=public.ff_share_invite(workspace,client_a,array[horse_a]);
select pg_temp.ff_expect(length(invitation->>'code')=104,'private invitation contains244bits of random secret') from ff_share_test;
update ff_share_test set result=public.ff_client_claim(invitation->>'code');
select pg_temp.ff_expect(result->>'status'='invalid','self invitation denied') from ff_share_test;
reset role;
select pg_temp.ff_expect(not exists(select 1 from ff_shared_private.invitations i,ff_share_test f
  where row_to_json(i)::text like '%'||(f.invitation->>'code')||'%'),'raw invitation code is never stored');
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_share_test;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'horses'='[]'::jsonb,'unconnected account sees no business data');
update ff_share_test set result=public.ff_client_claim(invitation->>'code');
select pg_temp.ff_expect(result->>'status'='joined','intended recipient can claim privately shared code') from ff_share_test;
select pg_temp.ff_expect(public.ff_client_claim(invitation->>'code')=result,'same-account retry is idempotent') from ff_share_test;
update ff_share_test set result=public.ff_client_feed();
select pg_temp.ff_expect(jsonb_array_length(result->'horses')=1 and result->'horses'->0->>'name'='Milo','only granted horses appear') from ff_share_test;
select pg_temp.ff_expect(jsonb_array_length(result->'appointments')=1
  and jsonb_array_length(result->'appointments'->0->'horseIDs')=1
  and result->'appointments'->0->'horseIDs'->>0=horse_a::text,'mixed-client appointment is scoped per horse') from ff_share_test;
select pg_temp.ff_expect(result::text !~ '(SAFETY|CLIENT|ADDRESS|ARRIVAL|APPT)_SECRET' and result::text not like '%Willow%',
  'client projection excludes internal notes, contacts, address and unrelated horses') from ff_share_test;
do $$declare f record; begin select * into f from ff_share_test;
  begin perform public.ff_share_connections(f.workspace,f.client_a); raise exception 'Client read owner controls';
    exception when insufficient_privilege then null; end;
  begin perform public.ff_share_revoke((f.invitation->>'connectionID')::uuid); raise exception 'Client used owner revoke';
    exception when insufficient_privilege then null; end;
end $$;
reset role;
-- A committed schedule change updates the feed without any client import or publishing call.
update ff_private.records set fields=jsonb_set(fields,'{startDate}',to_jsonb((extract(epoch from now())+172800)::text)),revision=2
  where id=(select appointment from ff_share_test);
set local role authenticated;
select pg_temp.ff_expect((public.ff_client_feed()->'appointments'->0->>'startDate')::numeric=extract(epoch from now())+172800,
  'appointments automatically reflect authoritative changes');
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',stranger_user,'session_id',stranger_session)::text,true) from ff_share_test;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'horses'='[]'::jsonb,'unrelated account cannot read a claimed connection');
select pg_temp.ff_expect(public.ff_client_claim(invitation->>'code')->>'status'='invalid','single-use claim cannot move to a second account') from ff_share_test;
do $$begin for i in 1..10 loop perform public.ff_client_claim('not-a-valid-code'); end loop; end $$;
select pg_temp.ff_expect(public.ff_client_claim('not-a-valid-code')->>'status'='rateLimited','failed claims retain their throttling counter');
reset role;
-- Reassignment is permanently revoking, even if a stale device later writes the original owner back.
update ff_private.records set fields=jsonb_set(fields,'{client}',to_jsonb((select client_b::text from ff_share_test))),revision=3
  where id=(select horse_a from ff_share_test);
update ff_private.records set fields=jsonb_set(fields,'{client}',to_jsonb((select client_a::text from ff_share_test))),revision=4
  where id=(select horse_a from ff_share_test);
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_share_test;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'horses'='[]'::jsonb,'stale ownership snapshot cannot restore a revoked horse grant');
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_share_test;
set local role authenticated;
select public.ff_share_revoke((invitation->>'connectionID')::uuid) from ff_share_test;
update ff_share_test set invitation=public.ff_share_invite(workspace,client_b,array[horse_b]);
reset role;
update ff_shared_private.invitations set created_at=now()-interval '8 days',expires_at=now()-interval '1 day'
  where connection_id=(select (invitation->>'connectionID')::uuid from ff_share_test);
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_share_test;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_claim(invitation->>'code')->>'status'='invalid','expired invitation denied') from ff_share_test;
reset role;
-- The account-deletion fence also denies access before its Auth session is removed.
insert into ff_private.workspaces(owner_id,deleting) select client_user,true from ff_share_test;
set local role authenticated;
do $$begin begin perform public.ff_client_feed(); raise exception 'Deleting account retained client access';
  exception when insufficient_privilege then null; end; end $$;
reset role;
delete from ff_private.workspaces where owner_id=(select client_user from ff_share_test);
-- A JWT is not sufficient after its live session is removed.
delete from auth.sessions where id=(select client_session from ff_share_test);
set local role authenticated;
do $$begin begin perform public.ff_client_feed(); raise exception 'Stale session retained client access';
  exception when insufficient_privilege then null; end; end $$;
reset role;
rollback;
