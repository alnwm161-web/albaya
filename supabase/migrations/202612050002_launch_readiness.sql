alter table public.orders
  add column if not exists tracking_reference text,
  add column if not exists delivery_notes text;
alter table public.profiles
  add column if not exists phone_public boolean not null default false;
grant select (phone_public) on public.profiles to anon, authenticated;
revoke select (phone) on public.profiles from anon, authenticated;

create or replace function public.get_public_seller_phone(p_seller_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select p.phone
  from public.profiles p
  where p.id = p_seller_id and p.phone_public;
$$;
revoke all on function public.get_public_seller_phone(uuid)
  from public, anon, authenticated;
grant execute on function public.get_public_seller_phone(uuid)
  to anon, authenticated;

create or replace function public.create_profile_for_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name, phone, governorate, phone_public)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data ->> 'full_name', ''),
             split_part(coalesce(new.email, new.phone, 'مستخدم السوق'), '@', 1)),
    new.raw_user_meta_data ->> 'phone',
    new.raw_user_meta_data ->> 'governorate',
    lower(coalesce(new.raw_user_meta_data ->> 'phone_public', 'false')) = 'true'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

create or replace function public.update_my_profile(
  p_full_name text,
  p_phone text,
  p_governorate text,
  p_address text,
  p_phone_public boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  update public.profiles
  set full_name = p_full_name,
      phone = p_phone,
      governorate = p_governorate,
      address = p_address,
      phone_public = p_phone_public
  where id = (select auth.uid());
  if not found then
    raise exception 'Profile not found';
  end if;
end;
$$;
revoke all on function public.update_my_profile(text, text, text, text, boolean)
  from public, anon, authenticated;
grant execute on function public.update_my_profile(text, text, text, text, boolean)
  to authenticated;

alter table public.products alter column seller_id drop not null;
alter table public.products drop constraint if exists products_seller_id_fkey;
alter table public.products
  add constraint products_seller_id_fkey
  foreign key (seller_id) references public.profiles(id) on delete set null;

alter table public.orders
  alter column buyer_id drop not null,
  alter column seller_id drop not null;
alter table public.orders drop constraint if exists orders_buyer_id_fkey;
alter table public.orders drop constraint if exists orders_seller_id_fkey;
alter table public.orders
  add constraint orders_buyer_id_fkey
  foreign key (buyer_id) references public.profiles(id) on delete set null,
  add constraint orders_seller_id_fkey
  foreign key (seller_id) references public.profiles(id) on delete set null;

create table if not exists public.app_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.app_admins enable row level security;
revoke all on public.app_admins from anon, authenticated;

create or replace function public.is_app_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.app_admins a
    where a.user_id = (select auth.uid())
  );
$$;
revoke all on function public.is_app_admin() from public, anon, authenticated;
grant execute on function public.is_app_admin() to authenticated;

