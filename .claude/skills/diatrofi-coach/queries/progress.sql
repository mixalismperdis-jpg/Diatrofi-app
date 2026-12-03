-- Πρόοδος ανά άσκηση σε όλο το ιστορικό: πρώτη/καλύτερη/τελευταία εκτίμηση 1RM (Epley) και οι τελευταίες 5 προπονήσεις.
-- Για ασκήσεις με σωματικό βάρος μετράει τις συνολικές επαναλήψεις, για χρόνο τα δευτερόλεπτα.
-- sessions_since_best = προπονήσεις μετά την ΠΡΩΤΗ φορά που έπιασε το καλύτερο σκορ (ισοβαθμία δε μετράει ως πρόοδος).
with me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
g as (
  select substr(k.key,5)::date d, k.value v
  from public.kv k join me using (user_id)
  where k.key like 'gym:%' and coalesce((k.value->>'deleted')::boolean,false) = false
    and jsonb_typeof(k.value->'ex') = 'array'
),
ex as (
  select g.d, trim(regexp_replace(e.x->>'n','\s+',' ','g')) name, coalesce(e.x->>'m','w') m, e.x
  from g cross join lateral jsonb_array_elements(g.v->'ex') e(x)
),
per as (  -- ένα σκορ ανά άσκηση ανά μέρα
  select ex.d, ex.name, ex.m,
         translate(lower(ex.name), 'άέήίόύώϊϋΐΰς', 'αεηιουωιυιυσ') xkey,
         case ex.m
           when 't'  then max(nullif(s->>'s','')::numeric)
           when 'bw' then sum(case when s->>'r' ~ '^\d+$' then (s->>'r')::numeric end)
           else round(max(nullif(s->>'w','')::numeric * (1 + case when s->>'r' ~ '^\d+$' then (s->>'r')::numeric end / 30)),1)
         end score,
         string_agg(case when (s->>'dr')::boolean then '↓' else '' end ||
                    coalesce(trim_scale(nullif(s->>'w','')::numeric)::text || '×','') || coalesce(s->>'r', (s->>'s') || '″', '—'), ' · ' order by k) sets
  from ex cross join lateral jsonb_array_elements(case when jsonb_typeof(ex.x->'sets') = 'array' then ex.x->'sets' else '[]'::jsonb end) with ordinality x(s, k)
  group by ex.d, ex.name, ex.m
),
ranked as (
  select *, row_number() over (partition by xkey, m order by d desc) rn_desc,
            row_number() over (partition by xkey, m order by d) rn_asc,
            max(score) over (partition by xkey, m) best
  from per where score is not null
)
select min(name) exercise,
       case m when 'w' then 'e1RM κιλά' when 'bw' then 'επαναλήψεις' else 'δευτ.' end unit,
       count(*) sessions, min(d)::text first_date, max(d)::text last_date,
       max(score) filter (where rn_asc = 1) first_score,
       max(best) best_score,
       max(score) filter (where rn_desc = 1) last_score,
       min(d) filter (where score = best)::text best_date,
       count(*) filter (where d > (select min(r2.d) from ranked r2 where r2.xkey = ranked.xkey and r2.m = ranked.m and r2.score = r2.best)) sessions_since_best,
       string_agg(to_char(d,'DD/MM') || ': ' || score::text, '  →  ' order by d) filter (where rn_desc <= 5) last5,
       max(sets) filter (where rn_desc = 1) last_sets
from ranked
group by xkey, m
order by max(d) desc, min(name);
