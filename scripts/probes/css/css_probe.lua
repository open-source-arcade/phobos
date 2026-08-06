--[[
  Derive a reliable "are we on the character-select screen" detector.

  gameState.lua has match_begun() (P1 and P2 CHAR_ACTIVE both == 1), but its
  negation is NOT "on CSS" -- that is equally true on the title screen, in
  attract mode, and on any menu. A real detector has to distinguish CSS from
  both of those, not just from a running match.

  Method: sample a bank of candidate addresses during a live match, then write
  RETURN_TO_CSS_TRIGGER (0x0C to SYSTEM_BASE+0x005) to force the game back to
  character select, let it settle, and sample again. Any address that differs
  consistently between the two states is a candidate signal; the ones that hold
  steady WITHIN each state are the usable ones.

  A/B from a single run on purpose: comparing two separate runs would confound
  the state change with anything else that differs between launches.

  RUN:
    lemalta test --alongside --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_probe.lua \
      --log css_probe.log --marker CSS_PROBE_DONE --timeout 200

  Log lands at scripts/probes/css/css_probe.log.

  ONE Dev.check, and it is also the NON-VACUITY check: "at least one address
  separates in-match from character-select". It reads 0 as failure, so a run
  that sampled nothing or never left the match fails instead of passing
  silently. It says nothing about WHICH addresses, so the evidence is the
  "--- separation ---" block, not the SUMMARY line.

  EXPECT: SUMMARY: 1 passed, 0 failed, with TEN `SEPARATES` lines --
  P1_CHAR_ACTIVE, P2_CHAR_ACTIVE, P1_CHAR_SEL_CURSOR, P2_CHAR_SEL_CURSOR,
  P1_CHARSELECT_TIMER, P1_ANIM_FRAME_PTR, P2_ANIM_FRAME_PTR, P1_ACTION_STATE,
  CURRENT_STAGE, ROUND_TIMER.

  [MEASURED] dev-scripts/css_probe.log, 2026-07-26, P1=Demitri P2=Morrigan.
  That log predates the move of these probes out of dev-scripts/ and is
  gitignored, so it may not be on your disk; a fresh run writes beside this
  script instead. The shape it recorded:

    in match   CHAR_ACTIVE 0x01/0x01, cursors 0x00/0x00, ANIM_FRAME_PTR live
               (12 and 14 distinct values), CURRENT_STAGE 0x08, ROUND_TIMER
               0x60..0x63
    on CSS     CHAR_ACTIVE 0x00/0x00, cursors 0x01/0x05, both ANIM_FRAME_PTRs
               0x00000000, CURRENT_STAGE 0x00, ROUND_TIMER 0x00

  P1_CHAR_ID and P2_CHAR_ID do NOT separate -- 0x01/0x05 in both states. That
  is exactly why GamePhase.on_css() is built from CHAR_ACTIVE and the anim
  pointer rather than from the character ids, and it is the phase-dependent
  address rule in miniature: on CSS the id byte describes a highlight, in a
  match it describes a fighter. (Same rule, sharper: cursor 0x0B is Random
  Select here and Zabel as a mid-match char_id --
  MemoryMap.CharSelect.RANDOM_SLOT.)

  FAIL LOOKS LIKE: `usable = 0` -- nothing separates, which means the CSS
  trigger did not fire and both windows sampled the same state; LOGICAL_FRAME
  appearing among the separators (a free-running counter separating is an
  artefact of the sampling windows, not a detector); ANIM_FRAME_PTR still
  non-zero in the AFTER block, or CURRENT_STAGE non-zero there, both of which
  mean the run never actually left the match and the ten SEPARATES lines are
  measuring nothing.
]]

local MemoryMap = require 'scripts.state.memory-map'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "character-select detector: in-match vs CSS",
  log = "css_probe.log",
  marker = "CSS_PROBE_DONE",
  require = { in_match = true },   -- must START in a match for the A/B to mean anything
}
if not run then return end
local log = run.log

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local SYS = MemoryMap.SYSTEM_BASE

