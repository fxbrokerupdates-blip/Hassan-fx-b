-- Indexed official regulator identities; no live status inferred.
begin;
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url,legal_entity)
select b.id,'CySEC',v.licence,'Cyprus','unverified',v.url,v.entity from (values ('fortrade','385/20','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/86639/','Fortrade Cyprus Ltd'),('etoro','109/10','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37683/','Etoro (Europe) Ltd')) v(slug,licence,url,entity) join public.brokers b on b.slug=v.slug where not b.is_sample and not exists(select 1 from broker_regulations r where r.broker_id=b.id and r.license_number=v.licence);
commit;