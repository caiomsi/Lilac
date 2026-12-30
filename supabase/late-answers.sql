-- The notification trigger on lilac_items, with its own wording for a daily question
-- answered after its day (the page sends data.late = true). Safe to re-run.
create or replace function public.lilac_items_notify()
returns trigger language plpgsql security definer set search_path = public, pg_catalog as $$
declare
  v_to text := case when new.who = 'g' then 'c' else 'g' end;
  v_name text := case when new.who = 'g' then 'Gabi' else 'Caio' end;
  v_pron text := case when new.who = 'g' then 'she' else 'he' end;
  v_what text := 'today''s question';
begin
  if new.kind = 'ping' then
    if exists (select 1 from lilac_items x where x.kind = 'ping' and x.who = new.who and x.id <> new.id
               and x.created_at > now() - interval '1 minute') then return new; end if;
    perform lilac_notify(v_to, '💜 ' || v_name, v_name || ' is thinking of you', 'ping', '');
  elsif new.kind = 'answer' then
    if new.data->>'late' = 'true' and new.data->>'day' ~ '^\d{4}-\d{2}-\d{2}$' then
      v_what := 'the question from ' || to_char(to_date(new.data->>'day', 'YYYY-MM-DD'), 'FMMonth FMDD');
    end if;
    if exists (select 1 from lilac_items x where x.kind = 'answer' and x.who = v_to and x.data->>'day' = new.data->>'day') then
      perform lilac_notify(v_to, 'Daily question', v_name || ' answered ' || v_what || '. Go see what ' || v_pron || ' said.', 'answer', '#today');
    else
      perform lilac_notify(v_to, 'Daily question', v_name || ' answered ' || v_what || '. Answer yours to see what ' || v_pron || ' said.', 'answer', '#today');
    end if;
  elsif new.kind = 'selfie' then
    perform lilac_notify(v_to, 'Selfie wall', v_name || ' added a new selfie 📸', 'selfie', '#selfies');
  elsif new.kind = 'event' then
    perform lilac_notify(v_to, 'Our story', v_name || ' added a moment: ' || coalesce(new.data->>'title', ''), 'story', '#story');
  end if;
  return new;
end $$;
