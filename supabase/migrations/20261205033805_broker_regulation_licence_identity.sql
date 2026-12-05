-- Preserve legacy incomplete records; reject duplicate identifiable licences for the same broker.
CREATE UNIQUE INDEX broker_regulations_licence_identity_uidx ON public.broker_regulations
 (broker_id, lower(btrim(regulator)), lower(btrim(jurisdiction)), lower(btrim(license_number)))
 WHERE nullif(btrim(regulator),'') IS NOT NULL AND nullif(btrim(jurisdiction),'') IS NOT NULL AND nullif(btrim(license_number),'') IS NOT NULL;
