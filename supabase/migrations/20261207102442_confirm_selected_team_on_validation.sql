-- Une validation de l'équipe ne constitue pas un accusé de lecture du bénévole.
alter table public.concert_volunteers
  add column team_validated_at timestamptz,
  drop constraint concert_volunteers_confirmation_requires_selection,
  add constraint concert_volunteers_confirmation_requires_selection check (
    (status = 'selected'
      and confirmation_status is not null
      and confirmation_requested_at is not null
      and confirmation_due_at is not null
      and (
        (confirmation_status = 'pending' and team_validated_at is null)
        or (confirmation_status = 'confirmed' and (
          (team_validated_at is null and confirmation_responded_at is not null and role_acknowledged_at is not null)
          or (team_validated_at is not null and confirmation_responded_at is null and role_acknowledged_at is null)
        ))
      )
    ) or (
      status <> 'selected' and confirmation_status is null and confirmation_requested_at is null
      and confirmation_due_at is null and confirmation_responded_at is null
      and role_acknowledged_at is null and team_validated_at is null
    )
  );

create or replace function private.normalize_volunteer_confirmation()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
declare
  changed_at timestamptz := clock_timestamp();
begin
  if new.status = 'selected'::public.concert_volunteer_status then
    if tg_op = 'INSERT'
      or old.status is distinct from
        'selected'::public.concert_volunteer_status
      or new.team_role is distinct from old.team_role
    then
      new.confirmation_status :=
        'pending'::public.volunteer_confirmation_status;
      new.confirmation_requested_at := changed_at;
      -- Real deadline only starts once the role is locked (see
      -- set_volunteer_role_lock) - a volunteer can't confirm before
      -- then, so a countdown here would just punish a slow admin.
      -- A concrete far-future date rather than 'infinity'::timestamptz:
      -- PostgREST/JSON renders 'infinity' as the string "infinity",
      -- which the Dart client's DateTime.parse can't parse.
      new.confirmation_due_at := changed_at + interval '100 years';
      new.team_validated_at := null;
      new.confirmation_responded_at := null;
      new.role_acknowledged_at := null;
      new.attendance_status :=
        'pending'::public.volunteer_attendance_status;
      new.attendance_validated_at := null;
      new.attendance_validated_by := null;
    elsif new.confirmation_status =
      'confirmed'::public.volunteer_confirmation_status
      and old.confirmation_status is distinct from
        'confirmed'::public.volunteer_confirmation_status
    then
      if new.team_validated_at is null then
        if new.role_acknowledged_at is null then
          raise exception 'La fiche de mission doit être reconnue'
            using errcode = '22023';
        end if;
        new.confirmation_responded_at := changed_at;
      else
        new.role_acknowledged_at := null;
        new.confirmation_responded_at := null;
      end if;
    end if;
  else
    new.team_validated_at := null;
    new.confirmation_status := null;
    new.confirmation_requested_at := null;
    new.confirmation_due_at := null;
    new.confirmation_responded_at := null;
    new.role_acknowledged_at := null;
    new.attendance_validated_at := null;
    new.attendance_validated_by := null;
  end if;

  new.last_modified_by := (select auth.uid());
  return new;
end;
$$;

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

    if selected_member_count < 3 or selected_leader_count <> 1 then
      raise exception 'Sélectionnez au moins trois bénévoles, dont exactement un chef d’équipe.'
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

    if confirmed_member_count < 3 or confirmed_leader_count <> 1 then
      raise exception
        'Trois bénévoles confirmés sont requis, dont exactement un chef d’équipe, avant de démarrer'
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