create or replace function public.create_market_order(
  p_product_id uuid,
  p_delivery_governorate text,
  p_delivery_address text,
  p_buyer_phone text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
  item public.products%rowtype;
  created_order_id uuid;
begin
  if current_user_id is null then
    raise exception 'Authentication required';
  end if;
  select * into item
  from public.products
  where id = p_product_id and status = 'active' and seller_id is not null
  for update;
  if not found then
    raise exception 'This listing is not available';
  end if;
  if item.seller_id = current_user_id then
    raise exception 'You cannot buy your own listing';
  end if;
  if nullif(trim(p_delivery_governorate), '') is null
      or nullif(trim(p_delivery_address), '') is null
      or nullif(trim(p_buyer_phone), '') is null then
    raise exception 'Delivery details are required';
  end if;

  update public.profiles
  set phone = p_buyer_phone,
      governorate = p_delivery_governorate,
      address = p_delivery_address
  where id = current_user_id;

  insert into public.orders (
    buyer_id, seller_id, product_id, total_price,
    delivery_governorate, delivery_address, buyer_phone
  ) values (
    current_user_id, item.seller_id, item.id, item.price,
    p_delivery_governorate, p_delivery_address, p_buyer_phone
  ) returning id into created_order_id;

  update public.products set status = 'hidden'
  where id = item.id and status = 'active';

  return created_order_id;
end;
$$;
revoke all on function public.create_market_order(uuid, text, text, text)
  from public, anon, authenticated;
grant execute on function public.create_market_order(uuid, text, text, text)
  to authenticated;

create or replace function public.cancel_my_order(p_order_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_user_id uuid := auth.uid();
  order_status text;
begin
  if current_user_id is null then
    raise exception 'Authentication required';
  end if;

  select status into order_status
  from public.orders
  where id = p_order_id and buyer_id = current_user_id
  for update;
  if not found or order_status <> 'preparing' then
    raise exception 'This order can no longer be cancelled';
  end if;

  update public.orders set status = 'cancelled'
  where id = p_order_id and buyer_id = current_user_id;
end;
$$;
revoke all on function public.cancel_my_order(uuid) from public, anon, authenticated;
grant execute on function public.cancel_my_order(uuid) to authenticated;

drop policy if exists "Public listings and own listings are visible"
  on public.products;
drop policy if exists "Public listings and order participants can view listings"
  on public.products;
create policy "Public listings and order participants can view listings"
  on public.products for select
  using (
    status in ('active', 'sold')
    or seller_id = (select auth.uid())
    or exists (
      select 1
      from public.orders o
      where o.product_id = products.id
        and (
          o.buyer_id = (select auth.uid())
          or o.seller_id = (select auth.uid())
        )
    )
    or exists (
      select 1
      from public.favorites f
      where f.product_id = products.id
        and f.user_id = (select auth.uid())
    )
  );

drop policy if exists "Sellers and profile owners are visible"
  on public.profiles;
drop policy if exists "Sellers, order participants, and profile owners are visible"
  on public.profiles;
create policy "Sellers, order participants, and profile owners are visible"
  on public.profiles for select
  using (
    id = (select auth.uid())
    or exists (
      select 1 from public.products p
      where p.seller_id = profiles.id and p.status in ('active', 'sold')
    )
    or exists (
      select 1 from public.orders o
      where o.seller_id = profiles.id
        and (o.buyer_id = (select auth.uid()) or o.seller_id = (select auth.uid()))
    )
    or exists (
      select 1 from public.orders o
      where o.buyer_id = profiles.id
        and (o.buyer_id = (select auth.uid()) or o.seller_id = (select auth.uid()))
    )
  );

create or replace function public.validate_order_and_sync_product()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actual_seller uuid;
  actual_status text;
begin
  if tg_op = 'INSERT' then
    select p.seller_id, p.status into actual_seller, actual_status
      from public.products p where p.id = new.product_id for update;
    if not found or actual_status <> 'active' or actual_seller is null then
      raise exception 'This listing is not available';
    end if;
    if new.seller_id <> actual_seller or new.buyer_id = actual_seller then
      raise exception 'Invalid buyer or seller for this listing';
    end if;
    if not exists (
      select 1
      from public.products p
      join public.profiles buyer on buyer.id = new.buyer_id
      where p.id = new.product_id
        and new.total_price = p.price
        and new.buyer_phone = buyer.phone
        and new.delivery_governorate = buyer.governorate
        and new.delivery_address = buyer.address
    ) then
      raise exception 'Order details must match the listing and buyer profile';
    end if;
    return new;
  end if;

  if old.buyer_id is distinct from new.buyer_id
      and not (old.buyer_id = (select auth.uid()) and new.buyer_id is null) then
    raise exception 'Order buyer cannot be changed';
  end if;
  if old.seller_id is distinct from new.seller_id
      and not (old.seller_id = (select auth.uid()) and new.seller_id is null) then
    raise exception 'Order seller cannot be changed';
  end if;
  if new.product_id is distinct from old.product_id
      or new.total_price is distinct from old.total_price then
    raise exception 'Order details cannot be changed';
  end if;
  if (
    new.tracking_reference is distinct from old.tracking_reference
    or new.delivery_notes is distinct from old.delivery_notes
  ) and not (
    old.seller_id = (select auth.uid())
    or (
      old.buyer_id = (select auth.uid())
      and new.tracking_reference is null
      and new.delivery_notes is null
    )
  ) then
    raise exception 'Only the seller can update delivery details';
  end if;

  if new.status is distinct from old.status then
    if (select auth.uid()) = old.seller_id then
      if not (
        (old.status = 'preparing' and new.status in ('in_transit', 'cancelled'))
        or (old.status = 'in_transit' and new.status in ('completed', 'cancelled'))
      ) then
        raise exception 'Invalid order status transition';
      end if;
    elsif (select auth.uid()) = old.buyer_id
        and old.status = 'preparing'
        and new.status = 'cancelled' then
      null;
    elsif new.status = 'cancelled'
        and (old.buyer_id = (select auth.uid())
             or old.seller_id = (select auth.uid()))
        and (new.buyer_id is null or new.seller_id is null) then
      null;
    else
      raise exception 'Only the buyer can cancel a preparing order and only the seller can advance it';
    end if;

    if new.status = 'completed' then
      update public.products set status = 'sold'
        where id = new.product_id and seller_id = old.seller_id;
    elsif new.status = 'cancelled' then
      update public.products set status = 'active'
        where id = new.product_id and status = 'hidden';
    end if;
  end if;

  return new;
end;
$$;

create or replace function public.admin_update_support_ticket(
  p_ticket_id uuid,
  p_status text,
  p_admin_reply text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_app_admin() then
    raise exception 'Administrator access required';
  end if;
  if p_status not in ('open', 'in_progress', 'resolved') then
    raise exception 'Invalid support ticket status';
  end if;

  update public.support_tickets
  set status = p_status, admin_reply = nullif(trim(p_admin_reply), '')
  where id = p_ticket_id;
  if not found then
    raise exception 'Support ticket not found';
  end if;
end;
$$;
revoke all on function public.admin_update_support_ticket(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.admin_update_support_ticket(uuid, text, text)
  to authenticated;
revoke update on public.support_tickets from anon, authenticated;

drop policy if exists "Admins can view all support tickets"
  on public.support_tickets;
create policy "Admins can view all support tickets"
  on public.support_tickets for select to authenticated
  using (public.is_app_admin());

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

  update public.orders
  set status = case
        when status in ('preparing', 'in_transit') then 'cancelled'
        else status
      end,
      buyer_id = case when buyer_id = current_user_id then null else buyer_id end,
      seller_id = case when seller_id = current_user_id then null else seller_id end,
      buyer_phone = case when buyer_id = current_user_id then '' else buyer_phone end,
      delivery_governorate = case
        when buyer_id = current_user_id then ''
        else delivery_governorate
      end,
      delivery_address = case
        when buyer_id = current_user_id then ''
        else delivery_address
      end,
      notes = case when buyer_id = current_user_id then null else notes end,
      tracking_reference = case
        when seller_id = current_user_id then null
        else tracking_reference
      end,
      delivery_notes = case
        when seller_id = current_user_id then null
        else delivery_notes
      end
  where buyer_id = current_user_id or seller_id = current_user_id;

  update public.products
  set status = 'hidden', images = '{}'
  where seller_id = current_user_id;

  update public.support_tickets
  set user_id = null,
      subject = 'طلب محذوف',
      message = 'تم حذف محتوى التذكرة عند حذف الحساب.',
      admin_reply = null
  where user_id = current_user_id;

  delete from auth.users where id = current_user_id;
  if not found then
    raise exception 'Account not found';
  end if;
end;
$$;
revoke all on function public.delete_my_account() from public, anon, authenticated;
grant execute on function public.delete_my_account() to authenticated;
