alter table public.box_stock
  add column product_name text not null default 'Saladier carton kraft rond 750 mL | Carton de 300 unités',
  add column order_url text not null default 'https://comptoir-du-consommable.com/products/saladier-carton-kraft-rond-500-ml-carton-de-300-unites-1',
  add column photo_url text default 'https://cdn.shopify.com/s/files/1/0553/7346/3713/files/saladier_750.jpg?v=1782742670',
  add column units_per_carton integer not null default 300 check (units_per_carton between 1 and 1000000);
alter table public.consumables add column order_url text, add column photo_url text,
  add column is_legacy_meal_box boolean not null default false;
update public.consumables set is_legacy_meal_box=true where unit='box'
  and (name ~* '^ECOLINE.*- *Boîtes$' or lower(btrim(name))='boîtes alimentaires');

create table public.stock_restock_requests (
  id uuid primary key default gen_random_uuid(),
  item_key text not null,
  requested_by uuid references public.profiles(id) on delete set null,
  requested_at timestamptz not null default now(),
  resolved_at timestamptz
);
create unique index stock_one_pending_request on public.stock_restock_requests(item_key) where resolved_at is null;

create table public.stock_purchase_orders (
  id uuid primary key,
  item_key text not null,
  product_name text not null,
  quantity integer not null check (quantity > 0),
  unit text not null,
  ordered_on date not null,
  recorded_by uuid references public.profiles(id) on delete set null,
  recorded_at timestamptz not null default now()
);
create index stock_orders_by_date on public.stock_purchase_orders(item_key, ordered_on desc, recorded_at desc);
alter table public.stock_restock_requests enable row level security;
alter table public.stock_purchase_orders enable row level security;
revoke all on public.stock_restock_requests, public.stock_purchase_orders from public, anon, authenticated;
grant select on public.stock_purchase_orders to authenticated;
create policy "Admins can consult stock orders" on public.stock_purchase_orders for select to authenticated
using (private.is_club_sandwich_admin((select auth.uid())));

create function public.get_stock_reorder_catalog()
returns table (item_key text, product_name text, order_url text, photo_url text, quantity numeric,
  unit text, units_per_carton integer, requested_at timestamptz, supplier_search boolean)
language sql stable security definer set search_path = '' as $$
  select i.*, r.requested_at, i.item_key <> 'boxes' and c.order_url is null
  from (
    select 'boxes'::text as item_key, b.product_name, b.order_url, b.photo_url,
      case when b.initialized_at is not null then b.quantity end as quantity, 'box'::text as unit, b.units_per_carton
    from public.box_stock b
    union all
    select c.id::text, c.name, coalesce(c.order_url,
      'https://comptoir-du-consommable.com/search?q=' ||
      regexp_replace(encode(convert_to(c.name,'UTF8'),'hex'),'([0-9a-f]{2})','%\1','g')), c.photo_url,
      c.current_quantity, c.unit::text, null::integer
    from public.consumables c where not c.is_archived and not c.is_legacy_meal_box
  ) i
  left join public.consumables c on c.id::text=i.item_key
  left join public.stock_restock_requests r on r.item_key=i.item_key and r.resolved_at is null
  where private.is_club_sandwich_admin((select auth.uid())) or private.is_volunteer_account((select auth.uid()))
  order by i.product_name;
$$;

create function public.request_stock_restock(requested_item text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare item record;
begin
  perform pg_advisory_xact_lock(hashtextextended(requested_item,0));
  select * into strict item from public.get_stock_reorder_catalog() where item_key=requested_item;
  insert into public.stock_restock_requests(item_key,requested_by) values (requested_item,auth.uid())
  on conflict (item_key) where resolved_at is null do nothing;
  if not found then return false; end if;
  insert into public.user_notifications(user_id, notification_type, title, body, send_email)
  select a.profile_id, 'stock_restock_requested', 'Réassort demandé · ' || item.product_name,
    'Un réassort a été demandé pour ' || item.product_name || '.' ||
    case when item.supplier_search then E'\nLe lien ouvre la recherche de cette référence chez le fournisseur.' else '' end ||
    E'\n\nLien de commande : ' || item.order_url, true
  from public.user_accounts a where private.is_club_sandwich_admin(a.profile_id);
  if not found then raise exception 'Aucun administrateur actif pour recevoir la demande'; end if;
  return true;
end;
$$;

create function public.record_stock_order(requested_item text, requested_quantity integer, requested_date date, requested_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare item record;
begin
  if not private.is_club_sandwich_admin((select auth.uid())) then raise insufficient_privilege; end if;
  if requested_quantity is null or requested_quantity < 1 or requested_date is null or
     requested_date > (now() at time zone 'Europe/Paris')::date then raise exception 'Date ou quantité invalide'; end if;
  perform pg_advisory_xact_lock(hashtextextended(requested_item,0));
  select * into strict item from public.get_stock_reorder_catalog() where item_key=requested_item;
  insert into public.stock_purchase_orders(id,item_key,product_name,quantity,unit,ordered_on,recorded_by)
  values(requested_id,requested_item,item.product_name,requested_quantity,item.unit,requested_date,auth.uid())
  on conflict(id) do nothing;
  if not found then
    if exists(select from public.stock_purchase_orders where id=requested_id and item_key=requested_item
      and quantity=requested_quantity and ordered_on=requested_date and recorded_by=auth.uid()) then return; end if;
    raise exception 'Identifiant de commande déjà utilisé';
  end if;
  update public.stock_restock_requests set resolved_at=now() where item_key=requested_item and resolved_at is null
    and (requested_at at time zone 'Europe/Paris')::date <= requested_date;
end;
$$;

create function public.configure_stock_reference(requested_item text, requested_name text, requested_url text,
  requested_photo text, requested_carton integer)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_club_sandwich_admin((select auth.uid())) then raise insufficient_privilege; end if;
  if requested_url is null or requested_url !~ '^https://[^/[:space:]?#]+[^[:space:]]*$' or
     (requested_photo is not null and requested_photo !~ '^https://[^/[:space:]?#]+[^[:space:]]*$')
     or nullif(btrim(requested_name),'') is null then raise exception 'Référence ou lien HTTPS invalide'; end if;
  if requested_item='boxes' then
    update public.box_stock set product_name=btrim(requested_name),order_url=requested_url,photo_url=requested_photo,
      units_per_carton=requested_carton where singleton;
  else
    update public.consumables set name=btrim(requested_name),order_url=requested_url,photo_url=requested_photo
    where id::text=requested_item and not is_archived and not is_legacy_meal_box;
  end if;
  if not found then raise exception 'Référence introuvable'; end if;
end;
$$;

create or replace function private.notify_low_box_stock() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.initialized_at is not null and new.quantity <= 120 and (old.initialized_at is null or old.quantity > 120) then
    insert into public.user_notifications(user_id,notification_type,title,body,send_email)
    select a.profile_id,'box_stock_low','Stock de boîtes bas',
      format('Stock actuel de %s boîtes. Pensez à recommander %s.',new.quantity,new.product_name)
      || E'\n\nLien de commande : ' || new.order_url,true
    from public.user_accounts a where private.is_club_sandwich_admin(a.profile_id);
  end if;
  return new;
end;
$$;
revoke all on function public.get_stock_reorder_catalog(), public.request_stock_restock(text),
  public.record_stock_order(text,integer,date,uuid),public.configure_stock_reference(text,text,text,text,integer) from public,anon;
grant execute on function public.get_stock_reorder_catalog(), public.request_stock_restock(text),
  public.record_stock_order(text,integer,date,uuid),public.configure_stock_reference(text,text,text,text,integer) to authenticated;
