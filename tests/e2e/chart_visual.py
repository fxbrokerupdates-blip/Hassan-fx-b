"""Visual-only readiness gate: inspect rendered colours, never extract quotes."""
from io import BytesIO
from time import monotonic
from PIL import Image
def wait_painted(frame, path, timeout=60):
    deadline=monotonic()+timeout
    last=(0,0)
    while monotonic()<deadline:
        raw=frame.screenshot(timeout=10000)
        im=Image.open(BytesIO(raw)).convert("RGB")
        w,h=im.size
        plot=im.crop((int(w*.20),int(h*.18),int(w*.82),int(h*.80)))
        red=green=0
        for r,g,b in plot.getdata():
            red+=r>150 and g<125 and b<135 and r>g*1.5
            green+=g>100 and b>85 and r<100 and g>r*1.5 and b>r*1.3
        last=(red,green)
        if red>=25 and green>=25:
            path.write_bytes(raw)
            print("PASS painted chart marks",last,flush=True)
            return
        frame.page.wait_for_timeout(800)
    path.write_bytes(raw)
    raise AssertionError(f"Chart never showed both plotted colours: {last}")
