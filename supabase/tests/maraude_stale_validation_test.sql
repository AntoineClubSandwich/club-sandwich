begin;

create extension if not exists pgtap with schema extensions;

select plan(13);

insert into auth.users (id, email, raw_user_meta_data)
values
  (
    '9a000000-0000-0000-0000-000000000001',
    'stale-admin@example.test',
    '{"first_name":"Admin","last_name":"Stale"}'::jsonb
  ),
  (
    '9a000000-0000-0000-0000-000000000002',
    'stale-leader@example.test',
    '{"first_name":"Chef","last_name":"Stale"}'::jsonb
  ),
  (
    '9a000000-0000-0000-0000-000000000003',
    'stale-member1@example.test',
    '{"first_name":"Membre1","last_name":"Stale"}'::jsonb
  ),
  (
    '9a000000-0000-0000-0000-000000000004',
    'stale-member2@example.test',
    '{"first_name":"Membre2","last_name":"Stale"}'::jsonb
  );

insert into public.user_accounts (profile_id, role, status, activated_at)
select id, case when email = 'stale-admin@example.test' then 'admin'::public.app_role
                else 'volunteer'::public.app_role end, 'active', now()
from auth.users
where id between '9a000000-0000-0000-0000-000000000001' and '9a000000-0000-0000-0000-000000000004'
on conflict (profile_id) do update set role = excluded.role, status = 'active', activated_at = now();

insert into public.volunteer_documents (user_id, document_type, storage_path, status)
select '9a000000-0000-0000-0000-000000000003', kind::public.volunteer_document_type, 'test/' || kind, 'approved'
from (values ('identity'),('social_security')) as required(kind);

-- Une équipe de trois puis deux désistements successifs.
insert into public.concerts (
  id, organization_id, artist, concert_date, venue_id, created_by,
  maraude_status
)
select
  '9b000000-0000-0000-0000-000000000001'::uuid,
  o.id,
  'Test désistement post-validation',
  current_date + 60,
  v.id,
  '9a000000-0000-0000-0000-000000000001'::uuid,
  'open'::public.maraude_status
from public.organizations o
cross join lateral (
  select id from public.venues order by name limit 1
) v
where o.slug = 'club-sandwich';

insert into public.concert_volunteers (id, concert_id, user_id, status, team_role)
values
  (
    '9c000000-0000-0000-0000-000000000001',
    '9b000000-0000-0000-0000-000000000001',
    '9a000000-0000-0000-0000-000000000002',
    'selected',
    'team_leader'
  ),
  (
    '9c000000-0000-0000-0000-000000000002',
    '9b000000-0000-0000-0000-000000000001',
    '9a000000-0000-0000-0000-000000000003',
    'selected',
    'logistics'
  ),
  (
    '9c000000-0000-0000-0000-000000000003',
    '9b000000-0000-0000-0000-000000000001',
    '9a000000-0000-0000-0000-000000000004',
    'selected',
    'communication'
  );

update public.concert_volunteers
set role_acknowledged_at = clock_timestamp(), confirmation_status = 'confirmed'
where concert_id = '9b000000-0000-0000-0000-000000000001';

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '9a000000-0000-0000-0000-000000000001',
  true
);

select lives_ok(
  $$
    select public.set_maraude_status(
      '9b000000-0000-0000-0000-000000000001',
      'team_ready'::public.maraude_status,
      null
    )
  $$,
  'L’administrateur valide l’équipe complète'
);

-- One confirmed, non-leader member withdraws by their own hand.
reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '9a000000-0000-0000-0000-000000000003',
  true
);

update public.concert_volunteers
set status = 'withdrawn'::public.concert_volunteer_status
where id = '9c000000-0000-0000-0000-000000000002'
  and user_id = '9a000000-0000-0000-0000-000000000003';

reset role;
select is((select maraude_status::text from public.concerts where id='9b000000-0000-0000-0000-000000000001'),
          'team_ready', 'Après un passage de trois à deux, le binôme avec son chef reste validé');
set local role authenticated;
select set_config('request.jwt.claim.sub','9a000000-0000-0000-0000-000000000004',true);
update public.concert_volunteers set status = 'withdrawn'
where id = '9c000000-0000-0000-0000-000000000003';
reset role;

select results_eq(
  $$
    select maraude_status::text
    from public.concerts
    where id = '9b000000-0000-0000-0000-000000000001'
  $$,
  array['open'::text],
  'Il ne reste que le chef, la maraude est rouverte'
);

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '9a000000-0000-0000-0000-000000000001',
  true
);

