begin;
do $gate$
declare s text; old_line text:='if p_limit>0 then perform fx_news_evidence.stage_trade_review_reports(3);perform fx_news_evidence.stage_energy_notice_reports(2);end if;';
begin
 s:=pg_get_functiondef('fx_news_evidence.publish_approved(integer)'::regprocedure);
 if strpos(s,old_line)=0 then raise exception 'Publication checkpoint changed';end if;
 execute replace(s,old_line,'if p_limit>0 then perform fx_news_evidence.stage_trade_review_reports(3);perform fx_news_evidence.stage_energy_notice_reports(2);perform fx_news_evidence.stage_bls_macro_reports(2);end if;');
end $gate$;
commit;