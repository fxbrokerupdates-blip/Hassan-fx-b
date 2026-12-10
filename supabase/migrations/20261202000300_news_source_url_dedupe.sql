-- Candidate shared database URL identity, no automatic deletion or merge of historic rows.
begin;
create or replace function public.news_source_url_key(p_url text)
returns text language plpgsql immutable strict security invoker set search_path='' as $url_key$
declare parts text[];base text; query text;
begin
  parts:=regexp_match(split_part(btrim(p_url),'#',1),'^(https?)://([^/?#]+)([^?#]*)(?:[?](.*))?$','i');
  if parts is null then return p_url;end if;
  base:=lower(parts[1])||'://'||regexp_replace(lower(parts[2]),'^www[.]','')||regexp_replace(coalesce(parts[3],''),'/$','');
  select string_agg(v,'&' order by ord) into query from unnest(string_to_array(coalesce(parts[4],''),'&')) with ordinality as q(v,ord) where v<>'' and split_part(v,'=',1)!~* '^(utm_|fbclid$|gclid$|mc_)';
  return base||case when query is not null then '?'||query else '' end;
end;
$url_key$;
-- Fail rather than erase existing conflicting historical source rows; review duplicates before production release.
create unique index news_source_excerpt_url_unique on public.news_articles(public.news_source_url_key(original_url)) where content_origin='source_excerpt' and original_url is not null and not is_sample;
commit;
