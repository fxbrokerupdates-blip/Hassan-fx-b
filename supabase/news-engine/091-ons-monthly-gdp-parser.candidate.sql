begin;
-- Private, deterministic parser for the main points of a dated ONS monthly GDP bulletin.
-- No network access; only a separately verified, no-redirect fetch may supply the bulletin.
create or replace function fx_news_evidence.parse_ons_monthly_gdp(p_html text,p_month text,p_year integer,p_release_date date)
returns jsonb language plpgsql immutable security invoker set search_path=pg_catalog as $fn$
declare clean text; lead text; m text[]; t text[]; monthly numeric; quarterly numeric; period text; slug text;
begin
 if p_html is null or octet_length(p_html)>2000000 or p_month is null or p_year is null or p_release_date is null or p_month not in ('January','February','March','April','May','June','July','August','September','October','November','December') or p_year not between 2000 and 2100 then return null; end if;
 period:=p_month||' '||p_year::text;slug:=lower(p_month)||p_year::text;
 if strpos(p_html,'https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/'||slug)=0 or p_html !~ '"license"[[:space:]]*:[[:space:]]*"https?://www[.]nationalarchives[.]gov[.]uk/doc/open-government-licence/version/3/"' or p_html !~ '"publisher"[[:space:]]*:[[:space:]]*[{][^}]*"name"[[:space:]]*:[[:space:]]*"Office for National Statistics"' then return null;end if;
 clean:=regexp_replace(regexp_replace(regexp_replace(p_html,'<(script|style)([[:space:]][^>]*)?>.*?</\1>',' ','gis'),'<[^>]+>',' ','g'),'[[:space:]]+',' ','g');
 if strpos(clean,'GDP monthly estimate, UK: '||period)=0 or strpos(clean,'Release date: '||to_char(p_release_date,'FMDD FMMonth YYYY'))=0 then return null; end if;
 lead:=split_part(split_part(clean,'1. Main points',2),'Back to table of contents',1);
 if length(lead) not between 80 and 12000 then return null;end if;
 t:=regexp_match(lead,'Real gross domestic product [(]GDP[)] (grew|fell) by ([0-9]+[.][0-9]+)%,','i');
 if t is null or strpos(lead,'three months to '||period||', compared with the three months to ')=0 then return null;end if;
 quarterly:=t[2]::numeric*case when lower(t[1])='fell' then -1 else 1 end;
 m:=regexp_match(lead,'Monthly GDP (saw no growth|grew by [0-9]+[.][0-9]+%|fell by [0-9]+[.][0-9]+%) in '||period||'[;,.]','i');
 if m is null then return null;end if;
 monthly:=case when lower(m[1])='saw no growth' then 0 else substring(m[1] from '[0-9]+[.][0-9]+')::numeric*case when m[1] ilike 'fell%' then -1 else 1 end end;
 if abs(monthly)>20 or abs(quarterly)>30 then return null;end if;
 return jsonb_build_object('reference_period',period,'monthly_percent',monthly,'three_month_percent',quarterly,'release_date',p_release_date,'bulletin_url','https://www.ons.gov.uk/economy/grossdomesticproductgdp/bulletins/gdpmonthlyestimateuk/'||slug);
end $fn$;
revoke all on function fx_news_evidence.parse_ons_monthly_gdp(text,text,integer,date) from public,anon,authenticated,service_role;
-- No scheduler changes until the no-redirect collector integration passes.
commit;