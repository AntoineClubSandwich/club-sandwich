begin;

create extension if not exists pgtap with schema extensions;

select plan(22);

insert into auth.users (id, email, raw_user_meta_data)
select ('94000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       'validation-' || i || '@example.test', '{}'::jsonb
from generate_series(1, 8) i;

insert into public.user_accounts (profile_id, role, status, activated_at)
select id, case when email = 'validation-1@example.test' then 'admin'::public.app_role
                else 'volunteer'::public.app_role end, 'active', now()
from auth.users where id between '94000000-0000-0000-0000-000000000001' and '94000000-0000-0000-0000-000000000008'
on conflict (profile_id) do update set role = excluded.role, status = 'active', activated_at = now();

insert into public.concerts (
  id, organization_id, artist, concert_date, venue_id, created_by,
  maraude_status
)
select
  '95000000-0000-0000-0000-000000000001'::uuid,
  o.id,
  'Test validation admin',
  current_date + 60,
  v.id,
  '94000000-0000-0000-0000-000000000001'::uuid,
  'open'::public.maraude_status
from public.organizations o
cross join lateral (
  select id from public.venues order by name limit 1
) v
where o.slug = 'club-sandwich';

insert into public.concert_volunteers (id, concert_id, user_id, status, team_role)
values
  (
    '96000000-0000-0000-0000-000000000001',
    '95000000-0000-0000-0000-000000000001',
    '94000000-0000-0000-0000-000000000002',
    'selected',
    'team_leader'
  ),
  (
    '96000000-0000-0000-0000-000000000002',
    '95000000-0000-0000-0000-000000000001',
    '94000000-0000-0000-0000-000000000003',
    'selected',
    'logistics'
  ),
  (
    '96000000-0000-0000-0000-000000000003',
    '95000000-0000-0000-0000-000000000001',
    '94000000-0000-0000-0000-000000000004',
    'selected',
    'communication'
  );

insert into public.concert_volunteers (id, concert_id, user_id, status)
select ('96000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       '95000000-0000-0000-0000-000000000001',
       ('94000000-0000-0000-0000-' || lpad(i::text, 12, '0'))::uuid,
       (array['pending','not_selected','withdrawn'])[i-4]::public.concert_volunteer_status
from generate_series(5, 7) i;

insert into public.concert_volunteer_unavailabilities (concert_id,user_id)
values ('95000000-0000-0000-0000-000000000001','94000000-0000-0000-0000-000000000008');

update public.concert_volunteers
set confirmation_status = 'confirmed', role_acknowledged_at = now() - interval '1 hour', team_role_locked = true
where id = '96000000-0000-0000-0000-000000000001';

set local role authenticated;
select set_config('request.jwt.claim.sub','94000000-0000-0000-0000-000000000001',true);
select results_eq(
  $$select confirmed_count, confirmed_leader_count, ready_for_team_validation
    from public.get_maraude_overview() where concert_id = '95000000-0000-0000-0000-000000000001'$$,
  $$values (1::bigint, 1::bigint, true)$$,
  'Une équipe complète est proposée à la validation même avec deux confirmations en attente'
);
reset role;

set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '94000000-0000-0000-0000-000000000002',
  true
);

select throws_ok(
  $$
    select public.set_maraude_status(
      '95000000-0000-0000-0000-000000000001',
      'in_progress'::public.maraude_status,
      null
    )
  $$,
  '42501',
  'Action réservée au chef d''équipe',
  'Le chef ne peut plus démarrer directement depuis "planifiée", même équipe complète'
);

select throws_ok(
  $$
    select public.set_maraude_status(
      '95000000-0000-0000-0000-000000000001',
      'team_ready'::public.maraude_status,
      null
    )
  $$,
  '42501',
  'Action réservée au chef d''équipe',
  'Le chef d’équipe ne peut pas valider l’équipe lui-même'
);

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '94000000-0000-0000-0000-000000000003',
  true
);

select throws_ok(
  $$
    select public.set_maraude_status(
      '95000000-0000-0000-0000-000000000001',
      'team_ready'::public.maraude_status,
      null
    )
  $$,
  '42501',
  'Concert inaccessible',
  'Un bénévole simple, ni admin ni chef confirmé, ne voit même pas la maraude'
);

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '94000000-0000-0000-0000-000000000001',
  true
);

-- Une équipe incomplète ne peut laisser aucune confirmation partielle.
reset role;
update public.concert_volunteers set team_role = null where id = '96000000-0000-0000-0000-000000000003';
set local role authenticated;
select throws_ok(
  $$select public.set_maraude_status('95000000-0000-0000-0000-000000000001','team_ready')$$,
  '22023','Attribuez un rôle à chaque bénévole sélectionné.','La validation attend le rôle de chaque personne retenue'
);
select is((select count(*) from public.concert_volunteers where concert_id='95000000-0000-0000-0000-000000000001' and team_validated_at is not null),0::bigint,'Aucun changement partiel');
reset role;
update public.concert_volunteers set team_role='communication' where id='96000000-0000-0000-0000-000000000003';
update public.concert_volunteers set team_role_locked=true where id='96000000-0000-0000-0000-000000000002';
set local role authenticated;

