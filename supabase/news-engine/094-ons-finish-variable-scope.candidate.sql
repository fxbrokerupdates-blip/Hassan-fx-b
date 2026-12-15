begin;
do $fix$
declare s text;
begin
 s:=pg_get_functiondef('public.news_ons_document_finish(uuid,uuid,uuid,text,text,text)'::regprocedure);
 if strpos(s,'news_ons_document_finish.facts')=0 or strpos(s,'declare j fx_news_evidence.ons_document_jobs%rowtype')=0 then raise exception 'ONS finish checkpoint changed';end if;
 s:=replace(s,'declare j fx_news_evidence.ons_document_jobs%rowtype','<<report_block>> declare j fx_news_evidence.ons_document_jobs%rowtype');
 s:=replace(s,'news_ons_document_finish.facts','report_block.facts');
 execute s;
end $fix$;
commit;