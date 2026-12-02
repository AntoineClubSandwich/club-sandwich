create table public.box_stock (
  singleton boolean primary key default true check (singleton),
  quantity numeric not null default 0,
  initialized_at timestamptz
);

insert into public.box_stock default values;

alter table public.box_stock enable row level security;
revoke all on public.box_stock from anon, authenticated;
grant select on public.box_stock to authenticated;
create policy "Club Sandwich admins can read box stock"
on public.box_stock for select to authenticated
using (private.is_club_sandwich_admin((select auth.uid())));

create function private.notify_low_box_stock()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if new.initialized_at is not null and new.quantity <= 120
    and (old.initialized_at is null or old.quantity > 120)
  then
    insert into public.user_notifications (
      user_id, notification_type, title, body, send_email
    )
    select account.profile_id, 'box_stock_low', 'Stock de boîtes bas',
      format('Stock actuel de boîtes : %s. Il est temps de préparer une nouvelle commande.',
        new.quantity),
      true
    from public.user_accounts account
    where private.is_club_sandwich_admin(account.profile_id);
  end if;
  return new;
end;
$$;

create trigger box_stock_low_alert
after update on public.box_stock
for each row execute function private.notify_low_box_stock();

-- A retried receipt must not increase the counter twice.
create table private.box_stock_receipts (
  id uuid primary key,
  quantity integer not null check (quantity > 0),
  recorded_by uuid not null
);

