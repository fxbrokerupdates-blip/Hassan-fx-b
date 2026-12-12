import datetime as dt
import pathlib
import sys
import unittest
from unittest.mock import patch
sys.path.insert(0,str(pathlib.Path(__file__).resolve().parents[1]/"scripts"))
import news_bulk_discovery as n

NOW=dt.datetime(2026,12,12,tzinfo=dt.timezone.utc)
class NewsAcceptance(unittest.TestCase):
    def test_private_and_redirect(self):
        for ip in ["127.0.0.1","10.0.0.1","169.254.169.254","::1","fc00::1","::ffff:127.0.0.1","224.0.0.1"]:
            self.assertFalse(n.public_address(ip))
        for url in ["http://example.com","https://127.0.0.1","https://a@bea.gov","https://bea.gov:444","https://internal.local"]:
            with self.assertRaises(ValueError):n.url_parts(url)
        with patch.object(n.socket,"getaddrinfo",return_value=[(2,1,6,"",("127.0.0.1",443))]),patch.object(n.socket,"create_connection") as connect:
            with self.assertRaises(ValueError):n.PinnedHTTPS("bea.gov").connect()
            connect.assert_not_called()
    def test_robots_longest(self):
        s="User-agent: *\nDisallow: /rss/*\nAllow: /rss/official.xml$\n"
        self.assertFalse(n.robots_rules(s,"https://bea.gov/rss/private.xml"))
        self.assertTrue(n.robots_rules(s,"https://bea.gov/rss/official.xml"))
        self.assertFalse(n.robots_rules(s,"https://bea.gov/rss/official.xml?q=1"))
    def test_feed_dedup_and_time(self):
        body=b"""<rss><channel>
        <item><title>Test official announcement</title><link>https://bea.gov/a?utm_source=x</link><pubDate>Fri, 11 Dec 2026 13:30:00 GMT</pubDate></item>
        <item><title>Repeated announcement</title><link>https://bea.gov/a</link><pubDate>Fri, 11 Dec 2026 13:30:00 GMT</pubDate></item>
        <item><title>Invalid time</title><link>https://bea.gov/b</link><pubDate>unknown</pubDate></item>
        <item><title>Foreign host</title><link>https://example.com/c</link><pubDate>Fri, 11 Dec 2026 13:30:00 GMT</pubDate></item>
        <item><title>Future headline</title><link>https://bea.gov/d</link><pubDate>Fri, 11 Dec 2027 13:30:00 GMT</pubDate></item>
        </channel></rss>"""
        items,dup=n.parse_feed(body,["bea.gov"],NOW)
        self.assertEqual((len(items),dup),(1,1))
        self.assertEqual(items[0]["url"],"https://bea.gov/a")
        with self.assertRaises(ValueError):n.parse_feed(b'<!DOCTYPE rss [<!ENTITY a "x">]><rss/>',["bea.gov"],NOW)
    def test_atom_and_json(self):
        atom=b'<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>Release</title><link href="https://bea.gov/a"/><published>2026-12-11T13:30:00Z</published></entry></feed>'
        self.assertEqual(len(n.parse_feed(atom,["bea.gov"],NOW)[0]),1)
        data=b'{"items":[{"title":"Release","url":"https://bea.gov/b","date_published":"2026-12-11T13:30:00Z"}]}'
        self.assertEqual(len(n.parse_feed(data,["bea.gov"],NOW)[0]),1)
    def test_no_permission_no_network(self):
        with patch.object(n,"fetch") as fetch:
            self.assertEqual(n.discover({"organization":"x","website_url":"https://bea.gov"})["status"],"permission_pending")
            self.assertEqual(n.verify({"organization":"x","url":"https://bea.gov"})["status"],"permission_pending")
            fetch.assert_not_called()
    def test_batch_bound(self):
        with self.assertRaises(ValueError):n.batch([{}]*251,lambda r:r)
    def test_feed_discovery(self):
        p=n.FeedLinks("https://bea.gov/")
        p.feed('<link rel="alternate" type="application/rss+xml" href="/rss.xml"><link rel="alternate" type="application/atom+xml" href="https://evil.com/x">')
        self.assertEqual(p.links,["https://bea.gov/rss.xml"])
if __name__=="__main__":unittest.main(verbosity=2)
