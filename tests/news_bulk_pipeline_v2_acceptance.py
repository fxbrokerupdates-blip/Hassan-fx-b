import json,pathlib,sys,tempfile,time,unittest
from unittest.mock import patch
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/"scripts"))
import news_bulk_pipeline_v2 as p

class PipelineV2(unittest.TestCase):
 def test_candidate_is_not_permission(self):
  rows=p.rows_from("fdic","institution",{"data":[{"data":{"CERT":123,"NAME":"Example Bank","WEBADDR":"www.example.org"}},{"data":{"CERT":124,"NAME":"Restricted","WEBADDR":"https://localhost/"}}]})
  self.assertEqual(rows[0]["website_url"],"https://www.example.org")
  self.assertIsNone(rows[1]["website_url"])
  self.assertNotIn("collection_approved",rows[0])
  self.assertEqual(p.review_manifest([{"url":"https://example.org/rss"}]),[])
 def test_fixed_directory_bounds(self):
  self.assertIn("limit=250",p.fdic_url(750))
  self.assertIn("query.wikidata.org",p.wikidata_url("Q66344",0))
  with self.assertRaises(ValueError):p.fdic_url(1000)
  with self.assertRaises(ValueError):p.wikidata_url("Q123456789",0)
 def test_staged_resume_no_repeat_request(self):
  payload={"data":[{"data":{"CERT":123,"NAME":"Example Bank","WEBADDR":"www.example.org"}}]}
  with tempfile.TemporaryDirectory() as d:
   with p.db(pathlib.Path(d)/"private.sqlite") as c:
    with patch.object(p.base,"fetch",return_value=(200,{"content-type":"application/json"},json.dumps(payload).encode())) as f:
     a=p.process_directory(c,"fdic","",0,"20261212")
     self.assertEqual(a["retrieved"],1)
     b=p.process_directory(c,"fdic","",0,"20261212")
     self.assertTrue(b["skipped"])
     f.assert_called_once()
    with patch.object(p,"import_db",return_value={"new_domains":1}) as write,patch.object(p.base,"fetch") as fetch:
     self.assertEqual(p.process_directory(c,"fdic","",0,"20261212",True)["state"],"committed")
     write.assert_called_once()
     fetch.assert_not_called()
 def test_retry_after_persists(self):
  with tempfile.TemporaryDirectory() as d:
   with p.db(pathlib.Path(d)/"private.sqlite") as c:
    with patch.object(p.base,"fetch",return_value=(429,{"retry-after":"7200"},b"")) as f:
     self.assertEqual(p.process_directory(c,"fdic","",0,"20261212")["state"],"retry")
     self.assertTrue(p.process_directory(c,"fdic","",0,"20261212")["skipped"])
     self.assertGreaterEqual(c.execute("select retry_at from batches").fetchone()[0]-time.time(),7190)
     f.assert_called_once()
 def test_no_unapproved_requests_and_host_cooldown(self):
  a={"organization":"A","url":"https://example.org/a","rights":"https://example.org/terms","article_hosts":["example.org"],"collection_approved":True,"publication_approved":True,"reviewed_at":"2026-12-12","reviewer":"test"}
  b=dict(a,organization="B",url="https://example.org/b")
  with tempfile.TemporaryDirectory() as d:
   with p.db(pathlib.Path(d)/"private.sqlite") as c:
    with patch.object(p.base,"fetch",return_value=(429,{"retry-after":"7200"},b"")) as f:
     self.assertEqual(p.verify_bulk(c,[{"url":"https://example.org/unapproved"}]),{})
     self.assertEqual(p.verify_bulk(c,[a,b]),{"retry":1})
     self.assertEqual(p.verify_bulk(c,[a,b]),{})
     f.assert_called_once()
 def test_private_checkpoint(self):
  with self.assertRaises(ValueError):p.db(pathlib.Path(__file__).parent/"never-created.sqlite")

if __name__=="__main__":unittest.main(verbosity=2)
