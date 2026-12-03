"""Negative and positive inventory tests, no network or browser needed."""
import json
import tempfile
import unittest
from pathlib import Path
from desktop_capture_manifest import *

class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.records = []
        for w in WIDTHS:
            for kind, routes in (("public", ROUTES), ("auth", AUTH_ROUTES), ("member", MEMBER_ROUTES),
                    ("admin", ADMIN_NAV + list(ADMIN_EXTRA) + ["/admin/users/fixture-id", "/admin/r/brokers/fixture-id"])):
                for r in routes:
                    self.records.append([w, kind, r, route_filename(w, kind, r)])
    def test_inventory(self):
        self.assertEqual(len(validate_capture_records(self.records)), 580)
        for bad in (self.records[:-1], self.records + self.records[:1],
                    self.records + [[1440,"public","/extra","1440-extra.png"]]):
            with self.assertRaises(ValueError):
                validate_capture_records(bad)
    def test_files_and_run(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for mode, kinds in (("guest", {"public","auth"}), ("auth", {"member","admin"})):
                (root / f"route-manifest-{mode}.json").write_text(json.dumps({"run":run_identity(),"mode":mode,"records":[r for r in self.records if r[1] in kinds]}))
            for name in validate_capture_records(self.records) | supplemental_names():
                (root / name).write_bytes(b"\x89PNG\r\n\x1a\n")
            routes, extras = validate_artifacts(root)
            self.assertEqual(len(routes), 116)
            self.assertEqual(len(extras), 11)
            (root / "1440-home.png").unlink()
            with self.assertRaises(ValueError):
                validate_artifacts(root)
            (root / "1440-home.png").write_bytes(b"\x89PNG\r\n\x1a\n")
            (root / "1440-duplicate.png").write_bytes(b"\x89PNG\r\n\x1a\n")
            with self.assertRaises(ValueError):
                validate_artifacts(root)
            (root / "1440-duplicate.png").unlink()
            (root / "1440-home.png").write_bytes(b"bad")
            with self.assertRaises(ValueError):
                validate_artifacts(root)
            (root / "1440-home.png").write_bytes(b"\x89PNG\r\n\x1a\n")
            path=root / "route-manifest-guest.json"
            stale=json.loads(path.read_text());stale["run"]=["old","1"];path.write_text(json.dumps(stale))
            with self.assertRaises(ValueError):
                validate_artifacts(root)

if __name__ == "__main__":
    unittest.main()
