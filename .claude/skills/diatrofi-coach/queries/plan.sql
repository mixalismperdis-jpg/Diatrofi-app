-- Το εβδομαδιαίο πρόγραμμα όπως είναι αποθηκευμένο: ανά μέρα (d: 0 = Δευτέρα … 6 = Κυριακή) και θέση (slot),
-- με ref (id συνταγής/τροφίμου) για το ταχυδρομείο (plan: remove με {slot, ref}). Για θερμίδες ανά μέρα χρησιμοποίησε το day_items.
-- Σε συνταγή, η qty δείχνει και τις αλλαγές υλικών μόνο για αυτό το γεύμα (adj, ανά 1 μερίδα· rep = «αντί για»).
with me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
doc as (select k.key, k.value from public.kv k join me using (user_id)),
lib  as (select value from doc where key = 'lib'),
plan as (select value from doc where key = 'plan'),
names as (
  select 'food' type, f->>'id' id, f->>'name' name, coalesce(f->>'u','g') u, f->>'pn' pn from lib, jsonb_array_elements(lib.value->'foods') f
  union all
  select 'meal', m->>'id', m->>'name', null, null from lib, jsonb_array_elements(lib.value->'meals') m
)
select (dd.ord - 1)::int as d,
       (array['Δευτέρα','Τρίτη','Τετάρτη','Πέμπτη','Παρασκευή','Σάββατο','Κυριακή'])[dd.ord] as day_name,
       (it->>'slot')::int as slot,
       (array['Πρωινό','Σνακ πρωί','Μεσημεριανό','Απογευματινό','Σνακ απόγευμα','Βραδινό'])[(it->>'slot')::int + 1] as slot_name,
       coalesce(it->>'type','food') as type, it->>'ref' as ref, coalesce(n.name, '(διαγραμμένο)') as name,
       case when coalesce(it->>'type','food') = 'meal' then 'x' || coalesce(it->>'qty','1') || coalesce((
              select ' · ' || string_agg(coalesce(fa.name, a.key) || ' ' || a.value || case when coalesce(fa.u,'g') = 'g' then ' γρ.' else '' end
                     || coalesce(' αντί για ' || (select coalesce(fr.name, r.key) from jsonb_each_text(case when jsonb_typeof(it->'rep') = 'object' then it->'rep' else '{}'::jsonb end) r
                                                   left join names fr on fr.type = 'food' and fr.id = r.key where r.value = a.key limit 1), ''), ', ')
              from jsonb_each_text(case when jsonb_typeof(it->'adj') = 'object' then it->'adj' else '{}'::jsonb end) a
              left join names fa on fa.type = 'food' and fa.id = a.key), '')
            else coalesce(it->>'qty','') || case when n.u = 'g' then ' γρ.' else ' ' || coalesce(nullif(n.pn,''),'τεμ.') end end as qty
from plan
cross join lateral jsonb_array_elements(case when jsonb_typeof(plan.value->'days') = 'array' then plan.value->'days' else '[]'::jsonb end) with ordinality dd(row, ord)
cross join lateral jsonb_array_elements(case when jsonb_typeof(dd.row) = 'array' then dd.row else '[]'::jsonb end) it
left join names n on n.type = coalesce(it->>'type','food') and n.id = it->>'ref'
where jsonb_typeof(it) = 'object'
order by d, slot, name;
