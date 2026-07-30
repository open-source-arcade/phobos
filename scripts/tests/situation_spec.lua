--[[
  Guards scripts/dev/situation.lua.

  Everything here runs against a FAKE WORLD -- Situation.reader is one table of
  reads, so the whole clause catalogue is exercisable with no FBNeo, no ROM and
  no savestate. That is the point of routing reads through it.

  The cases that matter most are the two the feature exists for, and both
  reproduce a real failure deliberately:

    * the savestate that silently didn't load -- an entire session measured
      Demitri while believing it was Morrigan. `verify` must NAME the mismatch,
      because a bare false is what made that take a session to find.
    * a situation that breaks mid-measurement -- currently indistinguishable
      from a clean one. `hold` must latch.
]]

local H = require("harness")
local eq, ok = H.assert.eq, H.assert.ok

local Situation = require("scripts.dev.situation")

-- ---------------------------------------------------------------------
-- A world that only exists in this file
-- ---------------------------------------------------------------------

local function player(over)
  local p = {
    character = "Demitri", x = 100, facing_right = true,
    attacking = false, hurt = false, thrown = false, airborne = false,
    action_sub = 0x00, hitfreeze = false, meter_stocks = 0, red_life = 144,
    y = 0,
  }
  for k, v in pairs(over or {}) do p[k] = v end
  return p
end

-- Builds a reader over two plain player tables. Deliberately implements exactly
-- the reader surface situation.lua uses -- a field it starts reading that is
-- absent here fails loudly rather than silently returning nil.
local function world(p1, p2, opts)
  opts = opts or {}
  local players = { [1] = player(p1), [2] = player(p2) }
  local function get(field)
    return function(n) return players[n][field] end
  end
  return {
    character = get("character"), x = get("x"), y = get("y"),
    facing_right = get("facing_right"),
    attacking = get("attacking"), hurt = get("hurt"), thrown = get("thrown"),
    airborne = get("airborne"), blocking = function(n)
      return players[n].action_sub == 0x0C
    end,
    action_sub = get("action_sub"), hitfreeze = get("hitfreeze"),
    meter_stocks = get("meter_stocks"), red_life = get("red_life"),
    in_match = function() return opts.in_match ~= false end,
    _players = players,
  }
end

-- p1 at 100 facing right, p2 at 136 facing left: 36 apart, facing each other.
local function facing_pair(p1, p2)
  return world(player(p1), player(p2 or {}))
end

local DEFAULT_P2 = { character = "Morrigan", x = 136, facing_right = false }

-- ---------------------------------------------------------------------
-- The failure this feature exists for
-- ---------------------------------------------------------------------

H.test("situation: the wrong character is named, not merely rejected", function()
  -- THE original bug, reproduced on purpose: a savestate that did not load, so
  -- the session measured Demitri while believing it was Morrigan.
  local w = world({ character = "Demitri" }, DEFAULT_P2)
  local okv, why = Situation.verify({ p1 = { character = "Morrigan" } }, w)
  eq(okv, false)
  ok(why:find("p1.character", 1, true) ~= nil, "names the clause: " .. why)
  ok(why:find("Demitri", 1, true) ~= nil, "says what was actually loaded: " .. why)
  ok(why:find("Morrigan", 1, true) ~= nil, "and what was expected: " .. why)
end)

H.test("situation: the two-letter code is accepted like the full name", function()
  local w = world({ character = "Demitri" }, DEFAULT_P2)
  eq(Situation.verify({ p1 = { character = "DE" } }, w), true)
end)

H.test("situation: a correct situation verifies", function()
  local w = world({}, DEFAULT_P2)
  eq(Situation.verify({
    p1 = { character = "Demitri", grounded = true, idle = true },
    p2 = { character = "Morrigan", neutral = true },
    spacing = 36, facing = "toward",
  }, w), true)
end)

-- ---------------------------------------------------------------------
-- Player-state clauses
-- ---------------------------------------------------------------------

H.test("situation: a blocking p2 is reported as blocking, not as 'not neutral'", function()
  -- "p2 is blocking, expected neutral" is actionable. "p2.neutral = false"
  -- sends the reader back to the memory map.
  local w = world({}, { character = "Morrigan", x = 136, facing_right = false,
                        action_sub = 0x0C })
  local okv, why = Situation.verify({ p2 = { neutral = true } }, w)
  eq(okv, false)
  ok(why:find("p2 is blocking", 1, true) ~= nil, why)
  ok(why:find("expected neutral", 1, true) ~= nil, why)
end)

