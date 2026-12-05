create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  phone text,
  governorate text,
  address text,
  avatar_url text,
  bio text,
  rating numeric not null default 5.0 check (rating between 0 and 5),
  created_at timestamptz not null default now()
);

create table if not exists public.categories (
  id serial primary key,
  name_ar text not null unique,
  icon_name text,
  sort_order int not null default 0
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  seller_id uuid not null references public.profiles(id) on delete cascade,
  category_id int references public.categories(id) on delete set null,
  title text not null,
  description text,
  price numeric not null check (price > 0),
  condition text not null check (condition in ('new', 'used')),
  status text not null default 'active'
    check (status in ('active', 'sold', 'hidden')),
  is_negotiable boolean not null default false,
  governorate text not null,
  district text,
  images text[] not null default '{}',
  views_count int not null default 0 check (views_count >= 0),
  created_at timestamptz not null default now()
);

create table if not exists public.favorites (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  product_id uuid not null references public.products(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint favorites_user_product_unique unique(user_id, product_id)
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number serial unique,
  buyer_id uuid not null references public.profiles(id),
  seller_id uuid not null references public.profiles(id),
  product_id uuid not null references public.products(id),
  total_price numeric not null check (total_price > 0),
  delivery_governorate text not null,
  delivery_address text not null,
  buyer_phone text not null,
  notes text,
  status text not null default 'preparing'
    check (status in ('preparing', 'in_transit', 'completed', 'cancelled')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint orders_not_self_purchased check (buyer_id <> seller_id)
);

create table if not exists public.support_tickets (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references public.profiles(id) on delete set null,
  subject text not null,
  category text not null,
  message text not null,
  status text not null default 'open'
    check (status in ('open', 'in_progress', 'resolved')),
  admin_reply text,
  created_at timestamptz not null default now()
);

create index if not exists products_active_created_idx
  on public.products (created_at desc) where status = 'active';
create index if not exists products_seller_created_idx
  on public.products (seller_id, created_at desc);
create index if not exists products_governorate_category_idx
  on public.products (governorate, category_id);
create index if not exists favorites_user_created_idx
  on public.favorites (user_id, created_at desc);
create index if not exists orders_buyer_created_idx
  on public.orders (buyer_id, created_at desc);
create index if not exists orders_seller_status_idx
  on public.orders (seller_id, status, created_at desc);
create unique index if not exists orders_one_open_order_per_product
  on public.orders (product_id) where status in ('preparing', 'in_transit');
create index if not exists support_tickets_user_created_idx
  on public.support_tickets (user_id, created_at desc);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create or replace function public.get_my_profile()
returns jsonb
language sql
security definer
set search_path = ''
as $$
  select to_jsonb(p)
  from public.profiles p
  where p.id = (select auth.uid());
$$;

create or replace function public.update_my_profile(
  p_full_name text,
  p_phone text,
  p_governorate text,
  p_address text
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
      address = p_address
  where id = (select auth.uid());
  if not found then
    raise exception 'Profile not found';
  end if;
end;
$$;
revoke all on function public.get_my_profile() from public, anon, authenticated;
revoke all on function public.update_my_profile(text, text, text, text)
  from public, anon, authenticated;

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
  where id = p_product_id and status = 'active'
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
  return created_order_id;
end;
$$;
revoke all on function public.create_market_order(uuid, text, text, text)
  from public, anon, authenticated;

drop trigger if exists orders_set_updated_at on public.orders;
create trigger orders_set_updated_at
before update on public.orders
for each row execute function public.set_updated_at();

create or replace function public.create_profile_for_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name, phone, governorate)
  values (
    new.id,
    coalesce(nullif(new.raw_user_meta_data ->> 'full_name', ''),
             split_part(coalesce(new.email, new.phone, 'مستخدم السوق'), '@', 1)),
    new.raw_user_meta_data ->> 'phone',
    new.raw_user_meta_data ->> 'governorate'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.create_profile_for_new_user();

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
    if not found or actual_status <> 'active' then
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

  if new.buyer_id <> old.buyer_id or new.seller_id <> old.seller_id
     or new.product_id <> old.product_id or new.total_price <> old.total_price then
    raise exception 'Order details cannot be changed';
  end if;
  if new.status <> old.status then
    if auth.uid() <> old.seller_id then
      raise exception 'Only the seller can update order status';
    end if;
    if not (
      (old.status = 'preparing' and new.status in ('in_transit', 'cancelled'))
      or (old.status = 'in_transit' and new.status in ('completed', 'cancelled'))
    ) then
      raise exception 'Invalid order status transition';
    end if;
    if new.status = 'completed' then
      update public.products set status = 'sold'
        where id = new.product_id and seller_id = new.seller_id;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists orders_validate_and_sync_product on public.orders;
create trigger orders_validate_and_sync_product
before insert or update on public.orders
for each row execute function public.validate_order_and_sync_product();

insert into public.categories (name_ar, icon_name, sort_order) values
  ('إلكترونيات وهواتف', 'devices', 1),
  ('سيارات ومركبات', 'directions_car', 2),
  ('أثاث ومنزل', 'chair', 3),
  ('أجهزة كهربائية', 'kitchen', 4),
  ('ملابس وأزياء', 'checkroom', 5),
  ('عدد وأدوات', 'handyman', 6),
  ('عقارات', 'apartment', 7),
  ('أخرى', 'category', 8)
on conflict (name_ar) do update
set icon_name = excluded.icon_name, sort_order = excluded.sort_order;

alter table public.profiles enable row level security;
alter table public.categories enable row level security;
alter table public.products enable row level security;
alter table public.favorites enable row level security;
alter table public.orders enable row level security;
alter table public.support_tickets enable row level security;

drop policy if exists "Profiles are visible to everyone" on public.profiles;
drop policy if exists "Sellers and profile owners are visible" on public.profiles;
create policy "Sellers and profile owners are visible"
  on public.profiles for select
  using (
    id = (select auth.uid())
    or exists (
      select 1 from public.products p
      where p.seller_id = profiles.id and p.status in ('active', 'sold')
    )
  );
drop policy if exists "Users can update their profile" on public.profiles;
drop policy if exists "Users can update their public profile fields" on public.profiles;
create policy "Users can update their public profile fields"
  on public.profiles for update to authenticated
  using (id = (select auth.uid())) with check (id = (select auth.uid()));

revoke all on public.profiles from anon, authenticated;
grant select (id, full_name, phone, governorate, avatar_url, bio, rating, created_at)
  on public.profiles to anon, authenticated;
grant update (full_name, phone, governorate, avatar_url, bio)
  on public.profiles to authenticated;
grant execute on function public.get_my_profile() to authenticated;
grant execute on function public.update_my_profile(text, text, text, text)
  to authenticated;
grant execute on function public.create_market_order(uuid, text, text, text)
  to authenticated;

drop policy if exists "Categories are public" on public.categories;
create policy "Categories are public"
  on public.categories for select using (true);

drop policy if exists "Active products and own listings are visible" on public.products;
drop policy if exists "Public listings and own listings are visible" on public.products;
create policy "Public listings and own listings are visible"
  on public.products for select
  using (status in ('active', 'sold') or seller_id = (select auth.uid()));
drop policy if exists "Authenticated users can create listings" on public.products;
create policy "Authenticated users can create listings"
  on public.products for insert to authenticated
  with check (seller_id = (select auth.uid()));
drop policy if exists "Sellers can update their listings" on public.products;
create policy "Sellers can update their listings"
  on public.products for update to authenticated
  using (seller_id = (select auth.uid()))
  with check (seller_id = (select auth.uid()));
drop policy if exists "Sellers can delete their listings" on public.products;
create policy "Sellers can delete their listings"
  on public.products for delete to authenticated
  using (seller_id = (select auth.uid()));

drop policy if exists "Users can view their favorites" on public.favorites;
create policy "Users can view their favorites"
  on public.favorites for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "Users can add their favorites" on public.favorites;
create policy "Users can add their favorites"
  on public.favorites for insert to authenticated
  with check (user_id = (select auth.uid()));
drop policy if exists "Users can remove their favorites" on public.favorites;
create policy "Users can remove their favorites"
  on public.favorites for delete to authenticated
  using (user_id = (select auth.uid()));

drop policy if exists "Buyers and sellers can view orders" on public.orders;
create policy "Buyers and sellers can view orders"
  on public.orders for select to authenticated
  using (buyer_id = (select auth.uid()) or seller_id = (select auth.uid()));
drop policy if exists "Buyers can create orders" on public.orders;
create policy "Buyers can create orders"
  on public.orders for insert to authenticated
  with check (
    buyer_id = (select auth.uid())
    and buyer_id <> seller_id
  );
drop policy if exists "Sellers can update order status" on public.orders;
create policy "Sellers can update order status"
  on public.orders for update to authenticated
  using (seller_id = (select auth.uid()))
  with check (seller_id = (select auth.uid()));

drop policy if exists "Users can view their support tickets" on public.support_tickets;
create policy "Users can view their support tickets"
  on public.support_tickets for select to authenticated
  using (user_id = (select auth.uid()));
drop policy if exists "Users can create support tickets" on public.support_tickets;
create policy "Users can create support tickets"
  on public.support_tickets for insert to authenticated
  with check (user_id = (select auth.uid()));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('products-images', 'products-images', true, 10485760,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update set public = true;

drop policy if exists "Product images are publicly readable" on storage.objects;
create policy "Product images are publicly readable"
  on storage.objects for select
  using (bucket_id = 'products-images');
drop policy if exists "Authenticated users upload to their own folder" on storage.objects;
create policy "Authenticated users upload to their own folder"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'products-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
drop policy if exists "Users manage their own product images" on storage.objects;
create policy "Users manage their own product images"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'products-images'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin
      alter publication supabase_realtime add table public.products;
    exception when duplicate_object then null;
    end;
    begin
      alter publication supabase_realtime add table public.orders;
    exception when duplicate_object then null;
    end;
  end if;
end;
$$;

