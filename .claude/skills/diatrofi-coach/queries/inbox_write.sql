-- Γράφει ΕΝΑ γράμμα στο ταχυδρομείο της εφαρμογής (κλειδί inbox:…). Τίποτα άλλο δεν αλλάζει από εδώ.
-- Κλειδί μόνο του: adj/rep σε γεύμα (plan/days → add) → inbox75:…, σβήσιμο συνταγής (meals με remove) → inbox51:…, swap → inbox50:…,
-- αλλιώς inbox:… (inboxNN = το περνάει μόνο η έκδοση vNN
-- και μετά· η παλιότερη το αφήνει για μετά την ενημέρωση).
-- Η εφαρμογή το περνάει μόνη της μόλις ο Μιχάλης την ανοίξει ή ξαναγυρίσει σε αυτήν, του δείχνει «Αναίρεση» και το σβήνει.
-- Άλλαξε ΜΟΝΟ το JSON ανάμεσα στα $inbox$ … $inbox$ (μορφή στο SKILL.md, «Εγγραφή»). Ό,τι λείπει ή είναι άκυρο, η εφαρμογή το αγνοεί.
with me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1),
letter as (select $inbox$
{
  "note": "Σύντομα τι αλλάζει",
  "foods": [],
  "meals": [],
  "plan": [],
  "days": [],
  "gym": [],
  "swap": []
}
$inbox$::jsonb as v)
insert into public.kv (user_id, key, value, updated_at)
select me.user_id,
       case when exists (select 1 from jsonb_array_elements(coalesce(letter.v->'plan', '[]') || coalesce(letter.v->'days', '[]')) op,
                           jsonb_array_elements(case when jsonb_typeof(op->'add') = 'array' then op->'add' else '[]'::jsonb end) a
                         where a ? 'adj' or a ? 'rep') then 'inbox75:'
            when exists (select 1 from jsonb_array_elements(coalesce(letter.v->'meals', '[]')) m where m->>'remove' = 'true') then 'inbox51:'
            when jsonb_array_length(coalesce(letter.v->'swap', '[]')) > 0 then 'inbox50:' else 'inbox:' end || to_char(clock_timestamp() at time zone 'Europe/Athens', 'YYYYMMDD-HH24MISS') || '-' || substr(md5(random()::text), 1, 6),
       letter.v || jsonb_build_object('_t', floor(extract(epoch from clock_timestamp()) * 1000)::bigint, 'from', 'coach'),
       now()
from me, letter
where jsonb_typeof(letter.v) = 'object'
returning key, value->>'note' note,
          jsonb_array_length(coalesce(value->'foods', '[]')) foods, jsonb_array_length(coalesce(value->'meals', '[]')) meals,
          jsonb_array_length(coalesce(value->'plan', '[]')) plan_days, jsonb_array_length(coalesce(value->'days', '[]')) days,
          jsonb_array_length(coalesce(value->'gym', '[]')) gym, jsonb_array_length(coalesce(value->'swap', '[]')) swap,
          (select count(*) from jsonb_array_elements(coalesce(value->'meals', '[]')) m where m->>'remove' = 'true') meals_removed;
