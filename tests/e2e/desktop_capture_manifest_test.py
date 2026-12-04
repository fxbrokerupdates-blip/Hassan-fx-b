"""Positive and negative inventory tests without network or browser."""
import json
import struct
import tempfile
import unittest
import zlib
from pathlib import Path
from desktop_capture_manifest import *

def png(w=1,h=1):
    def chunk(kind,data):
        return struct.pack('>I',len(data))+kind+data+struct.pack('>I',zlib.crc32(kind+data))
    return b'\x89PNG\r\n\x1a\n'+chunk(b'IHDR',struct.pack('>IIBBBBB',w,h,8,0,0,0,0))+chunk(b'IDAT',zlib.compress((b'\0'*(w+1))*h))+chunk(b'IEND',b'')

class ManifestTests(unittest.TestCase):
    def setUp(self):
        self.inventory=(("public", ROUTES),("auth",AUTH_ROUTES),("member",MEMBER_ROUTES),("admin",ADMIN_NAV+list(ADMIN_EXTRA)+["/admin/users/fixture-id","/admin/r/brokers/fixture-id"]))
        self.records=[[w,k,r,route_filename(w,k,r)] for w in WIDTHS for k,rs in self.inventory for r in rs]
    def test_inventory(self):
        self.assertEqual(tuple(WIDTHS),(1024,1280,1366,1440,1536,1648,1920))
        self.assertEqual(tuple(len(rs) for _,rs in self.inventory),(38,7,21,50))
        per_width=sum(len(rs) for _,rs in self.inventory)
        self.assertEqual(per_width,116)
        self.assertEqual(len(validate_capture_records(self.records)),per_width*len(WIDTHS))
        for width in WIDTHS:
            self.assertEqual(sum(r[0]==width for r in self.records),per_width)
        for bad in (self.records[:-1],self.records+self.records[:1],self.records+[[1440,"public","/extra","1440-extra.png"]],[r for r in self.records if r[0]!=1648]):
            with self.assertRaises(ValueError): validate_capture_records(bad)
    def test_files_and_run(self):
        with tempfile.TemporaryDirectory() as d:
            root=Path(d)
            for mode,kinds in (("guest",{"public","auth"}),("auth",{"member","admin"})):
                (root/f"route-manifest-{mode}.json").write_text(json.dumps({"run":run_identity(),"mode":mode,"records":[r for r in self.records if r[1] in kinds]}))
            names=validate_capture_records(self.records); extras=supplemental_names(); self.assertFalse(names&extras)
            reference={reference_filename(n,w,h):(w,h) for n,_,_,w,h in REFERENCE_CAPTURES}
            self.assertEqual(len(reference),8)
            for name in names|extras: (root/name).write_bytes(png(*reference.get(name,(1,1))))
            routes,review=validate_artifacts(root)
            self.assertEqual(len(routes),116); self.assertEqual(len(review),11)
            path=root/'1440-home.png'; original=path.read_bytes();path.unlink()
            with self.assertRaises(ValueError): validate_artifacts(root)
            path.write_bytes(original); unexpected=root/'1440-duplicate.png';unexpected.write_bytes(original)
            with self.assertRaises(ValueError): validate_artifacts(root)
            unexpected.unlink();path.write_bytes(original[:-3])
            with self.assertRaises(ValueError): validate_artifacts(root)
            path.write_bytes(b'bad')
            with self.assertRaises(ValueError): validate_artifacts(root)
            path.write_bytes(original)
            ref=root/next(iter(reference)); good=ref.read_bytes();ref.write_bytes(png())
            with self.assertRaises(ValueError): validate_artifacts(root)
            ref.write_bytes(good)
            path=root/'route-manifest-guest.json'; stale=json.loads(path.read_text());stale['run']=['old','1'];path.write_text(json.dumps(stale))
            with self.assertRaises(ValueError): validate_artifacts(root)
if __name__=='__main__': unittest.main()
