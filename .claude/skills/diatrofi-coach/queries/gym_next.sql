-- Πριν γράψεις σχέδιο προπόνησης (ταχυδρομείο, «gym»): τι υπάρχει ήδη από σήμερα και μετά, και ποια είναι η βάση κάθε τίτλου.
-- kind = 'επόμενη': προπόνηση σήμερα ή αργότερα. status: 'σχέδιο coach' (μπορείς να το αλλάξεις), 'κενή' (δική του, χωρίς σετ:
--        αλλάζει μόνο αν το ζητήσει), 'ξεκίνησε' (ΔΕΝ αλλάζει ποτέ: η εφαρμογή την προσπερνάει).
-- kind = 'βάση': η τελευταία προπόνηση που έγινε για κάθε τίτλο των τελευταίων 8 εβδομάδων· από αυτήν ξεκινάει το σχέδιο
--        όταν δεν δώσεις from (ίδια κιλά, κενές επαναλήψεις). Το name είναι ακριβώς όπως το γράφει: αυτό βάζεις στο ch[].n.
-- sets: κιλά×επαναλήψεις (στα σχέδια μόνο κιλά), ↓ = drop set. ss = σούπερ σετ με την επόμενη άσκηση. nt = σημείωση coach.
with params as (select (now() at time zone 'Europe/Athens')::date today),
me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
g as (
  select substr(k.key,5)::date d, k.value v,
         jsonb_path_exists(k.value, '$.ex[*].sets[*] ? (@.r != null || @.s != null)') logged
  from public.kv k join me using (user_id)
  where k.key like 'gym:%' and coalesce((k.value->>'deleted')::boolean,false) = false
    and jsonb_typeof(k.value->'ex') = 'array' and jsonb_array_length(k.value->'ex') > 0
),
pick as (
  select 'επόμενη' kind, g.d, g.v,
         case when g.v->>'t0' is not null or g.logged then 'ξεκίνησε'
              when coalesce((g.v->>'pl')::boolean,false) then 'σχέδιο coach' else 'κενή' end status
  from g, params where g.d >= params.today
  union all
  (select distinct on (lower(trim(g.v->>'title'))) 'βάση', g.d, g.v, 'έγινε'
   from g, params where g.d < params.today and g.d >= params.today - 56 and g.logged
   order by lower(trim(g.v->>'title')), g.d desc)
)
select p.kind, p.d::text date, (array['Δευ','Τρι','Τετ','Πεμ','Παρ','Σαβ','Κυρ'])[extract(isodow from p.d)::int] dow, p.v->>'title' title, p.status, p.v->>'nt' note,
       e.ord, trim(regexp_replace(e.x->>'n','\s+',' ','g')) name, coalesce(e.x->>'m','w') m,
       coalesce((e.x->>'ss')::boolean,false) ss,
       (select string_agg(case when (s->>'dr')::boolean then '↓' else '' end ||
                          case coalesce(e.x->>'m','w')
                            when 't' then coalesce((s->>'s') || '″', '—')
                            when 'bw' then coalesce(s->>'r', '—')
                            else coalesce(trim_scale(nullif(s->>'w','')::numeric)::text, '—') || coalesce('×' || (s->>'r'), '') end,
                          ' · ' order by k)
        from jsonb_array_elements(case when jsonb_typeof(e.x->'sets') = 'array' then e.x->'sets' else '[]'::jsonb end) with ordinality x(s, k)) sets,
       e.x->>'nt' nt
from pick p cross join lateral jsonb_array_elements(p.v->'ex') with ordinality e(x, ord)
order by p.kind desc, p.d, e.ord;