select lives_ok(
  $$select public.remind_volunteer_confirmation('96000000-0000-0000-0000-000000000002','Bonjour, peux-tu confirmer pour jeudi ?')$$,
  'Une confirmation en attente accepte une relance personnalisée avant la validation'
);
select throws_ok(
  $$select public.remind_volunteer_confirmation('96000000-0000-0000-0000-000000000002',E' \n ')$$,
  '22023','Le message de relance est vide.','Une relance vide ne part pas'
);
reset role;
select is((select count(*) from public.user_notifications where concert_id='95000000-0000-0000-0000-000000000001'
           and notification_type='confirmation_reminder' and body='Bonjour, peux-tu confirmer pour jeudi ?'),1::bigint,
           'La notification contient exactement le texte saisi');
set local role authenticated;

select lives_ok(
  $$
    select public.set_maraude_status(
      '95000000-0000-0000-0000-000000000001',
      'team_ready'::public.maraude_status,
      null
    )
  $$,
  'L’administrateur valide une équipe avec des réponses personnelles encore attendues'
);

select results_eq(
  $$
    select maraude_status::text
    from public.concerts
    where id = '95000000-0000-0000-0000-000000000001'
  $$,
  array['team_ready'::text],
  'La maraude passe à l’état "équipe validée"'
);

select lives_ok(
  $$select public.set_maraude_status('95000000-0000-0000-0000-000000000001','team_ready')$$,
  'Une répétition de la validation est sans effet'
);
select throws_ok(
  $$select public.remind_volunteer_confirmation('96000000-0000-0000-0000-000000000002')$$,
  '22023','Ce bénévole n''a pas de confirmation en attente','La relance cesse après la validation'
);
reset role;
select is((select count(*) from public.concert_volunteers where concert_id='95000000-0000-0000-0000-000000000001'
    and status='selected' and confirmation_status='confirmed' and team_validated_at is not null
    and confirmation_responded_at is null and role_acknowledged_at is null and attendance_status='pending'
    and attendance_validated_at is null),2::bigint,'Deux confirmations administratives sans réponse personnelle ni présence');
select results_eq(
  $$select team_role_locked from public.concert_volunteers where team_validated_at is not null
    and concert_id='95000000-0000-0000-0000-000000000001' order by id$$,
  $$values (true),(false)$$,'Le verrouillage des rôles reste celui choisi par l’admin'
);
select ok((select team_validated_at is null and role_acknowledged_at=now()-interval '1 hour'
   from public.concert_volunteers where id='96000000-0000-0000-0000-000000000001'),'La confirmation personnelle existante est conservée');
select is((select count(*) from public.concert_volunteers where concert_id='95000000-0000-0000-0000-000000000001'
    and status in ('pending','withdrawn','not_selected') and confirmation_status is null),3::bigint,'Les autres candidatures conservent leur état');
select is((select count(*) from public.concert_volunteer_unavailabilities where concert_id='95000000-0000-0000-0000-000000000001'),1::bigint,'L’indisponibilité est conservée');
select is((select count(*) from public.maraude_workflow_events where concert_id='95000000-0000-0000-0000-000000000001'
   and event_type='confirmation_completed' and actor_id='94000000-0000-0000-0000-000000000001'),2::bigint,'Les deux confirmations sont attribuées à l’admin une seule fois');
select is((select count(*) from public.user_notifications where concert_id='95000000-0000-0000-0000-000000000001'
   and notification_type='confirmation_reminder' and resolved_at is null),0::bigint,'Les anciennes relances sont résolues');

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '94000000-0000-0000-0000-000000000002',
  true
);

select lives_ok(
  $$
    select public.set_maraude_status(
      '95000000-0000-0000-0000-000000000001',
      'in_progress'::public.maraude_status,
      null
    )
  $$,
  'Le chef d’équipe démarre une fois l’équipe validée par l’admin'
);

reset role;
set local role authenticated;
select set_config(
  'request.jwt.claim.sub',
  '94000000-0000-0000-0000-000000000001',
  true
);

select results_eq(
  $$
    select count(*)::bigint
    from public.maraude_workflow_events
    where concert_id = '95000000-0000-0000-0000-000000000001'
      and event_type = 'status_changed'
  $$,
  array[1::bigint],
  'La validation admin est journalisée'
);

select * from finish();

rollback;