create function public.record_box_stock(
  requested_quantity integer,
  requested_initialization boolean,
  requested_receipt_id uuid default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not private.is_club_sandwich_admin((select auth.uid())) then
    raise exception 'Modification du stock non autorisée' using errcode = '42501';
  end if;
  if requested_quantity is null or requested_quantity < 0
    or requested_initialization is null
    or (not requested_initialization and (requested_quantity = 0 or requested_receipt_id is null))
  then
    raise exception 'Quantité de boîtes invalide' using errcode = '22023';
  end if;

  if not requested_initialization then
    insert into private.box_stock_receipts (id, quantity, recorded_by)
    values (requested_receipt_id, requested_quantity, (select auth.uid()))
    on conflict (id) do nothing;
    if not found then
      if exists (
        select 1 from private.box_stock_receipts
        where id = requested_receipt_id and quantity = requested_quantity
          and recorded_by = (select auth.uid())
      ) then
        return;
      end if;
      raise exception 'Cette livraison est déjà enregistrée' using errcode = '22023';
    end if;
  end if;

  update public.box_stock
  set quantity = quantity + requested_quantity,
    initialized_at = coalesce(initialized_at, clock_timestamp())
  where singleton and (initialized_at is null) = requested_initialization;

  if not found then
    raise exception 'Le stock a changé. Actualisez la page.' using errcode = '22023';
  end if;
end;
$$;

-- Rows already included in the opening count never affect the new counter.
alter table public.maraude_collections
  add column counts_towards_box_stock boolean not null default false;

create function private.mark_box_stock_collection()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  stock_initialized_at timestamptz;
begin
  if tg_op = 'INSERT' then
    -- Serialize the first collection with the opening stock count.
    select initialized_at into stock_initialized_at
    from public.box_stock where singleton for update;

    new.counts_towards_box_stock := stock_initialized_at is not null
      and not exists (
        select 1 from public.concerts concert
        where concert.id = new.concert_id
          and concert.maraude_status = 'completed'
          and coalesce(concert.actual_end_at,
            concert.concert_date::timestamp at time zone 'Europe/Paris')
            < stock_initialized_at
      );
  else
    new.counts_towards_box_stock := old.counts_towards_box_stock;
  end if;
  return new;
end;
$$;

create trigger maraude_collections_mark_box_stock
before insert or update on public.maraude_collections
for each row execute function private.mark_box_stock_collection();

create function private.update_box_stock_from_collection()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  delta numeric := 0;
begin
  if tg_op <> 'INSERT' and old.counts_towards_box_stock
    and old.category = 'prepared_meals' and old.unit in ('box', 'piece')
  then
    delta := delta + old.quantity;
  end if;
  if tg_op <> 'DELETE' and new.counts_towards_box_stock
    and new.category = 'prepared_meals' and new.unit in ('box', 'piece')
  then
    delta := delta - new.quantity;
  end if;

  if delta <> 0 then
    update public.box_stock set quantity = quantity + delta where singleton;
  end if;

  return null;
end;
$$;

create trigger maraude_collections_update_box_stock
after insert or update or delete on public.maraude_collections
for each row execute function private.update_box_stock_from_collection();

create function public.validate_maraude_equipment_preparation(
  requested_concert_id uuid,
  requested_equipment jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  if not private.can_edit_maraude_operations(
    requested_concert_id, (select auth.uid())
  ) then
    raise exception 'Préparation non autorisée' using errcode = '42501';
  end if;

  perform 1 from public.maraude_operations
  where concert_id = requested_concert_id
  for update;

  -- Close outstanding legacy plans without generating stock movements.
  update public.maraude_consumable_allocations
  set actual_quantity = 0, validated_at = clock_timestamp(),
    validated_by = (select auth.uid())
  where concert_id = requested_concert_id and validated_at is null;

  perform public.validate_maraude_preparation(
    requested_concert_id, '[]'::jsonb, requested_equipment
  );
end;
$$;

create function public.save_maraude_distribution_from_collection(
  requested_concert_id uuid,
  requested_beneficiaries integer,
  requested_comment text default null
)
returns setof public.maraude_distributions
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  collected_boxes integer;
begin
  if not private.can_edit_maraude_operations(
    requested_concert_id, (select auth.uid())
  ) then
    raise exception 'Vous ne pouvez pas modifier cette distribution'
      using errcode = '42501';
  end if;

  if requested_beneficiaries is null or requested_beneficiaries < 0 then
    raise exception 'Le nombre de bénéficiaires doit être positif ou nul'
      using errcode = '22023';
  end if;

  select coalesce(sum(quantity), 0)::integer into collected_boxes
  from public.maraude_collections
  where concert_id = requested_concert_id
    and category = 'prepared_meals' and unit in ('box', 'piece');

  return query insert into public.maraude_distributions (
    concert_id, estimated_beneficiaries, distributed_meals,
    collected_boxes, distributed_boxes, remaining_boxes, incident_comment,
    last_modified_by
  ) values (
    requested_concert_id, requested_beneficiaries, collected_boxes,
    collected_boxes, collected_boxes, 0, nullif(btrim(requested_comment), ''),
    (select auth.uid())
  ) on conflict (concert_id) do update set
    estimated_beneficiaries = excluded.estimated_beneficiaries,
    distributed_meals = excluded.distributed_meals,
    collected_boxes = excluded.collected_boxes,
    distributed_boxes = excluded.distributed_boxes,
    remaining_boxes = excluded.remaining_boxes,
    incident_comment = excluded.incident_comment,
    last_modified_by = excluded.last_modified_by
  returning *;
end;
$$;

revoke all on function private.notify_low_box_stock() from public, anon, authenticated;
revoke all on function private.mark_box_stock_collection() from public, anon, authenticated;
revoke all on function private.update_box_stock_from_collection() from public, anon, authenticated;
revoke all on function public.record_box_stock(integer, boolean, uuid) from public, anon;
revoke all on function public.validate_maraude_equipment_preparation(uuid, jsonb) from public, anon;
revoke all on function public.save_maraude_distribution_from_collection(uuid, integer, text) from public, anon;
grant execute on function public.record_box_stock(integer, boolean, uuid) to authenticated;
grant execute on function public.validate_maraude_equipment_preparation(uuid, jsonb) to authenticated;
grant execute on function public.save_maraude_distribution_from_collection(uuid, integer, text) to authenticated;

alter table private.box_stock_receipts enable row level security;