H.test("situation: each way of not being neutral is named distinctly", function()
  local cases = {
    { { attacking = true }, "attacking" },
    { { hurt = true },      "hurt"      },
    { { airborne = true },  "airborne"  },
    { { thrown = true },    "thrown"    },
  }
  for _, c in ipairs(cases) do
    local over = { character = "Morrigan", x = 136, facing_right = false }
    for k, v in pairs(c[1]) do over[k] = v end
    local _, why = Situation.verify({ p2 = { neutral = true } }, world({}, over))
    ok(why:find(c[2], 1, true) ~= nil,
       ("expected the message to say %q, got: %s"):format(c[2], tostring(why)))
  end
end)

H.test("situation: grounded is the inverse of airborne", function()
  local air = world({ airborne = true }, DEFAULT_P2)
  local okv, why = Situation.verify({ p1 = { grounded = true } }, air)
  eq(okv, false)
  ok(why:find("airborne", 1, true) ~= nil, why)
  eq(Situation.verify({ p1 = { grounded = true } }, world({}, DEFAULT_P2)), true)
end)

H.test("situation: a clause is only checked when it is declared", function()
  -- An undeclared key must not be silently enforced, or a probe that says
  -- nothing about p2 would start failing for p2's posture.
  local w = world({}, { character = "Morrigan", x = 136, facing_right = false,
                        attacking = true })
  eq(Situation.verify({ p1 = { character = "Demitri" } }, w), true)
end)

-- ---------------------------------------------------------------------
-- Spacing -- the hidden variable this feature promotes to a declared one
-- ---------------------------------------------------------------------

H.test("situation: spacing reports the actual distance against the bound", function()
  local w = world({ x = 100 }, { character = "Morrigan", x = 200, facing_right = false })
  local okv, why = Situation.verify({ spacing = 36 }, w)
  eq(okv, false)
  ok(why:find("spacing is 100", 1, true) ~= nil, why)
  ok(why:find("at most 36", 1, true) ~= nil, why)
end)

H.test("situation: spacing is absolute, so side does not matter", function()
  local left  = world({ x = 100 }, { character = "Morrigan", x = 136, facing_right = false })
  local right = world({ x = 136, facing_right = false }, { character = "Morrigan", x = 100, facing_right = true })
  eq(Situation.verify({ spacing = 36 }, left), true)
  eq(Situation.verify({ spacing = 36 }, right), true)
end)

H.test("situation: spacing accepts a band, and enforces both ends", function()
  local w = world({ x = 100 }, { character = "Morrigan", x = 150, facing_right = false })
  eq(Situation.verify({ spacing = { min = 40, max = 60 } }, w), true)
  local _, why = Situation.verify({ spacing = { min = 60, max = 80 } }, w)
  ok(why:find("at least 60", 1, true) ~= nil, why)
end)

-- ---------------------------------------------------------------------
-- Facing
-- ---------------------------------------------------------------------

H.test("situation: facing away is caught, and says which player", function()
  local w = world({ x = 100, facing_right = false },
                  { character = "Morrigan", x = 136, facing_right = false })
  local okv, why = Situation.verify({ facing = "toward" }, w)
  eq(okv, false)
  ok(why:find("p1 faces away from p2", 1, true) ~= nil, why)
end)

H.test("situation: facing is judged against positions, not the bit alone", function()
  -- The facing byte is a bare direction. On the other side of the opponent the
  -- SAME bit means the opposite thing; judging it without the x positions is
  -- how a mirrored setup silently passes.
  local w = world({ x = 200, facing_right = false },
                  { character = "Morrigan", x = 164, facing_right = true })
  eq(Situation.verify({ facing = "toward" }, w), true)
end)

-- ---------------------------------------------------------------------
-- Meter and health
-- ---------------------------------------------------------------------

H.test("situation: insufficient meter is an unmet precondition, named", function()
  -- Probing EX supers is blocked without this: drive a super with no meter and
  -- the move never comes out, which looks exactly like a failed probe.
  local w = world({ meter_stocks = 1 }, DEFAULT_P2)
  local okv, why = Situation.verify({ p1 = { meter = 2 } }, w)
  eq(okv, false)
  ok(why:find("meter is 1", 1, true) ~= nil, why)
  ok(why:find("at least 2", 1, true) ~= nil, why)
  eq(Situation.verify({ p1 = { meter = 1 } }, w), true, "at-least, not exactly")
end)

