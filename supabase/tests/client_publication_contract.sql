-- Publication and authenticated Storage policy contracts, isolated synthetic records.
begin;
create function pg_temp.ff_expect(ok boolean,label text) returns void language plpgsql as $$
begin if ok is distinct from true then raise exception 'FAIL: %',label; end if; end $$;
create temporary table ff_pub_ids as select gen_random_uuid() owner_id,gen_random_uuid() client_user,gen_random_uuid() stranger,
  gen_random_uuid() owner_session,gen_random_uuid() client_session,gen_random_uuid() stranger_session,
  gen_random_uuid() workspace,gen_random_uuid() profile,gen_random_uuid() client_a,gen_random_uuid() client_b,
  gen_random_uuid() horse_a,gen_random_uuid() horse_b,gen_random_uuid() barn,gen_random_uuid() appointment,gen_random_uuid() next_member,
  gen_random_uuid() visit,gen_random_uuid() member,gen_random_uuid() other_member,gen_random_uuid() work,gen_random_uuid() photo,
  null::jsonb invitation,null::jsonb request,null::jsonb staged,null::jsonb receipt,null::jsonb result;
grant select,update on ff_pub_ids to authenticated,service_role;
insert into auth.users(id) select owner_id from ff_pub_ids union all select client_user from ff_pub_ids union all select stranger from ff_pub_ids;
insert into auth.sessions(id,user_id) select owner_session,owner_id from ff_pub_ids union all select client_session,client_user from ff_pub_ids union all select stranger_session,stranger from ff_pub_ids;
insert into ff_private.workspaces(id,owner_id,revision) select workspace,owner_id,1 from ff_pub_ids;
insert into ff_private.memberships(workspace_id,user_id,role) select workspace,owner_id,'owner' from ff_pub_ids;
insert into ff_private.records(workspace_id,id,kind,revision,fields)
select workspace,profile,'businessProfile',1,jsonb_build_object('name','Public Farrier','email','BUSINESS_CONTACT_SECRET') from ff_pub_ids union all
select workspace,client_a,'client',1,jsonb_build_object('name','Alex','notes','CLIENT_SECRET') from ff_pub_ids union all
select workspace,client_b,'client',1,jsonb_build_object('name','Other Owner') from ff_pub_ids union all
select workspace,barn,'barn',1,jsonb_build_object('name','North Field','address','ADDRESS_SECRET') from ff_pub_ids union all
select workspace,horse_a,'horse',1,jsonb_build_object('name','Milo','client',client_a,'safetyNotes','SAFETY_SECRET') from ff_pub_ids union all
select workspace,horse_b,'horse',1,jsonb_build_object('name','Willow','client',client_b,'safetyNotes','OTHER_SAFETY_SECRET') from ff_pub_ids union all
select workspace,appointment,'appointment',1,jsonb_build_object('startDate',(extract(epoch from now())+86400)::text,'barn',barn,'notes','APPOINTMENT_SECRET') from ff_pub_ids union all
select workspace,next_member,'appointmentHorse',1,jsonb_build_object('appointment',appointment,'horse',horse_a) from ff_pub_ids union all
select workspace,visit,'visit',1,jsonb_build_object('startedAt',(extract(epoch from now())-604800)::text,'completedAt',(extract(epoch from now())-600000)::text,
  'serviceLocationNameSnapshot','North Field','serviceLocationAddressSnapshot','VISIT_ADDRESS_SECRET') from ff_pub_ids union all
select workspace,member,'visitHorse',1,jsonb_build_object('visit',visit,'horse',horse_a,'outcomeRawValue','serviced','workNotes','SOURCE_WORK_SECRET') from ff_pub_ids union all
select workspace,other_member,'visitHorse',1,jsonb_build_object('visit',visit,'horse',horse_b,'outcomeRawValue','serviced','workNotes','OTHER_WORK_SECRET') from ff_pub_ids union all
select workspace,work,'workItem',1,jsonb_build_object('visitHorse',member,'serviceNameSnapshot','Performed Trim','amountMinorUnits',12500) from ff_pub_ids union all
select workspace,gen_random_uuid(),'workItem',1,jsonb_build_object('visitHorse',other_member,'serviceNameSnapshot','OTHER_SERVICE_SECRET','amountMinorUnits',99999) from ff_pub_ids union all
select workspace,photo,'photograph',1,jsonb_build_object('visitHorse',member,'createdAt',(extract(epoch from now())-604700)::text,
  'pixelWidth',2000,'pixelHeight',1500,'byteCount',10000) from ff_pub_ids;
create temporary table ff_original_photo as select fields from ff_private.records where id=(select photo from ff_pub_ids);

