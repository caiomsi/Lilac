-- Tiers: a private page behind its own code. One shared set of checks per month:
-- tier 3 gets one, tier 2 gets two, tier 1 is unlimited. A new month starts empty
-- (Utah time); old months stay in the table but the page never shows them.
--
-- Same model as the album: RLS on, no grants, access only through lilac_tiers(),
-- which checks the page secret AND the code. The code lives in lilac_config under
-- 'tiers_code' and is never committed. Safe to re-run.

create table if not exists public.lilac_tier_checks (
  id         uuid primary key default gen_random_uuid(),
  month      text not null,
  tier       int  not null check (tier in (1, 2, 3)),
  who        text not null check (who in ('g', 'c')),
  created_at timestamptz not null default now()
);
create index if not exists lilac_tier_checks_month_idx on public.lilac_tier_checks (month, tier);
alter table public.lilac_tier_checks enable row level security;
revoke all on public.lilac_tier_checks from public, anon, authenticated;

-- act: 'get', 'add' (needs tier) or 'del' (needs id, this month only).
-- Always answers with the month as it stands, plus an 'error' when something was refused.
create or replace function public.lilac_tiers(
  secret text, code text, who text, act text default 'get', tier int default null, id uuid default null)
returns jsonb language plpgsql security definer set search_path = public, pg_catalog as $$
declare
  v_month text := to_char(now() at time zone 'America/Denver', 'YYYY-MM');
  v_max   int;
  v_err   text;
begin
  if not lilac_ok(secret) then raise exception 'forbidden' using errcode = '42501'; end if;
  if not exists (select 1 from lilac_config c where c.k = 'tiers_code' and c.v = lilac_tiers.code) then
    return jsonb_build_object('error', 'code');
  end if;
  if who is null or who not in ('g', 'c') then raise exception 'bad who'; end if;

  if act = 'add' then
    if tier is null or tier not in (1, 2, 3) then raise exception 'bad tier'; end if;
    v_max := case tier when 3 then 1 when 2 then 2 else 500 end;
    perform pg_advisory_xact_lock(hashtext('lilac_tiers')); -- two phones can't both take the last one
    if (select count(*) from lilac_tier_checks t where t.month = v_month and t.tier = lilac_tiers.tier) >= v_max then
      v_err := 'full';
    else
      insert into lilac_tier_checks (month, tier, who) values (v_month, lilac_tiers.tier, lilac_tiers.who);
    end if;
  elsif act = 'del' then
    delete from lilac_tier_checks t where t.id = lilac_tiers.id and t.month = v_month;
  elsif act is distinct from 'get' then
    raise exception 'bad act';
  end if;

  return jsonb_build_object('month', v_month, 'error', v_err, 'checks', coalesce((
    select jsonb_agg(jsonb_build_object('id', t.id, 'tier', t.tier, 'who', t.who, 'at', t.created_at) order by t.created_at)
    from lilac_tier_checks t where t.month = v_month), '[]'::jsonb));
end $$;

revoke all on function public.lilac_tiers(text, text, text, text, int, uuid) from public;
grant execute on function public.lilac_tiers(text, text, text, text, int, uuid) to anon, authenticated;

notify pgrst, 'reload schema';
