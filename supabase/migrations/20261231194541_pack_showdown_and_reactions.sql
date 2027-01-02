-- The Pack hybrid: weekly protein showdown, member list, and post reactions.

-- Each member's daily protein goal, shared only as a weekly aggregate through pack_weekly_leaderboard.
alter table public.profiles
  add column if not exists protein_goal_g numeric;

alter table public.profiles
  drop constraint if exists profiles_protein_goal_g_range;
alter table public.profiles
  add constraint profiles_protein_goal_g_range
  check (protein_goal_g is null or (protein_goal_g > 0 and protein_goal_g <= 1000));

-- Everyone who shares a pack with the caller, including the caller.
create or replace function public.pack_mate_ids()
returns table (user_id uuid)
language sql
stable
security definer
set search_path = public
as $$
  select distinct them.user_id
  from public.pack_members me
  join public.pack_members them on them.pack_id = me.pack_id
  where me.user_id = auth.uid();
$$;

revoke execute on function public.pack_mate_ids() from public, anon, authenticated;

-- Pack members with display names, for the header avatar row.
create or replace function public.pack_member_list()
returns table (
  user_id uuid,
  display_name text,
  is_you boolean
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;

  return query
  select m.user_id,
         coalesce(nullif(trim(p.display_name), ''), 'Pack member') as display_name,
         m.user_id = auth.uid() as is_you
  from public.pack_mate_ids() m
  left join public.profiles p on p.id = m.user_id
  order by (m.user_id = auth.uid()) desc, 2 asc;
end;
$$;

-- Weekly protein showdown. Percent = protein shared this week / (daily protein goal x days so far this week).
-- Only aggregates leave the function: no meal rows, no goals of people outside the caller's packs.
create or replace function public.pack_weekly_leaderboard(
  week_start timestamptz,
  day_start timestamptz,
  days_elapsed integer
)
returns table (
  user_id uuid,
  display_name text,
  is_you boolean,
  protein_g numeric,
  protein_goal_g numeric,
  protein_pct integer,
  streak_days integer
)
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  days integer := greatest(1, least(coalesce(days_elapsed, 1), 7));
begin
  if auth.uid() is null then
    raise exception 'Not authenticated';
  end if;
  if week_start is null or day_start is null then
    raise exception 'week_start and day_start are required';
  end if;

  return query
  with members as (
    select m.user_id from public.pack_mate_ids() m
  ),
  weekly as (
    select p.user_id, sum(p.protein_g) as protein_g
    from public.pack_meal_posts p
    join members mm on mm.user_id = p.user_id
    where p.logged_at >= week_start
    group by p.user_id
  ),
  post_days as (
    select distinct p.user_id,
           case
             when p.logged_at >= day_start then 0
             else floor(extract(epoch from (day_start - p.logged_at)) / 86400)::integer + 1
           end as days_ago
    from public.pack_meal_posts p
    join members mm on mm.user_id = p.user_id
    where p.logged_at >= day_start - interval '60 days'
      and p.logged_at < day_start + interval '1 day'
  ),
  anchors as (
    select d.user_id, min(d.days_ago) as anchor
    from post_days d
    where d.days_ago in (0, 1)
    group by d.user_id
  ),
  streaks as (
    select s.user_id, count(*)::integer as streak_days
    from (
      select d.user_id, d.days_ago, a.anchor,
             row_number() over (partition by d.user_id order by d.days_ago) - 1 as idx
      from post_days d
      join anchors a on a.user_id = d.user_id
      where d.days_ago >= a.anchor
    ) s
    where s.days_ago - s.anchor = s.idx
    group by s.user_id
  )
  select mm.user_id,
         coalesce(nullif(trim(pr.display_name), ''), 'Pack member') as display_name,
         mm.user_id = auth.uid() as is_you,
         round(coalesce(w.protein_g, 0), 1) as protein_g,
         pr.protein_goal_g,
         case
           when pr.protein_goal_g is null or pr.protein_goal_g <= 0 then null
           else round(coalesce(w.protein_g, 0) / (pr.protein_goal_g * days) * 100)::integer
         end as protein_pct,
         coalesce(st.streak_days, 0) as streak_days
  from members mm
  left join public.profiles pr on pr.id = mm.user_id
  left join weekly w on w.user_id = mm.user_id
  left join streaks st on st.user_id = mm.user_id;
end;
$$;

revoke execute on function public.pack_member_list() from public, anon;
revoke execute on function public.pack_weekly_leaderboard(timestamptz, timestamptz, integer) from public, anon;
grant execute on function public.pack_member_list() to authenticated;
grant execute on function public.pack_weekly_leaderboard(timestamptz, timestamptz, integer) to authenticated;

-- Reactions on pack posts: flex, chud, fire. One row per user, post, and reaction.
create table if not exists public.pack_post_reactions (
  post_id uuid not null references public.pack_meal_posts(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  reaction text not null check (reaction in ('flex', 'chud', 'fire')),
  created_at timestamptz not null default now(),
  primary key (post_id, user_id, reaction)
);

create index if not exists pack_post_reactions_user_id_idx on public.pack_post_reactions(user_id);

alter table public.pack_post_reactions enable row level security;

revoke all on table public.pack_post_reactions from public, anon;
grant select, insert, delete on table public.pack_post_reactions to authenticated;

drop policy if exists "pack members read reactions on pack posts" on public.pack_post_reactions;
create policy "pack members read reactions on pack posts"
  on public.pack_post_reactions for select
  to authenticated
  using (
    exists (
      select 1
      from public.pack_meal_posts post
      join public.pack_members them on them.user_id = post.user_id
      join public.pack_members me on me.pack_id = them.pack_id
      where post.id = pack_post_reactions.post_id
        and me.user_id = (select auth.uid())
    )
  );

drop policy if exists "pack members add own reactions" on public.pack_post_reactions;
create policy "pack members add own reactions"
  on public.pack_post_reactions for insert
  to authenticated
  with check (
    user_id = (select auth.uid())
    and exists (
      select 1
      from public.pack_meal_posts post
      join public.pack_members them on them.user_id = post.user_id
      join public.pack_members me on me.pack_id = them.pack_id
      where post.id = pack_post_reactions.post_id
        and me.user_id = (select auth.uid())
    )
  );

drop policy if exists "pack members remove own reactions" on public.pack_post_reactions;
create policy "pack members remove own reactions"
  on public.pack_post_reactions for delete
  to authenticated
  using (user_id = (select auth.uid()));