create or replace function public.get_concert_volunteer_bundle(
  requested_concert_id uuid
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public, pg_temp
as $$
declare
  caller_id uuid := (select auth.uid());
  account_profile_id uuid;
  account_role public.app_role;
  account_organization_id uuid;
  account_organization_name text;
  account_status public.user_account_status;
  count_application_count bigint;
  count_selected_count bigint;
  count_present_count bigint;
  count_absent_count bigint;
  access_can_view_applications boolean;
  access_can_manage_concert boolean;
  access_can_apply boolean;
  is_admin_flag boolean;
  is_promoter_flag boolean;
  is_volunteer_flag boolean;
  can_view_applications_flag boolean;
  can_apply_flag boolean;
  can_manage_concert_flag boolean;
  applications jsonb := '[]'::jsonb;
  is_unavailable_flag boolean := false;
  unavailable_volunteers jsonb := '[]'::jsonb;
begin
  select profile_id, role, organization_id, organization_name, status
  into
    account_profile_id,
    account_role,
    account_organization_id,
    account_organization_name,
    account_status
  from public.get_current_user_context();

  if not found then
    raise exception 'Compte utilisateur introuvable' using errcode = '22023';
  end if;

  if account_profile_id <> caller_id
    or account_status <> 'active'::public.user_account_status then
    raise exception 'Compte utilisateur inactif' using errcode = '42501';
  end if;

  select
    application_count, selected_count, present_count, absent_count
  into
    count_application_count,
    count_selected_count,
    count_present_count,
    count_absent_count
  from public.get_concert_volunteer_counts(requested_concert_id);

  select can_view_applications, can_manage_concert, can_apply
  into
    access_can_view_applications,
    access_can_manage_concert,
    access_can_apply
  from public.get_concert_access(requested_concert_id);

  is_admin_flag := account_role = 'admin'::public.app_role;
  is_promoter_flag := account_role = 'promoter'::public.app_role;
  is_volunteer_flag := account_role = 'volunteer'::public.app_role;
  can_view_applications_flag :=
    is_admin_flag
    or (is_promoter_flag and coalesce(access_can_view_applications, false));
  can_apply_flag := is_volunteer_flag and coalesce(access_can_apply, false);
  can_manage_concert_flag :=
    is_admin_flag
    or (is_promoter_flag and coalesce(access_can_manage_concert, false));

  if can_view_applications_flag or can_apply_flag then
    if is_promoter_flag then
      select coalesce(jsonb_agg(to_jsonb(candidate)), '[]'::jsonb)
      into applications
      from public.get_promoter_concert_applications(
        requested_concert_id
      ) candidate;
    else
      select coalesce(
        jsonb_agg(
          to_jsonb(candidate) || jsonb_build_object(
            'confirmation_status', confirmation.confirmation_status,
            'confirmation_requested_at',
              confirmation.confirmation_requested_at,
            'confirmation_due_at', confirmation.confirmation_due_at,
            'confirmation_responded_at',
              confirmation.confirmation_responded_at,
            'role_acknowledged_at', confirmation.role_acknowledged_at,
            'team_validated_at', confirmation.team_validated_at,
            'attendance_validated_at', confirmation.attendance_validated_at,
            'attendance_validated_by', confirmation.attendance_validated_by,
            'last_modified_by', confirmation.last_modified_by
          )
        ),
        '[]'::jsonb
      )
      into applications
      from public.get_concert_volunteer_team_details(
        requested_concert_id
      ) candidate
      join public.concert_volunteers confirmation
        on confirmation.id = candidate.id;
    end if;
  end if;

  if can_apply_flag then
    select exists (
      select 1
      from public.concert_volunteer_unavailabilities unavailability
      where unavailability.concert_id = requested_concert_id
        and unavailability.user_id = caller_id
    )
    into is_unavailable_flag;
  end if;

  if can_view_applications_flag then
    select coalesce(
      jsonb_agg(
        jsonb_build_object(
          'user_id', unavailability.user_id,
          'first_name', profile.first_name,
          'last_name', profile.last_name,
          'avatar_url', profile.avatar_url,
          'created_at', unavailability.created_at
        )
        order by profile.first_name, profile.last_name
      ),
      '[]'::jsonb
    )
    into unavailable_volunteers
    from public.concert_volunteer_unavailabilities unavailability
    join public.profiles profile on profile.id = unavailability.user_id
    where unavailability.concert_id = requested_concert_id;
  end if;

  return jsonb_build_object(
    'current_user_id', caller_id,
    'role', account_role,
    'is_admin', is_admin_flag,
    'is_promoter', is_promoter_flag,
    'can_view_applications', can_view_applications_flag,
    'can_manage_concert', can_manage_concert_flag,
    'can_apply', can_apply_flag,
    'counts', jsonb_build_object(
      'application_count', coalesce(count_application_count, 0),
      'selected_count', coalesce(count_selected_count, 0),
      'present_count', coalesce(count_present_count, 0),
      'absent_count', coalesce(count_absent_count, 0)
    ),
    'applications', applications,
    'is_unavailable', is_unavailable_flag,
    'unavailable_volunteers', unavailable_volunteers
  );
end;
$$;

drop function public.get_maraude_overview(integer);

create function public.get_maraude_overview(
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
      and count(application.id) filter (where application.status = 'selected') >= 3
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

revoke all on function public.get_maraude_overview(integer)
  from public, anon;
grant execute on function public.get_maraude_overview(integer)
  to authenticated;
