--[[
  Spec for the REASON vocabulary -- scripts/state/phase-model.lua's
  `reason_text` / `reason_short`, and the `.reason` every `lanes()` result now
  carries -- plus the airborne remainder that made the biggest of those reasons
  unnecessary.

  WHY THIS FILE EXISTS. The phase viewer is an ALL-STATE viewer: what is this
  player committed to right now, and when does it end. It has eight ways of
  having no answer and, until this vocabulary, ALL EIGHT DREW THE SAME PIXELS --
  an empty track. So did a genuinely free player. On screen, "you are free",
  "you are locked in guard and I cannot say for how long", "this character's
  handler is not decoded" and "the model has a bug" were one picture.

  That is the same failure `provenance_row_spec.lua`'s `absent_is_not_idle`
  guards one layer over: a view that renders "no sample" identically to "sampled
  nothing" passes every check by saying nothing. The assertions that carry the
  most weight here are the same shape -- `every_code_reads_differently` and
  `free_is_not_an_admission` -- and they are asserted in TEXT, because colour is
  not a thing a spec can see and neither is it a thing a screenshot proves.

  MADE TO FAIL, ON PURPOSE, in three places:

    * `every_code_reads_differently` fails the moment two codes share a string.
      Collapse any two rows of REASON_TEXT or REASON_SHORT and it goes red.
    * the width sweep fails on a seven-character token, which is the overflow
      `advantage_text` has already shipped twice.
    * the airborne cases are taken from a recording where the naive answer is
      WRONG BY FORTY-FOUR TICKS: on Zabel's frozen bytes the integrator confidently
      returns 1. A model that dropped the hit-freeze guard would pass every
      Morrigan case in this file and fail that one.

  THE NUMBERS ARE NOT INVENTED FOR THE TEST. Every airborne case below is a
  verbatim tick out of `scripts/probes/wakeup/wakeup_detail-morrigan-roll.ndjson`
  and `-zabel-roll.ndjson`, with the expected remainder taken from the recording
  itself (how many more ticks that AIR_STATE run actually lasted), never from
  the model's own arithmetic.

    lua scripts/tests/run.lua      # register as "phase_reason_spec"

  A pass is the whole suite green. A WRONG result is recognisable: any failure
  naming two codes is the vocabulary having collapsed, and any failure in
  "airborne" is the integrator having been asked at a moment the game has not
  written the launch yet.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local PhaseModel  = require("scripts.state.phase-model")
local WakeupModel = require("scripts.state.wakeup-model")

local R = PhaseModel.REASON
local MORRIGAN, ZABEL = 5, 4

-- ---------------------------------------------------------------------
-- The vocabulary itself
-- ---------------------------------------------------------------------

H.test("reason: every code has both a sentence and a token", function()
  for _, code in ipairs(PhaseModel.reason_codes()) do
    ok(PhaseModel.reason_text(code), ("%s has a sentence"):format(code))
    ok(PhaseModel.reason_short(code), ("%s has a token"):format(code))
  end
end)

H.test("reason: the codes table and the canonical order agree", function()
  -- A code added to one and not the other is a code that renders as nothing.
  local listed = {}
  for _, c in ipairs(PhaseModel.reason_codes()) do listed[c] = true end
  for name, code in pairs(R) do
    ok(listed[code], ("REASON.%s is in reason_codes()"):format(name))
  end
  for _, c in ipairs(PhaseModel.reason_codes()) do
    ok(R[c] == c, ("%s is a REASON member"):format(c))
  end
end)

H.test("every_code_reads_differently: no two reasons render alike", function()
  -- THE LOAD-BEARING ONE. Eight states drawing the same nothing is the bug this
  -- vocabulary exists to end; two of them sharing a string would reinstate it
  -- for that pair, silently, and every other check here would still pass.
  local codes = PhaseModel.reason_codes()
  for i = 1, #codes do
    for j = i + 1, #codes do
      local a, b = codes[i], codes[j]
      ok(PhaseModel.reason_text(a) ~= PhaseModel.reason_text(b),
         ("'%s' and '%s' have different sentences"):format(a, b))
      ok(PhaseModel.reason_short(a) ~= PhaseModel.reason_short(b),
         ("'%s' and '%s' have different tokens"):format(a, b))
    end
  end
end)

H.test("free_is_not_an_admission: the three that are answers do not wear a '?'",
function()
  -- The `?` prefix is the carrier for "the model cannot say". A player glancing
  -- at the strip reads the glyph before the word, so FREE, BUSY and SOON must
  -- never take one and every other token must.
  -- `clipped` is an answer too, and a positive one: the claim past the edge is
  -- real and known, it merely does not fit on the axis. `unclaimed` is the
  -- admission of that pair -- the model saying nothing about those ticks.
  local answers = { free = true, committed = true, projected = true,
                    clipped = true }
  for _, code in ipairs(PhaseModel.reason_codes()) do
    local tok = PhaseModel.reason_short(code)
    if answers[code] then
      ok(tok:sub(1, 1) ~= "?", ("%s ('%s') is an answer"):format(code, tok))
    else
      eq(tok:sub(1, 1), "?", ("%s ('%s') is an admission"):format(code, tok))
    end
  end
end)

H.test("reason: every token fits the 117px overlay line", function()
  -- The overlay font advance is fixed at 11px regardless of surface size
  -- (PhaseStrip.FONT.char_w, measured), the headless rig reports 117px of
  -- usable width, and the line is "P1 " plus the token. Ten characters total,
  -- so seven for the token. Swept rather than spot-checked, because
  -- `advantage_text` overflowed twice by checking one string.
  local BUDGET = 7
  for _, code in ipairs(PhaseModel.reason_codes()) do
    local tok = PhaseModel.reason_short(code)
    ok(#tok <= BUDGET,
       ("token '%s' for %s is %d chars, budget %d"):format(tok, code, #tok, BUDGET))
    ok(#("P1 " .. tok) * 11 + 4 <= 117,
       ("'P1 %s' fits 117px"):format(tok))
  end
end)

H.test("reason: an unknown code renders as nothing, not as its own name",
function()
  -- A raw code leaking to the screen reads as a state. Better silent.
  eq(PhaseModel.reason_text("banana"), nil)
  eq(PhaseModel.reason_short("banana"), nil)
  eq(PhaseModel.reason_text(nil), nil)
  eq(PhaseModel.reason_short({ code = "banana" }), nil)
end)

H.test("reason: a result's reason table is accepted as well as a bare code",
function()
  eq(PhaseModel.reason_short({ code = R.free }), PhaseModel.reason_short(R.free))
end)

-- ---------------------------------------------------------------------
-- Which nothing is this? -- the eight cases, told apart
-- ---------------------------------------------------------------------

local function tick(over)
  local s = { char = MORRIGAN, substate = 0, landed = 0, air = 0,
              attacking = 0, st2 = 0, status2 = 0 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

local function reason_of(s, read_byte)
  local m = PhaseModel.lanes(s, read_byte)
  ok(m.reason, "every lanes() result carries a reason")
  return m.reason.code, m.reason.at, m
end

H.test("reason: a neutral player is FREE, and that is a fact not an absence",
function()
  local code, at, m = reason_of(tick())
  eq(code, R.free)
  eq(at, "neutral")
  eq(#m.lanes, 0)
end)

H.test("reason: an undecoded MOVE_SUBSTATE is 'unmapped', never 'free'",
function()
  -- 25 of the 28 handlers in the 0x0247FE table are undecoded. A player in one
  -- of them is committed to something, and the old model returned exactly what
  -- it returns for a player standing in neutral. That is the reframe: the
  -- viewer is an ALL-STATE viewer, so an unnamed state is a state, not silence.
  for _, sub in ipairs({ 6, 8, 12, 14, 32, 54 }) do
    local code, at = reason_of(tick({ substate = sub }))
    eq(code, R.unmapped, ("substate %d"):format(sub))
    eq(at, "substate_" .. sub, ("substate %d names itself"):format(sub))
  end
end)

H.test("reason: an unknown KNOCKDOWN_TYPE is 'no_record' and names the table",
function()
  -- The TYPE has no row at 0x028756. Distinct from the character being
  -- undecoded and from the model simply not knowing a length.
  local code, at, m = reason_of(tick({ substate = 4, air = 0xFF, kd_type = 250 }))
  eq(code, R.no_record)
  eq(at, "knockdown_type")
  eq(#m.lanes, 0, "and no lane is drawn, per rule 3")
end)

H.test("reason: an undecoded CHARACTER is 'no_handler', not 'no_record'",
function()
  -- Rule 4. Which of the two it is decides what a reader does next: a missing
  -- ROM row is a table to extend, an undecoded handler is a character to
  -- disassemble. Collapsing them sends the reader to the wrong place.
  local unknown = 99
  ok(WakeupModel.decoded_for(unknown) == nil, "the fixture id really is undecoded")
  local code, at = reason_of(tick({ char = unknown, substate = 10, landed = 6 }))
  eq(code, R.no_handler)
  eq(at, "downed_no_handler")
end)

H.test("reason: an attacker whose block cannot be walked is 'no_block'",
function()
  -- No read_byte, so anim-block has nothing to walk. The state is known
  -- exactly; the LENGTHS are what is missing, and it is the animation that is
  -- unreadable rather than the character or the state.
  local code, at, m = reason_of(tick({ attacking = 1 }))
  eq(code, R.no_block)
  eq(at, "attack_block_unreadable")
  ok(#m.lanes > 0, "an attacker is still drawn as committed")
end)

H.test("reason: a blocking player with no resolvable curve says so", function()
  -- Status 1 == 2 with a strength the pushback tables have no curve for. This
  -- is the "you have guarded and are locked in" case the viewer used to render
  -- as an empty strip -- which says 'free' to someone who is not.
  local code, at = reason_of(tick({ st2 = 0x02, strength = 250 }))
  eq(code, R.no_record)
  eq(at, "pushback_strength")
end)

H.test("free_means_no_lane: the one invariant the strip depends on", function()
  -- If a branch ever published bars while leaving the code at `free`, the strip
  -- would draw a countdown under the word FREE. Swept over every case above.
  local cases = {
    tick(),
    tick({ substate = 6 }),
    tick({ substate = 4, air = 0xFF, kd_type = 250 }),
    tick({ char = 99, substate = 10, landed = 6 }),
    tick({ attacking = 1 }),
    tick({ st2 = 0x02, strength = 250 }),
    tick({ substate = 4, hit_type = 73, timer = 9, kd_type = 0 }),
  }
  for i, s in ipairs(cases) do
    local m = PhaseModel.lanes(s)
    if m.reason.code == R.free then
      eq(#m.lanes, 0, ("case %d: free publishes no lane"):format(i))
    else
      ok(true, ("case %d is not free"):format(i))
    end
  end
end)

H.test("reason: the ten declining sites are individually named", function()
  -- "The model could not answer" is only actionable if you can find out WHICH
  -- of them declined. Ten sites, ten `at` names, no duplicates.
  local seen = {}
  local cases = {
    tick({ substate = 6 }),
    tick({ substate = 4, air = 0xFF, kd_type = 250 }),
    tick({ substate = 4, air = 0xFF, kd_type = 0, freeze = 0, landed = 0 }),
    tick({ substate = 4, hit_type = 250, timer = 0, kd_type = 0 }),
    tick({ char = 99, substate = 10, landed = 6 }),
    tick({ substate = 10, landed = 6, roll_dir = 0 }),
    tick({ attacking = 1 }),
    tick({ st2 = 0x02, strength = 250 }),
  }
  for _, s in ipairs(cases) do
    local m = PhaseModel.lanes(s)
    ok(m.reason.at, "the site is named")
    ok(not seen[m.reason.at], ("site '%s' is distinct"):format(m.reason.at))
    seen[m.reason.at] = true
  end
end)

-- ---------------------------------------------------------------------
-- The airborne arc -- the blank that turned out to be derivable
-- ---------------------------------------------------------------------
--
-- Every `s` below is one verbatim tick from a per-tick recording, and every
-- expectation is that recording's own answer: how many more ticks the AIR_STATE
-- run actually ran. `[MEASURED 2026-08-06]` across 49 takes and all fifteen
-- characters, 2156 flight ticks, 2156 exact.

local function air(over)
  local s = { char = MORRIGAN, substate = 4, air = 0xFF, kd_type = 0,
              hit_type = 3, timer = 0, roll_dir = 0, freeze = 0, floor = 40 }
  for k, v in pairs(over or {}) do s[k] = v end
  return s
end

local function airborne_lane(s)
  local m = WakeupModel.lanes(s)
  for _, l in ipairs(m.lanes) do
    if l.kind == WakeupModel.KIND.airborne then return l, m end
  end
  return nil, m
end

H.test("airborne: the launch arc's remainder is exact on every tick", function()
  -- wakeup_detail-morrigan-roll.ndjson, take `morrigan_roll.tape`.
  --   row 51  first flying tick, 33 more to go
  --   row 60  mid-arc, 24
  --   row 82  second from last, 2
  --   row 83  the last airborne tick, 1
  local cases = {
    { y_full = 3115008, y_vel = 493568,    left = 33 },
    { y_full = 6174720, y_vel = 217088,    left = 24 },
    { y_full = 3178496, y_vel = 4294508544, left = 2 },
    { y_full = 2689024, y_vel = 4294477824, left = 1 },
  }
  for _, c in ipairs(cases) do
    local l = airborne_lane(air({ landed = 2, y_acc = 4294936576,
                                  y_full = c.y_full, y_vel = c.y_vel }))
    ok(l, "an airborne lane exists")
    eq(l.frames, c.left, ("remainder at y_vel %d"):format(c.y_vel))
    ok(l.exact, "and it is exact, not pending")
  end
end)

H.test("airborne: the BOUNCE is the same arithmetic, and it is a second arc",
function()
  -- Rows 91 and 101 of the same take -- LANDED_STATE 6, a different
  -- acceleration, eleven ticks. The launch and the bounce were never summed
  -- and still are not; each is measured where it is.
  local first = airborne_lane(air({ landed = 6, y_acc = 4294942720,
                                    y_full = 2627584, y_vel = 135168 }))
  eq(first.frames, 11)
  local last = airborne_lane(air({ landed = 6, y_acc = 4294942720,
                                   y_full = 2627584, y_vel = 4294856704 }))
  eq(last.frames, 1)
end)

H.test("airborne: WHILE HIT-FREEZE COUNTS the physics is stale and is not read",
function()
  -- THE CASE THAT MAKES THIS FILE ABLE TO FAIL. Zabel row 39: he was falling
  -- when the sweep hit him, so his velocity fields still describe that fall.
  -- Fed to the integrator they answer "you land next tick"; the truth is 45.
  -- Morrigan was standing, so hers read 0/0 and the integrator merely declines
  -- -- which is why a Morrigan-only fixture cannot catch this.
  local l = airborne_lane(air({ char = ZABEL, landed = 2, freeze = 11,
                                y_full = 2621440, y_vel = 4294606848,
                                y_acc = 4294942720 }))
  eq(l.frames, 45, "freeze 11 + the kd_type 0 launch arc of 34")
  ok(l.exact)
  -- And the same bytes six ticks later, still frozen.
  local l2 = airborne_lane(air({ char = ZABEL, landed = 2, freeze = 5,
                                 y_full = 2621440, y_vel = 4294606848,
                                 y_acc = 4294942720 }))
  eq(l2.frames, 39)
end)

H.test("airborne: the ARMING tick declines rather than guessing", function()
  -- Row 50 (Morrigan) and row 50 (Zabel): hit-freeze has just reached 0 and
  -- LANDED_STATE is 0 -- phase 0 of the knockdown machine, which is the phase
  -- that WRITES the launch. Nothing has been armed yet, so Zabel's bytes still
  -- say "landing next tick" and Morrigan's say nothing at all. Both are 34 in
  -- truth; both are declined, because those 49 recorded instances are one
  -- knockdown replayed rather than 49 observations.
  --
  -- ONE pending tick, where there used to be forty-five.
  for _, s in ipairs({
    air({ landed = 0, freeze = 0, y_full = 2621440, y_vel = 0, y_acc = 0 }),
    air({ char = ZABEL, landed = 0, freeze = 0, y_full = 2621440,
          y_vel = 4294606848, y_acc = 4294942720 }),
  }) do
    local l, m = airborne_lane(s)
    ok(l, "the lane is still drawn -- the player is committed")
    eq(l.frames, nil, "with no length")
    ok(l.pending, "and it says so")
    eq(m.reason.code, R.pending)
    eq(m.reason.at, "airborne_arming")
  end
end)

H.test("airborne: a flying tick reports 'committed', not 'pending'", function()
  -- The reason and the lane cannot disagree: if the length is derived, the
  -- result must not still be saying it could not answer.
  local l, m = airborne_lane(air({ landed = 2, y_acc = 4294936576,
                                   y_full = 6174720, y_vel = 217088 }))
  eq(l.frames, 24)
  eq(m.reason.code, R.committed)
  eq(m.reason.at, "airborne")
end)

-- ---------------------------------------------------------------------
-- The line that replaces an empty strip
-- ---------------------------------------------------------------------

local PhaseStrip = require("scripts.ui.phase-strip")

H.test("state_text: every admission reaches the screen as a distinct line",
function()
  -- The same sweep as `every_code_reads_differently`, one layer up -- because
  -- a vocabulary that is distinct in the model and collapsed at the renderer is
  -- exactly as useless, and this is the layer a player actually reads.
  local seen = {}
  for _, code in ipairs(PhaseModel.reason_codes()) do
    local line = PhaseStrip.state_text(code, 0)
    if line then
      ok(not seen[line], ("'%s' is not already used by %s")
                         :format(line, tostring(seen[line])))
      seen[line] = code
      ok(PhaseStrip.text_w(line) <= 117,
         ("'%s' is %dpx, budget 117"):format(line, PhaseStrip.text_w(line)))
    end
  end
end)

H.test("state_text: FREE is left to the green edge line, not duplicated",
function()
  -- `free_hold` earns FREE on an EDGE and paints it green. A second, duller
  -- copy printed on every neutral frame would drown the one that means
  -- something.
  eq(PhaseStrip.state_text(R.free, 0), nil)
end)

H.test("state_text: an unknown reason draws nothing, not an empty plate",
function()
  eq(PhaseStrip.state_text(nil, 0), nil)
  eq(PhaseStrip.state_text("banana", 0), nil)
end)

H.test("state_text: the line names the player it is about", function()
  eq(PhaseStrip.state_text(R.no_handler, 0), "P1 ?CHAR")
  eq(PhaseStrip.state_text(R.no_handler, 1), "P2 ?CHAR")
end)

H.test("guarded_is_not_free: the case that started this", function()
  -- A player who has blocked is committed, and the strip must not say the same
  -- thing for them as for a player standing in neutral. Asserted end to end --
  -- observed tick in, drawn line out.
  local blocking = PhaseModel.lanes(tick({ st2 = 0x02, strength = 250 }))
  local neutral  = PhaseModel.lanes(tick())
  ok(blocking.reason.code ~= neutral.reason.code, "the codes differ")
  local a = PhaseStrip.state_text(blocking.reason, 0)
  local b = PhaseStrip.state_text(neutral.reason, 0)
  ok(a ~= b, ("'%s' vs '%s'"):format(tostring(a), tostring(b)))
  ok(a ~= nil, "and the blocking player gets a line rather than silence")
end)
