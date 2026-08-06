--[[
  Spec for scripts/state/key-owner.lua -- WHO OWNS THE SHARED KEY TABLE.

  This is the part that will be wrong if anything is, so every case here names
  the specific way a plausible implementation quietly does the wrong thing. The
  failure the whole module exists to prevent is a SILENT one: a writer loses,
  nothing says so, and the bug is only found when someone notices the dummy is
  not blocking any more.

    lua scripts/tests/run.lua

  PASS: the whole suite green, including the 14 `owner:` cases below.

  PERTURBATIONS CONFIRMED TO FAIL (2026-08-06, each re-instated and reverted):

    1. In KeyOwner.decide, treat an `explicit` claim like a `standing` one
       (delete the `#explicits > 0` branch so the filler always wins).
       -> "owner: a filler DEFERS to an explicit writer, it does not outrank it"
          and "owner: a queued reversal sequence is explicit, not standing" FAIL.
          This is the key-ownership rule itself, and without the branch the
          module ships exactly the last-writer-wins defect it was written for.

    2. In KeyOwner.decide, return the filler as `owner` while ALSO listing the
       explicit claims in `refused` (i.e. report the conflict but write anyway).
       -> "owner: a refusal means the policy wrote NOTHING" FAILS. This is the
          near-miss version of (1): the report looks right and the input is
          still clobbered, which is worse than no report at all.

    3. In KeyOwner.rows, return {} when the tally is empty instead of the
       "uncontended" row.
       -> "owner: a clean tally still reports, so absence means something"
          FAILS. An empty row list renders identically to a feature that never
          ran, which is how a displaced writer goes back to being invisible.
]]

local H = require("harness")
local KO = require("scripts.state.key-owner")

local function filler(player, name)
  return { role = KO.ROLE.filler, name = name or "policy", player = player }
end
local function explicit(player, name)
  return { role = KO.ROLE.explicit, name = name or "MacroLua playback", player = player }
end
local function standing(player, name)
  return { role = KO.ROLE.standing, name = name or "auto-guard", player = player }
end

-- ------------------------------------------------------------------ decide --

H.test("owner: an unclaimed player is 'unclaimed', not 'owned by nobody'", function()
  -- These are different answers and only one of them is true. A caller that
  -- read `owner == nil` as permission would write on a player nothing claimed.
  local d = KO.decide({})
  H.assert.eq(d[0].outcome, KO.OUTCOME.unclaimed)
  H.assert.eq(d[1].outcome, KO.OUTCOME.unclaimed)
  H.assert.eq(KO.owns(d, 0), false, "unclaimed is not ownership")
end)

