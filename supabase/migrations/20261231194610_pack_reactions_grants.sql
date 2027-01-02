-- Tighten pack_post_reactions grants: default privileges gave authenticated UPDATE/TRUNCATE.
revoke all on table public.pack_post_reactions from public, anon, authenticated;
grant select, insert, delete on table public.pack_post_reactions to authenticated;
