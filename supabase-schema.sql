create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  role text not null check (role in ('user', 'vendor')),
  created_at timestamptz not null default now()
);

create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  vendor_id uuid not null references public.profiles (id) on delete cascade,
  name text not null check (length(trim(name)) > 0),
  category text not null,
  price numeric(10, 2) not null check (price > 0),
  stock integer not null check (stock >= 0),
  description text not null default '',
  emoji text not null default '🛍️',
  created_at timestamptz not null default now()
);

create table if not exists public.orders (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products (id),
  vendor_id uuid not null references public.profiles (id),
  user_id uuid not null references public.profiles (id),
  customer_email text not null default '',
  quantity integer not null check (quantity > 0),
  unit_price numeric(10, 2) not null check (unit_price > 0),
  status text not null default 'pending' check (status in ('pending', 'confirmed', 'fulfilled')),
  created_at timestamptz not null default now()
);

alter table public.orders
  add column if not exists customer_email text not null default '';

create index if not exists products_vendor_id_idx on public.products (vendor_id);
create index if not exists orders_vendor_created_idx on public.orders (vendor_id, created_at desc);
create index if not exists orders_user_created_idx on public.orders (user_id, created_at desc);

create or replace function public.create_marketlink_profile()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, name, role)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'name'), ''), split_part(new.email, '@', 1)),
    case when new.raw_user_meta_data ->> 'role' = 'vendor' then 'vendor' else 'user' end
  );
  return new;
end;
$$;

revoke all on function public.create_marketlink_profile() from public, anon, authenticated;

drop trigger if exists on_marketlink_user_created on auth.users;
create trigger on_marketlink_user_created
  after insert on auth.users
  for each row execute procedure public.create_marketlink_profile();

alter table public.profiles enable row level security;
alter table public.products enable row level security;
alter table public.orders enable row level security;

drop policy if exists "Profiles are visible to marketplace members" on public.profiles;
create policy "Profiles are visible to marketplace members"
  on public.profiles for select to authenticated using (true);

drop policy if exists "Products are visible to everyone" on public.products;
create policy "Products are visible to everyone"
  on public.products for select using (true);

drop policy if exists "Vendors can publish products" on public.products;
create policy "Vendors can publish products"
  on public.products for insert to authenticated
  with check (
    vendor_id = (select auth.uid())
    and exists (
      select 1 from public.profiles
      where profiles.id = (select auth.uid()) and profiles.role = 'vendor'
    )
  );

drop policy if exists "Vendors can update their products" on public.products;
create policy "Vendors can update their products"
  on public.products for update to authenticated
  using (vendor_id = (select auth.uid()))
  with check (vendor_id = (select auth.uid()));

drop policy if exists "Vendors can delete their products" on public.products;
create policy "Vendors can delete their products"
  on public.products for delete to authenticated
  using (vendor_id = (select auth.uid()));

drop policy if exists "Customers and vendors can view their orders" on public.orders;
create policy "Customers and vendors can view their orders"
  on public.orders for select to authenticated
  using (user_id = (select auth.uid()) or vendor_id = (select auth.uid()));

create or replace function public.place_market_order(p_product_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_product public.products%rowtype;
  new_order_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Sign in before placing an order.';
  end if;

  select * into selected_product
  from public.products
  where id = p_product_id and stock > 0
  for update;

  if not found then
    raise exception 'This product is out of stock.';
  end if;
  if selected_product.vendor_id = auth.uid() then
    raise exception 'You cannot order your own product.';
  end if;

  update public.products set stock = stock - 1 where id = p_product_id;
  insert into public.orders (product_id, vendor_id, user_id, customer_email, quantity, unit_price)
  values (selected_product.id, selected_product.vendor_id, auth.uid(), coalesce(auth.jwt() ->> 'email', ''), 1, selected_product.price)
  returning id into new_order_id;

  return new_order_id;
end;
$$;

create or replace function public.update_market_order_status(p_order_id uuid, p_status text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  selected_order public.orders%rowtype;
begin
  if auth.uid() is null then
    raise exception 'Sign in before updating an order.';
  end if;
  if p_status not in ('confirmed', 'fulfilled') then
    raise exception 'Invalid order status.';
  end if;

  select * into selected_order
  from public.orders
  where id = p_order_id
  for update;

  if not found or selected_order.vendor_id <> auth.uid() then
    raise exception 'Order not found.';
  end if;
  if not (
    (selected_order.status = 'pending' and p_status = 'confirmed')
    or (selected_order.status = 'confirmed' and p_status = 'fulfilled')
  ) then
    raise exception 'This order cannot move to the requested status.';
  end if;

  update public.orders set status = p_status where id = p_order_id;
end;
$$;

revoke all on function public.place_market_order(uuid) from public;
grant execute on function public.place_market_order(uuid) to authenticated;
revoke all on function public.update_market_order_status(uuid, text) from public;
grant execute on function public.update_market_order_status(uuid, text) to authenticated;

do $$
begin
  alter publication supabase_realtime add table public.products;
exception when duplicate_object then
  null;
end;
$$;

do $$
begin
  alter publication supabase_realtime add table public.orders;
exception when duplicate_object then
  null;
end;
$$;


revoke all on function public.create_marketlink_profile() from public, anon, authenticated;

drop policy if exists "Products are visible to everyone" on public.products;
create policy "Products are visible to everyone"
  on public.products for select to authenticated using (true);

grant select on public.profiles to authenticated;
grant select, insert, update, delete on public.products to authenticated;
grant select on public.orders to authenticated;
