--[[
  WHO OWNS THE SHARED KEY TABLE THIS FRAME, and what the losers do instead of
  vanishing.

  phobos drives input by having every writer mutate ONE table
  (`globals.state._input`, threaded through hooks/register-before.lua) with a
  single joypad.set at the end. That works only while the writers are ADDITIVE:
  dummyNeutral writes `keys["P2 Down"] = true`, autoguard writes
  `keys[away_btn] = true`, and two `true`s on different keys compose into one
  input nobody had to arbitrate.

  A FILL POLICY IS NOT ADDITIVE, and that is the whole reason this file exists.
  FillPolicy.apply_to_keys writes EVERY bit, pressed or not
  (scripts/state/fill-policy.lua:142-156) -- it has to, because setting only the
  true ones leaves the rest at whatever was held last frame, which is how a
  scripted dummy ends up mashing. So a policy writing P2 on the same frame as
  autoguard is last-writer-wins, and which one wins depends on the order of two
  lines in register-before. That is the C++ input-ordering defect
  (fbneo-rr TODO.md, "an input provenance view") reproduced one layer up in Lua,
  and shipping it silently is the thing this whole capability was ranked second
  to avoid.

  ---------------------------------------------------------------------------
  THE RULE, AND WHY IT IS THIS ONE.

  Three roles, because there are three genuinely different kinds of writer:

    filler    the destructive writer asking permission. A fill policy filling
              an OPEN macro row: the take itself declared, at record time, that
              it declines to answer for that player there.
    explicit  a deliberate, in-flight action by the same user, right now --
              MacroLua replaying a recording (register-before.lua:131-139), or
              a queued reversal sequence being executed
              (controller.process_pending_input_sequence).
    standing  a menu default that is simply switched on -- dummy neutral,
              auto-guard, throw-tech. It has no opinion about THIS frame; it
              has an opinion about every frame.

  Then:

    filler + standing   -> THE FILLER WINS, and every standing writer it
                          displaced is NAMED AND COUNTED. An explicit per-frame
                          declaration (this row is open, for this player) beats
                          a standing default, and the displacement is finite:
                          the trainers resume the instant the region closes.

    filler + explicit   -> THE FILLER REFUSES. Two deliberate statements
                          disagreeing is a configuration error, not an
                          arbitration problem, and picking a winner would be
                          this module inventing an intent neither writer
                          expressed. Nothing is written by the filler; the
                          explicit writer's frame stands exactly as it does
                          today, and the refusal is reported.

    two fillers         -> BOTH REFUSE. Cannot happen with one policy, and the
                          point is that it must not silently pick if it ever
                          can.

  WHY NOT "COMPOSE INSTEAD OF OVERWRITE", which is the tempting third option:
  it is unimplementable without breaking the every-bit rule above. Composing
  means OR-ing, and OR-ing a policy's `false` against autoguard's `true` makes
  RELEASE inexpressible -- so FillPolicy.neutral(), whose entire job is to
  suppress whoever is pressing, would stop existing. verify_fill_policies.lua
  measures exactly that distinction (`neutral vs nobody-pressing-at-all: 0
  differing`), so composition would silently delete a behaviour that has been
  measured to work.

  ---------------------------------------------------------------------------
  A LOSING WRITER IS NEVER SILENT. decide() returns the losers; note() folds
  them into a tally that survives the frame; rows() turns the tally into
  readout rows. A displacement that nobody can see is the same defect as a
  displacement that never happened, one layer further out.

  PURE. No memory, no globals, no emulator. Specced in
  scripts/tests/key_owner_spec.lua.
]]

local KeyOwner = {}

KeyOwner.ROLE = {
  filler   = "filler",
  explicit = "explicit",
  standing = "standing",
}

-- Outcomes, named so a caller compares against these rather than a string it
-- typed from memory.
KeyOwner.OUTCOME = {
  unclaimed = "unclaimed",   -- no filler asked; nothing here is our business
  owned     = "owned",       -- the filler writes
  refused   = "refused",     -- the filler stands down
}

KeyOwner.PLAYERS = { 0, 1 }

-- A claim is { role, name, player }. `name` is what gets REPORTED, so it is
-- required: "something was displaced" is not a finding.
local function valid(c)
  return type(c) == "table"
     and KeyOwner.ROLE[c.role] ~= nil
     and type(c.name) == "string" and c.name ~= ""
     and (c.player == 0 or c.player == 1)
end

KeyOwner.valid_claim = valid

-- ------------------------------------------------------------------ decide --

