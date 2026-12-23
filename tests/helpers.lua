local H = { failures = 0, passed = 0 }

function H.check(cond, msg)
  if cond then H.passed = H.passed + 1
  else H.failures = H.failures + 1; print("FAIL: " .. msg) end
end

function H.near(a, b, tol, msg)
  H.check(type(a) == "number" and abs_ok(a, b, tol), msg .. " (got " .. tostring(a) .. ", want " .. b .. ")")
end

function abs_ok(a, b, tol) return math.abs(a - b) <= tol end

--- interleaved sine; amps: one amplitude per channel
function H.sine(fs, seconds, freq, amps)
  local t, n = {}, #amps
  local frames = math.floor(fs * seconds + 0.5)
  for f = 0, frames - 1 do
    local v = math.sin(2 * math.pi * freq * f / fs)
    for c = 1, n do t[f * n + c] = amps[c] * v end
  end
  return t, frames
end

return H
