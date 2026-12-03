-- Προπονήσεις: μία γραμμή ανά άσκηση ανά προπόνηση (προεπιλογή: τελευταίες 6 εβδομάδες).
-- e1rm = εκτίμηση 1RM με Epley, κιλά × (1 + επαναλήψεις/30), το καλύτερο σετ της άσκησης (όπως η «Πρόοδος» της εφαρμογής).
with params as (
  select (now() at time zone 'Europe/Athens')::date - 41 as d0,
         (now() at time zone 'Europe/Athens')::date      as d1
),
me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
g as (
  select substr(k.key,5)::date d, k.value v
  from public.kv k join me using (user_id), params
  where k.key like 'gym:%' and coalesce((k.value->>'deleted')::boolean,false) = false
    and jsonb_typeof(k.value->'ex') = 'array'
    and substr(k.key,5)::date between params.d0 and params.d1
),
ex as (
  select g.d, g.v->>'title' title,
         case when g.v ? 't0' and g.v ? 't1' then round(((g.v->>'t1')::numeric - (g.v->>'t0')::numeric)/60000) end mins,
         e.ord, e.x
  from g cross join lateral jsonb_array_elements(g.v->'ex') with ordinality e(x, ord)
),
st as (
  select ex.d, ex.title, ex.mins, ex.ord, trim(regexp_replace(ex.x->>'n','\s+',' ','g')) name,
         coalesce(ex.x->>'m','w') m, coalesce((ex.x->>'ss')::boolean,false) ss,
         s.k, coalesce((s.s->>'dr')::boolean,false) dr,
         nullif(s.s->>'w','')::numeric w,
         s.s->>'r' r_raw,
         case when s.s->>'r' ~ '^\d+(\.\d+)?$' then (s.s->>'r')::numeric end r,
         nullif(s.s->>'s','')::numeric sec
  from ex cross join lateral jsonb_array_elements(case when jsonb_typeof(ex.x->'sets') = 'array' then ex.x->'sets' else '[]'::jsonb end)
       with ordinality s(s, k)
)
select d::text date, (array['Δευ','Τρι','Τετ','Πεμ','Παρ','Σαβ','Κυρ'])[extract(isodow from d)::int] dow,
       title, mins, ord, name,
       case m when 'w' then 'κιλά' when 'bw' then 'σωματικό βάρος' when 't' then 'χρόνος' end mode,
       bool_or(ss) superset,
       count(*) filter (where not dr and (r is not null or r_raw = 'max' or sec is not null)) work_sets,
       count(*) filter (where dr and (r is not null or r_raw = 'max')) drop_sets,
       string_agg(case when dr then '↓' else '' end ||
                  case m when 't' then coalesce(trim_scale(sec)::text || '″','—')
                         when 'bw' then coalesce(r_raw,'—')
                         else coalesce(trim_scale(w)::text || '×','') || coalesce(r_raw,'—') end,
                  ' · ' order by k) sets,
       max(w) filter (where r is not null or r_raw = 'max') top_kg,
       round(max(w*(1 + r/30)),1) e1rm,
       round(sum(w*r)) volume_kg,
       sum(r) reps,
       max(sec) best_sec
from st
group by d, title, mins, ord, name, m
order by d, ord;