-- This test-only builder substitutes for the farrier's local reviewed projection/journal.
create function pg_temp.ff_pub_request(p_visit uuid,p_member uuid,p_note text,p_photos boolean,p_next boolean) returns jsonb
language plpgsql security definer set search_path='' as $$
declare f record; expected jsonb; photos jsonb; ids uuid[];
begin
  select * into f from pg_temp.ff_pub_ids;
  ids:=array[f.profile,f.client_a,f.horse_a,p_visit,p_member];
  ids:=ids||array(select id from ff_private.records where workspace_id=f.workspace and kind='workItem' and fields->>'visitHorse'=p_member::text);
  if p_photos then ids:=array_append(ids,f.photo); end if;
  if p_next then ids:=ids||array[f.appointment,f.next_member,f.barn]; end if;
  select jsonb_object_agg(id,revision) into expected from ff_private.records where workspace_id=f.workspace and id=any(ids);
  photos:=case when p_photos then jsonb_build_array(jsonb_build_object('photoID',f.photo,'digest',repeat('a',64),
    'byteCount',1234,'pixelWidth',800,'pixelHeight',600)) else '[]'::jsonb end;
  return jsonb_build_object('connectionID',f.invitation->>'connectionID','visitID',p_visit,'operationID',gen_random_uuid(),
    'expectedRevisions',expected,'expectedPublicationVersion',coalesce((select version from ff_shared_private.publications where connection_id=(f.invitation->>'connectionID')::uuid and visit_id=p_visit),0),'includesNextAppointment',p_next,
    'horses',jsonb_build_array(jsonb_build_object('horseID',f.horse_a,'note',p_note,'photos',photos,
      'nextAppointmentID',case when p_next then f.appointment else null end)));
end $$;
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_pub_ids;
set local role authenticated;
update ff_pub_ids set invitation=public.ff_share_invite(workspace,client_a,array[horse_a]);
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_claim(invitation->>'code')->>'status'='joined','client connects before publication') from ff_pub_ids;
reset role;
update ff_pub_ids set request=pg_temp.ff_pub_request(visit,member,'Approved client copy',true,true);
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_pub_ids;
set local role authenticated;
update ff_pub_ids set staged=public.ff_share_stage(request);
select pg_temp.ff_expect(public.ff_share_stage(request)=staged,'staging retry keeps identical immutable asset identities') from ff_pub_ids;
do $$declare f record; begin select * into f from ff_pub_ids;
  begin perform public.ff_share_finalize((f.staged->>'revisionID')::uuid);raise exception 'Missing photograph was published';
    exception when check_violation then null;end;
  begin perform public.ff_share_stage(f.request||jsonb_build_object('safetyNotes','UNEXPECTED_SECRET'));raise exception 'Unexpected private field accepted';
    exception when invalid_parameter_value then null;end;
end $$;
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'summaries'='[]'::jsonb,'staged/partially uploaded summaries remain invisible');
do $$declare f record; begin select * into f from ff_pub_ids;
  begin perform public.ff_share_finalize((f.staged->>'revisionID')::uuid);raise exception 'Client finalized an owner publication';
    exception when insufficient_privilege then null;end;
  begin perform public.ff_share_stage(f.request);raise exception 'Client staged an owner publication';
    exception when insufficient_privilege then null;end;
end $$;
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_pub_ids;
set local role authenticated;
insert into storage.objects(bucket_id,name,metadata) select 'farrierflow-shared',staged->'assets'->0->>'path',jsonb_build_object('size',1234,'mimetype','image/jpeg') from ff_pub_ids;
-- A publisher cannot delete an active staged asset between integrity verification and finalize.
delete from storage.objects where bucket_id='farrierflow-shared' and name=(select staged->'assets'->0->>'path' from ff_pub_ids);
select pg_temp.ff_expect((select count(*) from storage.objects where bucket_id='farrierflow-shared')=1,'fresh staged photos survive concurrent cleanup');
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect((select count(*) from storage.objects where bucket_id='farrierflow-shared')=0,'client cannot download a staged asset');
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_pub_ids;
set local role authenticated;
update ff_pub_ids set receipt=public.ff_share_finalize((staged->>'revisionID')::uuid);
select pg_temp.ff_expect(public.ff_share_finalize((staged->>'revisionID')::uuid)=receipt,'finalization retry is idempotent') from ff_pub_ids;
do $$declare f record; stale jsonb; begin select * into f from ff_pub_ids;
  stale:=jsonb_set(jsonb_set(f.request,'{operationID}',to_jsonb(gen_random_uuid())), '{expectedPublicationVersion}','0');
  begin perform public.ff_share_stage(stale);raise exception 'An earlier review replaced a newer publication';
    exception when serialization_failure then null;end;
