-- FOHMate/jsfx.lua: the meter JSFX.
-- Part of FOH-Mate, loaded by FOHMate.lua (see the note there).
--
-- Copyright (C) 2026 Bianca and the FOH-Mate contributors
-- SPDX-License-Identifier: MIT

---------------------------------------------------------------- JSFX

JSFX_SRC = [==[
desc:FOHMate Meter
// Part of FOH-Mate (FOHMate.lua) - do not remove. Audio passes through untouched.
// Copyright (C) 2026 Bianca and the FOH-Mate contributors. MIT License (see LICENSE).
// Stage 0 = chain input, stage 1 = chain output (before the track fader), stages 2 and up = just before / after one FX (the FX meter:
// their blocks come after the racks' ones, 8 stages of 16 words per rack).
// Publishes peak and RMS data to the panel through gmem. A rack's block is 32 words: 16 per stage.
//   +0 +1 peak L R, +2 blocks, +3 +4 sum of squares L R, +5 samples          (always)
//   +6 request mask (1 true peak, 2 L x R sum, 4 mid / side peak, 8 mid / side true peak), +7 heartbeat   (written by the panel)
//   +8 +9 true peak L R, +10 sum of L x R, +11 +12 peak mid side, +13 +14 true peak mid side            (only when asked)
// The extra measurements run only for half a second after the panel's last heartbeat: no meter asks, no extra CPU.
options:gmem=FOHMateMeters

slider1:0<0,255,1>-Slot (managed by FOH-Mate)
slider2:0<0,9,1>-Stage (0 input, 1 output, 2 and up: before / after an FX, for the FX meter)

in_pin:Left
in_pin:Right
out_pin:Left
out_pin:Right

@init
bpl = 0;
bpr = 0;
ssl = 0;
ssr = 0;
cnt = 0;
base = 0;
hb = -1;
idle = 1000000000;
mask = 0;
tpl = 0;
tpr = 0;
slr = 0;
l0 = l1 = l2 = l3 = 0;
r0 = r1 = r2 = r3 = 0;
mp = sp = mtp = stp = 0;
m0 = m1 = m2 = m3 = 0;
s0 = s1 = s2 = s3 = 0;

// the highest value between p1 and p2 (4 times oversampled, a cubic curve through four samples)
function crp(p0, p1, p2, p3, t)
  ( 0.5 * (2 * p1 + (p2 - p0) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t * t + (3 * p1 - p0 - 3 * p2 + p3) * t * t * t); );
function tpk(p0, p1, p2, p3)
  ( max(abs(p2), max(abs(crp(p0, p1, p2, p3, 0.25)), max(abs(crp(p0, p1, p2, p3, 0.5)), abs(crp(p0, p1, p2, p3, 0.75))))); );

@slider
base = slider2 < 2 ? floor(slider1) * 32 + floor(slider2) * 16 : 8192 + (floor(slider1) * 8 + floor(slider2) - 2) * 16;

@block
h = gmem[base + 7];
h != hb ? ( hb = h; idle = 0; mask = floor(gmem[base + 6]); ) : idle += samplesblock;
idle > srate * 0.5 ? mask = 0;
act_tp = (mask & 1) != 0;
act_lr = (mask & 2) != 0;
act_ms = (mask & 4) != 0;
act_mt = (mask & 8) != 0;
gmem[base + 0] = max(gmem[base + 0], bpl);
gmem[base + 1] = max(gmem[base + 1], bpr);
gmem[base + 2] += 1;
gmem[base + 3] += ssl;
gmem[base + 4] += ssr;
gmem[base + 5] += cnt;
act_tp ? ( gmem[base + 8] = max(gmem[base + 8], tpl); gmem[base + 9] = max(gmem[base + 9], tpr); );
act_lr ? gmem[base + 10] += slr;
act_ms ? ( gmem[base + 11] = max(gmem[base + 11], mp); gmem[base + 12] = max(gmem[base + 12], sp); );
act_mt ? ( gmem[base + 13] = max(gmem[base + 13], mtp); gmem[base + 14] = max(gmem[base + 14], stp); );
bpl = 0;
bpr = 0;
ssl = 0;
ssr = 0;
cnt = 0;
tpl = 0;
tpr = 0;
slr = 0;
mp = 0;
sp = 0;
mtp = 0;
stp = 0;

@sample
a = abs(spl0);
a > bpl ? bpl = a;
b = abs(spl1);
b > bpr ? bpr = b;
ssl += spl0 * spl0;
ssr += spl1 * spl1;
cnt += 1;
act_lr ? slr += spl0 * spl1;
act_tp ? (
  l0 = l1; l1 = l2; l2 = l3; l3 = spl0;
  r0 = r1; r1 = r2; r2 = r3; r3 = spl1;
  tpl = max(tpl, tpk(l0, l1, l2, l3));
  tpr = max(tpr, tpk(r0, r1, r2, r3));
);
(act_ms || act_mt) ? (
  mid = (spl0 + spl1) * 0.5;
  side = (spl0 - spl1) * 0.5;
  act_ms ? ( mp = max(mp, abs(mid)); sp = max(sp, abs(side)); );
  act_mt ? (
    m0 = m1; m1 = m2; m2 = m3; m3 = mid;
    s0 = s1; s1 = s2; s2 = s3; s3 = side;
    mtp = max(mtp, tpk(m0, m1, m2, m3));
    stp = max(stp, tpk(s0, s1, s2, s3));
  );
);
]==]

function install_jsfx()
  local dir  = reaper.GetResourcePath() .. '/Effects/FOHMate'
  local path = dir .. '/FOHMate_Meter'
  local f = io.open(path, 'r')
  if f then
    local cur = f:read('*a')
    f:close()
    if cur == JSFX_SRC then return true end
  end
  reaper.RecursiveCreateDirectory(dir, 0)
  f = io.open(path, 'w')
  if not f then return false end
  f:write(JSFX_SRC)
  f:close()
  return true
end