H.test("situation: a near-dead player fails min_health", function()
  local w = world({}, { character = "Morrigan", x = 136, facing_right = false,
                        red_life = 3 })
  local okv, why = Situation.verify({ p2 = { min_health = 20 } }, w)
  eq(okv, false)
  ok(why:find("health is 3", 1, true) ~= nil, why)
end)

-- ---------------------------------------------------------------------
-- Match phase
-- ---------------------------------------------------------------------

H.test("situation: not being in a match is caught before anything else", function()
  local w = world({}, DEFAULT_P2, { in_match = false })
  local okv, why = Situation.verify({ p1 = { character = "Demitri" } }, w)
  eq(okv, false)
  ok(why:find("not in a live match", 1, true) ~= nil, why)
end)

-- ---------------------------------------------------------------------
-- hold -- the half nothing did before
-- ---------------------------------------------------------------------

H.test("situation: hold passes while the situation stands", function()
  local w = world({}, DEFAULT_P2)
  local h = Situation.hold({ p1 = { character = "Demitri" }, spacing = 36 }, w,
                           { also = {"spacing"} })
  for _ = 1, 5 do eq(h.check(), true) end
  eq(h.broken(), nil)
  eq(h.ticks(), 5)
end)

H.test("situation: hold invalidates the measurement when the situation breaks", function()
  local w = world({}, DEFAULT_P2)
  local h = Situation.hold({ p1 = { character = "Demitri" }, spacing = 36 }, w,
                           { also = {"spacing"} })
  eq(h.check(), true)
  -- Force the break, exactly as the acceptance criterion asks.
  w._players[2].x = 400
  local okc, why = h.check()
  eq(okc, false)
  ok(why:find("spacing is 300", 1, true) ~= nil, why)
  ok(why:find("broke at tick 2", 1, true) ~= nil, "says WHEN it broke: " .. why)
end)

H.test("situation: the savestate that did not reload breaks the hold", function()
  -- The realistic mid-run break, and the one this feature was built for: a
  -- per-rep reload that silently did nothing, so rep 2 measures rep 1's
  -- character. Character is held BY DEFAULT -- no opt-in required, because
  -- forgetting to ask is how the original bug survived a whole session.
  local w = world({}, DEFAULT_P2)
  local h = Situation.hold({ p1 = { character = "Demitri" } }, w)
  eq(h.check(), true)
  w._players[1].character = "Morrigan"
  local okc, why = h.check()
  eq(okc, false)
  ok(why:find("p1.character is Morrigan", 1, true) ~= nil, why)
end)

H.test("situation: a KO mid-measurement breaks the hold", function()
  local w = world({}, DEFAULT_P2, { in_match = true })
  local h = Situation.hold({ p1 = { character = "Demitri" } }, w)
  eq(h.check(), true)
  w.in_match = function() return false end
  local okc, why = h.check()
  eq(okc, false)
  ok(why:find("not in a live match", 1, true) ~= nil, why)
end)

H.test("situation: a broken hold stays broken even if the situation recovers", function()
  -- A reading taken across a situation change is invalid even if the situation
  -- comes back; a momentary check would silently forgive it.
  local w = world({}, DEFAULT_P2)
  local h = Situation.hold({ spacing = 36 }, w, { also = {"spacing"} })
  eq(h.check(), true)
  w._players[2].x = 400
  eq(h.check(), false)
  w._players[2].x = 136                    -- recovered
  eq(h.check(), false, "must not un-break")
end)

H.test("situation: hold does NOT enforce what the measurement itself changes", function()
  -- The attack phase necessarily makes p1 attacking and p2 hurt, and pushback
  -- moves spacing on every hit. Holding those would fail by construction on
  -- every run -- and a check that always fails gets ignored exactly as fast as
  -- one that never does.
  local w = world({}, DEFAULT_P2)
  local h = Situation.hold({
    p1 = { character = "Demitri", idle = true },
    p2 = { character = "Morrigan", neutral = true },
    spacing = 36,
  }, w)
  eq(h.check(), true)
  w._players[1].attacking = true
  w._players[2].hurt = true
  w._players[2].x = 190                    -- pushback
  eq(h.check(), true, "the measurement itself must not break its own hold")
  -- But the invariants still bite.
  w._players[1].character = "Morrigan"
  eq(h.check(), false, "character must still be held")
end)