H.test("owner: a filler alone owns the player", function()
  local d = KO.decide({ filler(1, "dummy: roll toward") })
  H.assert.eq(d[1].outcome, KO.OUTCOME.owned)
  H.assert.eq(d[1].owner.name, "dummy: roll toward")
  H.assert.eq(#d[1].displaced, 0)
  H.assert.eq(KO.owns(d, 1), true)
  -- And it says nothing about the other player.
  H.assert.eq(KO.owns(d, 0), false, "P1 was never claimed")
end)

H.test("owner: a filler DISPLACES standing writers, and NAMES every one", function()
  -- The whole point: fill-policy writes every bit including releases, so a
  -- trainer writing the same player on the same frame is overwritten. That is
  -- intended -- an open macro row is a per-frame declaration and a menu toggle
  -- is a standing default -- but it must be reported.
  local d = KO.decide({
    standing(1, "dummy neutral"), filler(1, "dummy: roll away"),
    standing(1, "auto-guard"), standing(1, "throw tech"),
  })
  H.assert.eq(d[1].outcome, KO.OUTCOME.owned)
  H.assert.eq(#d[1].displaced, 3, "all three, not just the first")
  H.assert.eq(d[1].displaced[1].name, "dummy neutral", "in claim order")
  H.assert.eq(d[1].displaced[2].name, "auto-guard")
  H.assert.eq(d[1].displaced[3].name, "throw tech")
  H.assert.ok(d[1].reason:find("dummy neutral", 1, true) ~= nil,
    "the reason names them, so a log line is actionable on its own")
end)

H.test("owner: a filler DEFERS to an explicit writer, it does not outrank it", function()
  -- THE KEY-OWNERSHIP RULE. Two deliberate, in-flight statements by the same
  -- user disagreeing is a configuration error; picking a winner would be this
  -- module inventing an intent neither writer expressed.
  local d = KO.decide({ filler(1), explicit(1, "MacroLua playback") })
  H.assert.eq(d[1].outcome, KO.OUTCOME.refused)
  H.assert.eq(d[1].owner, nil)
  H.assert.eq(KO.owns(d, 1), false, "and owns() agrees, so no caller can write")
  H.assert.eq(#d[1].refused, 1)
  H.assert.eq(d[1].refused[1].name, "MacroLua playback")
end)

H.test("owner: a refusal means the policy wrote NOTHING", function()
  -- The near-miss: report the conflict AND write anyway. The report would look
  -- correct while the input was still clobbered -- worse than no report, because
  -- it would be believed.
  local d = KO.decide({ filler(0), explicit(0), standing(0) })
  H.assert.eq(KO.owns(d, 0), false)
  H.assert.eq(d[0].owner, nil, "no owner on a refusal")
  H.assert.eq(#d[0].displaced, 0,
    "and nothing was displaced -- the standing writer's frame stands untouched")
end)

H.test("owner: a queued reversal sequence is explicit, not standing", function()
  -- controller.process_pending_input_sequence clears every key for its player
  -- and writes a queued move. That is the reversal list executing, not a
  -- default sitting switched on, so the policy defers to it.
  local d = KO.decide({ filler(1), explicit(1, "queued reversal sequence") })
  H.assert.eq(d[1].outcome, KO.OUTCOME.refused)
  H.assert.eq(d[1].refused[1].name, "queued reversal sequence")
end)

H.test("owner: two fillers REFUSE rather than pick", function()
  -- Cannot happen with one policy today. The point is that it must not silently
  -- pick if it ever can -- same shape as MacroOracle.variant raising on an
  -- out-of-window step.
  local d = KO.decide({ filler(0, "policy A"), filler(0, "policy B") })
  H.assert.eq(d[0].outcome, KO.OUTCOME.refused)
  H.assert.eq(#d[0].refused, 2)
  H.assert.eq(d[0].owner, nil)
end)

H.test("owner: the two players are decided independently", function()
  local d = KO.decide({ filler(0), explicit(1), filler(1), standing(0) })
  H.assert.eq(d[0].outcome, KO.OUTCOME.owned, "P1 has no explicit writer")
  H.assert.eq(d[1].outcome, KO.OUTCOME.refused, "P2 does")
end)

H.test("owner: a malformed claim is dropped, not counted as a writer", function()
  -- A claim with no name cannot be reported, and an unreportable loser is the
  -- exact defect. Dropping it is visible (the count is wrong); accepting it
  -- would produce a row reading "displaced: nil".
  local d = KO.decide({
    filler(1),
    { role = KO.ROLE.standing, player = 1 },              -- no name
    { role = "nonsense", name = "x", player = 1 },         -- no such role
    { role = KO.ROLE.standing, name = "y", player = 7 },   -- no such player
  })
  H.assert.eq(#d[1].displaced, 0)
  H.assert.eq(KO.valid_claim({ role = KO.ROLE.filler, name = "", player = 0 }), false,
    "an empty name is not a name")
end)

-- ------------------------------------------------------------------- tally --

H.test("owner: the tally counts a displacement per frame, not per run", function()
  local t = KO.new_tally()
  for _ = 1, 5 do
    KO.note(t, KO.decide({ filler(1, "P"), standing(1, "auto-guard") }))
  end
  H.assert.eq(t.frames, 5)
  H.assert.eq(t.owned, 5)
  H.assert.eq(#t.order, 1, "one entry, counted five times -- not five entries")
  H.assert.eq(t.entries[t.order[1]].count, 5)
end)

H.test("owner: displacements and refusals are tallied apart", function()
  local t = KO.new_tally()
  KO.note(t, KO.decide({ filler(1, "P"), standing(1, "auto-guard") }))
  KO.note(t, KO.decide({ filler(1, "P"), explicit(1, "MacroLua playback") }))
  H.assert.eq(t.owned, 1)
  H.assert.eq(t.refused, 1)
  H.assert.eq(#t.order, 2)
  local rows = KO.rows(t)
  H.assert.eq(#rows, 2)
  -- A displacement is intended and finite; a refusal means the feature did
  -- nothing on those frames, which is what "the policy is not working" looks
  -- like from the outside.
  H.assert.eq(rows[1].kind, "warn")
  H.assert.eq(rows[2].kind, "bad")
end)

H.test("owner: a clean tally still reports, so absence means something", function()
  -- "Nothing was displaced" and "nobody looked" must not render identically --
  -- the nil-versus-empty rule fill-policy.lua is built around.
  local t = KO.note(KO.new_tally(), KO.decide({ filler(0, "P") }))
  local rows = KO.rows(t)
  H.assert.eq(#rows, 1)
  H.assert.eq(rows[1].kind, "good")
  H.assert.ok(rows[1].value:find("uncontended", 1, true) ~= nil, rows[1].value)
  H.assert.ok(rows[1].value:find("1 frame", 1, true) ~= nil,
    "and it says over how many frames, so 'uncontended' is not a claim about zero")
end)

H.test("owner: rows name the loser, the player and the winner", function()
  local t = KO.note(KO.new_tally(),
    KO.decide({ filler(1, "dummy: roll away"), standing(1, "auto-guard") }))
  local r = KO.rows(t)[1]
  H.assert.ok(r.label:find("auto-guard", 1, true) ~= nil, r.label)
  H.assert.ok(r.value:find("P2", 1, true) ~= nil, r.value)
  H.assert.ok(r.value:find("dummy: roll away", 1, true) ~= nil,
    "by whom -- otherwise the reader has to guess which writer won")
  H.assert.eq(r.group, "Scenario")
end)

H.test("owner: row order is stable across identical runs", function()
  -- A set-ordered report reads as a flapping value and trains the reader to
  -- ignore it.
  local function build()
    local t = KO.new_tally()
    KO.note(t, KO.decide({
      filler(1, "P"), standing(1, "dummy neutral"),
      standing(1, "auto-guard"), standing(1, "throw tech"),
    }))
    local names = {}
    for i, r in ipairs(KO.rows(t)) do names[i] = r.label end
    return table.concat(names, "|")
  end
  H.assert.eq(build(), build())
  H.assert.ok(build():find("dummy neutral", 1, true) < build():find("auto%-guard"),
    "claim order, not hash order")
end)
