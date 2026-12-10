-- Indexed regulator records, direct live status not independently confirmed.
begin;
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url,legal_entity)
select b.id,'CySEC',v.licence,'Cyprus','unverified',v.url,v.entity from (values ('colmex-pro','123/10','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37695/','Colmex Pro Ltd'),('fxopen','194/13','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37576/','FXOpen EU Ltd'),('fxglobe','205/13','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37672/','FXGLOBE Ltd') ) v(slug,licence,url,entity) join public.brokers b on b.slug=v.slug where not b.is_sample and not exists(select 1 from broker_regulations r where r.broker_id=b.id and r.license_number=v.licence);
commit;
