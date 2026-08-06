--[[
  Live check for the breakpoint library (scripts/core/breakpoints.lua).

  Two questions, in order of how much they matter:

    1. Does the library actually work in the emulator -- does arming a catalogue
       entry by name produce a hook that fires? Everything in the catalogue is
       verified = false; nothing has ever been observed firing.

    2. Is the `_Attempt` table indexed per MOVE or per move VARIANT? Morrigan's
       MO_SoulFist_Attempt (0x03981A) and MO_SPCL_SoulFist_Air_Attempt
       (0x039828) are separate labels for what char-moves records as one move.
       Ground and air Soul Fist firing DIFFERENT addresses confirms variant
       indexing; the same address means that reading is wrong.

  Adaptive by design: it reports whichever characters are actually loaded and
  arms their attempt handlers, so the run is informative even if Morrigan isn't
  in the savestate. Question 2 only gets answered if she is.

  RUN (from the fbneo-rr checkout, script path absolute -- no symlink needed):
    lemalta.py --display :3 test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/bp_live_check.lua \
      --log bp_live_check.log --marker BP_LIVE_DONE --timeout 180

  EXPECT, IN THE VERDICT BANNER -- THERE IS NO SUMMARY LINE. Bare `io.open`, no
  `Dev.check`, so no `SUMMARY: N passed` and no audit by
  `tools/probe_headers.py`. lemalta sees `BP_LIVE_DONE` and reports success
  whatever happened. Two results are wanted, both prose:

    # total armed: N              <- the library works at all
    # BOTH Soul Fist entries fired -> table is indexed per VARIANT (confirmed)

  THE SECOND IS THE QUESTION: is `_Attempt` indexed per MOVE or per move
  VARIANT? Both the ground and the air Soul Fist entry firing settles it as
  per-variant. The two weaker banners -- `only one Soul Fist entry fired ->
  inconclusive` and `neither Soul Fist entry fired` -- are non-answers, not
  failures, and must not be read as the negative case.

  `[OPEN]` -- NO LOG SITS BESIDE THIS PROBE. `bp_live_check.log` does not exist
  in `scripts/probes/engine/`. A 2026-07-26 run survives at the PRE-MOVE path
  `dev-scripts/bp_live_check.log`, ending `BOTH Soul Fist entries fired ->
  table is indexed per VARIANT (confirmed)`.

  TWO THINGS IN THAT LOG THE PROBE DOES NOT COMMENT ON, and a reader should:
  every one of the ten Morrigan handlers reports `first=0 last=2399` at about
  `x6121` -- near-identical counts from unrelated addresses, which is the
  anomaly `bp_isolate.lua` was written to chase and which `bp_prove_move.lua`
  then traced to an input program that produced no specials at all. And eight
  handlers were armed for LE while zero LE entries appear in the hit list,
  which nothing in the output explains.

  So `BOTH ... fired` is a real observation about which addresses executed, but
  it is NOT evidence that either Soul Fist was ever performed.

  A `# NO HITS.` banner or `# total armed: 0` means the library did not arm, or
  the addresses never executed -- and the run still ends with its marker.

]]

local BP        = require 'scripts.core.breakpoints'
local MemoryMap = require 'scripts.state.memory-map'

local FRAMES = 2400

local log = io.open("bp_live_check.log", "w")
local function L(s)
  if log then log:write(s .. "\n"); log:flush() end
  print(s)
end

-- char_id -> 2-letter code. Only used to pick which handlers to arm; the
-- catalogue itself is the source of truth for addresses.
local CHAR_CODE = {
  [0x00] = "DE", [0x01] = "MO", [0x02] = "FE", [0x03] = "AU",
  [0x04] = "SA", [0x05] = "LE", [0x06] = "BI", [0x07] = "ZA",
  [0x08] = "VI", [0x09] = "AN", [0x0A] = "GA", [0x0B] = "ZA",
  [0x0C] = "JE", [0x0D] = "LI", [0x0E] = "QB", [0x0F] = "BU",
}

L("# breakpoint library live check")
L(string.format("# catalogue: %d entries, %d characters",
  BP.meta.count or -1, BP.meta.characters or -1))

local p1_id = memory.readbyte(MemoryMap.addr(1, MemoryMap.Player.CHAR_ID))
local p2_id = memory.readbyte(MemoryMap.addr(2, MemoryMap.Player.CHAR_ID))
local p1_code, p2_code = CHAR_CODE[p1_id], CHAR_CODE[p2_id]
L(string.format("# P1 char_id=0x%02X -> %s    P2 char_id=0x%02X -> %s",
  p1_id, tostring(p1_code), p2_id, tostring(p2_code)))

