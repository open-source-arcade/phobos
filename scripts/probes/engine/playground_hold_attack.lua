--[[
  Hold a MOVE on screen long enough to photograph its phases.

  The sibling of playground_hold_knockdown.lua, for the half of the strip
  nobody has ever looked at. Every check on the attack view so far has been
  NUMERIC -- lane counts, geometry in 0..1, per-tick countdowns against an
  oracle -- and that is exactly the coverage the strip already had when its
  label ran 32 pixels off the right edge of a 131px surface. The numbers were
  perfectly correct. It took a photograph.

  WHY IT MUST BE PINNED. The overlay draws with gui.hires*, straight into the
  D3D9 backbuffer -- not into any CPU-side buffer Lua can read back.
  gui.gdscreenshot() and MakeScreenShot() capture the GAME frame, so neither
  sees it, and gui.savescreenshot() is a stub. What CAN see it is an X11 window
  grab (`lemalta screenshot`), and the only problem is time: Demitri's 5HP is
  35 ticks, well under a second. So this snapshots the moment and reloads it
  every frame -- frames keep advancing so the overlay keeps being drawn, while
  the state never moves on.

  WHERE IT HOLDS, and this is the frame worth looking at: the first tick the
  attack box is OUT. At that moment startup is behind, `active` is running NOW
  (solid), and `recovery` is still ahead (ghosted) -- so a single photograph
  shows whether the running/ghosted distinction is legible at all, which is the
  one thing the geometry checks cannot answer.

  Gated on the state the game publishes -- the frame's own +0x0A going non-zero
  -- never "wait N ticks". Startup is 2 to 9 ticks depending on the move and a
  fixed count lands somewhere different for every one of them.

  PLAYGROUND, not a check: it asserts only that there IS something to see, and
  produces no artifact of its own. The evidence is the PNG.

    lemalta test --alongside \
      --lua scripts/probes/engine/playground_hold_attack.lua \
      --setup 'sleep 18; lemalta --display :3 screenshot ~/Documents/screencaps4claude/strip-attack.png' \
      --log hold_attack.log --marker HOLD_READY --timeout 120

    VSAV_ROLL_CHAR=<slug>   which savestate (default morrigan)
    VSAV_HOLD_BUTTON=<name> which normal to throw (default "Strong Punch")

  NOTE THE --display ON THE SCREENSHOT. The harness runs on :3; without it
  lemalta looks at :1, finds no FBNeo window and refuses to capture the whole
  desktop of an attached display -- which is the right refusal and reads as a
  capture failure.

  PASS: 4 checks, and the last one holds the frame for ~45s. What a WRONG
  result looks like: "the strip has geometry" failing means the model published
  nothing for an attacker, which is the 50-empty-ticks bug in a new place.

  EXPECT: `SUMMARY: 4 passed, 0 failed` -- AND THAT IS A STAGING REPORT, NOT A
  FINDING. This is a playground: it holds the first ACTIVE tick of a normal on
  screen so the strip can be photographed, and the evidence is the PNG. What
  the log tells you is whether the frame being held is the one you aimed at:

    # P1 attacking=1, anim=0x17D554, slot=0x07 after 7 frames
    # lanes: active=4@0  recovery=24@4
    # strip bars: 2, span: 28, actionable: nil
    # strip placed: surface 380x222  bar x=22..358 y=168..178  label 'P1 hit 4' at y=155

  READ `slot=0x07` AND THE PIXEL RECTANGLE BEFORE TRUSTING THE PHOTOGRAPH.
  Those two lines are what say the picture shows the moment you wanted, at the
  geometry you expected -- so that a wrong-looking PNG can be attributed to the
  overlay rather than to having held the wrong frame.

  ONE OF THE FOUR PASSES CANNOT FAIL. `Dev.check(run, true, "holding the frame
  -- capture during this window")` is a timestamp marking the capture window,
  not an assertion. So `4 passed` is three checked facts and one log line;
  reading it as four verified facts over-counts by one.

  [MEASURED 2026-08-04] `hold_attack.log` beside this file (Morrigan): 4
  passed, 0 failed, with the four lines above.

  FAIL LOOKS LIKE: `the attack box came out` failing -- `slot=0x00`, the move
  whiffed into a state with no attack frame, and the held frame is somewhere
  else in the move, so the PNG photographs the wrong moment rather than a
  broken overlay. `# strip bars: 0` -- the model published nothing for an
  attacker, which is the fifty-empty-ticks bug in a new place. `the bar is
  inside the surface` failing -- geometry correct in 0..1 and off the edge in
  pixels, which is the class of bug only a photograph caught the first time.

]]
local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local Feed      = require 'scripts.state.phase-feed'
local Strip     = require 'scripts.ui.phase-strip'
local AnimBlock = require 'scripts.state.anim-block'

