-- Explicit manual Apple revocation. Apply before deploying the new Edge function.
-- Preserves current records, receipts, jobs, permissions and native Apple flow.
begin;
alter table ff_private.deletion_jobs add column if not exists manual_apple_revocation boolean not null default false;
create or replace function ff_private.queue_deletion(p_account uuid, p_session uuid, p_workspace uuid,
  p_operation uuid, p_receipt_hash text, p_token jsonb, p_manual boolean) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare w ff_private.workspaces%rowtype; job ff_private.deletion_jobs%rowtype;
begin
  if p_account is null or p_session is null or p_workspace is null or p_operation is null
     or p_receipt_hash is null or p_receipt_hash !~ '^[a-f0-9]{64}$'
     or p_manual is null or (p_manual and p_token is not null)
     or (not p_manual and (p_token is null or jsonb_typeof(p_token) <> 'object'
     or (select count(*) from jsonb_object_keys(p_token)) <> 3
     or p_token->>'version' is distinct from '1'
     or coalesce(p_token->>'iv','') !~ '^[A-Za-z0-9_-]{16}$'
     or length(coalesce(p_token->>'ciphertext','')) not between 23 and 21867
     or coalesce(p_token->>'ciphertext','') !~ '^[A-Za-z0-9_-]+$')) then
    raise exception 'Invalid deletion request' using errcode = '22023';
  end if;
  select * into w from ff_private.workspaces where id = p_workspace for update;
  if w.id is null or w.owner_id is distinct from p_account then
    raise exception 'Owner required' using errcode = '42501';
  end if;
  select * into job from ff_private.deletion_jobs where id = p_operation;
  if found then
    if job.user_id is distinct from p_account or job.workspace_id is distinct from p_workspace
       or job.receipt_hash is distinct from p_receipt_hash then
      raise exception 'Deletion identity reused' using errcode = '22023';
    end if;
    return jsonb_build_object('jobID', job.id, 'state', 'pending');
  end if;
  if w.deleting or not exists(select 1 from auth.sessions where id = p_session and user_id = p_account)
     or not exists(select 1 from ff_private.memberships where workspace_id = p_workspace
       and user_id = p_account and role = 'owner' and revoked_at is null)
     or (select count(*) from ff_private.memberships where workspace_id = p_workspace and revoked_at is null) <> 1 then
    raise exception 'Active solo owner session required' using errcode = '42501';
  end if;
  insert into ff_private.deletion_jobs(id, workspace_id, user_id, receipt_hash, encrypted_apple_token, manual_apple_revocation)
    values(p_operation, p_workspace, p_account, p_receipt_hash, p_token, p_manual);
  update ff_private.workspaces set deleting = true where id = p_workspace;
  update ff_private.memberships set revoked_at = now() where workspace_id = p_workspace;
  return jsonb_build_object('jobID', p_operation, 'state', 'pending');
end $$;

create or replace function ff_private.queue_deletion(p_account uuid, p_session uuid, p_workspace uuid,
  p_operation uuid, p_receipt_hash text, p_token jsonb) returns jsonb
language sql security invoker set search_path = '' as $$
  select ff_private.queue_deletion(p_account,p_session,p_workspace,p_operation,p_receipt_hash,p_token,false)
$$;

create or replace function ff_private.deletion_job_json(p_job ff_private.deletion_jobs) returns jsonb
language sql immutable set search_path = '' as $$
  select jsonb_build_object('jobID', (p_job).id, 'accountID', (p_job).user_id,
    'workspaceID', (p_job).workspace_id, 'leaseID', (p_job).lease_id,
    'photosRemoved', (p_job).photos_removed, 'recordsRemoved', (p_job).records_removed,
    'appleRevoked', (p_job).apple_revoked, 'manualAppleRevocation', (p_job).manual_apple_revocation, 'encryptedAppleToken', (p_job).encrypted_apple_token)
$$;

