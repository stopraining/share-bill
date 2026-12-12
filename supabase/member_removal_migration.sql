-- Run in Supabase Dashboard → SQL Editor to let ledger owners remove members.
-- Requires the ledger/member and expense/split schema. Settlement checks run
-- automatically when the settlement tables have been installed.
create or replace function public.remove_ledger_member(
  p_ledger_id uuid,
  p_user_id uuid
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
  v_owner_id uuid;
  v_removed_id uuid;
  v_has_active_settlement boolean := false;
  v_has_unsettled_expense boolean := false;
begin
  if v_user_id is null then
    raise exception '請先登入後移除帳本成員。';
  end if;

  select l.owner_id into v_owner_id
  from public.ledgers l
  where l.id = p_ledger_id
  for update;
  if v_owner_id is null then
    raise exception '找不到此帳本。';
  end if;
  if v_owner_id <> v_user_id then
    raise exception '只有帳本擁有者可以移除成員。';
  end if;
  if p_user_id is null or p_user_id = v_owner_id then
    raise exception '不可移除帳本擁有者。';
  end if;
  if not exists (
    select 1 from public.ledger_members lm
    where lm.ledger_id = p_ledger_id and lm.user_id = p_user_id
  ) then
    raise exception '此使用者不是帳本成員，請重新整理後再試。';
  end if;

  if to_regclass('public.settlements') is not null then
    execute
      'select exists (
         select 1 from public.settlements s
         where s.ledger_id = $1 and s.status = ''active''
       )'
      into v_has_active_settlement
      using p_ledger_id;
    if v_has_active_settlement then
      raise exception '此帳本有進行中的結算，請先完成或取消結算再移除成員。';
    end if;
  end if;

  if to_regclass('public.settlement_expenses') is not null then
    execute
      'select exists (
         select 1 from public.expenses e
         where e.ledger_id = $1
           and (e.paid_by = $2 or exists (
             select 1 from public.expense_splits sp
             where sp.expense_id = e.id and sp.user_id = $2
           ))
           and not exists (
             select 1 from public.settlement_expenses se
             where se.expense_id = e.id
           )
       )'
      into v_has_unsettled_expense
      using p_ledger_id, p_user_id;
  else
    select exists (
      select 1 from public.expenses e
      where e.ledger_id = p_ledger_id
        and (e.paid_by = p_user_id or exists (
          select 1 from public.expense_splits sp
          where sp.expense_id = e.id and sp.user_id = p_user_id
        ))
    ) into v_has_unsettled_expense;
  end if;
  if v_has_unsettled_expense then
    raise exception '此成員仍參與尚未結算的費用，請先完成結算再移除。';
  end if;

  delete from public.ledger_members lm
  where lm.ledger_id = p_ledger_id and lm.user_id = p_user_id
  returning lm.user_id into v_removed_id;
  if v_removed_id is null then
    raise exception '移除成員失敗，請重新整理後再試。';
  end if;
  return v_removed_id;
end;
$$;

revoke all on function public.remove_ledger_member(uuid, uuid) from public, anon;
grant execute on function public.remove_ledger_member(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';