// Extract the patched methods from the minified bundle and drive them with a
// fake `this`, so the carry math is checked rather than eyeballed.
import { readFileSync } from "node:fs";

const src = readFileSync(process.argv[2], "utf8");
globalThis.ft = 200;

function extract(name) {
  let start = src.indexOf(name + "(){");
  if (start < 0) start = src.indexOf(name + "(e){");
  if (start < 0) throw new Error("missing " + name);
  if (start < 0) throw new Error("missing " + name);
  let i = src.indexOf("{", start);
  let depth = 0;
  for (let j = i; j < src.length; j++) {
    if (src[j] === "{") depth++;
    else if (src[j] === "}" && --depth === 0) return src.slice(start, j + 1);
  }
  throw new Error("unbalanced " + name);
}

function bind(body) {
  return new Function("return (function(){" + body + "});call(this)")();
}

const mk = (name) =>
  new Function("return function" + extract(name).slice(name.length))();
const emitY = mk("_emitWheelY");
const emitX = mk("_emitWheelX");
const finger = mk("_fingerScroll");

function run(scale, clicks) {
  const out = [];
  const that = {
    _scrollScale: scale,
    _wheelAccumY: 0,
    _wheelAccumX: 0,
    _wheelDirY: "down",
    _wheelDirX: "right",
    _scrollMagnitude: 10,
    _triggerMouseWheel: (dir, t) => out.push(t),
    _triggerHorizontalMouseWheel: (dir, t) => out.push(t),
    _pointerScale: () => ({ x: 1, y: 1 }),
    send: (msg) => out.push(msg),
  };
  // Each browser wheel click: one notch onto the accumulator, then emit.
  for (let i = 0; i < clicks; i++) {
    that._wheelAccumY += 1;
    emitY.call(that);
  }
  return { notches: out.reduce((a, b) => a + b, 0), emitted: out, carry: that._wheelAccumY };
}

const results = [1, 0.5, 0.35, 2].map((s) => {
  const r = run(s, 10);
  return `scale ${s}: 10 clicks -> ${r.notches} notches, carry ${r.carry.toFixed(3)}`;
});
console.log(results.join("\n"));

const fx = [];
const f = {
  _scrollScale: 0.5,
  _pointerScale: () => ({ x: 1, y: 1 }),
  send: (m) => fx.push(m),
  _fingerScrollTimer: null,
  _endFingerScroll: () => {},
};
finger.call(f, { deltaX: 0, deltaY: -100 });
console.log("finger 100px @0.5 ->", fx.join(" | "));

const bad = run(0.5, 10).notches;
if (bad !== 5) {
  console.error("FAIL: expected 5 notches for 10 clicks at 0.5, got " + bad);
  process.exit(1);
}
console.log("OK");
