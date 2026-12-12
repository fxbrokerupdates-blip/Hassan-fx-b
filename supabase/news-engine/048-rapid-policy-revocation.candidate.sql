begin;
create or replace function fx_news_evidence.hide_disabled_rapid_policy() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if tg_op='DELETE' then
  update public.news_live_headlines h set visible=false where exists(select 1 from fx_news_evidence.edge_sources e where e.source_id=h.source_id and e.endpoint=old.endpoint);
  return old;
 end if;
 if not new.enabled or new.rights_url is distinct from old.rights_url or new.endpoint is distinct from old.endpoint or new.article_pattern is distinct from old.article_pattern or new.title_pattern is distinct from old.title_pattern then
  update public.news_live_headlines h set visible=false where exists(select 1 from fx_news_evidence.edge_sources e where e.source_id=h.source_id and e.endpoint=old.endpoint);
 end if;
 return new;
end; $$;
drop trigger if exists rapid_policy_revocation on fx_news_evidence.rapid_source_policies;
create trigger rapid_policy_revocation after update or delete on fx_news_evidence.rapid_source_policies for each row execute function fx_news_evidence.hide_disabled_rapid_policy();
create or replace function fx_news_evidence.hide_changed_rapid_rights() returns trigger language plpgsql set search_path=pg_catalog as $$
begin
 if new.rights_url is distinct from old.rights_url then update public.news_live_headlines set visible=false where source_id=new.source_id;end if;
 return new;
end; $$;
drop trigger if exists rapid_rights_changed on fx_news_evidence.source_reviews;
create trigger rapid_rights_changed after update of rights_url on fx_news_evidence.source_reviews for each row execute function fx_news_evidence.hide_changed_rapid_rights();
revoke all on function fx_news_evidence.hide_disabled_rapid_policy(),fx_news_evidence.hide_changed_rapid_rights() from public,anon,authenticated;
commit;