-- claims : a flat list of claims, any order, both players mixed.
-- returns: { [0] = decision, [1] = decision }
--
--   decision = { player, outcome, owner = claim|nil,
--                displaced = { claim, ... },   -- lost, and the filler wrote
--                refused   = { claim, ... },   -- the filler stood down for these
--                reason    = <one line, for a human> }
--
-- ORDER IS PRESERVED inside `displaced`/`refused`, in claim order, so two runs
-- of the same frame produce the same report. A set-ordered report reads as a
-- flapping value and trains the reader to ignore it.
function KeyOwner.decide(claims)
  local out = {}
  local by = { [0] = {}, [1] = {} }

  for _, c in ipairs(claims or {}) do
    if valid(c) then
      local list = by[c.player]
      list[#list + 1] = c
    end
  end

  for _, player in ipairs(KeyOwner.PLAYERS) do
    local list = by[player]
    local fillers, explicits, standings = {}, {}, {}
    for _, c in ipairs(list) do
      if c.role == KeyOwner.ROLE.filler then
        fillers[#fillers + 1] = c
      elseif c.role == KeyOwner.ROLE.explicit then
        explicits[#explicits + 1] = c
      else
        standings[#standings + 1] = c
      end
    end

    local d = {
      player = player, outcome = KeyOwner.OUTCOME.unclaimed,
      owner = nil, displaced = {}, refused = {}, reason = nil,
    }

    if #fillers == 0 then
      d.reason = "no fill policy claimed this player"
    elseif #fillers > 1 then
      -- Two destructive writers. Refuse both rather than pick, for the same
      -- reason MacroOracle.variant raises on an out-of-window step: a confident
      -- answer to a question nobody asked is worse than no answer.
      d.outcome = KeyOwner.OUTCOME.refused
      for _, c in ipairs(fillers) do d.refused[#d.refused + 1] = c end
      d.reason = ("%d fill policies claim P%d -- refusing rather than picking one")
                 :format(#fillers, player + 1)
    elseif #explicits > 0 then
      d.outcome = KeyOwner.OUTCOME.refused
      for _, c in ipairs(explicits) do d.refused[#d.refused + 1] = c end
      local names = {}
      for i, c in ipairs(explicits) do names[i] = c.name end
      d.reason = ("%s stood down on P%d: %s is already driving it deliberately")
                 :format(fillers[1].name, player + 1, table.concat(names, ", "))
    else
      d.outcome = KeyOwner.OUTCOME.owned
      d.owner = fillers[1]
      for _, c in ipairs(standings) do d.displaced[#d.displaced + 1] = c end
      if #standings == 0 then
        d.reason = ("%s owns P%d"):format(fillers[1].name, player + 1)
      else
        local names = {}
        for i, c in ipairs(standings) do names[i] = c.name end
        d.reason = ("%s owns P%d, displacing %s")
                   :format(fillers[1].name, player + 1, table.concat(names, ", "))
      end
    end

    out[player] = d
  end

  return out
end

-- May this player's keys be written by the filler? The one question the
-- caller actually asks per frame, so it does not re-derive it from `outcome`
-- and get it subtly wrong.
function KeyOwner.owns(decision, player)
  local d = decision and decision[player]
  return (d ~= nil) and d.outcome == KeyOwner.OUTCOME.owned
end

-- ------------------------------------------------------------------- tally --

-- The losers, accumulated across frames. A single frame's displacement is
-- invisible at 60 Hz; a count is not.
function KeyOwner.new_tally()
  return { frames = 0, owned = 0, refused = 0, entries = {}, order = {} }
end

local function bump(tally, kind, claim, by_name)
  local key = ("%s|%s|P%d"):format(kind, claim.name, claim.player + 1)
  local e = tally.entries[key]
  if not e then
    e = { kind = kind, name = claim.name, player = claim.player,
          by = by_name, count = 0 }
    tally.entries[key] = e
    tally.order[#tally.order + 1] = key
  end
  e.count = e.count + 1
  return e
end

-- Fold one frame's decision in. Returns the tally, so a caller can chain.
function KeyOwner.note(tally, decision)
  if type(tally) ~= "table" or type(decision) ~= "table" then return tally end
  tally.frames = tally.frames + 1
  for _, player in ipairs(KeyOwner.PLAYERS) do
    local d = decision[player]
    if d then
      if d.outcome == KeyOwner.OUTCOME.owned then
        tally.owned = tally.owned + 1
        for _, c in ipairs(d.displaced) do
          bump(tally, "displaced", c, d.owner and d.owner.name or "?")
        end
      elseif d.outcome == KeyOwner.OUTCOME.refused then
        tally.refused = tally.refused + 1
        for _, c in ipairs(d.refused) do bump(tally, "deferred to", c, nil) end
      end
    end
  end
  return tally
end

-- Readout rows: { label, value, group, kind }, the shape
-- scripts/state/video/readout.lua's panel takes.
--
-- A CLEAN FRAME STILL GETS A ROW. "Nothing was displaced" and "nobody looked"
-- must not render identically -- that is the same nil-versus-empty rule
-- fill-policy.lua is built around, and it is what makes the absence of a
-- warning mean something.
function KeyOwner.rows(tally, group)
  group = group or "Scenario"
  local rows = {}
  if type(tally) ~= "table" then return rows end

  if #tally.order == 0 then
    rows[1] = { group = group, label = "key owner",
                value = ("uncontended over %d frame(s)"):format(tally.frames or 0),
                kind = "good" }
    return rows
  end

  for _, key in ipairs(tally.order) do
    local e = tally.entries[key]
    local value
    if e.kind == "displaced" then
      value = ("P%d, %d frame(s), by %s"):format(e.player + 1, e.count, tostring(e.by))
    else
      value = ("P%d, %d frame(s) -- the policy did NOT write")
              :format(e.player + 1, e.count)
    end
    rows[#rows + 1] = {
      group = group,
      label = ("%s: %s"):format(e.kind, e.name),
      value = value,
      -- Displacement is intended and finite -> warn. A refusal means the
      -- feature did nothing on those frames, which is what someone reading
      -- "the policy is not working" needs to see -> bad.
      kind = (e.kind == "displaced") and "warn" or "bad",
    }
  end
  return rows
end

return KeyOwner
