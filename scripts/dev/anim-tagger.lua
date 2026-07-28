--[[
  Tags animation blocks with the move the GAME says it just started.

  THE PROBLEM THIS SOLVES. anim-names.lua's labels come from a human's Ghidra
  annotations. --audit proves the blocks are well-formed; nothing proves the
  block labelled "LP_Chaos_Flare" is Chaos Flare. Holding a button while it
  plays is correlation. What settles it is the game naming the move itself.

  IT ALREADY DOES. breakpoint-catalog.lua carries per-character, per-move code
  addresses -- DE_ChaosFlare_Attempt, DE_BatSpin_Attempt, DE_DemonCradle_Attempt,
  DE_SPCL_ChaosFlare_Air. Hook one, and when it fires the game has told you
  which move is being attempted, by name. Whatever animation block goes live
  in the next few ticks is that move. Agreement between the handler's name and
  the block's label is CONFIRMATION from two independent annotation efforts;
  disagreement is a mislabelled block, which is worth more than a silent pass.

  TWO TRAPS, both encoded below.

  1. Four of Demitri's 29 catalog entries (DE_idle, DE_walk_forward,
     DE_walk_backward, DE_crouch) have addresses that are animation DATA, not
     code -- the catalog inferred "handler" from the label. An exec hook there
     never fires, and a never-firing hook is indistinguishable from a move
     that never happened. armable() drops them.

  2. Every catalog entry is verified = false: inferred from its label, never
     observed firing. So a hook that does fire is itself evidence about the
     CATALOG, not just about the animation. Both directions are recorded.

  Pure: no emulator calls, no io. Testable in the plain runner.
]]

local Tagger = {}

--[[ Reduce a name to comparable words.

  Handler and block names come from different annotation passes and different
  conventions: "DE_ChaosFlare_Attempt" vs "LP_Chaos_Flare",
  "DE_CommaEX_MidnightPleasure" vs "Midnight_Pleasure_Hit". Stripping the
  character prefix, the strength/variant prefixes, the role suffixes and all
  separators leaves the move itself: "chaosflare", "midnightpleasure".

  Deliberately NOT fuzzy. A near-match between two independent labels is
  exactly the kind of thing that reads as confirmation while being wrong, so
  this only ever reports exact-after-normalisation, and the raw names are kept
  so a human can judge the rest.
]]
local STRENGTH = { "^lp", "^mp", "^hp", "^lk", "^mk", "^hk", "^es", "^ex",
                   "^commaex", "^spcl", "^air", "^ground", "^dash" }
local ROLE = { "attempt$", "execute$", "start$", "hit$", "end$", "recovery$",
               "middle$", "whiff$", "air$", "%d+$" }

function Tagger.normalise(name)
  if type(name) ~= "string" then return nil end
  local s = name:lower():gsub("[^%a%d]", "")
  s = s:gsub("^de", ""):gsub("^bu", ""):gsub("^mo", ""):gsub("^bi", "")
  -- Strip role suffixes and strength prefixes repeatedly: names carry more
  -- than one ("DE_CommaEX_MidnightPleasure_Attempt").
  for _ = 1, 3 do
    for _, p in ipairs(ROLE)     do s = s:gsub(p, "") end
    for _, p in ipairs(STRENGTH) do s = s:gsub(p, "") end
  end
  return s ~= "" and s or nil
end

-- True when a handler name and a block label denote the same move.
function Tagger.match(handler, label)
  local a, b = Tagger.normalise(handler), Tagger.normalise(label)
  return a ~= nil and b ~= nil and a == b
end

--[[ Catalog entries safe to arm as exec hooks.

  Drops any whose address falls inside a known animation block: that is data,
  and hooking it fires never. `blocks` is anim-names.lua's BLOCKS.
]]
function Tagger.armable(entries, blocks)
  local out, dropped = {}, {}
  for _, e in ipairs(entries or {}) do
    local is_data = false
    for _, b in ipairs(blocks or {}) do
      if e.address >= b.addr and e.address < b.addr + b.frames * 0x18 then
        is_data = true
        break
      end
    end
    if is_data then dropped[#dropped + 1] = e else out[#out + 1] = e end
  end
  return out, dropped
end

--[[ Decide what a fired handler says about a block that went live after it.

  Returns a verdict table rather than a boolean, because "they disagree" is a
  finding to surface, not a failure to swallow:
    agree    = true  -> the block's label is confirmed by the game
    agree    = false -> the names denote different moves; one of the two
                        annotation passes is wrong, and which is a human call
]]
function Tagger.verdict(handler, label, ticks_apart, window)
  window = window or 12
  if not handler or not label then return nil end
  if ticks_apart and ticks_apart > window then return nil end
  return {
    handler = handler,
    label = label,
    agree = Tagger.match(handler, label),
    normalised = { Tagger.normalise(handler), Tagger.normalise(label) },
    ticks_apart = ticks_apart,
  }
end

return Tagger
