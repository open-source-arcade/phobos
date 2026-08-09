--[[
  The few lines that bind scripts/state/tape-marks.lua to the running machine,
  plus the readout rows the "VSAV Readout" tab draws.

  Everything that DECIDES anything is in tape-marks.lua and is pure. This is the
  adapter, and it is deliberately thin -- the phase-strip/phase-model and
  scrub/scrub-live pattern, for the reason those files give: a rule that can
  only be checked by running the emulator is a rule that will not be checked.

  ---------------------------------------------------------------------------
  WHY THE LIST IS A READOUT TAB AND NOT A NEW WINDOW, A NEW BAND OR NEW INK.
  ---------------------------------------------------------------------------

  Four surfaces were available and three of them cost something this repo has
  already decided not to spend:

    the margin band   is where the tape is, and it is the obvious home. It is
                      also 25px per chip line out of a budget that ALREADY drops
                      13 chips at the 104px grant, and another session is
                      spending 129 -> 154 on `jumped`/`launched` today. A list
                      is not a chip, so it would need band height of its own.
    over the game     `PhaseStrip.draw_on_game` is false by default precisely
                      because two full-height blocks over the fighters were
                      "unusable" in the user's own words. Twelve lines of 26px
                      hires text is 312px of play area.
    a new ImGui window  `imgui.Begin` is bound with no flags (lua_imgui.cpp:173),
                      so every Lua window has a collapse arrow and ImGui
                      persists collapsed-by-name. scripts/ui/scrub-readout.lua
                      exists BECAUSE the deck was collapsed in every screenshot
                      taken on 2026-08-08 and its answer could not be read.
    the Readout tab   costs the play area ZERO pixels, is already fed once per
                      frame by scripts/state/video/publish.lua, already has a
                      grouping mechanism, already reports its own dropped and
                      truncated rows on a banner, and already has a precedent
                      appending a feature's rows to it (WakeupScenario).

  So this publishes rows and nothing else. Alt+L opens the second window; the
  tab is named "VSAV Readout" and the rows are grouped under "Tape marks". The
  panels are ImGui docks the user can rearrange, so find the tab by NAME rather
  than by position -- see CLAUDE.md on why "the 8th tab" was wrong twice.

  ---------------------------------------------------------------------------
  THE JUMP, AND WHAT IT IS NOT ALLOWED TO BE.
  ---------------------------------------------------------------------------

  A jump goes through `ScrubLive.seek(player, off)` and nothing here reimplements
  it. That function is the announce -> seek -> retract-on-failure -> republish ->
  pause sequence, and every one of those steps closes a defect written up in its
  own header. A second copy here would be the most delicate sequence in the
  feature, maintained twice.

  WHICH SEAT: 0, and either would do. `scrub-live.lua`'s own header settles it --
  "reachability is a fact about the machine, so both lists carry the same frame
  stamps over the same offsets. Inventing a merge here would invent a case where
  they can disagree."

  *** WHAT THIS CANNOT DO, STATED PLAINLY RATHER THAN WORKED AROUND. ***

  `ScrubLive.seek` takes a tick OFFSET and resolves it through
  `PhaseFeed.recent(player)`, so it can only reach a mark that is still on the
  100-tick history ring. A mark older than that is real, is listed, and is
  reported `no stamp` -- and it cannot be jumped to from here even when the
  rewind ring plainly still holds that moment, because there is no entry point
  that takes a FRAME.

  The fix is one function in scripts/state/scrub-live.lua (a `seek_frame` beside
  `seek`) plus a `cframe` on each event record in scripts/state/phase-feed.lua,
  and BOTH ARE DELIBERATELY NOT DONE HERE: scrub-live.lua is another session's
  file today. It is written up in fbneo-rr/TODO.md under "Thread: tape marks".
]]

