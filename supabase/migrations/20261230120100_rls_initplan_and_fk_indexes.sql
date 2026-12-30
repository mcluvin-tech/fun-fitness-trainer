-- QA-07: evaluate auth.uid() once per statement in RLS policies, and index foreign keys.
-- Policy logic is unchanged. Only auth.uid() becomes (select auth.uid()).

alter policy "insert own pack meal posts" on public.pack_meal_posts
  with check ((select auth.uid()) = user_id);

alter policy "read pack mate meal posts" on public.pack_meal_posts
  using (exists (
    select 1
    from pack_members me
    join pack_members them on me.pack_id = them.pack_id
    where me.user_id = (select auth.uid())
      and them.user_id = pack_meal_posts.user_id
  ));

alter policy "insert own pack membership" on public.pack_members
  with check ((select auth.uid()) = user_id);

alter policy "read pack members in shared packs" on public.pack_members
  using (pack_id in (
    select pack_members_1.pack_id
    from pack_members pack_members_1
    where pack_members_1.user_id = (select auth.uid())
  ));

alter policy "pack_members read own packs" on public.packs
  using (exists (
    select 1
    from pack_members m
    where m.pack_id = packs.id
      and m.user_id = (select auth.uid())
  ));

alter policy "Users insert own profile" on public.profiles
  with check ((select auth.uid()) = id);

alter policy "Users read own profile" on public.profiles
  using ((select auth.uid()) = id);

alter policy "Users update own profile" on public.profiles
  using ((select auth.uid()) = id);

alter policy "read profiles of pack mates" on public.profiles
  using (
    id = (select auth.uid())
    or exists (
      select 1
      from pack_members me
      join pack_members them on me.pack_id = them.pack_id
      where me.user_id = (select auth.uid())
        and them.user_id = profiles.id
    )
  );

alter policy "Users manage own phrases" on public.trainer_phrases
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create index if not exists pack_meal_posts_user_id_idx on public.pack_meal_posts (user_id);
create index if not exists packs_created_by_idx on public.packs (created_by);
create index if not exists trainer_phrases_user_id_idx on public.trainer_phrases (user_id);