select throws_ok(
  $$select public.set_maraude_status('9b000000-0000-0000-0000-000000000001','team_ready')$$,
  '22023','Sélectionnez au moins 2 bénévoles, dont exactement un chef d’équipe.',
  'La validation est refusée pour une seule personne, même chef d’équipe'
);

select results_eq(
  $$
    select count(*)::bigint
    from public.maraude_workflow_events
    where concert_id = '9b000000-0000-0000-0000-000000000001'
      and event_type = 'status_changed'
      and new_value ->> 'reason' = 'team_no_longer_complete'
  $$,
  array[1::bigint],
  'La rétrogradation est journalisée avec sa raison'
);

-- The team leader's "Démarrer" self-service must be blocked again now
-- that the maraude reverted to "open" (needs re-validation first).
reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '9a000000-0000-0000-0000-000000000002',
  true
);

select throws_ok(
  $$
    select public.set_maraude_status(
      '9b000000-0000-0000-0000-000000000001',
      'in_progress'::public.maraude_status,
      null
    )
  $$,
  '42501',
  'Action réservée au chef d''équipe',
  'Le chef ne peut plus démarrer tant que l’équipe n’est pas re-validée'
);

-- Maraude 2: validated team, an unrelated field changes elsewhere on
-- the same volunteer (no completeness lost) - must NOT be downgraded.
reset role;
insert into public.concerts (
  id, organization_id, artist, concert_date, venue_id, created_by, maraude_status
)
select
  '9b000000-0000-0000-0000-000000000002'::uuid,
  o.id,
  'Test faux positif',
  current_date + 61,
  v.id,
  '9a000000-0000-0000-0000-000000000001'::uuid, 'open'::public.maraude_status
from public.organizations o
cross join lateral (
  select id from public.venues order by name limit 1
) v
where o.slug = 'club-sandwich';

insert into public.concert_volunteers (id, concert_id, user_id, status, team_role)
values
  (
    '9c000000-0000-0000-0000-000000000004',
    '9b000000-0000-0000-0000-000000000002',
    '9a000000-0000-0000-0000-000000000002',
    'selected',
    'communication'
  ),
  (
    '9c000000-0000-0000-0000-000000000005',
    '9b000000-0000-0000-0000-000000000002',
    '9a000000-0000-0000-0000-000000000003',
    'selected',
    'logistics'
  );

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '9a000000-0000-0000-0000-000000000001',
  true
);

select throws_ok(
  $$select public.set_maraude_status('9b000000-0000-0000-0000-000000000002','team_ready')$$,
  '22023','Sélectionnez au moins 2 bénévoles, dont exactement un chef d’équipe.',
  'Deux personnes sans chef ne peuvent pas valider une maraude'
);
reset role;
update public.concert_volunteers set team_role='team_leader'
where id='9c000000-0000-0000-0000-000000000004';
set local role authenticated;
select results_eq(
  $$select ready_for_team_validation, pending_confirmation_count from public.get_maraude_overview()
    where concert_id='9b000000-0000-0000-0000-000000000002'$$,
  $$values (true,2::bigint)$$, 'Le planning propose de valider un binôme encore en attente'
);

select lives_ok(
  $$
    select public.set_maraude_status(
      '9b000000-0000-0000-0000-000000000002',
      'team_ready'::public.maraude_status,
      null
    )
  $$,
  'L’admin valide une équipe de deux personnes'
);

select is((select count(*) from public.concert_volunteers
           where concert_id='9b000000-0000-0000-0000-000000000002' and status='selected'
             and confirmation_status='confirmed' and team_validated_at is not null),2::bigint,
           'Les deux participations sont confirmées par la validation admin');

select lives_ok(
  $$
    select public.set_volunteer_team_role(
      '9c000000-0000-0000-0000-000000000005',
      'logistics'::public.maraude_role
    )
  $$,
  'L’admin réattribue le même rôle (aucune perte de complétude)'
);

select results_eq(
  $$
    select maraude_status::text
    from public.concerts
    where id = '9b000000-0000-0000-0000-000000000002'
  $$,
  array['team_ready'::text],
  'Une équipe toujours complète n’est jamais rétrogradée par erreur'
);

select set_config('request.jwt.claim.sub','9a000000-0000-0000-0000-000000000002',true);
select lives_ok(
  $$
    select public.set_maraude_status(
      '9b000000-0000-0000-0000-000000000002',
      'in_progress'::public.maraude_status,
      null
    )
  $$,
  'Le chef peut démarrer la maraude avec son binôme'
);

select * from finish();

rollback;
