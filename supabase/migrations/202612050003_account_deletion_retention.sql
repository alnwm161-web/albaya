alter table public.orders
  add column if not exists account_data_deleted_at timestamptz;
alter table public.products
  add column if not exists account_data_deleted_at timestamptz;
alter table public.support_tickets
  add column if not exists account_data_deleted_at timestamptz;

update public.orders
set account_data_deleted_at = now()
where account_data_deleted_at is null
  and (buyer_id is null or seller_id is null);
update public.products
set account_data_deleted_at = now()
where account_data_deleted_at is null
  and seller_id is null
  and status = 'hidden';
update public.support_tickets
set account_data_deleted_at = now()
where account_data_deleted_at is null
  and user_id is null
  and subject = 'طلب محذوف';

create index if not exists orders_account_data_deleted_idx
  on public.orders (account_data_deleted_at)
  where account_data_deleted_at is not null;
create index if not exists products_account_data_deleted_idx
  on public.products (account_data_deleted_at)
  where account_data_deleted_at is not null;
create index if not exists support_tickets_account_data_deleted_idx
  on public.support_tickets (account_data_deleted_at)
  where account_data_deleted_at is not null;

create or replace function public.archive_deleted_profile_data()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  update public.orders
  set status = case
        when status in ('preparing', 'in_transit') then 'cancelled'
        else status
      end,
      buyer_phone = case when buyer_id = old.id then '' else buyer_phone end,
      delivery_governorate = case
        when buyer_id = old.id then ''
        else delivery_governorate
      end,
      delivery_address = case
        when buyer_id = old.id then ''
        else delivery_address
      end,
      notes = case when buyer_id = old.id then null else notes end,
      tracking_reference = case
        when seller_id = old.id then null
        else tracking_reference
      end,
      delivery_notes = case
        when seller_id = old.id then null
        else delivery_notes
      end,
      buyer_id = case when buyer_id = old.id then null else buyer_id end,
      seller_id = case when seller_id = old.id then null else seller_id end,
      account_data_deleted_at = coalesce(account_data_deleted_at, now())
  where buyer_id = old.id or seller_id = old.id;

  update public.products
  set seller_id = null,
      status = 'hidden',
      images = '{}',
      account_data_deleted_at = coalesce(account_data_deleted_at, now())
  where seller_id = old.id;

  update public.support_tickets
  set user_id = null,
      subject = 'طلب محذوف',
      message = 'تم حذف محتوى التذكرة عند حذف الحساب.',
      admin_reply = null,
      account_data_deleted_at = coalesce(account_data_deleted_at, now())
  where user_id = old.id;

  return old;
end;
$$;
revoke all on function public.archive_deleted_profile_data()
  from public, anon, authenticated;

drop trigger if exists archive_deleted_profile_data on public.profiles;
create trigger archive_deleted_profile_data
before delete on public.profiles
for each row execute function public.archive_deleted_profile_data();

create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
begin
  if current_user_id is null then
    raise exception 'Authentication required';
  end if;

  delete from auth.users where id = current_user_id;
  if not found then
    raise exception 'Account not found';
  end if;
end;
$$;
revoke all on function public.delete_my_account()
  from public, anon, authenticated;
grant execute on function public.delete_my_account() to authenticated;

create or replace function public.purge_expired_account_data()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.orders
  where account_data_deleted_at < now() - interval '12 months';

  delete from public.support_tickets
  where account_data_deleted_at < now() - interval '12 months';

  delete from public.products
  where seller_id is null
    and status = 'hidden'
    and account_data_deleted_at < now() - interval '12 months';
end;
$$;
revoke all on function public.purge_expired_account_data()
  from public, anon, authenticated;

create extension if not exists pg_cron with schema extensions;

do $$
declare
  existing_job record;
begin
  for existing_job in
    select jobid from cron.job
    where jobname = 'purge-expired-account-data'
  loop
    perform cron.unschedule(existing_job.jobid);
  end loop;

  perform cron.schedule(
    'purge-expired-account-data',
    '0 4 * * *',
    'select public.purge_expired_account_data()'
  );
end;
$$;
