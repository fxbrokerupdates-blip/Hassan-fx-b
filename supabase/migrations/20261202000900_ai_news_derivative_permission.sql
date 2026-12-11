-- Default off. Collection permission alone does not authorize AI adaptation.
begin;
alter table public.news_sources add column ai_derivatives_permitted boolean not null default false;
comment on column public.news_sources.ai_derivatives_permitted is 'Editorial confirmation that source terms allow AI-assisted derivative drafts; independent of collection rights.';
commit;