H.test("situation: followed_by keeps setup ahead of measurement", function()
  local phases = Situation.followed_by(
    Situation.reach({ spacing = 36 }, { reader = world({}, DEFAULT_P2) }),
    { { name = "attack", until_ = function() end, timeout = 600 } })
  local names = {}
  for i, p in ipairs(phases) do names[i] = p.name end
  eq(table.concat(names, ","),
     "settle,close_distance,settle_spacing,verify_situation,attack")
end)

H.test("situation: a hold that was never ticked reports zero, not a pass", function()
  local h = Situation.hold({ spacing = 36 }, world({}, DEFAULT_P2))
  eq(h.ticks(), 0, "a caller that forgets to tick it must be detectable")
end)

-- ---------------------------------------------------------------------
-- Presets
-- ---------------------------------------------------------------------

H.test("situation: presets differ in spacing, which is the whole point", function()
  ok(Situation.PRESETS.point_blank_hit.spacing ~= Situation.PRESETS.mid_range_hit.spacing,
     "re-running at a second spacing is the cheapest test of the +/-1 discrepancy")
  eq(Situation.PRESETS.blocked.p2.blocking, true)
end)

H.test("situation: preset() merges overrides into the player sub-table", function()
  local s = Situation.preset("point_blank_hit",
    { p1 = { character = "Demitri" }, p2 = { character = "Morrigan" } })
  eq(s.spacing, 36)
  eq(s.p2.neutral, true, "the preset's own clause survives the override")
  eq(s.p2.character, "Morrigan")
  eq(s.p1.character, "Demitri")
end)

H.test("situation: an unknown preset names the ones that exist", function()
  local okc, err = pcall(Situation.preset, "nonsense")
  eq(okc, false)
  ok(tostring(err):find("point_blank_hit", 1, true) ~= nil, tostring(err))
end)

-- ---------------------------------------------------------------------
-- reach -- Timeline-compatible phases
-- ---------------------------------------------------------------------

