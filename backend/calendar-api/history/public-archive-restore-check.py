"""Read-only public archive export; restore only into disposable local PostgreSQL."""
import csv, hashlib, io, json, os, pathlib, re, subprocess, urllib.request
root=pathlib.Path(__file__).resolve().parents[3]
tmp=pathlib.Path(os.environ['RUNNER_TEMP'])/'fx-archive-restore'
tmp.mkdir(exist_ok=True)
base='https://uunqgrxixpbahftmdigc.supabase.co/rest/v1/fx_calendar_official_archive'
key='sb_publishable_u8FSxspJY4yyL0swCOpj0g_uL0xXpNe'
fields='archive_id,provider,currency,series_key,reference_period,release_stage,released_at,observed_at,value_kind,metric,value_text,source_url,observation_origin'.split(',')
rows=[]; last=0
while True:
    req=urllib.request.Request(base+'?select='+','.join(fields)+'&order=archive_id.asc&archive_id=gt.'+str(last)+'&limit=500',headers={'apikey':key,'Accept':'application/json'})
    with urllib.request.urlopen(req,timeout=20) as response: part=json.load(response)
    if not part: break
    assert isinstance(part,list) and len(part)<=500
    for row in part:
        assert set(row)==set(fields) and row['archive_id']>last
        assert row['value_kind'] in ('actual','previous','revised_previous')
        last=row['archive_id']; rows.append(row)
    assert len(rows)<=25000
assert len(rows)>=377
# All database commands explicitly target disposable local service, never production.
env=dict(os.environ,PGHOST='127.0.0.1',PGPORT='5432',PGUSER='postgres',PGPASSWORD='local_archive_test',PGDATABASE='postgres',PGSSLMODE='disable')
def command(args,**kwargs):
    return subprocess.run(args,env=env,check=True,**kwargs)
def sql(db,statement):
    return command(['psql','-X','-v','ON_ERROR_STOP=1','-qAt','-d',db],input=statement,text=True,capture_output=True).stdout.strip()
command(['createdb','archive_seed']); command(['createdb','archive_restored'])
schema=(root/'backend/calendar-api/history/013-isolated-official-archive.sql').read_text()
ddl=schema[schema.index('CREATE TABLE public.fx_calendar_official_archive('):schema.index('\nALTER TABLE public.fx_calendar_official_archive ENABLE ROW LEVEL SECURITY;')]
origin=re.search(r'ALTER TABLE public.fx_calendar_official_archive ADD COLUMN observation_origin[^;]+;',schema).group()
sql('archive_seed',ddl+'\n'+origin)
data=io.StringIO(); writer=csv.DictWriter(data,fieldnames=fields,lineterminator='\n'); writer.writeheader(); writer.writerows(rows)
csvfile=tmp/'archive.csv'; csvfile.write_text(data.getvalue())
command(['psql','-X','-v','ON_ERROR_STOP=1','-d','archive_seed','-c',"\\copy public.fx_calendar_official_archive("+','.join(fields)+") FROM '"+str(csvfile)+"' WITH (FORMAT csv, HEADER true)"],capture_output=True)
sql('archive_seed',"SELECT setval(pg_get_serial_sequence('public.fx_calendar_official_archive','archive_id'),MAX(archive_id)) FROM public.fx_calendar_official_archive;")
dump=tmp/'archive.dump'; command(['pg_dump','-Fc','-d','archive_seed','-f',str(dump)])
command(['pg_restore','--exit-on-error','-d','archive_restored',str(dump)],capture_output=True)
query="SELECT row_to_json(t)::text FROM (SELECT "+','.join(fields)+" FROM public.fx_calendar_official_archive ORDER BY archive_id)t;"
before=sql('archive_seed',query); after=sql('archive_restored',query)
assert before==after and len(after.splitlines())==len(rows)
# Test candidate allowlist on restored copy, preserving all recovered rows.
migration=(root/'backend/calendar-api/history/014-isolated-regional-source-allowlist.candidate.sql').read_text()
sql('archive_restored',migration)
assert sql('archive_restored',query)==before
print('ARCHIVE_RESTORE_PASS '+json.dumps({'rows':len(rows),'sha256':hashlib.sha256(after.encode()).hexdigest(),'candidateMigrationPreservesRows':True,'scope':'official archive table only; no production writes'}))
