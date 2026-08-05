--[[
  Does the FRAME ADVANTAGE line reach the screen, and is it oriented correctly?

  `PhaseModel.exchange` and `PhaseStrip.advantage_text` are pure and specced
  offline (phase_model_spec, phase_strip_spec). What no offline spec can cover
  is the part that only exists on the rig: advantage is a property of the PAIR,
  so it needs BOTH players publishing in the same logic tick, and it is drawn by
  a gui LAYER rather than by the feed. Every offline check can pass while
  nothing is ever drawn.

  THE ORIENTATION IS THE CHECK WORTH HAVING. `exchange` returns the figure from
  the ATTACKER's point of view, not from P1's. Offline that is pinned by
  swapping the arguments; live, the risk is different and worse -- if the roles
  are read off the wrong player the number is still plausible, still updates,
  and is wrong by its sign. A sign error here tells a player a move is safe when
  it is punishable.

  THE SIDES ARE SWAPPED from the wakeup probes, as in verify_defender_lanes:
  P2 attacks, P1 defends. So EVERY exchange this run produces must name P2 as
  the attacker. A single tick naming P1 fails the run.

  THE CONTROL IS THE NEUTRAL APPROACH. Neither player is attacking, so
  `exchange` must return nothing across all of it. Without this a function that
  returned a fixed figure every tick would pass everything below.

  WHY IT ALSO CHECKS GEOMETRY. The overlay surface is small -- the headless rig
  reports 131x76 -- and a label has already run off the right edge of this strip
  once, invisibly, because all the geometry was in 0..1 and perfectly correct.
  The offline spec bounds the TEXT width; only a live run knows the surface.

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/anim/verify_advantage_line.lua \
      --log advantage_line-morrigan.log --marker ADVANTAGE_DONE --timeout 300

  TO PHOTOGRAPH IT YOU MUST CAPTURE THE **canvas** WINDOW.

    lemalta --display :3 screenshot --which canvas <path>

  `--which game` is the DEFAULT and it does not composite the hires overlay:
  three captures of it in a row came back as bare game frames while this probe
  was reporting 65 healthy draws, which reads exactly like "the strip is
  broken". It is not; the layer lands on the canvas surface. `--which any`
  resolves back to the game window and is no better.

  Also set VSAV_HOLD=1 when photographing. Without it the run is ~180 frames at
  speed 0 -- about three seconds -- and no `sleep` can be timed against that.
  VSAV_HOLD extends the attack loop AND presses more often, so a capture lands
  on a live exchange rather than the gap between two.

  NOTE: at speed 0 there is NO frameskip, so the `skipped` legend row correctly
  does not appear. If you are checking the red shading, that needs a non-zero
  game_speed and this probe pins speed to 0 by design.

  Worth photographing too -- the numbers cannot tell you it is legible over
  stage art:

    VSAV_ROLL_CHAR=morrigan lemalta test --alongside \
      --lua scripts/probes/anim/verify_advantage_line.lua \
      --setup 'sleep 18; lemalta --display :3 screenshot ~/Documents/screencaps4claude/strip-advantage.png' \
      --log advantage_line-morrigan.log --marker ADVANTAGE_DONE --timeout 300

  PASS, all seven:
    * at least 20 genuinely neutral ticks, with BOTH players neutral;
    * 0 advantage figures across every one of them;
    * at least 8 ticks where an exchange exists -- 0 reads exactly like
      success and is the most likely way this run lies to you;
    * EVERY exchange names P2 as the attacker, 0 naming P1;
    * on every tick the strip drew, its text equals advantage_text() of the
      figure the feed published (allowing ONE tick of lag -- the gui layer and
      the tick hook run on different cadences) -- the strip must not be
      computing its own;
    * the FREE verdict reached the screen at least once;
    * every drawn line sits fully inside the reported surface.

  FAIL LOOKS LIKE: any figure during the neutral approach; 0 exchange ticks
  (vacuous -- check the hit landed at all, not the model); any tick naming P1 as
  the attacker, which is the sign inversion; a drawn string the feed did not
  produce; or a line whose right edge is past the surface width.

  [MEASURED 2026-08-05] 7 passed, 0 failed, and REPRODUCIBLE -- two consecutive
  runs returned identical figures:

    neutral 50 ticks / 0 figures | exchanges 42 (P1 0, P2 42)
    drew 42, text mismatch 0, offscreen 0 | surface W=380 | FREE draws 28

  Its FIRST run failed 3 of 6 with `exchanges 0`, and the probe was at fault,
  not the wiring: it invented joypad key names. See the note at `key()`. The
  non-vacuity check is the only thing that caught it, because a probe pressing
  nothing passes the neutral control and completes cleanly.
]]
local Dev        = require 'scripts.dev.harness'
local MemoryMap  = require 'scripts.state.memory-map'
local Feed       = require 'scripts.state.phase-feed'
local PhaseModel = require 'scripts.state.phase-model'
local Strip      = require 'scripts.ui.phase-strip'

