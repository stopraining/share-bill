-- Run in Supabase Dashboard → SQL Editor to enable cropped profile pictures.
-- Requires public.users and the existing list_ledger_members RPC.
alter table public.users add column if not exists avatar_url text;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'profile-avatars',
  'profile-avatars',
  true,
  5242880,
  array['image/jpeg']::text[]
)
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Users can upload their profile avatar" on storage.objects;
create policy "Users can upload their profile avatar"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists "Users can delete their profile avatar" on storage.objects;
create policy "Users can delete their profile avatar"
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'profile-avatars'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop function if exists public.list_ledger_members(uuid);
create function public.list_ledger_members(p_ledger_id uuid)
returns table (
  user_id uuid,
  display_name text,
  avatar_emoji text,
  avatar_url text,
  email text,
  role text,
  joined_at timestamptz
)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then
    raise exception '請先登入後查看帳本成員。';
  end if;
  if not public.is_ledger_member(p_ledger_id, auth.uid()) then
    raise exception '只有帳本成員可以查看此帳本的成員。';
  end if;

  return query
  select lm.user_id, u.display_name, u.avatar_emoji, u.avatar_url,
    u.email, lm.role, lm.joined_at
  from public.ledger_members lm
  join public.users u on u.id = lm.user_id
  where lm.ledger_id = p_ledger_id
  order by case lm.role when 'owner' then 0 when 'admin' then 1 else 2 end,
    lm.joined_at;
end;
$$;

revoke all on function public.list_ledger_members(uuid) from public, anon;
grant execute on function public.list_ledger_members(uuid) to authenticated;
notify pgrst, 'reload schema';