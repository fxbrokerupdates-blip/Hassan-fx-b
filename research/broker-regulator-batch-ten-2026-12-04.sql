-- Official register identity records. Snapshot ACTIVE FMA evidence preserved in profile; no live register status certification from cached data.
begin;
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url,legal_entity,verified_at)
select b.id,'FMA','FSP403326','New Zealand','unverified','https://www.fma.govt.nz/business/licensed-providers/black-bull-group-limited/','Black Bull Group Limited',null from public.brokers b where b.slug='blackbull' and not b.is_sample and not exists(select 1 from public.broker_regulations r where r.broker_id=b.id and r.license_number='FSP403326');
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url,legal_entity)
select b.id,v.regulator,v.licence,v.jurisdiction,'unverified',v.url,v.entity from (values
('admirals','CySEC','201/13','Cyprus','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37716','Admirals Europe Ltd'),
('amana','DFSA','F003269','Dubai (DIFC), UAE','https://www.dfsa.ae/public-register/firms/amana-financial-services-dubai-limited','Amana Financial Services (Dubai) Limited'),
('avatrade','CMA','262','Kenya','https://licensees.cma.or.ke/licenses/5/?q=262','Ava Trade Kenya Limited'),
('axi','DFSA','F003742','Dubai (DIFC), UAE','https://www.dfsa.ae/public-register/firms/axicorp-financial-services-pty-ltd','AxiCorp Financial Services Pty Ltd')
) v(slug,regulator,licence,jurisdiction,url,entity) join public.brokers b on b.slug=v.slug where not b.is_sample and not exists(select 1 from public.broker_regulations r where r.broker_id=b.id and r.license_number=v.licence);
commit;