local run = Dev.begin{
  title = "hold a move on screen so its phases can be photographed",
  log = "hold_attack.log", marker = "HOLD_READY",
  savestate = (os.getenv("VSAV_ROLL_CHAR") or "morrigan"):lower(),
  require = { in_match = true },
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

local P1 = MemoryMap.P1_BASE
local P = MemoryMap.Player

-- The strip normally rides on register-start's hooks; a bare probe has none, so
-- attach both halves here. Publish must run every frame or the panel's
-- staleness window closes and the strip stops being drawn.
Strip.attach()

local BUTTON = os.getenv("VSAV_HOLD_BUTTON") or "Strong Punch"

local function step(p1set)
  pcall(joypad.set, p1set or {})
  Feed.publish()
  emu.frameadvance()
end

-- Settle first: a savestate can land mid-animation, and holding a frame from
-- whatever the state happened to be doing is not a photograph of an attack.
for _ = 1, 20 do step{} end

-- Throw it. Live frames rather than a rollout -- a rollout never draws, which
-- is the whole point of this file.
for _ = 1, 3 do step{ [key("P1 " .. BUTTON)] = true } end

-- HOLD AT THE FIRST ACTIVE TICK. The frame record's +0x0A is the attack-box
-- slot, so non-zero IS "the box is out" -- read from the game rather than
-- inferred from a tick count.
local active, waited = false, 0
for _ = 1, 90 do
  step{}
  waited = waited + 1
  local ptr = memory.readdword(P1 + P.ANIM_FRAME_PTR)
  if ptr and ptr >= 0x100000 then
    local slot = memory.readbyte(ptr + AnimBlock.OFF.SLOT)
    if (slot or 0) ~= 0 then active = true; break end
  end
end

-- PUBLISH AGAIN BEFORE READING BACK. `step()` publishes and THEN advances, so
-- the newest publication describes the tick before the one the loop just
-- stopped on. Reading it without this shows the model a tick stale -- it
-- reported `startup=1` while the attack box was already out, which looks
-- exactly like the model failing to notice an active window and is not.
Feed.publish()

local ptr = memory.readdword(P1 + P.ANIM_FRAME_PTR)
log(("# P1 attacking=%d, anim=0x%06X, slot=0x%02X after %d frames"):format(
  memory.readbyte(P1 + P.IS_ATTACKING), ptr or 0,
  (ptr and ptr >= 0x100000) and memory.readbyte(ptr + AnimBlock.OFF.SLOT) or 0,
  waited))

-- NOT a hard stop. If the box never came out the move may have whiffed into a
-- state with no attack frame, and holding whatever IS on screen is still worth
-- photographing -- it just is not the frame this file aimed at. Say which.
Dev.check(run, active,
  "the attack box came out -- holding the first ACTIVE tick (if this failed, "
  .. "the frame held below is somewhere else in the move and the photograph "
  .. "shows that instead)")

if gui.hiresresolution then
  local ok, w, h = pcall(gui.hiresresolution)
  log(("# hires surface: %s x %s"):format(tostring(ok and w), tostring(ok and h)))
end

local pub = vsav.publishedlanes and vsav.publishedlanes(0, 8) or nil
local g   = pub and Strip.layout(pub, Strip.filters) or nil
if pub then
  local names = {}
  for _, l in ipairs(pub.lanes) do
    names[#names + 1] = ("%s=%s@%s"):format(l.label, tostring(l.frames),
                                            tostring(l.start))
  end
  log("# lanes: " .. table.concat(names, "  "))
end
log(("# strip bars: %d, span: %s, actionable: %s"):format(
  g and #g.bars or -1, pub and tostring(pub.span) or "?",
  pub and pub.actionable and tostring(pub.actionable.frames) or "none"))

Dev.check(run, g ~= nil and #g.bars > 0,
  "the strip has geometry at the moment being held")

Strip.draw()
local L = Strip.last
if L then
  log(("# strip placed: surface %dx%d  bar x=%d..%d y=%d..%d  label %s at y=%s")
    :format(L.W, L.H, L.x, L.x + L.w, L.y, L.y + L.h,
            L.label and ("'" .. L.label .. "'") or "none", tostring(L.text_y)))
  Dev.check(run, L.x + L.w <= L.W and L.y + L.h <= L.H,
    "the bar is inside the surface")
end

-- PIN IT, and emit the marker LAST. `lemalta test` polls the log and tears the
-- run down the moment the marker appears, so emitting it before the hold kills
-- the emulator instantly and leaves nothing to photograph. The capture comes
-- from --setup, which lemalta runs after the harness is up and before it polls.
local slot = "hold_attack.fs"
pcall(savestate.save, slot)

Dev.check(run, true, "holding the frame -- capture during this window")

for _ = 1, 60 * 45 do
  pcall(savestate.load, slot)
  Feed.publish()
  emu.frameadvance()
end

Dev.finish(run)
