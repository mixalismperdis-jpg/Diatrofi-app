-- Προπονήσεις: μία γραμμή ανά άσκηση ανά προπόνηση. Προεπιλογή: από τη Δευτέρα της προηγούμενης εβδομάδας μέχρι σήμερα
-- (αρκεί για σετ ανά μυϊκή ομάδα). Για μεγαλύτερο διάστημα προτίμησε το progress.sql· εδώ κάθε εβδομάδα ≈ 25 γραμμές.
-- score = για κιλά: e1RM Epley, κιλά × (1 + επαναλήψεις/30) από το καλύτερο σετ (όπως η «Πρόοδος» της εφαρμογής)·
--         για σωματικό βάρος: συνολικές επαναλήψεις· για χρόνο: τα περισσότερα δευτερόλεπτα. ↓ = drop set.
with params as (
  select date_trunc('week', (now() at time zone 'Europe/Athens')::date)::date - 7 as d0,
         (now() at time zone 'Europe/Athens')::date      as d1
),
me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
g as (
  select substr(k.key,5)::date d, k.value v
  from public.kv k join me using (user_id), params
  where k.key like 'gym:%' and coalesce((k.value->>'deleted')::boolean,false) = false
    and jsonb_typeof(k.value->'ex') = 'array'
    and substr(k.key,5)::date between params.d0 and params.d1
    -- όχι τα σχέδια του coach που δεν ξεκίνησαν (αυτά είναι στο gym_next.sql)
    and not (coalesce((k.value->>'pl')::boolean,false) and k.value->>'t0' is null
             and not jsonb_path_exists(k.value, '$.ex[*].sets[*] ? (@.r != null || @.s != null)'))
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
select d::text date, title, name,
       count(*) filter (where not dr and (r is not null or r_raw = 'max' or sec is not null)) work_sets,
       count(*) filter (where dr and (r is not null or r_raw = 'max')) drop_sets,
       case when bool_or(ss) then 'σούπερ σετ · ' else '' end ||
       string_agg(case when dr then '↓' else '' end ||
                  case m when 't' then coalesce(trim_scale(sec)::text || '″','—')
                         when 'bw' then coalesce(r_raw,'—')
                         else coalesce(trim_scale(w)::text || '×','') || coalesce(r_raw,'—') end,
                  ' · ' order by k) sets,
       case m when 'w' then round(max(w*(1 + r/30)),1) when 'bw' then sum(r) else max(sec) end score
from st
group by d, title, mins, ord, name, m
order by d, ord;