H.test("situation: reach emits phases timeline accepts, ending in a verify", function()
  local Timeline = require("scripts.dev.timeline")
  local phases = Situation.reach({ spacing = 36, p2 = { neutral = true } },
                                 { reader = world({}, DEFAULT_P2) })
  local names = {}
  for i, p in ipairs(phases) do names[i] = p.name end
  eq(table.concat(names, ","), "settle,close_distance,settle_spacing,verify_situation")
  -- Normalisation is timeline's contract: every phase needs until_ and timeout.
  local norm = Timeline.normalize{ name = "t", phases = phases }
  eq(#norm, 4)
end)

--[[ Why settle_spacing exists, pinned.

  Walking changes x every tick, so close_distance's gate can fire on a value
  the players are merely passing through. Measured on the real game: the gate
  fired at 36 and the next tick read 39, while releasing the input settled to
  33 and held. Since which active frame connects is a function of the distance
  at the moment of the attack, gating on a transient silently varies the thing
  every downstream number depends on.

  So the gate must require the distance to be the SAME on two consecutive
  ticks -- not merely small, and not a tick count.
]]
H.test("situation: settle_spacing waits for the distance to stop changing", function()
  local phases = Situation.reach({ spacing = 36 }, { reader = world({}, DEFAULT_P2) })
  local settle
  for _, p in ipairs(phases) do if p.name == "settle_spacing" then settle = p end end
  ok(settle ~= nil, "reach must emit it whenever a spacing is declared")
  eq(settle.hold, nil, "it must drive no input -- that is what lets x come to rest")

  -- Still moving: small enough, but not the same twice.
  eq(settle.until_{ cur = { spacing = 33 }, prev = { spacing = 36 } }, false)
  -- At rest.
  eq(settle.until_{ cur = { spacing = 33 }, prev = { spacing = 33 } }, true)
  -- Unreadable is not "unchanged", even when both sides are nil.
  eq(settle.until_{ cur = { spacing = nil }, prev = { spacing = nil } }, false)
end)

H.test("situation: verify_situation observes what it is about to verify", function()
  local phases = Situation.reach({ spacing = 36 }, { reader = world({}, DEFAULT_P2) })
  local verify
  for _, p in ipairs(phases) do if p.name == "verify_situation" then verify = p end end
  -- Without its own observe, the phase inherits the previous one's values and
  -- the tape prints a stale number against a fresh tick -- which is how a
  -- verify failure reading 39 came to sit beside a tape row claiming 36 for
  -- the same tick.
  ok(verify.observe ~= nil, "the tape must show the value verify actually read")
  eq(verify.observe().spacing, DEFAULT_P2.x - 100)
end)

H.test("situation: reach's plan renders the spacing it will establish", function()
  local Timeline = require("scripts.dev.timeline")
  local out = {}
  Timeline.plan({ name = "t",
                  phases = Situation.reach({ spacing = 36 },
                                           { reader = world({}, DEFAULT_P2) }) },
                function(s) out[#out + 1] = s end)
  local blob = table.concat(out, "\n")
  ok(blob:find("spacing <= 36", 1, true) ~= nil,
     "spacing is visible in the plan rather than buried in a gate: " .. blob)
  ok(blob:find("P1:toward%-p2") ~= nil, blob)
end)

H.test("situation: close_distance walks toward p2 from either side", function()
  local left = Situation.reach({ spacing = 36 },
    { reader = world({ x = 10 }, { character = "Morrigan", x = 200, facing_right = false }) })
  eq(left[2].hold()[1], "right", "p1 left of p2 walks right")

  local right = Situation.reach({ spacing = 36 },
    { reader = world({ x = 200 }, { character = "Morrigan", x = 10, facing_right = false }) })
  eq(right[2].hold()[1], "left", "p1 right of p2 walks left")
end)

H.test("situation: reach omits close_distance when no spacing is declared", function()
  local phases = Situation.reach({ p2 = { neutral = true } },
                                 { reader = world({}, DEFAULT_P2) })
  eq(#phases, 2)
  eq(phases[2].name, "verify_situation")
end)

H.test("situation: the verify phase aborts the rep, naming the clause", function()
  local w = world({ character = "Demitri" }, DEFAULT_P2)
  local phases = Situation.reach({ p1 = { character = "Morrigan" } }, { reader = w })
  local verify = phases[#phases]

  local logged, aborted = {}, nil
  local ctx = { log = function(s) logged[#logged + 1] = s end,
                abort = function(r) aborted = r end }
  eq(verify.until_(ctx), false, "the gate must not fire on a broken situation")
  ok(aborted ~= nil, "the rep is aborted rather than measured")
  ok(tostring(aborted):find("p1.character", 1, true) ~= nil, tostring(aborted))
  ok(table.concat(logged, "\n"):find("situation NOT established", 1, true) ~= nil)
end)

H.test("situation: the verify phase fires when the situation is established", function()
  local w = world({}, DEFAULT_P2)
  local phases = Situation.reach({ p1 = { character = "Demitri" }, spacing = 36 },
                                 { reader = w })
  local aborted = nil
  eq(phases[#phases].until_{ log = function() end,
                             abort = function(r) aborted = r end }, true)
  eq(aborted, nil)
end)

-- ---------------------------------------------------------------------
-- Post-conditions
-- ---------------------------------------------------------------------

H.test("situation: a whiff fails the connected post-condition", function()
  local run = { passed = 0, failed = 0, log = function() end }
  local Dev = require("scripts.dev.harness")
  Situation.check_post(run, { startup = nil }, {"connected"}, world({}, DEFAULT_P2))
  eq(run.failed, 1, "a whiff must not pass for a measurement")
  eq(run.passed, 0)

  run.passed, run.failed = 0, 0
  Situation.check_post(run, { startup = 8 }, {"connected"}, world({}, DEFAULT_P2))
  eq(run.passed, 1)
  eq(Dev.SPECIAL, 0x0E, "was_special reads the authoritative constant")
end)

H.test("situation: was_special reads ACTION_SUB_STATE, not a guess", function()
  local run = { passed = 0, failed = 0, log = function() end }
  Situation.check_post(run, {}, {"was_special"},
                       world({ action_sub = 0x0E }, DEFAULT_P2))
  eq(run.passed, 1)

  run.passed, run.failed = 0, 0
  Situation.check_post(run, {}, {"was_special"},
                       world({ action_sub = 0x00 }, DEFAULT_P2))
  eq(run.failed, 1)
end)

H.test("situation: an unknown post-condition fails loudly", function()
  -- Silently skipping one would make a typo read as a passing assertion, which
  -- is the "a check that cannot fail is worse than no check" trap.
  local run = { passed = 0, failed = 0, log = function() end }
  Situation.check_post(run, {}, {"conected"}, world({}, DEFAULT_P2))
  eq(run.failed, 1)
end)
