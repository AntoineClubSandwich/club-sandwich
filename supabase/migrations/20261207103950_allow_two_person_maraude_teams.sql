create or replace function private.minimum_maraude_team_size()
returns integer
language sql
immutable
parallel safe
set search_path = ''
as $$ select 2 $$;

revoke all on function private.minimum_maraude_team_size()
  from public, anon, authenticated;

create or replace function public.set_maraude_status(
  requested_concert_id uuid,
  requested_status public.maraude_status,
  requested_cancellation_reason text default null
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  changed_at timestamptz := clock_timestamp();
  current_status public.maraude_status;
  concert_artist text;
  concert_date_value date;
  concert_time_value time;
  is_admin boolean :=
    private.is_club_sandwich_admin((select auth.uid()));
  is_confirmed_team_leader boolean;
  selected_member_count integer;
  assigned_role_count integer;
  selected_leader_count integer;
  confirmed_member_count integer;
  confirmed_leader_count integer;
begin
  if requested_status = 'cancelled'::public.maraude_status then
    raise exception
      'Utilisez cancel_maraude pour annuler une maraude'
      using errcode = '22023';
  end if;

  if requested_status <> 'team_ready'::public.maraude_status then
    perform public.expire_volunteer_confirmations();
  end if;

  select
    concert.maraude_status,
    concert.artist,
    concert.concert_date,
    concert.concert_time
  into
    current_status,
    concert_artist,
    concert_date_value,
    concert_time_value
  from public.concerts concert
  where concert.id = requested_concert_id
    and (
      (
        is_admin
        and private.is_organization_member(
          concert.organization_id,
          (select auth.uid())
        )
      )
      or (not is_admin and exists (
        select 1
        from public.concert_volunteers leader
        where leader.concert_id = concert.id
          and leader.user_id = (select auth.uid())
          and leader.status =
            'selected'::public.concert_volunteer_status
          and leader.team_role = 'team_leader'::public.maraude_role
          and leader.confirmation_status =
            'confirmed'::public.volunteer_confirmation_status
      ))
    )
  for update;

  if not found then
    raise exception 'Concert inaccessible' using errcode = '42501';
  end if;

  select exists (
    select 1
    from public.concert_volunteers leader
    where leader.concert_id = requested_concert_id
      and leader.user_id = (select auth.uid())
      and leader.status = 'selected'::public.concert_volunteer_status
      and leader.team_role = 'team_leader'::public.maraude_role
      and leader.confirmation_status =
        'confirmed'::public.volunteer_confirmation_status
  )
  into is_confirmed_team_leader;

  if not is_admin and not (
    is_confirmed_team_leader
    and (
      (
        current_status = 'team_ready'::public.maraude_status
        and requested_status = 'in_progress'::public.maraude_status
      )
      or (
        current_status = 'in_progress'::public.maraude_status
        and requested_status = 'completed'::public.maraude_status
      )
    )
  ) then
    raise exception 'Action réservée au chef d''équipe'
      using errcode = '42501';
  end if;

  if requested_status = 'team_ready'::public.maraude_status then
    if current_status = 'team_ready'::public.maraude_status then
      return;
    end if;
    if current_status <> 'open'::public.maraude_status then
      raise exception 'Seule une maraude planifiée peut être validée'
        using errcode = '22023';
    end if;

    -- Stabilise également les candidatures qui pourraient rejoindre la sélection
    -- pendant la validation. Le verrou sur le concert protège les insertions.
    perform 1 from public.concert_volunteers
    where concert_id = requested_concert_id
    order by id for update;

    select count(*), count(team_role), count(*) filter (where team_role = 'team_leader')
    into selected_member_count, assigned_role_count, selected_leader_count
    from public.concert_volunteers
    where concert_id = requested_concert_id and status = 'selected';

    if selected_member_count < private.minimum_maraude_team_size() or selected_leader_count <> 1 then
      raise exception 'Sélectionnez au moins % bénévoles, dont exactement un chef d’équipe.', private.minimum_maraude_team_size()
        using errcode = '22023';
    end if;
    if assigned_role_count <> selected_member_count then
      raise exception 'Attribuez un rôle à chaque bénévole sélectionné.'
        using errcode = '22023';
    end if;

    update public.concert_volunteers
    set confirmation_status = 'confirmed', team_validated_at = changed_at
    where concert_id = requested_concert_id and status = 'selected' and confirmation_status = 'pending';

    update public.user_notifications n set resolved_at = changed_at
    where n.concert_id = requested_concert_id and n.notification_type = 'confirmation_reminder'
      and n.resolved_at is null and exists (
        select 1 from public.concert_volunteers cv
        where cv.concert_id = n.concert_id and cv.user_id = n.user_id and cv.status = 'selected'
      );
  end if;

  if requested_status = 'in_progress'::public.maraude_status then
    select
      count(*),
      count(*) filter (
        where application.team_role =
          'team_leader'::public.maraude_role
      )
    into confirmed_member_count, confirmed_leader_count
    from public.concert_volunteers application
    where application.concert_id = requested_concert_id
      and application.status =
        'selected'::public.concert_volunteer_status
      and application.confirmation_status =
        'confirmed'::public.volunteer_confirmation_status;

    if current_status not in (
      'open'::public.maraude_status,
      'team_ready'::public.maraude_status
    ) then
      raise exception 'Cette maraude ne peut pas être démarrée'
        using errcode = '22023';
    end if;

    if confirmed_member_count < private.minimum_maraude_team_size() or confirmed_leader_count <> 1 then
      raise exception
        '% bénévoles confirmés sont requis, dont exactement un chef d’équipe, avant de démarrer', private.minimum_maraude_team_size()
        using errcode = '22023';
    end if;
  end if;

  if requested_status = 'completed'::public.maraude_status
    and current_status <> 'in_progress'::public.maraude_status
  then
    raise exception 'La maraude doit être en cours avant sa clôture'
      using errcode = '22023';
  end if;

  if current_status in (
    'completed'::public.maraude_status,
    'cancelled'::public.maraude_status
  ) and requested_status is distinct from current_status
  then
    raise exception 'Une maraude archivée ne peut plus changer d''état'
      using errcode = '22023';
  end if;

  update public.concerts
  set
    maraude_status = requested_status,
    actual_start_at = case
      when requested_status = 'in_progress'::public.maraude_status
        then coalesce(actual_start_at, changed_at)
      else actual_start_at
    end,
    actual_end_at = case
      when requested_status = 'completed'::public.maraude_status
        then greatest(changed_at, coalesce(actual_start_at, changed_at))
      else actual_end_at
    end
  where id = requested_concert_id;

  if requested_status in (
    'team_ready'::public.maraude_status,
    'in_progress'::public.maraude_status,
    'completed'::public.maraude_status
  ) and requested_status is distinct from current_status
  then
    insert into public.maraude_workflow_events (
      concert_id,
      event_type,
      actor_id,
      previous_value,
      new_value
    )
    values (
      requested_concert_id,
      case
        when requested_status = 'team_ready'::public.maraude_status
          then 'status_changed'
        when requested_status = 'in_progress'::public.maraude_status
          then 'maraude_started'
        else 'maraude_completed'
      end,
      (select auth.uid()),
      jsonb_build_object('status', current_status),
      jsonb_build_object('status', requested_status, 'at', changed_at)
    );
  end if;

  -- Cas limite : une maraude tout juste ouverte à moins de 3 jours de son
  -- horaire mérite un signalement immédiat, même si plus rien ne
  -- l'annule automatiquement à J-3 désormais.
  if requested_status = 'open'::public.maraude_status
    and requested_status is distinct from current_status
    and (
      (concert_date_value + concert_time_value) at time zone 'Europe/Paris'
    ) <= changed_at + interval '3 days'
  then
    perform private.notify_active_admins(
      requested_concert_id,
      'urgent_staffing_alert',
      format('Décision urgente — %s', concert_artist),
      format(
        'La maraude %s a été ouverte à moins de 3 jours de son horaire, '
        || 'sans équipe confirmée. Vérifiez la situation rapidement.',
        concert_artist
      )
    );
  end if;
end;
$$;

create or replace function private.require_complete_team_before_start()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  confirmed_member_count integer;
  confirmed_leader_count integer;
begin
  if new.maraude_status in (
    'team_ready'::public.maraude_status,
    'in_progress'::public.maraude_status
  )
    and old.maraude_status is distinct from new.maraude_status
  then
    select
      count(*),
      count(*) filter (
        where application.team_role =
          'team_leader'::public.maraude_role
      )
    into confirmed_member_count, confirmed_leader_count
    from public.concert_volunteers application
    where application.concert_id = new.id
      and application.status =
        'selected'::public.concert_volunteer_status
      and application.confirmation_status =
        'confirmed'::public.volunteer_confirmation_status;

    if confirmed_member_count < private.minimum_maraude_team_size() or confirmed_leader_count <> 1 then
      raise exception
        '% bénévoles confirmés sont requis, dont exactement un chef d’équipe', private.minimum_maraude_team_size()
        using errcode = '22023';
    end if;
  end if;

  return new;
end;
$$;

create or replace function private.downgrade_stale_team_validation()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  current_maraude_status public.maraude_status;
  confirmed_member_count integer;
  confirmed_leader_count integer;
begin
  select concert.maraude_status
  into current_maraude_status
  from public.concerts concert
  where concert.id = new.concert_id;

  if current_maraude_status is distinct from
    'team_ready'::public.maraude_status
  then
    return new;
  end if;

  select
    count(*),
    count(*) filter (
      where application.team_role = 'team_leader'::public.maraude_role
    )
  into confirmed_member_count, confirmed_leader_count
  from public.concert_volunteers application
  where application.concert_id = new.concert_id
    and application.status = 'selected'::public.concert_volunteer_status
    and application.confirmation_status =
      'confirmed'::public.volunteer_confirmation_status;

  if confirmed_member_count < private.minimum_maraude_team_size() or confirmed_leader_count <> 1 then
    update public.concerts
    set maraude_status = 'open'::public.maraude_status
    where id = new.concert_id
      and maraude_status = 'team_ready'::public.maraude_status;

    if found then
      insert into public.maraude_workflow_events (
        concert_id,
        event_type,
        actor_id,
        previous_value,
        new_value
      )
      values (
        new.concert_id,
        'status_changed',
        (select auth.uid()),
        jsonb_build_object('status', 'team_ready'),
        jsonb_build_object(
          'status', 'open',
          'reason', 'team_no_longer_complete'
        )
      );
    end if;
  end if;

  return new;
end;
$$;

create or replace function public.get_maraude_overview(
  requested_limit integer default 100
)
returns table (
  concert_id uuid,
  artist text,
  concert_date date,
  concert_time time,
  maraude_status public.maraude_status,
  venue_name text,
  venue_address text,
  catering_name text,
  catering_closes_at time,
  application_count bigint,
  pending_application_count bigint,
  selected_count bigint,
  pending_confirmation_count bigint,
  confirmed_count bigint,
  confirmed_leader_count bigint,
  pending_credit_validation_count bigint,
  total_weight_kg numeric,
  estimated_meals integer,
  own_status public.concert_volunteer_status,
  own_team_role public.maraude_role,
  own_confirmation_status public.volunteer_confirmation_status,
  is_admin boolean,
  ready_for_team_validation boolean
)
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select
    concert.id,
    concert.artist,
    concert.concert_date,
    concert.concert_time,
    concert.maraude_status,
    venue.name,
    concat_ws(
      ', ',
      nullif(venue.public_address_line1, ''),
      nullif(venue.postal_code, ''),
      nullif(venue.city, '')
    ),
    concert.catering_contact_name,
    concert.catering_closes_at,
    count(application.id) filter (
      where application.status <>
        'withdrawn'::public.concert_volunteer_status
    ),
    count(application.id) filter (
      where application.status =
        'pending'::public.concert_volunteer_status
    ),
    count(application.id) filter (
      where application.status =
        'selected'::public.concert_volunteer_status
    ),
    count(application.id) filter (
      where application.status =
        'selected'::public.concert_volunteer_status
        and application.confirmation_status =
          'pending'::public.volunteer_confirmation_status
    ),
    count(application.id) filter (
      where application.status =
        'selected'::public.concert_volunteer_status
        and application.confirmation_status =
          'confirmed'::public.volunteer_confirmation_status
    ),
    count(application.id) filter (
      where application.status =
        'selected'::public.concert_volunteer_status
        and application.confirmation_status =
          'confirmed'::public.volunteer_confirmation_status
        and application.team_role =
          'team_leader'::public.maraude_role
    ),
    count(application.id) filter (
      where application.status =
        'selected'::public.concert_volunteer_status
        and application.confirmation_status =
          'confirmed'::public.volunteer_confirmation_status
        and application.attendance_validated_at is null
    ),
    report.total_weight_kg,
    report.estimated_meals,
    own_application.status,
    own_application.team_role,
    own_application.confirmation_status,
    private.is_club_sandwich_admin((select auth.uid())),
    concert.maraude_status = 'open'
      and count(application.id) filter (where application.status = 'selected') >= private.minimum_maraude_team_size()
      and count(*) filter (where application.status = 'selected' and application.team_role = 'team_leader') = 1
      and count(*) filter (where application.status = 'selected' and application.team_role is null) = 0
  from public.concerts concert
  join public.venues venue on venue.id = concert.venue_id
  left join public.concert_volunteers application
    on application.concert_id = concert.id
  left join public.concert_volunteers own_application
    on own_application.concert_id = concert.id
    and own_application.user_id = (select auth.uid())
  left join public.maraude_operational_reports report
    on report.concert_id = concert.id
  where private.is_active_user((select auth.uid()))
    and (
      private.is_club_sandwich_admin((select auth.uid()))
      or private.is_promoter_account_member(
        concert.promoter_organization_id,
        (select auth.uid())
      )
      or (
        private.is_volunteer_account((select auth.uid()))
        and (
          concert.maraude_status = 'open'::public.maraude_status
          or own_application.id is not null
        )
      )
    )
  group by
    concert.id,
    venue.id,
    report.concert_id,
    own_application.id
  order by
    concert.concert_date desc,
    concert.concert_time desc nulls last
  limit least(greatest(requested_limit, 1), 200);
$$;

create or replace function public.save_maraude_team(
  requested_concert_id uuid,
  requested_team jsonb
)
returns void
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  requested_count integer;
  distinct_application_count integer;
  assigned_role_count integer;
  matched_count integer;
  leader_count integer;
begin
  if not private.is_club_sandwich_admin((select auth.uid())) then
    raise exception 'Seul un administrateur peut constituer une équipe'
      using errcode = '42501';
  end if;

  perform public.expire_volunteer_confirmations();

  perform 1
  from public.concerts concert
  where concert.id = requested_concert_id
    and private.is_organization_member(
      concert.organization_id,
      (select auth.uid())
    )
  for update;

  if not found then
    raise exception 'Concert inaccessible' using errcode = '42501';
  end if;

  if jsonb_typeof(requested_team) is distinct from 'array' then
    raise exception 'L’équipe doit être transmise sous forme de liste'
      using errcode = '22023';
  end if;

  requested_count := jsonb_array_length(requested_team);

  if requested_count < private.minimum_maraude_team_size() then
    raise exception
      'L’équipe doit comprendre au moins % bénévoles, dont un chef d’équipe.', private.minimum_maraude_team_size()
      using errcode = '22023';
  end if;

  begin
    select
      count(distinct requested.application_id),
      count(requested.team_role),
      count(*) filter (
        where requested.team_role = 'team_leader'::public.maraude_role
      )
    into distinct_application_count, assigned_role_count, leader_count
    from jsonb_to_recordset(requested_team)
      as requested(application_id uuid, team_role public.maraude_role);
  exception
    when invalid_text_representation then
      raise exception 'Un rôle ou un identifiant est invalide'
        using errcode = '22023';
  end;

  if distinct_application_count <> requested_count
    or assigned_role_count <> requested_count
  then
    raise exception 'Chaque bénévole doit apparaître une fois avec un rôle'
      using errcode = '22023';
  end if;

  if leader_count > 1 then
    raise exception 'Un seul chef d''équipe est autorisé'
      using errcode = '23505';
  end if;

  if leader_count = 0 then
    raise exception 'L’équipe doit avoir exactement un chef d’équipe'
      using errcode = '22023';
  end if;

  perform 1
  from public.concert_volunteers application
  where application.concert_id = requested_concert_id
  for update;

  select count(*)
  into matched_count
  from public.concert_volunteers application
  join jsonb_to_recordset(requested_team)
    as requested(application_id uuid, team_role public.maraude_role)
    on requested.application_id = application.id
  where application.concert_id = requested_concert_id
    and application.status <>
      'withdrawn'::public.concert_volunteer_status;

  if matched_count <> requested_count then
    raise exception 'Une candidature est invalide ou désistée'
      using errcode = '22023';
  end if;

  if exists (
    select 1
    from public.concert_volunteers application
    join jsonb_to_recordset(requested_team)
      as requested(application_id uuid, team_role public.maraude_role)
      on requested.application_id = application.id
    where application.concert_id = requested_concert_id
      and not private.volunteer_has_required_documents(application.user_id)
  ) then
    raise exception
      'Un bénévole sélectionné n’a pas tous ses documents validés'
      using errcode = '22023';
  end if;

  update public.concert_volunteers application
  set status = 'not_selected'::public.concert_volunteer_status
  where application.concert_id = requested_concert_id
    and application.status = 'selected'::public.concert_volunteer_status
    and not exists (
      select 1
      from jsonb_to_recordset(requested_team)
        as requested(application_id uuid, team_role public.maraude_role)
      where requested.application_id = application.id
    );

  update public.concert_volunteers application
  set
    status = 'selected'::public.concert_volunteer_status,
    team_role = requested.team_role
  from jsonb_to_recordset(requested_team)
    as requested(application_id uuid, team_role public.maraude_role)
  where application.id = requested.application_id
    and application.concert_id = requested_concert_id;
end;
$$;

create or replace function private.notify_volunteer_application_changes()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
declare
  concert_artist text;
  concert_date_value date;
  venue_name_value text;
  selected_count integer;
  escalate boolean;
begin
  select concert.artist, concert.concert_date, venue.name
  into concert_artist, concert_date_value, venue_name_value
  from public.concerts concert
  left join public.venues venue on venue.id = concert.venue_id
  where concert.id = new.concert_id;

  if tg_op = 'INSERT'
    and new.status = 'pending'::public.concert_volunteer_status
  then
    select count(*)
    into selected_count
    from public.concert_volunteers
    where concert_id = new.concert_id
      and status = 'selected'::public.concert_volunteer_status;

    escalate := coalesce(concert_date_value <= current_date + 3, false)
      or selected_count < private.minimum_maraude_team_size();

    perform private.notify_user(
      new.user_id,
      new.concert_id,
      'application_received',
      'Volontariat enregistré',
      format(
        'Votre volontariat pour la maraude %s a bien été enregistré.',
        concert_artist
      ),
      false
    );

    perform private.notify_active_admins(
      new.concert_id,
      'volunteer_application_submitted',
      format(
        'Nouveau volontariat — %s — %s',
        coalesce(to_char(concert_date_value, 'DD/MM/YYYY'), 'date à confirmer'),
        coalesce(venue_name_value, 'lieu à confirmer')
      ),
      format(
        'Un bénévole s’est positionné sur la maraude %s.',
        concert_artist
      ),
      escalate
    );
  elsif new.status is distinct from old.status then
    if new.status = 'not_selected'::public.concert_volunteer_status then
      perform private.notify_user(
        new.user_id,
        new.concert_id,
        'application_rejected',
        'Volontariat non retenu',
        format(
          'Votre volontariat pour la maraude %s n’a pas été retenu.',
          concert_artist
        )
      );
    elsif new.status = 'withdrawn'::public.concert_volunteer_status
      and old.status = 'selected'::public.concert_volunteer_status
    then
      perform private.notify_active_admins(
        new.concert_id,
        'volunteer_withdrawn',
        'Désistement bénévole',
        format(
          'Un bénévole %s s’est désisté de la maraude %s.',
          case
            when old.team_role is not null
              then 'sélectionné en tant que ' ||
                private.maraude_role_label(old.team_role)
            else 'sélectionné'
          end,
          concert_artist
        )
      );
    end if;
  end if;
  return new;
end;
$$;
