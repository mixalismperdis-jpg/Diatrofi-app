-- Σώμα & στόχοι: προφίλ, μετρήσεις, ΒΜR/TDEE όπως τα υπολογίζει η εφαρμογή, και οι στόχοι σε σχέση με το βάρος.
with me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
b as (select k.value v from public.kv k join me using (user_id) where k.key = 'body'),
p as (
  select v,
         nullif(v->'profile'->>'weight','')::numeric w, nullif(v->'profile'->>'height','')::numeric h,
         nullif(v->'profile'->>'age','')::numeric a,    coalesce(nullif(v->'profile'->>'activity','')::numeric,1.55) act,
         coalesce(v->'profile'->>'sex','m') <> 'f' male,
         nullif(v->'profile'->>'neck','')::numeric neck, nullif(v->'profile'->>'waist','')::numeric waist,
         nullif(v->'profile'->>'hip','')::numeric hip,
         coalesce(nullif(v->'manual'->>'kcal','')::numeric,0) kcal, coalesce(nullif(v->'manual'->>'p','')::numeric,0) prot,
         coalesce(nullif(v->'manual'->>'c','')::numeric,0) carb, coalesce(nullif(v->'train'->>'extra','')::numeric,0) extra
  from b
),
c as (
  select p.*,
         case when h > 0 and neck > 0 and waist > 0 and male and waist > neck
                then 495/(1.0324 - 0.19077*log(waist-neck) + 0.15456*log(h)) - 450
              when h > 0 and neck > 0 and waist > 0 and not male and hip > 0 and waist + hip > neck
                then 495/(1.29579 - 0.35004*log(waist+hip-neck) + 0.221*log(h)) - 450 end bf_raw,
         10*w + 6.25*h - 5*a + case when male then 5 else -161 end mifflin
  from p
),
d as (
  select c.*, case when bf_raw > 2 and bf_raw < 60 then bf_raw end bf from c
),
e as (
  select d.*, w*(1 - bf/100) lbm, case when bf is not null then 370 + 21.6*w*(1 - bf/100) end katch from d
),
f as (
  select e.*, case when katch is not null then (mifflin + katch)/2 else mifflin end bmr from e
)
select
  w weight_kg, h height_cm, a age, case when male then 'άνδρας' else 'γυναίκα' end sex, act activity,
  round(bf,1) bf_pct, round(lbm,1) lbm_kg, round(w/((h/100)^2),1) bmi, round(waist/h,2) waist_to_height,
  round(mifflin) mifflin, round(katch) katch, round(bmr) bmr, round(bmr*act) tdee_est,
  kcal t_kcal, prot t_prot, carb t_carb, round(greatest(0,(kcal-4*prot-4*carb)/9)) t_fat, extra train_extra_kcal,
  round(100*(kcal/(bmr*act) - 1)) kcal_vs_tdee_pct,
  round(prot/w,2) prot_g_per_kg, round(carb/w,2) carb_g_per_kg, round(greatest(0,(kcal-4*prot-4*carb)/9)/w,2) fat_g_per_kg,
  (select string_agg(x.dn, ', ' order by x.i) from jsonb_array_elements_text(v->'train'->'days') with ordinality t(on_, i)
          join (values (1,'Δευ'),(2,'Τρι'),(3,'Τετ'),(4,'Πεμ'),(5,'Παρ'),(6,'Σαβ'),(7,'Κυρ')) x(i,dn) using (i)
    where t.on_ = 'true') usual_train_days,
  v->>'since' using_app_since,
  v->'history' measurements
from f;