create or replace function ff_private.deletion_phase(p_job uuid, p_lease uuid, p_phase text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare job ff_private.deletion_jobs%rowtype;
begin
  job := ff_private.require_deletion_job(p_job, p_lease);
  if p_phase = 'photos' then
    if exists(select 1 from storage.objects where bucket_id = 'farrierflow-photos'
      and lower(split_part(name, '/', 1)) = job.workspace_id::text) then
      raise exception 'Photo cleanup not confirmed' using errcode = '23514';
    end if;
    update ff_private.deletion_jobs set photos_removed = true where id = p_job returning * into job;
  elsif p_phase = 'records' then
    if not job.photos_removed then raise exception 'Photos remain' using errcode = '23514'; end if;
    delete from ff_private.photo_manifest where workspace_id = job.workspace_id;
    delete from ff_private.records where workspace_id = job.workspace_id;
    delete from ff_private.commits where workspace_id = job.workspace_id;
    update ff_private.deletion_jobs set records_removed = true where id = p_job returning * into job;
  elsif p_phase = 'apple' then
    if not job.records_removed then raise exception 'Records remain' using errcode = '23514'; end if;
    update ff_private.deletion_jobs set apple_revoked = true, encrypted_apple_token = null
      where id = p_job returning * into job;
  elsif p_phase = 'ready' then
    if not job.photos_removed or not job.records_removed or not (job.apple_revoked or job.manual_apple_revocation)
       or exists(select 1 from storage.objects where bucket_id = 'farrierflow-photos'
         and lower(split_part(name, '/', 1)) = job.workspace_id::text) then
      raise exception 'Cleanup not ready' using errcode = '23514';
    end if;
  else raise exception 'Invalid deletion phase' using errcode = '22023'; end if;
  return ff_private.deletion_job_json(job);
end $$;

create or replace function ff_private.finish_deletion(p_job uuid, p_lease uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare job ff_private.deletion_jobs%rowtype;
begin
  job := ff_private.require_deletion_job(p_job, p_lease);
  if not job.photos_removed or not job.records_removed or not (job.apple_revoked or job.manual_apple_revocation)
     or exists(select 1 from auth.users where id = job.user_id)
     or exists(select 1 from auth.sessions where user_id = job.user_id)
     or exists(select 1 from storage.objects where bucket_id = 'farrierflow-photos'
       and lower(split_part(name, '/', 1)) = job.workspace_id::text)
     or exists(select 1 from ff_private.records where workspace_id = job.workspace_id)
     or exists(select 1 from ff_private.commits where workspace_id = job.workspace_id)
     or exists(select 1 from ff_private.photo_manifest where workspace_id = job.workspace_id) then
    raise exception 'Deletion not complete' using errcode = '23514';
  end if;
  -- The unlinked random receipt contains no account ID or business content.
  insert into ff_private.deletion_receipts(id, receipt_hash) values(job.id, job.receipt_hash);
  delete from ff_private.deletion_jobs where id = p_job;
  delete from ff_private.devices where workspace_id = job.workspace_id;
  delete from ff_private.memberships where workspace_id = job.workspace_id;
  delete from ff_private.workspaces where id = job.workspace_id;
end $$;

create or replace function public.ff_queue_deletion_manual(p_account uuid,p_session uuid,p_workspace uuid,p_operation uuid,p_receipt_hash text) returns jsonb language sql security invoker set search_path = '' as $$ select ff_private.queue_deletion(p_account,p_session,p_workspace,p_operation,p_receipt_hash,null,true) $$;
revoke all on function ff_private.queue_deletion(uuid,uuid,uuid,uuid,text,jsonb,boolean), public.ff_queue_deletion_manual(uuid,uuid,uuid,uuid,text) from public,anon,authenticated,service_role;
grant execute on function ff_private.queue_deletion(uuid,uuid,uuid,uuid,text,jsonb,boolean), public.ff_queue_deletion_manual(uuid,uuid,uuid,uuid,text) to service_role;
commit;
