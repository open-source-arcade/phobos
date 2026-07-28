--[[
  How strongly a claim is held, and what it takes to change that.

  This codebase keeps producing confident wrong answers -- the tile page as a
  fixed 0x30000, the descriptor's size byte read as flip, the polled handlers
  taken for events, positions recorded from a frame that was not on screen.
  Every one looked like data at the time. What they had in common was that
  nothing recorded HOW WELL each claim was evidenced, so a guess and a
  measurement were stored the same way and became indistinguishable an hour
  later.

  The docs already use a vocabulary for this -- [ROM] / [MEASURED] /
  [OBSERVED] / [OPEN]. This makes it a property of the data rather than of
  the prose, so tools and panels can act on it.

  THE LEVELS, weakest to strongest:

    REFUTED    evidence contradicts it. Kept, not deleted: knowing a thing is
               false is worth as much as knowing it is true, and deleting it
               invites rediscovery.
    TENTATIVE  asserted by a human or inferred from a label. The Ghidra
               annotations live here. Plausible, untested.
    OBSERVED   seen once live. Real, but one sighting can be a coincidence --
               a frame that was not on screen, a handler that polls.
    MEASURED   seen enough times, consistently, to be reproducible.
    ROM        decoded from the program image. Not in doubt.

  THE RULES:

  * Promotion is never automatic and never silent. It happens when stated
    thresholds are met, and the reason is returned so it can be shown.
  * A claim NEVER promotes past ROM, and observation never demotes ROM --
    if live data contradicts the program image, that is a finding about the
    reader, not about the ROM.
  * Contradiction demotes to REFUTED rather than overwriting. Overwriting
    loses the fact that two sources disagreed, which is usually the most
    interesting thing in the room.
  * Regeneration must MERGE, not clobber. Rebuilding a table from ROM must
    not discard confirmations earned by play; see Evidence.reconcile.

  Pure: no emulator, no io, no globals. Testable in the plain runner.
]]

local Evidence = {}

Evidence.REFUTED   = 0
Evidence.TENTATIVE = 1
Evidence.OBSERVED  = 2
Evidence.MEASURED  = 3
Evidence.ROM       = 4

Evidence.NAMES = {
  [0] = "REFUTED", [1] = "TENTATIVE", [2] = "OBSERVED",
  [3] = "MEASURED", [4] = "ROM",
}

-- Sightings before a claim is reproducible rather than lucky. Three because
-- one can be a coincidence and two can be the same coincidence twice -- a
-- frame mid-transition looks identical on consecutive ticks.
Evidence.MEASURED_MIN = 3

function Evidence.name(level)
  return Evidence.NAMES[level] or "UNKNOWN"
end

-- A fresh claim. `level` defaults to TENTATIVE: anything created without
-- stated evidence is a guess until shown otherwise.
function Evidence.new(level, source)
  return {
    level = level or Evidence.TENTATIVE,
    source = source,
    sightings = 0,
    conflicts = 0,
    why = nil,
  }
end

--[[ Record one live sighting, promoting if the thresholds are met.

  `agrees` says whether this sighting matches what is already claimed. A
  disagreement does not average away -- it counts, and enough of them refute.
]]
function Evidence.observe(claim, agrees)
  claim = claim or Evidence.new()
  if claim.level == Evidence.ROM then
    -- ROM is not strengthened by watching, and not weakened either. A
    -- disagreement is recorded so it can be investigated, but the claim
    -- stands: the program image is the authority.
    if agrees == false then
      claim.conflicts = claim.conflicts + 1
      claim.why = "live data disagrees with ROM -- check the reader"
    end
    return claim
  end

  if agrees == false then
    claim.conflicts = claim.conflicts + 1
    if claim.conflicts >= claim.sightings and claim.conflicts >= 2 then
      claim.level = Evidence.REFUTED
      claim.why = ("contradicted %dx against %d supporting sighting(s)")
        :format(claim.conflicts, claim.sightings)
    end
    return claim
  end

  claim.sightings = claim.sightings + 1
  if claim.level < Evidence.OBSERVED then
    claim.level = Evidence.OBSERVED
    claim.why = "seen live at least once"
  end
  if claim.sightings >= Evidence.MEASURED_MIN and claim.conflicts == 0
     and claim.level < Evidence.MEASURED then
    claim.level = Evidence.MEASURED
    claim.why = ("%d consistent sightings, no contradictions"):format(claim.sightings)
  end
  return claim
end

--[[ Merge a regenerated claim with what was already known.

  Regenerating anim-names.lua from ROM must not throw away confirmations
  earned by play. The ROM half is authoritative for STRUCTURE (addresses,
  sizes, tiles); the live half is authoritative for CONFIDENCE. Keeping the
  stronger level, and carrying the counts, is what lets `--write` be run
  freely instead of being something to fear.
]]
function Evidence.reconcile(fresh, prior)
  fresh = fresh or Evidence.new()
  if not prior then return fresh end
  local out = Evidence.new(fresh.level, fresh.source)
  out.sightings = prior.sightings or 0
  out.conflicts = prior.conflicts or 0
  -- Take the stronger claim, EXCEPT that a refutation survives: a rebuild
  -- must not launder a known-false claim back into a tentative one.
  if prior.level == Evidence.REFUTED then
    out.level = Evidence.REFUTED
    out.why = prior.why or "previously refuted"
  elseif (prior.level or 0) > (out.level or 0) then
    out.level = prior.level
    out.why = prior.why
  else
    out.why = fresh.why
  end
  return out
end

-- Display colour, so a panel can show confidence without a legend.
Evidence.COLOURS = {
  [0] = { 255, 107, 107, 255 },   -- REFUTED   red
  [1] = { 150, 155, 160, 255 },   -- TENTATIVE grey
  [2] = { 255, 200,  87, 255 },   -- OBSERVED  amber
  [3] = { 143, 227, 136, 255 },   -- MEASURED  green
  [4] = { 120, 200, 255, 255 },   -- ROM       blue
}

function Evidence.colour(level)
  return Evidence.COLOURS[level] or Evidence.COLOURS[1]
end

-- One-line summary for a panel or a report.
function Evidence.describe(claim)
  if not claim then return "unknown" end
  local s = Evidence.name(claim.level)
  if claim.sightings and claim.sightings > 0 then
    s = ("%s (%dx"):format(s, claim.sightings)
    if claim.conflicts and claim.conflicts > 0 then
      s = ("%s, %d conflict%s"):format(s, claim.conflicts,
                                       claim.conflicts == 1 and "" or "s")
    end
    s = s .. ")"
  elseif claim.conflicts and claim.conflicts > 0 then
    s = ("%s (%d conflict%s)"):format(s, claim.conflicts,
                                      claim.conflicts == 1 and "" or "s")
  end
  return s
end

return Evidence
