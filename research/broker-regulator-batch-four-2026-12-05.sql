-- Official register snapshots; retain unverified current status until direct current acceptance.
begin;
insert into public.broker_regulations(broker_id,regulator,license_number,jurisdiction,status,verification_url,legal_entity)
select b.id,'CySEC',v.licence,'Cyprus','unverified',v.url,v.entity from (values ('gbe-brokers','240/14','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/40644/','GBE Brokers Ltd'),('go-markets','322/17','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/42449/','GO Markets Ltd'),('iforex','143/11','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/37660/','ICFD Ltd'),('ingot-brokers','462/25','https://www.cysec.gov.cy/en-GB/entities/investment-firms/cypriot/101696/','Ingot Brokers Europe Ltd') ) v(slug,licence,url,entity) join public.brokers b on b.slug=v.slug where not b.is_sample and not exists(select 1 from broker_regulations r where r.broker_id=b.id and r.license_number=v.licence);
commit;
