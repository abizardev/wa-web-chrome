#!/usr/bin/env python3
"""Scale Selkies' client-side scroll so a streamed session scrolls at local speed.

Selkies converts each browser wheel event into X/Wayland scroll notches (or, on
the Wayland backend, into pixel finger-scroll deltas). Neither path has a
user-facing multiplier, so a wheel that scrolls a local window three lines
scrolls the remote one a screen, and a trackpad is worse because small deltas
accumulate into whole notches.

Patch the two emission points plus the finger-scroll path so every delta is
multiplied by a factor read from `?scroll=<n>` on the page URL (clamped to
0.05..3, default 0.5). Single discrete clicks still emit: the accumulator keeps
its fraction, so two clicks at 0.5 emit one notch instead of dropping both.

Usage: apply.py <path to selkies-core.js>. Idempotent.
"""
import sys

SCALE_INIT = (
    'this.fingerScroll=!1,this._fingerScrollTimer=null,'
    'this._scrollScale=(()=>{let raw=new URLSearchParams(location.search).get("scroll"),'
    'v=raw===null?NaN:parseFloat(raw);return v>0?Math.min(3,Math.max(.05,v)):.5})(),'
)

EDITS = [
    # Constructor: read ?scroll= once.
    (
        'this.fingerScroll=!1,this._fingerScrollTimer=null,',
        SCALE_INIT,
    ),
    # Discrete wheel path, vertical. Floor keeps the fractional carry in the
    # accumulator; `e/s` puts back the notch-units that were actually emitted.
    (
        '_emitWheelY(){let e=Math.floor(this._wheelAccumY);'
        'if(!(e<1))for(this._wheelAccumY-=e;e>0;)',
        '_emitWheelY(){let s=this._scrollScale,e=Math.floor(this._wheelAccumY*s);'
        'if(!(e<1))for(this._wheelAccumY-=e/s;e>0;)',
    ),
    # Discrete wheel path, horizontal.
    (
        '_emitWheelX(){let e=Math.floor(this._wheelAccumX);'
        'if(!(e<1))for(this._wheelAccumX-=e;e>0;)',
        '_emitWheelX(){let s=this._scrollScale,e=Math.floor(this._wheelAccumX*s);'
        'if(!(e<1))for(this._wheelAccumX-=e/s;e>0;)',
    ),
    # Pixel / finger-scroll path (Wayland backend): scale the delta itself.
    (
        '_fingerScroll(e){let t=this._pointerScale(),n=e.deltaX*t.x,r=e.deltaY*t.y;',
        '_fingerScroll(e){let t=this._pointerScale(),s=this._scrollScale,'
        'n=e.deltaX*t.x*s,r=e.deltaY*t.y*s;',
    ),
]


def main(path: str) -> int:
    with open(path, encoding="utf-8") as f:
        src = f.read()

    if "this._scrollScale=" in src:
        print("already patched")
        return 0

    for old, new in EDITS:
        count = src.count(old)
        if count != 1:
            print(f"FAIL: expected 1 match, got {count} for: {old[:70]!r}", file=sys.stderr)
            return 1
        src = src.replace(old, new, 1)

    with open(path, "w", encoding="utf-8") as f:
        f.write(src)
    print(f"patched {path}: {len(EDITS)} edits")
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("usage: apply.py FILE", file=sys.stderr)
        raise SystemExit(2)
    raise SystemExit(main(sys.argv[1]))