-- Candidates, named so the log reads as evidence rather than raw addresses.
local PROBES = {
  {"P1_CHAR_ACTIVE",   P1 + MemoryMap.Player.CHAR_ACTIVE,     "byte"},
  {"P2_CHAR_ACTIVE",   P2 + MemoryMap.Player.CHAR_ACTIVE,     "byte"},
  {"P1_CHAR_SEL_CURSOR", P1 + MemoryMap.Player.CHAR_SEL_CURSOR, "byte"},
  {"P2_CHAR_SEL_CURSOR", P2 + MemoryMap.Player.CHAR_SEL_CURSOR, "byte"},
  {"P1_CHARSELECT_TIMER", P1 + MemoryMap.Player.CHARSELECT_TIMER, "byte"},
  {"P1_CHAR_ID",       P1 + MemoryMap.Player.CHAR_ID,         "byte"},
  {"P2_CHAR_ID",       P2 + MemoryMap.Player.CHAR_ID,         "byte"},
  {"P1_ANIM_FRAME_PTR", P1 + MemoryMap.Player.ANIM_FRAME_PTR, "dword"},
  {"P2_ANIM_FRAME_PTR", P2 + MemoryMap.Player.ANIM_FRAME_PTR, "dword"},
  {"P1_ACTION_STATE",  P1 + MemoryMap.Player.ACTION_STATE,    "byte"},
  {"P1_AIR_STATE",     P1 + MemoryMap.Player.AIR_STATE,       "byte"},
  {"CURRENT_STAGE",    SYS + MemoryMap.Match.CURRENT_STAGE,   "byte"},
  {"ROUND_TIMER",      SYS + MemoryMap.Match.ROUND_TIMER,     "byte"},
  {"LOGICAL_FRAME",    SYS + MemoryMap.Match.LOGICAL_FRAME_COUNTER, "byte"},
}

local function read(p)
  if p[3] == "dword" then return memory.readdword(p[2]) end
  return memory.readbyte(p[2])
end

-- Sample repeatedly and record the set of distinct values, so a field that
-- merely ticks (a timer, a frame counter) is visibly different from one that
-- holds a steady state value.
local function new_sample()
  local s = {}
  for _, p in ipairs(PROBES) do s[p[1]] = {} end
  return s
end

local function take(s)
  for _, p in ipairs(PROBES) do
    local v = read(p)
    s[p[1]][v] = (s[p[1]][v] or 0) + 1
  end
end

local function summarise(s, name)
  log("# --- " .. name .. " ---")
  for _, p in ipairs(PROBES) do
    local vals, n = {}, 0
    for v in pairs(s[p[1]]) do n = n + 1; vals[#vals + 1] = v end
    table.sort(vals)
    local shown = {}
    for i = 1, math.min(#vals, 4) do
      shown[i] = (p[3] == "dword") and string.format("0x%08X", vals[i])
                                   or string.format("0x%02X", vals[i])
    end
    log(string.format("#   %-20s distinct=%-3d %s%s", p[1], n,
        table.concat(shown, " "), n > 4 and " ..." or ""))
  end
end

local MATCH_UNTIL   = 240
local TRIGGER_FRAME = 260
local SETTLE_UNTIL  = 620
local CSS_UNTIL     = 900

local in_match_s, css_s = new_sample(), new_sample()
local triggered = false

emu.registerafter(function()
  run.frame = run.frame + 1

  if run.frame <= MATCH_UNTIL then
    take(in_match_s)

  elseif run.frame == TRIGGER_FRAME and not triggered then
    triggered = true
    log("# forcing return to character select "
        .. string.format("(write 0x0C -> 0x%06X)",
                         SYS + MemoryMap.Match.RETURN_TO_CSS_TRIGGER))
    memory.writebyte(SYS + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)

  elseif run.frame > SETTLE_UNTIL and run.frame <= CSS_UNTIL then
    take(css_s)

  elseif run.frame > CSS_UNTIL then
    summarise(in_match_s, "IN MATCH")
    summarise(css_s, "AFTER CSS TRIGGER")

    -- Report which probes actually separate the two states. A field that never
    -- overlaps between them is a usable detector; one that overlaps is not,
    -- however suggestive its name.
    log("# --- separation ---")
    local usable = 0
    for _, p in ipairs(PROBES) do
      local overlap = false
      for v in pairs(css_s[p[1]]) do
        if in_match_s[p[1]][v] then overlap = true; break end
      end
      local a, b = next(in_match_s[p[1]]) ~= nil, next(css_s[p[1]]) ~= nil
      if a and b and not overlap then
        usable = usable + 1
        log("#   SEPARATES  " .. p[1])
      end
    end
    Dev.check(run, usable > 0,
      "at least one address separates in-match from character-select")
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
