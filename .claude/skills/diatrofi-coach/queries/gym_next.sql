-- Πριν γράψεις σχέδιο προπόνησης (ταχυδρομείο, «gym»): τι υπάρχει ήδη από σήμερα και μετά, και ποια είναι η βάση κάθε τίτλου.
-- kind = 'επόμενη': προπόνηση σήμερα ή αργότερα. status: 'σχέδιο coach' (μπορείς να το αλλάξεις), 'κενή' (δική του, χωρίς σετ:
--        αλλάζει μόνο αν το ζητήσει), 'ξεκίνησε' (ΔΕΝ αλλάζει ποτέ: η εφαρμογή την προσπερνάει).
-- kind = 'βάση': η τελευταία προπόνηση που έγινε για κάθε τίτλο των τελευταίων 8 εβδομάδων· από αυτήν ξεκινάει το σχέδιο
--        όταν δεν δώσεις from. Το name είναι ακριβώς όπως το γράφει: αυτό βάζεις στο ch[].n.
-- sets: κιλά×επαναλήψεις (στα σχέδια μόνο κιλά), ↓ = drop set. ss = σούπερ σετ με την επόμενη άσκηση. nt = σημείωση coach.
-- rg: εύρος επαναλήψεων [από, έως] (το rg της άσκησης, αλλιώς από τη σημείωση, π.χ. «3×6–10»).
-- rs: διάλειμμα της άσκησης σε δευτερόλεπτα (0 = το γενικό του, κενό = δεν έχει γραφτεί· τότε από τη σημείωση ή από παλιότερη φορά).
-- πρόταση (μόνο στη βάση): ό,τι θα έβαζε η ίδια η εφαρμογή στη «+ Νέα» και στο σχέδιο χωρίς w/sets (ίδια λογική με sugOf/nextW
--        στο index.html): όλα τα κανονικά σετ στο πάνω όριο → τα επόμενα κιλά (τα μικρότερα που έχει ήδη σηκώσει σε αυτή την
--        άσκηση πάνω από τα τωρινά, ως +15%, αλλιώς +2,5 · κάτω από 10 κιλά +1) και στόχος το κάτω όριο· αλλιώς ίδια κιλά, +1 επανάληψη.
--        w_next = τα κιλά που θα πάρουν τα σετ με τα κορυφαία κιλά (τα drop ακολουθούν με την ίδια αναλογία).
with params as (select (now() at time zone 'Europe/Athens')::date today),
me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
g as (
  select substr(k.key,5)::date d, k.value v,
         jsonb_path_exists(k.value, '$.ex[*].sets[*] ? (@.r != null || @.s != null)') logged
  from public.kv k join me using (user_id)
  where k.key like 'gym:%' and coalesce((k.value->>'deleted')::boolean,false) = false
    and jsonb_typeof(k.value->'ex') = 'array' and jsonb_array_length(k.value->'ex') > 0
),
-- κάθε άσκηση, με κλειδί όπως το exKey (κεφαλαία/τόνοι/κενά δεν μετράνε) και το εύρος της (rgOf)
gx as (
  select g.d, e.ord, e.x, coalesce(e.x->>'m','w') m,
         regexp_replace(trim(translate(lower(e.x->>'n'), 'άέήίόύώϊϋΐΰς', 'αεηιουωιυιυσ')), '\s+', ' ', 'g') xk,
         exists (select 1 from jsonb_array_elements(case when jsonb_typeof(e.x->'sets') = 'array' then e.x->'sets' else '[]'::jsonb end) s
                 where (case when coalesce(e.x->>'m','w') = 't' then s->>'s' else s->>'r' end) is not null) done,
         coalesce(
           (select array[a, b] from (select (e.x->'rg'->>0) ~ '^\d+$' ok1, (e.x->'rg'->>1) ~ '^\d+$' ok2) t,
                   lateral (select case when ok1 and ok2 then (e.x->'rg'->>0)::int end a, case when ok1 and ok2 then (e.x->'rg'->>1)::int end b) u
            where jsonb_typeof(e.x->'rg') = 'array' and jsonb_array_length(e.x->'rg') = 2 and a >= 1 and b > a and b <= 50),
           (select array[mm[1]::int, mm[2]::int]
            from (select coalesce(regexp_match(e.x->>'nt', '[×x]\s*(\d{1,2})(?!\d)\s*[–—−-]\s*(\d{1,2})(?!\d)(?!\s*(?:[΄''′"″]|λεπτ|δευτ|min|sec))', 'i'),
                                  regexp_match(e.x->>'nt', '(\d{1,2})(?!\d)\s*[–—−-]\s*(\d{1,2})(?!\d)\s*(?:επαν|reps?)', 'i')) mm) t
            where mm is not null and mm[1]::int >= 1 and mm[2]::int > mm[1]::int and mm[2]::int <= 50)) rg
  from g cross join lateral jsonb_array_elements(g.v->'ex') with ordinality e(x, ord)
),
-- η τελευταία φορά που έγινε κάθε άσκηση (prevEx): από αυτήν βγαίνει η πρόταση
pv as (select distinct on (xk) xk, d, x, m, rg from gx where done order by xk, d desc, ord),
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
       e.x->>'nt' nt,
       coalesce(sg.lo || '–' || sg.hi, gx.rg[1] || '–' || gx.rg[2]) rg,
       case when sg.m = 'bw' and sg.rmin is not null then (least(coalesce(sg.hi, 999), greatest(coalesce(sg.lo, 0), sg.rmin + 1))) || ' επαν.'
            when sg.m = 'w' and sg.top is not null then
              trim_scale(sg.w_next)::text || ' × ' ||
              case when sg.up then sg.lo || '–' || sg.hi || ' (+' || trim_scale(sg.w_next - sg.top)::text || ')'
                   else least(coalesce(sg.hi, 999), greatest(coalesce(sg.lo, 0), sg.rtop + 1)) ||
                        coalesce(' · εύρος ' || sg.lo || '–' || sg.hi, '') end end πρόταση,
       case when sg.m = 'w' and sg.top is not null then trim_scale(sg.w_next) end w_next,
       e.x->>'rs' rs
