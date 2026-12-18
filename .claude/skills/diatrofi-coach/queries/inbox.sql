-- Γράμματα του coach που δεν έχει περάσει ακόμα η εφαρμογή. Περνάνε μόλις ο Μιχάλης ανοίξει την εφαρμογή ή ξαναγυρίσει σε αυτήν.
-- Μέχρι τότε τα άλλα ερωτήματα (days, day_items, library, gym_next) ΔΕΝ τα δείχνουν.
with me as (select user_id from public.kv where key = 'body' order by updated_at desc limit 1)
select k.key, to_char(k.updated_at at time zone 'Europe/Athens', 'DD/MM HH24:MI') written, k.value->>'note' note,
       jsonb_array_length(coalesce(k.value->'foods', '[]')) foods, jsonb_array_length(coalesce(k.value->'meals', '[]')) meals,
       jsonb_array_length(coalesce(k.value->'plan', '[]')) plan_days, jsonb_array_length(coalesce(k.value->'days', '[]')) days,
       jsonb_array_length(coalesce(k.value->'gym', '[]')) gym, jsonb_array_length(coalesce(k.value->'swap', '[]')) swap,
       (select count(*) from jsonb_array_elements(coalesce(k.value->'meals', '[]')) m where m->>'remove' = 'true') meals_removed
from public.kv k join me using (user_id)
where k.key like 'inbox%:%'
order by k.key;