end $$;
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
update ff_pub_ids set result=public.ff_client_feed();
select pg_temp.ff_expect(jsonb_array_length(result->'summaries')=1 and result->'summaries'->0->'horses'->0->>'note'='Approved client copy','only approved client note copy is published') from ff_pub_ids;
select pg_temp.ff_expect(result::text !~ '(CONTACT|CLIENT|ADDRESS|SAFETY|APPOINTMENT|WORK|SERVICE)_SECRET'
  and result::text not like '%Willow%' and result::text not like '%amountMinorUnits%','publication has no internal notes, unrelated horses or prices') from ff_pub_ids;
select pg_temp.ff_expect((select count(*) from storage.objects where bucket_id='farrierflow-shared')=1,'client can download a finalized selected asset');
reset role;
-- Deleting a source photo withdraws that shared copy permanently; a stale restore cannot expose it again.
update ff_private.records set fields=null,revision=2 where id=(select photo from ff_pub_ids);
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'summaries'->0->'horses'->0->'photos'='[]'::jsonb,'deleted source photo is removed from the client projection');
select pg_temp.ff_expect((select count(*) from storage.objects where bucket_id='farrierflow-shared')=0,'deleted source photo loses download authorization');
reset role;
update ff_private.records set fields=(select fields from ff_original_photo),revision=3 where id=(select photo from ff_pub_ids);
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'summaries'->0->'horses'->0->'photos'='[]'::jsonb,'restoring an old source snapshot cannot re-expose a withdrawn photo');
reset role;
-- An added performed-work row after staging invalidates finalize and leaves the old publication intact.
update ff_pub_ids set request=pg_temp.ff_pub_request(visit,member,'New approved client copy',false,false);
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_pub_ids;
set local role authenticated;
update ff_pub_ids set staged=public.ff_share_stage(request);
reset role;
insert into ff_private.records(workspace_id,id,kind,revision,fields) select workspace,gen_random_uuid(),'workItem',2,
  jsonb_build_object('visitHorse',member,'serviceNameSnapshot','Added After Review','amountMinorUnits',9999) from ff_pub_ids;
set local role authenticated;
do $$declare f record;begin select * into f from ff_pub_ids;
  begin perform public.ff_share_finalize((f.staged->>'revisionID')::uuid);raise exception 'New performed work silently entered publication';
    exception when serialization_failure then null;end;
end $$;
select public.ff_share_abandon((staged->>'revisionID')::uuid) from ff_pub_ids;
reset role;
update ff_pub_ids set request=pg_temp.ff_pub_request(visit,member,'New approved client copy',false,false);
set local role authenticated;
update ff_pub_ids set staged=public.ff_share_stage(request);
update ff_pub_ids set receipt=public.ff_share_finalize((staged->>'revisionID')::uuid);
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
update ff_pub_ids set result=public.ff_client_feed();
select pg_temp.ff_expect(jsonb_array_length(result->'summaries')=1 and result->'summaries'->0->>'version'='2'
  and result->'summaries'->0->'horses'->0->>'note'='New approved client copy'
  and result->'summaries'->0->'horses'->0->'photos'='[]'::jsonb,'replacement is atomic and removes old selected content') from ff_pub_ids;
select pg_temp.ff_expect(public.ff_client_summary((invitation->>'connectionID')::uuid,visit)->>'visitID'=visit::text,'an open historical visit can refresh directly') from ff_pub_ids;
select pg_temp.ff_expect(jsonb_array_length(public.ff_client_history((invitation->>'connectionID')::uuid,horse_a,null,null,20)->'summaries')=1,'shared horse history is available without re-import') from ff_pub_ids;
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',owner_id,'session_id',owner_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect(jsonb_array_length(public.ff_share_cleanup(workspace))=1,'only unreferenced/withdrawn derivative files become cleanup candidates') from ff_pub_ids;
select public.ff_share_unpublish((invitation->>'connectionID')::uuid,visit,2) from ff_pub_ids;
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'summaries'='[]'::jsonb,'explicit unpublish removes client history entry');
select pg_temp.ff_expect(public.ff_client_summary((invitation->>'connectionID')::uuid,visit) is null,'unpublish removes an open historical detail too') from ff_pub_ids;
reset role;
-- Deletion integrates the second bucket without altering another farrier's business.
create temporary table ff_delete_ids as select gen_random_uuid() job_id,gen_random_uuid() other_workspace,
  gen_random_uuid() other_client,gen_random_uuid() other_connection,null::uuid lease_id;
grant select,update on ff_delete_ids to service_role,authenticated;
insert into ff_private.workspaces(id,owner_id) select d.other_workspace,f.stranger from ff_delete_ids d,ff_pub_ids f;
insert into ff_private.memberships(workspace_id,user_id,role) select d.other_workspace,f.stranger,'owner' from ff_delete_ids d,ff_pub_ids f;
insert into ff_private.records(workspace_id,id,kind,revision,fields) select other_workspace,gen_random_uuid(),'businessProfile',1,
  jsonb_build_object('name','Other farrier business') from ff_delete_ids;
