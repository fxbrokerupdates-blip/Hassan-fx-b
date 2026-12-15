-- Review-only delta following assignment 001-B; fail closed on changed function shapes.
begin;
do $patch$
declare d text; before text; after text;
begin
 d:=pg_get_functiondef('public.get_live_visitors(integer)'::regprocedure);
 before:='select v.presence_key, v.user_id, p.full_name,';
 after:='select v.presence_key, v.user_id, case when v_pii then p.full_name else null end,';
 if strpos(d,before)=0 then raise exception 'Unexpected live visitor definition';end if;
 execute replace(d,before,after);
 d:=pg_get_functiondef('public.get_leaderboard(date,date,text,text,text,text,integer,integer)'::regprocedure);
 before:='r.pr, m.user_id, m.full_name, m.profession, m.country,';
 after:='r.pr, m.user_id, case when public.has_permission(''users.pii'') or public.is_trusted_backend() then m.full_name else null end, m.profession, m.country,';
 if strpos(d,before)=0 then raise exception 'Unexpected leaderboard definition';end if;
 execute replace(d,before,after);
 d:=pg_get_functiondef('public.compute_retention_cohorts(text,integer)'::regprocedure);
 before:='if p_type not in (''week'',''month'') then raise exception ''Invalid cohort type''; end if;';
 after:='if p_type is null or p_type not in (''week'',''month'') or p_count is null or p_count not between 1 and (case when p_type=''week'' then 52 else 24 end) then raise exception ''Invalid cohort range'' using errcode=''22023''; end if;';
 if strpos(d,before)=0 then raise exception 'Unexpected retention definition';end if;
 execute replace(d,before,after);
 -- Require publisher permission to change already-public content even without status change.
 d:=pg_get_functiondef('public.guard_news_publication()'::regprocedure);
 before:='  if (tg_op = ''INSERT'' and new.status in (''published'',''scheduled''))';
 after:='  if tg_op = ''UPDATE'' then
    if old.status in (''published'',''scheduled'') and new is distinct from old and not public.has_permission(''news.publish'') then
      raise exception ''Missing permission news.publish'' using errcode=''42501'';
    end if;
  end if;
  if (tg_op = ''INSERT'' and new.status in (''published'',''scheduled''))';
 if strpos(d,before)=0 then raise exception 'Unexpected publication guard definition';end if;
 execute replace(d,before,after);
end $patch$;
commit;
