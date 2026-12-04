-- Διατροφή ανά μέρα + μέσοι όροι εβδομάδας, με την ίδια λογική με την εφαρμογή.
-- Άλλαξε μόνο το d0/d1 στο params. Προεπιλογή: από τη Δευτέρα 3 εβδομάδες πριν μέχρι ΧΘΕΣ
-- (η σημερινή μέρα και το μέλλον είναι «σχέδιο», όχι ό,τι έφαγε· βάλε d1 = today μόνο αν το θες ρητά).
-- Τικ ✓ («το έφαγα»): σε μέρα που πέρασε με έστω ένα τικ μετράνε μόνο τα τσεκαρισμένα (ticked = true).
with params as (
  select date_trunc('week', (now() at time zone 'Europe/Athens')::date)::date - 21 as d0,
         (now() at time zone 'Europe/Athens')::date - 1  as d1,
         (now() at time zone 'Europe/Athens')::date      as today
),
me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
doc as (select k.key, k.value from public.kv k join me using (user_id)),
lib  as (select value from doc where key = 'lib'),
plan as (select value from doc where key = 'plan'),
body as (select value from doc where key = 'body'),
foods as (
  select f->>'id' id, f->>'name' name, coalesce(f->>'u','g') u,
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
meal_ing as (  -- υλικά ανά 1 μερίδα (parts, αλλιώς ing), για τις αλλαγές υλικών ενός γεύματος (adj)
  select mb.id meal_id, x->>'food' food_id, sum(coalesce(nullif(x->>'qty','')::numeric,0))/mb.sv base
  from meal_base mb
  cross join lateral jsonb_array_elements(case when mb.np > 0 then mb.m->'parts'
                                               when jsonb_typeof(mb.m->'ing') = 'array' then mb.m->'ing'
                                               else '[]'::jsonb end) x
  group by mb.id, mb.sv, x->>'food'
),
meals as (
  select mb.id, mb.name,
         case when mb.np > 0 then coalesce(mp.k,0)  else coalesce(nullif(mb.m->>'kcal','')::numeric,0) end k,
         case when mb.np > 0 then coalesce(mp.p,0)  else coalesce(nullif(mb.m->>'p','')::numeric,0)    end p,
         case when mb.np > 0 then coalesce(mp.c,0)  else coalesce(nullif(mb.m->>'c','')::numeric,0)    end c,
         case when mb.np > 0 then coalesce(mp.fa,0) else coalesce(nullif(mb.m->>'f','')::numeric,0)    end fa
  from meal_base mb left join meal_parts mp on mp.id = mb.id
),
days as (
  select g::date d, extract(isodow from g)::int - 1 wd
  from params, generate_series(params.d0, params.d1, interval '1 day') g
),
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
         jsonb_typeof(dd.v->'own') = 'array' has_own,
         case when coalesce((dd.v->>'edited')::boolean,false) and jsonb_typeof(dd.v->'items') = 'array'
              then exists (select 1 from jsonb_array_elements(dd.v->'items') x where x->'done' = 'true'::jsonb) else false end has_done
  from days dy left join day_docs dd on dd.d = dy.d
),
items as (
  -- μέρες με αλλαγές: τα δικά τους items (για σήμερα/μέλλον μόνο οι θέσεις στο own)
  select s.d, it
  from day_src s, params
  cross join lateral jsonb_array_elements(case when s.logged then s.v->'items' else '[]'::jsonb end) it
  where (s.d < params.today or not coalesce(s.has_own,false)
         or (it->>'slot') in (select jsonb_array_elements_text(s.v->'own')))
    -- περασμένη μέρα με τικ: μόνο τα τσεκαρισμένα
    and (not (s.d < params.today and s.has_done) or it->'done' = 'true'::jsonb)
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
  select i.d,
         case i.it->>'type'
           when 'meal'   then coalesce(nullif(i.it->>'qty','')::numeric,1)
           when 'custom' then coalesce(nullif(nullif(i.it->>'qty','')::numeric,0),1)
           else case when fd.u = 'g' then coalesce(nullif(i.it->>'qty','')::numeric,0)/100
                     else coalesce(nullif(i.it->>'qty','')::numeric,0) end
         end mul,
         case i.it->>'type' when 'meal' then greatest(0, ml.k + coalesce(ad.k,0))  when 'custom' then coalesce(nullif(i.it->>'kcal','')::numeric,0) else fd.k  end k,
         case i.it->>'type' when 'meal' then greatest(0, ml.p + coalesce(ad.p,0))  when 'custom' then coalesce(nullif(i.it->>'p','')::numeric,0)    else fd.p  end p,
         case i.it->>'type' when 'meal' then greatest(0, ml.c + coalesce(ad.c,0))  when 'custom' then coalesce(nullif(i.it->>'c','')::numeric,0)    else fd.c  end c,
         case i.it->>'type' when 'meal' then greatest(0, ml.fa + coalesce(ad.fa,0)) when 'custom' then coalesce(nullif(i.it->>'f','')::numeric,0)    else fd.fa end fa
  from items i
  left join meals ml on i.it->>'type' = 'meal' and ml.id = i.it->>'ref'
  left join foods fd on coalesce(i.it->>'type','') not in ('meal','custom') and fd.id = i.it->>'ref'
  left join lateral (  -- αλλαγές υλικών μόνο για αυτό το γεύμα: it.adj = {τρόφιμο: ποσότητα ανά 1 μερίδα}
    select sum(fa2.k*z.dq) k, sum(fa2.p*z.dq) p, sum(fa2.c*z.dq) c, sum(fa2.fa*z.dq) fa,
           string_agg(case when z.nq > 0 then fa2.name || ' ' || trim_scale(round(mi.base*z.iq,1))::text || '→' || trim_scale(round(z.nq*z.iq,1))::text
                           else 'χωρίς ' || fa2.name end, ', ') txt
    from jsonb_each_text(case when i.it->>'type' = 'meal' and jsonb_typeof(i.it->'adj') = 'object' then i.it->'adj' else '{}'::jsonb end) a(fid, q)
    join meal_ing mi on mi.meal_id = i.it->>'ref' and mi.food_id = a.fid
    join foods fa2 on fa2.id = a.fid
    cross join lateral (select coalesce(nullif(a.q,'')::numeric,0) nq, coalesce(nullif(i.it->>'qty','')::numeric,1) iq,
                               (coalesce(nullif(a.q,'')::numeric,0) - mi.base) * case when fa2.u = 'g' then 0.01 else 1 end dq) z
    where abs(z.nq - mi.base) > 0.000001
  ) ad on true
),
tot as (
  select d, sum(coalesce(k,0)*mul) k, sum(coalesce(p,0)*mul) p, sum(coalesce(c,0)*mul) c, sum(coalesce(fa,0)*mul) fa
  from item_n group by d
),
daily as (
  select s.d, s.wd, s.logged, s.d < params.today and s.has_done ticked,
         coalesce(case when jsonb_typeof(s.v->'train') = 'boolean' then (s.v->>'train')::boolean end,
                  case when g.d is not null then true end,
                  coalesce((body.value->'train'->'days'->>s.wd)::boolean,false)) train,
         g.title gym, g.mins gym_min,
         coalesce(t.k,0) k, coalesce(t.p,0) p, coalesce(t.c,0) c, coalesce(t.fa,0) fa,
         coalesce(nullif(body.value->'manual'->>'kcal','')::numeric,0) mk,
         coalesce(nullif(body.value->'manual'->>'p','')::numeric,0)    mp,
         coalesce(nullif(body.value->'manual'->>'c','')::numeric,0)    mc,
         coalesce(nullif(body.value->'train'->>'extra','')::numeric,0) extra
  from day_src s cross join body cross join params
  left join gym_on g on g.d = s.d
  left join tot t on t.d = s.d
),
scored as (
  select *, mk + case when train then extra else 0 end tk, mp tp,
         mc + case when train then extra/4 else 0 end tc
  from daily
),
final as (
  select *, greatest(0, (tk - 4*tp - 4*tc)/9) tf,
         abs(k - tk) <= tk*0.1 and p >= tp*0.95 hit
  from scored
)
select 'day' as row, d::text as date, (array['Δευ','Τρι','Τετ','Πεμ','Παρ','Σαβ','Κυρ'])[wd+1] as dow,
       logged, ticked, train, gym, gym_min,
       round(k) kcal, round(p,1) prot, round(c) carb, round(fa) fat,
       round(tk) t_kcal, round(tp) t_prot, round(tc) t_carb, round(tf) t_fat, hit,
       null::int n_days, null::int n_logged, null::int n_ticked, null::int n_train, null::int n_gym, null::int n_hit
from final
union all
select 'week', min(d)::text || ' έως ' || max(d)::text, null, null, null, null, null, null,
       round(avg(k)), round(avg(p),1), round(avg(c)), round(avg(fa)),
       round(avg(tk)), round(avg(tp)), round(avg(tc)), round(avg(tf)), null,
       count(*)::int, count(*) filter (where logged)::int, count(*) filter (where ticked)::int, count(*) filter (where train)::int,
       count(gym)::int, count(*) filter (where hit)::int
from final group by date_trunc('week', d)
order by row, date;
