-- Βιβλιοθήκη: τρόφιμα (ανά 100 γρ. ή ανά τεμάχιο) και συνταγές (ανά μερίδα), για προτάσεις μόνο με ό,τι έχει ο Μιχάλης.
-- id: για το ταχυδρομείο (υλικά συνταγής, ref στο πρόγραμμα ή σε μια μέρα).
with me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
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
meals as (
  select mb.id, mb.name,
         case when mb.np > 0 then coalesce(mp.k,0)  else coalesce(nullif(mb.m->>'kcal','')::numeric,0) end k,
         case when mb.np > 0 then coalesce(mp.p,0)  else coalesce(nullif(mb.m->>'p','')::numeric,0)    end p,
         case when mb.np > 0 then coalesce(mp.c,0)  else coalesce(nullif(mb.m->>'c','')::numeric,0)    end c,
         case when mb.np > 0 then coalesce(mp.fa,0) else coalesce(nullif(mb.m->>'f','')::numeric,0)    end fa
  from meal_base mb left join meal_parts mp on mp.id = mb.id
)
select 'τρόφιμο' kind, f->>'name' name, f->>'cat' category,
       case when coalesce(f->>'u','g') = 'g' then '100 γρ.' else coalesce(nullif(f->>'pn',''),'τεμ.') end per,
       nullif(f->>'sn','') || case when nullif(f->>'sg','') is not null then ' = ' || (f->>'sg') || ' γρ.' else '' end serving,
       round(coalesce(nullif(f->>'kcal','')::numeric,0)) kcal, round(coalesce(nullif(f->>'p','')::numeric,0),1) prot,
       round(coalesce(nullif(f->>'c','')::numeric,0),1) carb, round(coalesce(nullif(f->>'f','')::numeric,0),1) fat,
       round(100*4*coalesce(nullif(f->>'p','')::numeric,0)/nullif(coalesce(nullif(f->>'kcal','')::numeric,0),0)) prot_pct_kcal,
       f->>'id' id
from lib, jsonb_array_elements(lib.value->'foods') f
union all
select 'συνταγή', ml.name,
       (select string_agg((array['Πρωινό','Σνακ πρωί','Μεσημεριανό','Απογευματινό','Σνακ απόγευμα','Βραδινό'])[(s::int)+1], ', ')
          from meal_base mb, jsonb_array_elements_text(case when jsonb_typeof(mb.m->'s') = 'array' then mb.m->'s' else '[]'::jsonb end) s where mb.id = ml.id),
       'μερίδα', null, round(ml.k), round(ml.p,1), round(ml.c,1), round(ml.fa,1), round(100*4*ml.p/nullif(ml.k,0)), ml.id
from meals ml
order by kind, category nulls last, name;
