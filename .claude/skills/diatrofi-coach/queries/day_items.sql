-- Τα γεύματα μιας μέρας (προεπιλογή: σήμερα), ανά θέση, με θερμίδες/μακρο, συν ΣΥΝΟΛΟ, ΣΤΟΧΟΣ και ΜΕΝΕΙ.
-- Όπως στην εφαρμογή: οι θέσεις που άλλαξε ο Μιχάλης + το πρόγραμμα για τις υπόλοιπες (άρα μέσα είναι και ό,τι σχεδιάζεται για αργότερα).
-- Για άλλη μέρα άλλαξε μόνο το d0 (π.χ. date '2026-12-01').
with params as (
  select (now() at time zone 'Europe/Athens')::date as d0,
         (now() at time zone 'Europe/Athens')::date      as today
),
me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
doc as (select k.key, k.value from public.kv k join me using (user_id)),
lib  as (select value from doc where key = 'lib'),
plan as (select value from doc where key = 'plan'),
body as (select value from doc where key = 'body'),
foods as (
  select f->>'id' id, f->>'name' name, coalesce(f->>'u','g') u, nullif(f->>'pn','') pn,
         coalesce(nullif(f->>'kcal','')::numeric,0) k, coalesce(nullif(f->>'p','')::numeric,0) p,
         coalesce(nullif(f->>'c','')::numeric,0) c,    coalesce(nullif(f->>'f','')::numeric,0) fa
  from lib, jsonb_array_elements(lib.value->'foods') f
),
meal_base as (
  select m->>'id' id, m->>'name' name, m,
         greatest(1, coalesce(nullif(m->>'n','')::numeric,1)) sv,
         case when jsonb_typeof(m->'parts') = 'array' then jsonb_array_length(m->'parts') else 0 end np
  from lib, jsonb_array_elements(lib.value->'meals') m
),
meal_parts as (
  select mb.id,
         sum(fd.k*x.mul)/mb.sv k, sum(fd.p*x.mul)/mb.sv p, sum(fd.c*x.mul)/mb.sv c, sum(fd.fa*x.mul)/mb.sv fa
  from meal_base mb
  cross join lateral jsonb_array_elements(case when mb.np > 0 then mb.m->'parts' else '[]'::jsonb end) pt
  join foods fd on fd.id = pt->>'food'
  cross join lateral (select case when fd.u = 'g' then coalesce(nullif(pt->>'qty','')::numeric,0)/100
                                  else coalesce(nullif(pt->>'qty','')::numeric,0) end mul) x
  group by mb.id, mb.sv
),
meals as (
  select mb.id, mb.name,
         case when mb.np > 0 then coalesce(mp.k,0)  else coalesce(nullif(mb.m->>'kcal','')::numeric,0) end k,
         case when mb.np > 0 then coalesce(mp.p,0)  else coalesce(nullif(mb.m->>'p','')::numeric,0)    end p,
         case when mb.np > 0 then coalesce(mp.c,0)  else coalesce(nullif(mb.m->>'c','')::numeric,0)    end c,
         case when mb.np > 0 then coalesce(mp.fa,0) else coalesce(nullif(mb.m->>'f','')::numeric,0)    end fa
  from meal_base mb left join meal_parts mp on mp.id = mb.id
),
days as (select params.d0 d, extract(isodow from params.d0)::int - 1 wd from params),
day_docs as (select substr(key,5)::date d, value v from doc where key like 'day:%'),
gym_on as (
  select substr(key,5)::date d, value->>'title' title,
         case when (value->>'t0') is not null and (value->>'t1') is not null
              then round(((value->>'t1')::numeric - (value->>'t0')::numeric)/60000) end mins
  from doc
  where key like 'gym:%' and coalesce((value->>'deleted')::boolean,false) = false
    and case when jsonb_typeof(value->'ex') = 'array' then jsonb_array_length(value->'ex') > 0 else false end
),
day_src as (
  select dy.d, dy.wd, dd.v,
         coalesce((dd.v->>'edited')::boolean,false) and jsonb_typeof(dd.v->'items') = 'array' logged,
         jsonb_typeof(dd.v->'own') = 'array' has_own
  from days dy left join day_docs dd on dd.d = dy.d
),
items as (
  -- μέρες με αλλαγές: τα δικά τους items (για σήμερα/μέλλον μόνο οι θέσεις στο own)
  select s.d, it
  from day_src s, params
  cross join lateral jsonb_array_elements(case when s.logged then s.v->'items' else '[]'::jsonb end) it
  where s.d < params.today or not coalesce(s.has_own,false)
     or (it->>'slot') in (select jsonb_array_elements_text(s.v->'own'))
  union all
  -- μέρες χωρίς αλλαγές = το πρόγραμμα της ημέρας· σήμερα/μέλλον: οι θέσεις εκτός own από το πρόγραμμα
  select s.d, it
  from day_src s, params, plan
  cross join lateral jsonb_array_elements(coalesce(plan.value->'days'->s.wd, '[]'::jsonb)) it
  where not s.logged
     or (s.d >= params.today and coalesce(s.has_own,false)
         and (it->>'slot') not in (select jsonb_array_elements_text(s.v->'own')))
),
item_n as (
  select i.d, (i.it->>'slot')::int slot, coalesce(i.it->>'type','food') type,
         coalesce(ml.name, fd.name, i.it->>'name', '(διαγραμμένο)') name,
         case i.it->>'type' when 'meal' then 'x' || coalesce(i.it->>'qty','1')
              when 'custom' then coalesce((i.it->>'grams') || ' γρ.', 'σταθερές τιμές')
              else trim_scale(coalesce(nullif(i.it->>'qty','')::numeric,0))::text || case when fd.u = 'g' then ' γρ.' else ' ' || coalesce(fd.pn,'τεμ.') end end qty,
         case i.it->>'type'
           when 'meal'   then coalesce(nullif(i.it->>'qty','')::numeric,1)
           when 'custom' then coalesce(nullif(nullif(i.it->>'qty','')::numeric,0),1)
           else case when fd.u = 'g' then coalesce(nullif(i.it->>'qty','')::numeric,0)/100
                     else coalesce(nullif(i.it->>'qty','')::numeric,0) end
         end mul,
         case i.it->>'type' when 'meal' then ml.k  when 'custom' then coalesce(nullif(i.it->>'kcal','')::numeric,0) else fd.k  end k,
         case i.it->>'type' when 'meal' then ml.p  when 'custom' then coalesce(nullif(i.it->>'p','')::numeric,0)    else fd.p  end p,
         case i.it->>'type' when 'meal' then ml.c  when 'custom' then coalesce(nullif(i.it->>'c','')::numeric,0)    else fd.c  end c,
         case i.it->>'type' when 'meal' then ml.fa when 'custom' then coalesce(nullif(i.it->>'f','')::numeric,0)    else fd.fa end fa
  from items i
  left join meals ml on i.it->>'type' = 'meal' and ml.id = i.it->>'ref'
  left join foods fd on coalesce(i.it->>'type','') not in ('meal','custom') and fd.id = i.it->>'ref'
),
tgt as (
  select s.logged, g.title gym_title,
         case when jsonb_typeof(s.v->'train') = 'boolean' then 'διακόπτης της μέρας'
              when g.d is not null then 'έγινε προπόνηση: ' || coalesce(nullif(g.title,''),'χωρίς τίτλο')
              else 'συνήθης μέρα (Το σώμα μου)' end train_src,
         coalesce(case when jsonb_typeof(s.v->'train') = 'boolean' then (s.v->>'train')::boolean end,
                  case when g.d is not null then true end,
                  coalesce((body.value->'train'->'days'->>s.wd)::boolean,false)) train,
         coalesce(nullif(body.value->'manual'->>'kcal','')::numeric,0) mk,
         coalesce(nullif(body.value->'manual'->>'p','')::numeric,0)    mp,
         coalesce(nullif(body.value->'manual'->>'c','')::numeric,0)    mc,
         coalesce(nullif(body.value->'train'->>'extra','')::numeric,0) extra
  from day_src s cross join body left join gym_on g on g.d = s.d
),
t2 as (select logged, train, train_src, mk + case when train then extra else 0 end tk, mp tp, mc + case when train then extra/4 else 0 end tc from tgt),
t3 as (select *, greatest(0,(tk-4*tp-4*tc)/9) tf from t2),
slots as (select * from (values (0,'Πρωινό'),(1,'Σνακ πρωί'),(2,'Μεσημεριανό'),(3,'Απογευματινό'),(4,'Σνακ απόγευμα'),(5,'Βραδινό')) v(slot, slot_name))
select line, slot_name, name, qty, kcal, prot, carb, fat from (
  -- κάθε τρόφιμο/συνταγή
  select slot*10 + 1 o, 'είδος' line, sl.slot_name, i.name, i.qty,
         round(coalesce(k,0)*mul) kcal, round(coalesce(p,0)*mul,1) prot, round(coalesce(c,0)*mul) carb, round(coalesce(fa,0)*mul) fat
  from item_n i join slots sl using (slot)
  union all
  -- υποσύνολο ανά θέση (για «χωρίς το βραδινό» αφαίρεσε αυτή τη γραμμή από το ΣΥΝΟΛΟ)
  select slot*10 + 5, 'θέση', sl.slot_name, 'υποσύνολο θέσης', null,
         round(sum(coalesce(k,0)*mul)), round(sum(coalesce(p,0)*mul),1), round(sum(coalesce(c,0)*mul)), round(sum(coalesce(fa,0)*mul))
  from item_n i join slots sl using (slot) group by slot, sl.slot_name
  union all
  select 900, 'ΣΥΝΟΛΟ', null,
         case when (select logged from t3) then 'μέρα με αλλαγές + πρόγραμμα στις άλλες θέσεις' else 'όπως το πρόγραμμα (καμία αλλαγή)' end,
         (select case when train then 'μέρα προπόνησης · ' else 'μέρα ξεκούρασης · ' end || train_src from t3),
         round(sum(coalesce(k,0)*mul)), round(sum(coalesce(p,0)*mul),1), round(sum(coalesce(c,0)*mul)), round(sum(coalesce(fa,0)*mul))
  from item_n
  union all
  select 910, 'ΣΤΟΧΟΣ', null, null, null, round(tk), round(tp,1), round(tc), round(tf) from t3
  union all
  select 920, 'ΜΕΝΕΙ', null, null, null,
         round(t3.tk - coalesce(sum(coalesce(k,0)*mul),0)), round(t3.tp - coalesce(sum(coalesce(p,0)*mul),0),1),
         round(t3.tc - coalesce(sum(coalesce(c,0)*mul),0)), round(t3.tf - coalesce(sum(coalesce(fa,0)*mul),0))
  from t3 left join item_n on true group by t3.tk, t3.tp, t3.tc, t3.tf
) x
order by o, kcal desc;