from pick p cross join lateral jsonb_array_elements(p.v->'ex') with ordinality e(x, ord)
left join gx on gx.d = p.d and gx.ord = e.ord
left join lateral (
  select q.*, case when q.up then coalesce(
           (select min((s->>'w')::numeric) from gx h cross join lateral jsonb_array_elements(h.x->'sets') s
            where h.done and h.xk = gx.xk and jsonb_typeof(h.x->'sets') = 'array' and jsonb_typeof(s->'w') = 'number'
              and not coalesce((s->>'dr')::boolean, false)
              and (s->>'w')::numeric > q.top + .01 and (s->>'w')::numeric <= q.top * 1.15 + .01),
           round(q.top + case when q.top < 10 then 1 else 2.5 end, 2)) else q.top end w_next
  from (
    select pv.m, r0.rr[1] lo, r0.rr[2] hi, st.top, st.rmin,
           (select min((s->>'r')::numeric) from jsonb_array_elements(pv.x->'sets') s
            where not coalesce((s->>'dr')::boolean, false) and jsonb_typeof(s->'r') = 'number' and jsonb_typeof(s->'w') = 'number'
              and (s->>'w')::numeric = st.top) rtop,
           r0.rr is not null and st.nps > 0 and st.nps = st.nhi up
    from pv, lateral (select coalesce(gx.rg, pv.rg) rr) r0,
    lateral (select max((s->>'w')::numeric) filter (where jsonb_typeof(s->'r') = 'number' and jsonb_typeof(s->'w') = 'number') top,
                    min((s->>'r')::numeric) filter (where jsonb_typeof(s->'r') = 'number') rmin,
                    count(*) nps,
                    count(*) filter (where jsonb_typeof(s->'r') = 'number' and (s->>'r')::numeric >= r0.rr[2]) nhi
             from jsonb_array_elements(case when jsonb_typeof(pv.x->'sets') = 'array' then pv.x->'sets' else '[]'::jsonb end) s
             where not coalesce((s->>'dr')::boolean, false)) st
    where pv.xk = gx.xk and pv.m = gx.m and gx.m <> 't' and p.kind = 'βάση'
  ) q
) sg on true
order by p.kind desc, p.d, e.ord;
