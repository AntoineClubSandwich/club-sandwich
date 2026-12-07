begin;
create extension if not exists pgtap with schema extensions;
select plan(3);

do $fixture$
declare
  admin_id uuid := gen_random_uuid();
  volunteer_id uuid := gen_random_uuid();
  item_id uuid := gen_random_uuid();
begin
  insert into auth.users(id,email,raw_user_meta_data)
  values (admin_id,admin_id || '@example.test','{}'),(volunteer_id,volunteer_id || '@example.test','{}');
  insert into public.user_accounts(profile_id,role,status,activated_at)
  values(admin_id,'admin','active',now()),(volunteer_id,'volunteer','active',now())
  on conflict(profile_id) do update set role=excluded.role,status='active',activated_at=now();
  insert into public.consumables(id,name,category,unit,current_quantity)
  values(item_id,'Test réassort '||item_id,'Test','pack',5);
  perform set_config('test.stock_admin',admin_id::text,true);
  perform set_config('test.stock_volunteer',volunteer_id::text,true);
  perform set_config('test.stock_item',item_id::text,true);
end;
$fixture$;

set local role authenticated;
select set_config('request.jwt.claim.sub',current_setting('test.stock_admin'),true);
select lives_ok($suite$
  do $test$
  begin
    perform public.configure_stock_reference(current_setting('test.stock_item'),'Test '||current_setting('test.stock_item'),
      'https://example.test/commander','https://example.test/photo.jpg',null);
    if not exists (select from public.get_stock_reorder_catalog() where item_key=current_setting('test.stock_item')
      and order_url='https://example.test/commander' and photo_url='https://example.test/photo.jpg') then
      raise exception 'La fiche modifiée doit apparaître dans le catalogue';
    end if;
  end;
  $test$;
$suite$,'Les références sont configurables par les admins');

select set_config('request.jwt.claim.sub',current_setting('test.stock_volunteer'),true);
select lives_ok($suite$
  do $test$
  declare item text:=current_setting('test.stock_item');
  begin
    if not public.request_stock_restock(item) then raise exception 'Première demande refusée'; end if;
    if public.request_stock_restock(item) then raise exception 'Demande dupliquée'; end if;
    begin
      perform public.record_stock_order(item,2,current_date,gen_random_uuid());
      raise exception 'Commande autorisée au bénévole';
    exception when insufficient_privilege then null;
    end;
    if not exists(select from public.get_stock_reorder_catalog() where item_key=item and requested_at is not null) then
      raise exception 'Demande en cours manquante';
    end if;
  end;
  $test$;
$suite$,'Un bénévole signale le besoin une fois et peut voir la demande en cours');

select set_config('request.jwt.claim.sub',current_setting('test.stock_admin'),true);
select lives_ok($suite$
  do $test$
  declare item text:=current_setting('test.stock_item'); order_id uuid:=gen_random_uuid();
  begin
    perform public.record_stock_order(item,20,(now() at time zone 'Europe/Paris')::date,order_id);
    perform public.record_stock_order(item,20,(now() at time zone 'Europe/Paris')::date,order_id);
    if (select count(*) from public.stock_purchase_orders where item_key=item and quantity=20) <> 1
      or not exists(select from public.get_stock_reorder_catalog() where item_key=item and requested_at is null and quantity=5)
      then raise exception 'Commande, clôture ou quantité physique incorrecte'; end if;
    if (select count(*) from public.user_notifications where user_id=auth.uid() and notification_type='stock_restock_requested'
        and title like '%'||item and body like '%https://example.test/commander' and send_email) <> 1 then
      raise exception 'La notification doit contenir le lien de la référence et demander un mail'; end if;
  end;
  $test$;
$suite$,'Une commande datée clôt la demande sans augmenter le stock disponible');

reset role;
select * from finish();
rollback;
