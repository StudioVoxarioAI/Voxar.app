create or replace function public.ashes_train(p_stat text)
returns jsonb
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  uid uuid := public.ashes_require();
  ch public.ashes_characters;
  val int;
  cost int;
begin
  if p_stat not in ('sila', 'obratnost', 'intelekt', 'vydrz', 'stesti') then
    raise exception 'Neznámá vlastnost.';
  end if;

  select * into ch from public.ashes_characters where user_id = uid for update;
  val := (to_jsonb(ch) ->> p_stat)::int;
  cost := public.ashes_train_cost(val);
  if ch.gold < cost then
    raise exception 'Nemáš dost zlata.';
  end if;

  case p_stat
    when 'sila' then
      update public.ashes_characters set sila = sila + 1, gold = gold - cost where user_id = uid;
    when 'obratnost' then
      update public.ashes_characters set obratnost = obratnost + 1, gold = gold - cost where user_id = uid;
    when 'intelekt' then
      update public.ashes_characters set intelekt = intelekt + 1, gold = gold - cost where user_id = uid;
    when 'vydrz' then
      update public.ashes_characters set vydrz = vydrz + 1, gold = gold - cost where user_id = uid;
    when 'stesti' then
      update public.ashes_characters set stesti = stesti + 1, gold = gold - cost where user_id = uid;
  end case;

  return public.ashes_state();
end;
$function$;