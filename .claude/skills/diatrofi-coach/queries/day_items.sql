-- Τα γεύματα μιας μέρας (προεπιλογή: σήμερα), ανά θέση, με θερμίδες/μακρο, συν ΣΥΝΟΛΟ, ΣΤΟΧΟΣ και ΜΕΝΕΙ.
-- Όπως στην εφαρμογή: οι θέσεις που άλλαξε ο Μιχάλης + το πρόγραμμα για τις υπόλοιπες (άρα μέσα είναι και ό,τι σχεδιάζεται για αργότερα).
-- Τικ ✓ («το έφαγα»): σε μέρα που πέρασε, αν έχει έστω ένα τικ, μετράνε μόνο τα τσεκαρισμένα (όπως η εφαρμογή).
-- Σήμερα μετράει όλη η μέρα· τα τσεκαρισμένα μέχρι τώρα βγαίνουν στη γραμμή ΕΦΑΓΕ.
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
days as (select params.d0 d, extract(isodow from params.d0)::int - 1 wd from params),
day_docs as (select substr(key,5)::date d, value v from doc where key like 'day:%'),
gym_on as (
  select substr(key,5)::date d, value->>'title' title,
         case when (value->>'t0') is not null and (value->>'t1') is not null
              then round(((value->>'t1')::numeric - (value->>'t0')::numeric)/60000) end mins
  from doc, params
  where key like 'gym:%' and coalesce((value->>'deleted')::boolean,false) = false
    and case when jsonb_typeof(value->'ex') = 'array' then jsonb_array_length(value->'ex') > 0 else false end
    -- σχέδιο του coach που δεν έγινε, σε μέρα που πέρασε: δεν μετράει (όπως η εφαρμογή)
    and not (coalesce((value->>'pl')::boolean,false) and value->>'t0' is null and substr(key,5)::date < params.today
             and not jsonb_path_exists(value, '$.ex[*].sets[*] ? (@.r != null || @.s != null)'))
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
  select i.d, (i.it->>'slot')::int slot, coalesce(i.it->>'type','food') type, i.it->>'ref' ref,
         coalesce(i.it->'done' = 'true'::jsonb, false) done,
         coalesce(ml.name, fd.name, i.it->>'name', '(διαγραμμένο)') name,
         case i.it->>'type' when 'meal' then 'x' || coalesce(i.it->>'qty','1') || coalesce(' · ' || ad.txt, '')
              when 'custom' then coalesce((i.it->>'grams') || ' γρ.', 'σταθερές τιμές')
              else trim_scale(coalesce(nullif(i.it->>'qty','')::numeric,0))::text || case when fd.u = 'g' then ' γρ.' else ' ' || coalesce(fd.pn,'τεμ.') end end qty,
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
  left join lateral (  -- αλλαγές υλικών μόνο για αυτό το γεύμα: it.adj = {τρόφιμο: ποσότητα ανά 1 μερίδα},
                       -- it.rep = {υλικό της συνταγής: τρόφιμο που μπαίνει στη θέση του} (η ποσότητα του νέου είναι στο adj)
    with aj as (select case when i.it->>'type' = 'meal' and jsonb_typeof(i.it->'adj') = 'object' then i.it->'adj' else '{}'::jsonb end v),
    rp as (  -- έγκυρες αντικαταστάσεις: το παλιό είναι στη συνταγή, το νέο υπάρχει και δεν είναι ήδη μέσα
      select distinct on (r.to_id) r.from_id, r.to_id
      from jsonb_each_text(case when i.it->>'type' = 'meal' and jsonb_typeof(i.it->'rep') = 'object' then i.it->'rep' else '{}'::jsonb end) r(from_id, to_id)
      where exists (select 1 from meal_ing m1 where m1.meal_id = i.it->>'ref' and m1.food_id = r.from_id)
        and not exists (select 1 from meal_ing m2 where m2.meal_id = i.it->>'ref' and m2.food_id = r.to_id)
        and exists (select 1 from foods f1 where f1.id = r.from_id) and exists (select 1 from foods f2 where f2.id = r.to_id)
      order by r.to_id, r.from_id
    ),
    ch as (
      -- υλικά της συνταγής με άλλη ποσότητα· όσα αντικαταστάθηκαν πάνε στο 0 (tq = πόσο μπαίνει από το νέο)
      select mi.food_id fid, mi.base,
             case when rp.to_id is not null then 0 else coalesce(nullif(aj.v->>mi.food_id,'')::numeric,0) end nq,
             rp.to_id rep_to, coalesce(nullif(aj.v->>rp.to_id,'')::numeric,0) tq, false nw
      from meal_ing mi cross join aj left join rp on rp.from_id = mi.food_id
      where mi.meal_id = i.it->>'ref' and ((aj.v->mi.food_id) is not null or rp.to_id is not null)
      union all
      -- τα τρόφιμα που μπήκαν στη θέση τους: από 0 στην ποσότητα του adj
      select rp.to_id, 0, coalesce(nullif(aj.v->>rp.to_id,'')::numeric,0), null, null, true
      from rp cross join aj
    )
    select sum(fa2.k*z.dq) k, sum(fa2.p*z.dq) p, sum(fa2.c*z.dq) c, sum(fa2.fa*z.dq) fa,
           string_agg(case when ch.rep_to is not null then
                             case when ch.tq > 0 then ft.name || ' ' || trim_scale(round(ch.tq*z.iq,1))::text || case when ft.u = 'g' then ' γρ.' else '' end || ' αντί για ' || fa2.name
                                  else 'χωρίς ' || fa2.name end
                           when ch.nw then null  -- γράφεται μαζί με το υλικό που αντικατέστησε
                           when z.nq > 0 then fa2.name || ' ' || trim_scale(round(ch.base*z.iq,1))::text || '→' || trim_scale(round(z.nq*z.iq,1))::text
                           else 'χωρίς ' || fa2.name end, ', ') txt
    from ch
    join foods fa2 on fa2.id = ch.fid
    left join foods ft on ft.id = ch.rep_to
    cross join lateral (select ch.nq, coalesce(nullif(i.it->>'qty','')::numeric,1) iq,
                               (ch.nq - ch.base) * case when fa2.u = 'g' then 0.01 else 1 end dq) z
    where abs(z.nq - ch.base) > 0.000001
  ) ad on true
),
ctx as (select p.d0 < p.today and exists (select 1 from item_n where done) only_done from params p),
item_c as (  -- cm = ό,τι μετράει στα σύνολα (0 για τα χωρίς τικ σε περασμένη μέρα με τικ)
  select i.*, ctx.only_done, case when i.done or not ctx.only_done then i.mul else 0 end cm from item_n i cross join ctx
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
-- ref (στις γραμμές «είδος»): το id της συνταγής/του τροφίμου, για το ταχυδρομείο (remove/done με {slot, ref}).
select line, slot_name, name, qty, kcal, prot, carb, fat, ref from (
  -- κάθε τρόφιμο/συνταγή
  select slot*10 + 1 o, 'είδος' line, sl.slot_name,
         case when i.done then '✓ ' else '' end || i.name || case when i.only_done and not i.done then ' · χωρίς τικ, δεν μετράει' else '' end name, i.qty,
         round(coalesce(k,0)*mul) kcal, round(coalesce(p,0)*mul,1) prot, round(coalesce(c,0)*mul) carb, round(coalesce(fa,0)*mul) fat, i.ref
  from item_c i join slots sl using (slot)
  union all
  -- υποσύνολο ανά θέση (για «χωρίς το βραδινό» αφαίρεσε αυτή τη γραμμή από το ΣΥΝΟΛΟ)
  select slot*10 + 5, 'θέση', sl.slot_name, 'υποσύνολο θέσης', null,
         round(sum(coalesce(k,0)*cm)), round(sum(coalesce(p,0)*cm),1), round(sum(coalesce(c,0)*cm)), round(sum(coalesce(fa,0)*cm)), null
  from item_c i join slots sl using (slot) group by slot, sl.slot_name
  union all
  select 900, 'ΣΥΝΟΛΟ', null,
         case when (select only_done from ctx) then 'μετράνε μόνο τα τσεκαρισμένα (✓)'
              when (select logged from t3) then 'μέρα με αλλαγές + πρόγραμμα στις άλλες θέσεις' else 'όπως το πρόγραμμα (καμία αλλαγή)' end,
         (select case when train then 'μέρα προπόνησης · ' else 'μέρα ξεκούρασης · ' end || train_src from t3),
         round(sum(coalesce(k,0)*cm)), round(sum(coalesce(p,0)*cm),1), round(sum(coalesce(c,0)*cm)), round(sum(coalesce(fa,0)*cm)), null
  from item_c
  union all
  -- ό,τι έχει τσεκάρει μέχρι τώρα (μόνο σήμερα/μέλλον· σε περασμένη μέρα με τικ αυτό είναι ήδη το ΣΥΝΟΛΟ)
  select 905, 'ΕΦΑΓΕ', null, 'τσεκαρισμένα ✓ μέχρι τώρα', count(*)::text || ' είδη',
         round(sum(coalesce(k,0)*mul)), round(sum(coalesce(p,0)*mul),1), round(sum(coalesce(c,0)*mul)), round(sum(coalesce(fa,0)*mul)), null
  from item_c where done and not only_done having count(*) > 0
  union all
  select 910, 'ΣΤΟΧΟΣ', null, null, null, round(tk), round(tp,1), round(tc), round(tf), null from t3
  union all
  select 920, 'ΜΕΝΕΙ', null, null, null,
         round(t3.tk - coalesce(sum(coalesce(k,0)*cm),0)), round(t3.tp - coalesce(sum(coalesce(p,0)*cm),0),1),
         round(t3.tc - coalesce(sum(coalesce(c,0)*cm),0)), round(t3.tf - coalesce(sum(coalesce(fa,0)*cm),0)), null
  from t3 left join item_c on true group by t3.tk, t3.tp, t3.tc, t3.tf
) x
order by o, kcal desc;
