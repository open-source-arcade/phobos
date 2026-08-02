--[[
  Find the transient that made css_make_savestate think it had already arrived.

  css_cursor_watch proved the cursor is completely stable once CSS is up --
  0 changes across 720 frames with nothing pressed. But css_make_savestate read
  slot 0x01 in its to_css phase and 0x05 on the very next frame, concluding it
  had reached the target "after 0 taps". Both cannot be true of the same steady
  address, so the odd read must land in the one window css_cursor_watch does not
  sample: the frames right around on_css() first becoming true. That probe
  starts recording AFTER the transition; this one records straight through it.

  Logs every frame rather than bucketing, because a single-frame glitch is
  exactly what is being hunted and any aggregation would hide it.

  RUN:
    lemalta test --lua /home/nbee/dev/anita/phobos/scripts/probes/css/css_transient.lua \
      --log css_transient.log --marker CSS_TRANSIENT_DONE --timeout 260
]]

local MemoryMap = require 'scripts.state.memory-map'
local GamePhase = require 'scripts.state.game-phase'
local Dev       = require 'scripts.dev.harness'

local run = Dev.begin{
  title = "cursor across the CSS transition, frame by frame",
  log = "css_transient.log",
  marker = "CSS_TRANSIENT_DONE",
  require = { in_match = true },
}
if not run then return end
local log = run.log

local P1, P2 = MemoryMap.P1_BASE, MemoryMap.P2_BASE
local CUR = MemoryMap.Player.CHAR_SEL_CURSOR

local function p1cur() return memory.readbyte(P1 + CUR) end
local function p2cur() return memory.readbyte(P2 + CUR) end

local TRIGGER_AT = 60
local WATCH_FOR  = 420

local triggered, first_css_frame = false, nil
local rows, distinct_p1 = {}, {}
local prev = nil

emu.registerafter(function()
  run.frame = run.frame + 1
  Dev.release_all()

  if run.frame == TRIGGER_AT then
    log("# forcing return to character select; recording every frame from here")
    memory.writebyte(MemoryMap.SYSTEM_BASE + MemoryMap.Match.RETURN_TO_CSS_TRIGGER, 0x0C)
    triggered = true
    return
  end
  if not triggered then return end

  local css, a, b = GamePhase.on_css(), p1cur(), p2cur()
  distinct_p1[a] = (distinct_p1[a] or 0) + 1

  if css and not first_css_frame then
    first_css_frame = run.frame
    log(string.format("# on_css() first true at frame %d (P1cur=0x%02X P2cur=0x%02X)",
        run.frame, a, b))
  end

  -- Record only where something CHANGES, so the log is the transition itself
  -- rather than hundreds of identical lines.
  local key = string.format("%s/%02X/%02X", tostring(css), a, b)
  if key ~= prev then
    rows[#rows + 1] = string.format("#   f%-5d on_css=%-5s P1cur=0x%02X P2cur=0x%02X",
      run.frame, tostring(css), a, b)
    prev = key
  end

  if triggered and run.frame >= TRIGGER_AT + WATCH_FOR then
    log("# --- every distinct state, in order ---")
    for _, r in ipairs(rows) do log(r) end

    log("# --- P1 cursor values seen, with frame counts ---")
    local vals = {}
    for v in pairs(distinct_p1) do vals[#vals + 1] = v end
    table.sort(vals)
    for _, v in ipairs(vals) do
      log(string.format("#   0x%02X seen on %d frame(s)", v, distinct_p1[v]))
    end

    Dev.check(run, #vals >= 1, "recorded at least one cursor value")
    Dev.check(run, first_css_frame ~= nil, "on_css() became true during the window")
    -- The question this run exists to answer.
    Dev.check(run, #vals == 1,
      string.format("P1 cursor took exactly ONE value across the transition "
                    .. "(saw %d) -- more means a real transient", #vals))
    Dev.finish(run)
    emu.registerafter(nil)
  end
end)