insert into ff_shared_private.connections(id,workspace_id,client_id,client_user_id)
  select d.other_connection,d.other_workspace,d.other_client,f.owner_id from ff_delete_ids d,ff_pub_ids f;
set local role service_role;
select public.ff_queue_deletion_manual(f.owner_id,f.owner_session,f.workspace,d.job_id,repeat('b',64)) from ff_pub_ids f,ff_delete_ids d;
update ff_delete_ids set lease_id=(public.ff_claim_deletions(1)->0->>'leaseID')::uuid;
select pg_temp.ff_expect(jsonb_array_length(public.ff_shared_deletion_photos(d.job_id,d.lease_id))=1,
  'leased cleanup lists the sharing bucket separately') from ff_delete_ids d;
do $$declare d record; begin select * into d from ff_delete_ids;
  begin perform public.ff_deletion_phase(d.job_id,d.lease_id,'photos');raise exception 'Shared photo falsely marked removed';
    exception when check_violation then null;end;
  begin perform public.ff_shared_deletion_photos(d.job_id,gen_random_uuid());raise exception 'Stale sharing cleanup lease accepted';
    exception when object_not_in_prerequisite_state then null;end;
end $$;
reset role;
select set_config('request.jwt.claims',jsonb_build_object('sub',client_user,'session_id',client_session)::text,true) from ff_pub_ids;
set local role authenticated;
select pg_temp.ff_expect(public.ff_client_feed()->'horses'='[]'::jsonb,'owner deletion fence immediately removes client access');
do $$declare d record; begin select * into d from ff_delete_ids;
  begin perform public.ff_shared_deletion_photos(d.job_id,d.lease_id);raise exception 'Client invoked service cleanup';
    exception when insufficient_privilege then null;end;
end $$;
reset role;
-- Metadata-only stand-in for the worker's Storage API; production SQL never deletes Storage rows.
delete from storage.objects where bucket_id='farrierflow-shared' and split_part(name,'/',1)=(select workspace::text from ff_pub_ids);
set local role service_role;
select public.ff_deletion_phase(job_id,lease_id,'photos') from ff_delete_ids;
select public.ff_deletion_phase(job_id,lease_id,'records') from ff_delete_ids;
reset role;
select pg_temp.ff_expect(not exists(select 1 from ff_shared_private.connections c,ff_pub_ids f
  where c.workspace_id=f.workspace or c.client_user_id=f.owner_id),'deletion removes owned sharing and received grants across roles');
select pg_temp.ff_expect(exists(select 1 from ff_private.records where workspace_id=(select other_workspace from ff_delete_ids)),
  'another farrier business is retained');
insert into storage.objects(bucket_id,name,metadata) select 'farrierflow-shared',workspace::text||'/'||gen_random_uuid()::text||'.jpg',jsonb_build_object('size',1234,'mimetype','image/jpeg') from ff_pub_ids;
set local role service_role;
do $$declare d record; begin select * into d from ff_delete_ids;
  begin perform public.ff_shared_deletion_ready(d.job_id,d.lease_id);raise exception 'Late shared object reached Auth removal';
    exception when check_violation then null;end;end $$;
reset role;
delete from storage.objects where bucket_id='farrierflow-shared' and split_part(name,'/',1)=(select workspace::text from ff_pub_ids);
set local role service_role;
select public.ff_shared_deletion_ready(job_id,lease_id) from ff_delete_ids;
reset role;
delete from auth.users where id=(select owner_id from ff_pub_ids);
insert into storage.objects(bucket_id,name,metadata) select 'farrierflow-shared',workspace::text||'/'||gen_random_uuid()::text||'.jpg',
  jsonb_build_object('size',1234,'mimetype','image/jpeg') from ff_pub_ids;
set local role service_role;
do $$declare d record; begin select * into d from ff_delete_ids;
  begin perform public.ff_finish_deletion(d.job_id,d.lease_id);raise exception 'Late shared object falsely completed deletion';
    exception when check_violation then null;end;
  perform pg_temp.ff_expect(public.ff_deletion_status(repeat('b',64))->>'state'='pending','late shared upload keeps receipt pending');
end $$;
reset role;
delete from storage.objects where bucket_id='farrierflow-shared' and split_part(name,'/',1)=(select workspace::text from ff_pub_ids);
set local role service_role;
select public.ff_finish_deletion(job_id,lease_id) from ff_delete_ids;
select pg_temp.ff_expect(public.ff_deletion_status(repeat('b',64))->>'state'='complete','confirmed cleanup completes after both buckets are absent');
reset role;
rollback;
