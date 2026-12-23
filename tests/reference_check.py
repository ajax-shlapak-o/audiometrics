#!/usr/bin/env python3
"""Compare lib/dsp.lua with numpy (Audacity formula) and ffmpeg ebur128 on real files.

usage: python3 tests/reference_check.py file.wav [...]   (needs numpy, lupa, ffmpeg)
"""
import json, pathlib, re, subprocess, sys
import numpy as np
from lupa import lua54

ROOT = pathlib.Path(__file__).resolve().parent.parent
lua = lua54.LuaRuntime(unpack_returned_tuples=True, encoding=None)
lua.execute(f"package.path = {json.dumps(str(ROOT) + '/?.lua;')} .. package.path".encode())
analyze = lua.eval(b"""(function()
  local DSP = require "lib.dsp"
  return function(blob, channels, rate)
    local a = DSP.new { sample_rate = rate, channels = channels }
    local frame = 4 * channels
    local fmt = "<" .. string.rep("f", channels)
    local data, n = {}, 0
    for pos = 1, #blob, frame do
      local v = { string.unpack(fmt, blob, pos) }
      for c = 1, channels do data[n * channels + c] = v[c] end
      n = n + 1
      if n == 8192 then a:process(data, n); n = 0 end
    end
    if n > 0 then a:process(data, n) end
    local r = a:finish()
    return r.peak_max, r.rms[1], r.rms[2], r.rms_total, r.lufs
  end
end)()""")


def probe(path):
    out = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries",
                          "stream=sample_rate,channels", "-of", "json", path],
                         capture_output=True, check=True, text=True).stdout
    s = json.loads(out)["streams"][0]
    return int(s["sample_rate"]), int(s["channels"])


def ffmpeg_lufs(path):
    err = subprocess.run(["ffmpeg", "-nostats", "-i", path, "-af",
                          "ebur128=metadata=1,ametadata=mode=print:key=lavfi.r128.I",
                          "-f", "null", "-"], capture_output=True, text=True).stderr
    values = re.findall(r"lavfi\.r128\.I=(-?[\d.]+)", err)
    return float(values[-1]) if values else None


failed = False
for path in sys.argv[1:]:
    rate, ch = probe(path)
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    x = np.frombuffer(raw, dtype="<f4").astype(np.float64).reshape(-1, ch)
    peak, rms_l, rms_r, total, lufs = analyze(raw, ch, rate)

    ms = (x ** 2).mean(axis=0)
    ref_rms = 10 * np.log10(ms)
    ref = {"peak": 20 * np.log10(np.abs(x).max()), "rms_l": ref_rms[0],
           "rms_r": ref_rms[1] if ch > 1 else None, "total": 10 * np.log10(ms.mean())}
    ours = {"peak": peak, "rms_l": rms_l, "rms_r": rms_r, "total": total}
    print(f"{pathlib.Path(path).name}: {ch} ch, {rate} Hz")
    for key, want in ref.items():
        if want is None:
            continue
        ok = abs(ours[key] - want) <= 0.001
        failed |= not ok
        print(f"  {key:6} ours {ours[key]:10.4f}  numpy {want:10.4f}  {'ok' if ok else 'FAIL'}")
    want = ffmpeg_lufs(path)
    if want is not None and lufs is not None:
        ok = abs(lufs - want) <= 0.1
        failed |= not ok
        print(f"  LUFS-I ours {lufs:10.4f}  ffmpeg {want:9.3f}  {'ok' if ok else 'FAIL'}")
sys.exit(1 if failed else 0)
