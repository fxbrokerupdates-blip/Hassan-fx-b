begin;
-- Manual claims must not bypass collection permission. Disabled sources may be
-- manually tested only after permission is recorded; scheduled runs still need enabled.
create or replace function public.claim_due_sources(p_limit int default 10, p_lock_seconds int default 120, p_source uuid default null)
returns setof public.news_sources language plpgsql security definer set search_path = public as $$
begin
  return query
  update public.news_sources s set locked_until = now() + make_interval(secs => p_lock_seconds)
  where s.id in (
    select id from public.news_sources
    where collection_permitted and ((p_source is not null and id = p_source)
       or (p_source is null and enabled and next_run_at <= now()))
      and (locked_until is null or locked_until < now())
    order by priority desc, next_run_at
    limit p_limit for update skip locked)
  returning s.*;
end $$;
revoke execute on function public.claim_due_sources(int,int,uuid) from public,anon,authenticated;
grant execute on function public.claim_due_sources(int,int,uuid) to service_role;

-- Official RSS discovery, not authorization to fetch or republish.
-- FCA legal terms https://www.fca.org.uk/legal section 4.8 require consent for automation.
insert into public.news_sources(name,website_url,feed_url,source_type,news_type,category_id,country,refresh_minutes,enabled,trusted,auto_publish,collection_permitted)
select 'FCA warning notices (permission required)','https://www.fca.org.uk/consumers/warning-list-unauthorised-firms','https://www.fca.org.uk/news/warnings/rss.xml','regulator','broker',
  (select id from public.news_categories where slug='scam-alerts' limit 1),'GB',60,false,false,false,false
where not exists(select 1 from public.news_sources where feed_url='https://www.fca.org.uk/news/warnings/rss.xml');
commit;