local TapeMarks = require 'scripts.state.tape-marks'
local PhaseFeed = require 'scripts.state.phase-feed'
local ScrubLive = require 'scripts.state.scrub-live'
-- THE ONE EDGE FROM state/ TO ui/, AND IT ONLY GOES ONE WAY.
--
-- This module reads the strip's live filter (`PhaseStrip.filters`) and PUSHES
-- the highlight back into `PhaseStrip.marked`. It does not export anything the
-- strip requires, and the strip requires nothing from here -- if it pulled the
-- highlight instead, phase-strip -> tape-marks-live -> phase-strip would be a
-- require cycle, and a cycle resolved by a function-local require is exactly
-- the shape that stopped the whole strip drawing on 2026-08-08
-- (scrub-live.lua's header, "AT THE TOP, and it must stay here").
--
-- The push is also what keeps ONE filter. Rebuilding the filter here from
-- `Margin.hidden_kinds()` would be a second reader of the checkboxes, and two
-- readers is how the list and the tape come to hide different things.
local PhaseStrip = require 'scripts.ui.phase-strip'

local MarksLive = {}

-- WHICH SEAT'S CELLS ARE READ for reachability. See the header: not a choice
-- between two answers, because there is only one.
MarksLive.CELL_PLAYER = 0

-- Observability, the ScrubClick/TransportRows discipline: `builds` rising is
-- "this ran", which is a DIFFERENT fact from `last.marks` being non-empty,
-- which is "there was something to list". A probe that cannot tell those apart
-- reads a quiet match as a broken list.
MarksLive.builds = 0
MarksLive.last = nil
MarksLive.last_error = nil

--[[
  sample() -> the opts table `TapeMarks.build` consumes

  ONE INSTANT'S READINGS. Every binding is type-tested before it is called, so
  this degrades to an empty list on an older build rather than raising inside a
  per-frame publish path.

  THE FILTER IS THE TAPE'S OWN. `PhaseStrip.filters.hide` is rebuilt every draw
  from `Margin.hidden_kinds()` -- the shell's Input Viewer checkboxes -- so
  reading it here means the list and the tape are switched by one control. A
  second checkbox is what this avoids; see tape-marks.lua's header.
]]
function MarksLive.sample()
  local cells = PhaseFeed.recent(MarksLive.CELL_PLAYER)
  local current = nil
  if type(rewind) == "table" and type(rewind.current) == "function" then
    local ok, c = pcall(rewind.current)
    if ok then current = c end
  end
  return {
    events = { [0] = PhaseFeed.recent_events(0),
               [1] = PhaseFeed.recent_events(1) },
    cells  = cells,
    ring   = ScrubLive.ring(),
    current = current,
    shown  = function(kind)
      return PhaseStrip.shown_label(kind, PhaseStrip.filters or {})
    end,
  }
end

-- The list as of now. Cached on `MarksLive.last` so the readout and the tape's
-- highlight are the SAME list rather than two builds a frame apart -- which is
-- the "surface computing its own figure" failure phase-strip's advantage_text
-- was pulled out of the drawing to prevent.
function MarksLive.build()
  local ok, st = pcall(function() return TapeMarks.build(MarksLive.sample()) end)
  if not ok then
    -- A path that raises every frame and is silent about it looks exactly like
    -- a path that never ran, and those need different fixes.
    MarksLive.last_error = tostring(st)
    return nil
  end
  MarksLive.last_error = nil
  MarksLive.builds = (MarksLive.builds or 0) + 1
  MarksLive.last = st
  -- PUSHED, not pulled -- see the require note at the top. The strip reads this
  -- table on its next draw; an empty one is a real answer ("nothing to mark")
  -- and is why this is assigned unconditionally rather than only when there is
  -- a cursor. A stale highlight left standing over a mark the filter has since
  -- removed is the frozen-projection hazard, one layer up.
  PhaseStrip.marked = TapeMarks.highlight(st)
  return st
end

-- WHICH HOTKEY SLOT THE JUMP IS ON. Restated in one place so the registration
-- (scripts/hooks/hotkeys.lua) and the help row cannot name different keys.
MarksLive.JUMP_SLOT = 5

--[[
  key_text() -> string | nil

  WHAT TO PRESS, ASKED OF THE EMULATOR rather than written down.

  `input.gethotkey(slot)` reports `binding`, `chord` and `chordactive`, and
  `HotkeyBindings.describe` turns those into a sentence -- returning nil, never
  "", for a slot nothing reaches. That distinction is the whole value: the seven
  existing hotkeys are undiscoverable precisely because the only documentation
  possible was a hand-written string nothing could check, and four of them are
  documented nowhere a player can see (docs/settings-inventory.md §6.3).

  A literal "Alt+5" here would be that same unverifiable string. It would also
  be WRONG on the other romset: `config/games/vsav.ini` binds slots 1-4 and
  `vsavj.ini` binds none, so the answer differs by which file the build loaded.
]]
function MarksLive.key_text()
  if type(input) ~= "table" or type(input.gethotkey) ~= "function" then
    return nil
  end
  local ok, info = pcall(input.gethotkey, MarksLive.JUMP_SLOT)
  if not ok then return nil end
  local HotkeyBindings = require 'scripts.core.hotkey-bindings'
  return HotkeyBindings.describe(info)
end

-- The rows the "VSAV Readout" tab renders, ready to append -- the same shape
-- and the same contract as WakeupScenario.readout_rows.
--
-- IT RETURNS ROWS EVEN WHEN NOTHING HAS HAPPENED, and that is how a user finds
-- out the feature exists at all. `TapeMarks.rows` words the empty cases.
function MarksLive.readout_rows()
  local st = MarksLive.build()
  if not st then return {} end
  st.key = MarksLive.key_text()
  st.last_jump = MarksLive.last_jump
  return TapeMarks.rows(st)
end

-- The set of tick offsets the tape should mark, for `PhaseStrip.layout`'s sixth
-- argument. Reads the CACHED build rather than making another: the highlight
-- must be on the row the list is showing, and two builds a frame apart could
-- disagree about which mark the cursor is on.
function MarksLive.highlight()
  return TapeMarks.highlight(MarksLive.last)
end

--[[
  jump_back() -> plan-shaped table

  Walk one transition into the past. Returns whatever `ScrubLive.seek` returned,
  or a refusal in the same shape -- `{ ok, action, message }` -- so a caller has
  one thing to read rather than two.

  RE-BUILT RATHER THAN READ FROM THE CACHE, because this is the one path that
  ACTS: the cache is whatever the last publish saw, and acting on a stale
  reachability verdict is how a jump lands somewhere nobody pointed.
]]
function MarksLive.jump_back()
  local st = MarksLive.build()
  if not st then
    return { ok = false, action = "refuse", message = "the marks list is unavailable" }
  end
  local i, skipped = TapeMarks.previous(st.marks, st.playhead)
  if not i then
    return { ok = false, action = "refuse",
             message = (skipped > 0)
               and ("no reachable transition further back (%d unstamped)"):format(skipped)
               or "no transition further back on the tape" }
  end
  local plan = ScrubLive.seek(MarksLive.CELL_PLAYER, st.marks[i].at)
  plan.mark = st.marks[i]
  plan.skipped = skipped
  return plan
end

-- Back to nothing. No arguments, for `PhaseFeed.reset`'s reason: a reset that
-- can be parameterised is a reset that can leave a fixture behind.
function MarksLive.reset()
  MarksLive.builds, MarksLive.last, MarksLive.last_error = 0, nil, nil
end

return MarksLive