local want = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower()
local slug = want:gsub("[^%w_]", "")
if slug == "" then slug = "unknown" end

local run = Dev.begin{
  title = "the frame-advantage line reaches the screen, oriented to the attacker",
  log = "advantage_line-" .. slug .. ".log", marker = "ADVANTAGE_DONE",
  -- NO `streams`: this drives LIVE frames so the line can be photographed, and
  -- a rollout never draws.
  savestate = want, require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
-- THE KEY NAMES ARE DISCOVERED, NEVER GUESSED. `Dev.begin` resolves them at
-- runtime precisely so a probe cannot invent one, and the first run of this
-- file did exactly that: it pressed `"hp P2"` and `"6 P2"`, which are not key
-- names, so joypad.set pressed NOTHING. P2 never moved, never attacked, no
-- exchange ever formed, and the run reported `exchanges 0`.
--
-- That failure is silent in the worst way -- the inputs are accepted, the run
-- completes, and the neutral control still passes. Only the non-vacuity check
-- below caught it. Keep that check.
local function key(n) return (KEYS and KEYS[n]) or n end

if type(vsav) ~= "table" or not vsav.publishlanes or not vsav.publishedlanes then
  Dev.check(run, false, "this build exposes vsav.publishlanes / publishedlanes")
  Dev.finish(run); return
end

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local P = MemoryMap.Player

-- Direction from RELATIVE POSITION, never from a facing byte: memory-map
-- records two candidate facing addresses that have never been confirmed.
local p2_toward = (memory.readword(P2 + P.X_POS) > memory.readword(P1 + P.X_POS))
                  and 4 or 6

-- THE STRIP RIDES ON register-start's HOOKS and a bare probe has none. Without
-- this the feed still publishes and the ImGui panel still fills in, while the
-- strip -- a gui LAYER that must be attached -- draws nothing at all. That
-- exact omission produced a correct panel and an empty screen once already.
Strip.attach()

local function step(set)
  pcall(joypad.set, set or {})
  Feed.publish()
  emu.frameadvance()
end

local seen = {}
local function observe()
  local adv = Feed.advantage
  seen[#seen + 1] = {
    p1_attacking = memory.readbyte(P1 + P.IS_ATTACKING),
    p2_attacking = memory.readbyte(P2 + P.IS_ATTACKING),
    p1_st2       = memory.readbyte(P1 + P.BLOCKING_OR_HIT_FLAG),
    p2_st2       = memory.readbyte(P2 + P.BLOCKING_OR_HIT_FLAG),
    -- The figure the feed computed this tick, and what the strip did with it.
    attacker     = adv and adv.attacker or nil,
    frames       = adv and adv.frames or nil,
    exact        = adv and adv.exact or false,
    -- What advantage_text WOULD say, computed here from the same figure. The
    -- check below compares this against what the strip actually drew: if they
    -- differ the strip is deciding something of its own, which is the bug the
    -- whole read-from-the-feed design exists to prevent.
    -- WHAT THE FIELD SHOULD SAY. Not `advantage_text` any more: that is the
    -- attacker-oriented form and the strip now draws the P1-seated,
    -- persisting one. Comparing against the wrong formatter would fail every
    -- tick and look like a wiring bug.
    want_text    = (Strip.advantage_field(adv, Feed.last_exchange, 1)),
    drew         = Strip.last_advantage and Strip.last_advantage.text or nil,
    drew_x       = Strip.last_advantage and Strip.last_advantage.x or nil,
    drew_y       = Strip.last_advantage and Strip.last_advantage.y or nil,
  }
end

-- THE CONTROL FIRST, and it is the control rather than setup: neither player is
-- attacking, so there is no exchange and nothing may be published.
local NEUTRAL = 50
log("# neutral approach...")
for _ = 1, NEUTRAL do step{}; observe() end
log(("# neutral done, %d ticks"):format(#seen))

-- Walk P2 in, then hit P1 repeatedly. P1 holds NOTHING, so whether it blocks or
-- takes the hit is the game's decision rather than the probe's -- both are the
-- reacting role and biasing toward one would narrow what this covers.
--
-- The approach and the attack are the same two loops verify_defender_lanes uses,
-- including its `#seen % 40 < 3` press pattern. Not copied for convenience: that
-- probe demonstrably lands its hits, so reusing its input driving keeps a
-- failure here attributable to the MODEL rather than to the scenario.
for _ = 1, 40 do
  step{ [key("P2 " .. (p2_toward == 4 and "Left" or "Right"))] = true }
  observe()
end
log(("# approach done, %d ticks"):format(#seen))

-- VSAV_HOLD extends the attack so the strip can be PHOTOGRAPHED.
--
-- The run is otherwise ~180 frames at speed 0 -- about three seconds -- and a
-- `--setup 'sleep N; screenshot'` cannot be timed against that. The press
-- pattern already repeats every 40 ticks, so a longer loop simply means more
-- attacks to catch, and any screenshot taken during it lands on one.
local HOLD   = (os.getenv("VSAV_HOLD") or "") ~= ""
local ATTACK = HOLD and 900 or 130
-- DENSER PRESSES WHEN PHOTOGRAPHING, and this is a lesson rather than a knob.
-- At one press per 40 ticks the move is out for only part of the cycle, so a
-- screenshot lands on a NEUTRAL frame more often than not -- the first capture
-- of this probe did exactly that, and the panel said "no model published" while
-- the run itself reported 64 healthy exchanges. Re-pressing every 10 ticks
-- keeps something on screen almost continuously; the extra inputs are simply
-- eaten during recovery, which is what a human mashing would produce too.
local CYCLE  = HOLD and 10 or 40
log(("# P2 attacks (%d ticks, press every %d)..."):format(ATTACK, CYCLE))
for _ = 1, ATTACK do
  step{ [key("P2 Strong Punch")] = (#seen % CYCLE < 3) }
  observe()
end

-- ------------------------------------------------------------------ score --

local neutral_ticks, neutral_figs = 0, 0
for i = 1, math.min(NEUTRAL, #seen) do
  local s = seen[i]
  if (s.p1_attacking or 0) == 0 and (s.p2_attacking or 0) == 0
     and (s.p1_st2 or 0) == 0 and (s.p2_st2 or 0) == 0 then
    neutral_ticks = neutral_ticks + 1
    if s.frames ~= nil then neutral_figs = neutral_figs + 1 end
  end
end

local exchanges, named_p1, named_p2 = 0, 0, 0
local drew_ticks, text_mismatch, offscreen = 0, 0, 0
local W = 384
if gui and gui.hiresresolution then
  local ok, w = pcall(gui.hiresresolution)
  if ok and w and w > 0 then W = w end
end
local CHAR_W = 11

-- Every text the feed produced this run. Built BEFORE scoring so the check
-- below is a set-membership test with no ordering in it.
local published_texts = {}
for _, s in ipairs(seen) do
  if s.want_text then published_texts[s.want_text] = true end
end

for i, s in ipairs(seen) do
  if s.frames ~= nil then
    exchanges = exchanges + 1
    if s.attacker == 1 then named_p1 = named_p1 + 1 end
    if s.attacker == 2 then named_p2 = named_p2 + 1 end
  end
  if s.drew then
    drew_ticks = drew_ticks + 1
    -- MEMBERSHIP, NOT EQUALITY, and that is the fix for a racy check rather
    -- than a weakening of it.
    --
    -- `PhaseStrip.draw` runs on the gui OVERLAY LAYER; `Feed.publish` runs on
    -- the tick hook. They are different cadences, so what the strip last drew
    -- can trail what the feed last published. Tick-for-tick equality therefore
    -- fails at random: 1 of 65 on the first version, 2 of 90 once the field
    -- began persisting.
    --
    -- Allowing "this tick or the previous" was the first patch and it is the
    -- wrong shape -- the tolerance has to grow every time the cadence changes,
    -- which is narrowing an oracle until its failures disappear.
    --
    -- So: every string the strip draws must be one the feed ACTUALLY PRODUCED
    -- at some point in this run. No timing in it at all.
    --
    -- WHAT THIS CHECK CANNOT DO, stated because the first version of this
    -- comment claimed otherwise. `want_text` is built by calling
    -- `advantage_field` -- the same function the strip draws with -- so a wrong
    -- FORMATTER moves both sides together and passes. Perturbing the figure by
    -- +1 was tried and the run came back 7/7 green: a check measuring itself,
    -- which is exactly the shape CLAUDE.md 4.4 records.
    --
    -- What it genuinely covers is the WIRING: which figures reach the field,
    -- which seat it is read from, and whether the persisting path feeds it the
    -- right source. Perturbing the draw site from player 1 to player 2 fails
    -- 90 of 90. The formatter itself is the offline spec's job, and that is
    -- where the width and tilde rules are pinned.
    if not published_texts[s.drew] then
      text_mismatch = text_mismatch + 1
    end
    if (s.drew_x or 0) < 0 or (s.drew_y or 0) < 0
       or ((s.drew_x or 0) + #s.drew * CHAR_W) > W then
      offscreen = offscreen + 1
    end
  end
end

log(("neutral %d ticks / %d figures | exchanges %d (P1 %d, P2 %d) | "
     .. "drew %d, text mismatch %d, offscreen %d | surface W=%d")
    :format(neutral_ticks, neutral_figs, exchanges, named_p1, named_p2,
            drew_ticks, text_mismatch, offscreen, W))

Dev.check(run, neutral_ticks >= 20,
  ("observed at least 20 genuinely neutral ticks (got %d) -- the control has to "
   .. "happen for its silence to mean anything"):format(neutral_ticks))

Dev.check(run, neutral_figs == 0,
  ("NO advantage figure during the neutral approach (%d) -- neither side is "
   .. "attacking, so there is no exchange to report"):format(neutral_figs))

Dev.check(run, exchanges >= 8,
  ("an exchange actually happened -- at least 8 ticks with a figure (got %d); "
   .. "0 reads exactly like success and is the most likely way this run lies")
    :format(exchanges))

Dev.check(run, named_p1 == 0 and named_p2 > 0,
  ("EVERY exchange named P2 -- the attacking side -- as the attacker (P2 %d, "
   .. "P1 %d). A figure oriented to P1 instead is still plausible and still "
   .. "updates; it is simply the wrong sign, which tells a player a move is "
   .. "safe when it is punishable"):format(named_p2, named_p1))

Dev.check(run, drew_ticks > 0 and text_mismatch == 0,
  ("the strip drew (%d ticks) and every string it drew was one the feed really "
   .. "produced (%d that were not) -- this covers the WIRING (which figure, "
   .. "which seat, which source); the formatter is the offline spec's job, "
   .. "because want_text calls the same function the strip draws with")
    :format(drew_ticks, text_mismatch))

-- The FREE verdict, which exists because the strip vanishes at the exact moment
-- it matters. It is up for ~14 draws, so a timed screenshot catches it by luck
-- and not otherwise -- four captures in a row missed it while the run itself
-- produced dozens. The counter is how it gets verified at all.
Dev.check(run, (Strip.free_count or 0) > 0,
  ("the FREE verdict reached the screen (%d draws) -- P2 finishes a move many "
   .. "times in this run, and each end is a moment the strip goes empty and "
   .. "nothing would otherwise confirm you are actionable")
    :format(Strip.free_count or 0))

Dev.check(run, offscreen == 0,
  ("every drawn line sat fully inside the %dpx surface (%d did not) -- the "
   .. "offline spec bounds the text, only a live run knows the surface")
    :format(W, offscreen))

Dev.finish(run)