-- Arm the attempt handlers for whoever is actually on screen, plus Morrigan's
-- Soul Fist pair unconditionally (harmless if she isn't loaded -- the address
-- simply never executes).
local hits, order = {}, {}
local function record(entry, frame)
  if not hits[entry.name] then
    hits[entry.name] = {count = 0, first = frame, address = entry.address}
    order[#order + 1] = entry.name
  end
  local h = hits[entry.name]
  h.count = h.count + 1
  h.last = frame
end

local frame = 0
local armed_total = 0
local function arm_for(code)
  if not code then return end
  local group = BP.find{char = code, kind = "attempt"}
  local n = BP.arm(group, function(entry) record(entry, frame) end)
  armed_total = armed_total + n
  L(string.format("# armed %d attempt handlers for %s", n, code))
end

arm_for(p1_code)
if p2_code ~= p1_code then arm_for(p2_code) end

-- The variant pair, by name, so the answer is unambiguous in the log.
local PAIR = {"MO_SoulFist_Attempt", "MO_SPCL_SoulFist_Air_Attempt"}
for _, name in ipairs(PAIR) do
  local e = BP.get(name)
  if e and not BP.is_armed(name) then
    local ok = BP.on(name, function(entry) record(entry, frame) end)
    if ok then armed_total = armed_total + 1 end
  end
  if e then L(string.format("# variant probe: %s @ 0x%06X", name, e.address)) end
end

L(string.format("# total armed: %d", armed_total))
L("# ---- hits (frame, name) ----")

-- Drive P1 through a repeating pattern that includes quarter-circle-forward +
-- punch on the ground and again after a jump, since that is the input that
-- produces Soul Fist for Morrigan. Buttons are discovered rather than guessed,
-- the same way objtap_varied_state.lua does it, so a naming difference shows up
-- as a logged warning instead of a silent no-op.
local KEYS = {}
do
  local ok, t = pcall(joypad.get, 1)
  if ok and type(t) == "table" then
    local names = {}
    for k in pairs(t) do names[#names + 1] = k end
    table.sort(names)
    local want = {
      down = "Down", right = "Right", left = "Left", up = "Up",
      lp = "Weak Punch", mp = "Medium Punch", hp = "Strong Punch",
    }
    for role, suffix in pairs(want) do
      for _, n in ipairs(names) do
        if n:sub(-#suffix) == suffix and n:find("p1") then KEYS[role] = n; break end
      end
      if not KEYS[role] then
        for _, n in ipairs(names) do
          if n:sub(-#suffix) == suffix then KEYS[role] = n; break end
        end
      end
    end
  else
    L("# joypad.get(1) unavailable: " .. tostring(t))
  end
end

-- qcf+P on the ground, then jump and qcf+P in the air; idle between so the
-- inputs aren't swallowed by the previous move's recovery.
local PROGRAM = {
  {12, {}},
  {3, {"down"}}, {3, {"down", "right"}}, {3, {"right"}}, {3, {"right", "lp"}},
  {40, {}},
  {3, {"down"}}, {3, {"down", "right"}}, {3, {"right"}}, {3, {"right", "hp"}},
  {40, {}},
  {6, {"up"}},                      -- jump
  {3, {"down"}}, {3, {"down", "right"}}, {3, {"right"}}, {3, {"right", "lp"}},
  {50, {}},
}

local step, step_frame = 1, 0
local function drive()
  if not next(KEYS) then return end
  local entry = PROGRAM[step]
  if not entry then step, step_frame = 1, 0; entry = PROGRAM[1] end
  local set = {}
  for _, role in ipairs(entry[2]) do
    if KEYS[role] then set[KEYS[role]] = true end
  end
  pcall(joypad.set, set)
  step_frame = step_frame + 1
  if step_frame >= entry[1] then step, step_frame = step + 1, 0 end
end

emu.registerafter(function()
  frame = frame + 1
  drive()
  if frame >= FRAMES then
    L("# ---- SUMMARY ----")
    if #order == 0 then
      L("# NO HITS. Either the addresses never executed, or arming does not work.")
    end
    for _, name in ipairs(order) do
      local h = hits[name]
      L(string.format("#   %-34s 0x%06X  x%-5d first=%d last=%d",
        name, h.address, h.count, h.first, h.last))
    end
    local g, a = hits[PAIR[1]], hits[PAIR[2]]
    L("# ---- variant question ----")
    if g and a then
      L("# BOTH Soul Fist entries fired -> table is indexed per VARIANT (confirmed)")
    elseif g or a then
      L("# only one Soul Fist entry fired -> inconclusive; the other input never landed")
    else
      L("# neither Soul Fist entry fired -> Morrigan not in play, or input never landed")
    end
    L("BP_LIVE_DONE")
    BP.disarm_all()
    emu.registerafter(nil)
  end
end)
