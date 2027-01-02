-- QA-02: lock down SECURITY DEFINER functions.
-- get_friend_challenge keeps anon EXECUTE on purpose: the app looks up an invite link
-- before the person signs in, sending the publishable key as the anon role.

revoke execute on function public.accept_friend_challenge(text) from public, anon;
revoke execute on function public.create_friend_challenge() from public, anon;
revoke execute on function public.ensure_my_pack() from public, anon;
revoke execute on function public.list_my_friend_challenges() from public, anon;
revoke execute on function public.join_pack(text) from public, anon;
revoke execute on function public.get_friend_challenge(text) from public;
-- Keep the auth trigger working even if it checks EXECUTE as supabase_auth_admin.
grant execute on function public.handle_new_user() to supabase_auth_admin;
revoke execute on function public.handle_new_user() from public, anon, authenticated;

grant execute on function public.accept_friend_challenge(text) to authenticated;
grant execute on function public.create_friend_challenge() to authenticated;
grant execute on function public.ensure_my_pack() to authenticated;
grant execute on function public.list_my_friend_challenges() to authenticated;
grant execute on function public.join_pack(text) to authenticated;
grant execute on function public.get_friend_challenge(text) to anon, authenticated;

alter function public.handle_new_user() set search_path = public;
