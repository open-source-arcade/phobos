--[[
  Accumulates what was actually seen live, so ordinary play becomes evidence.

  WHY THIS EXISTS. anim-names.lua is generated from a human's Ghidra
  annotations. --audit proves the blocks are well-formed; nothing proves the
  block labelled "5HP" is standing heavy punch. The only thing that can settle
  that is the game: hold HP, see which block goes live. This records exactly
  that, from normal play, so no scripted probe is needed.

  It also records pointers that land in NO block -- the 39 unnamed gaps
  between Demitri's named animations, and every character the annotations do
  not cover. Those are the map's blank areas, and playing the game is the
  cheapest way to find out where they are.

  WHAT "CONFIRMED" MEANS HERE, precisely: a label was live while a stable set
  of inputs was held. That is evidence the annotation is right, not proof --
  a move can be reached more than one way, and an input can be held during a
  move it did not cause. So this stores the SIGNATURE and the counts and
  leaves judgement to tools/anim_names_from_rom.py --confirm and to a human
  reading it. It never rewrites a label.

  Pure: no emulator calls, no io. State goes in, a serialisable table comes
  out, which is what makes it testable in the plain Lua runner.
]]

local Obs = {}

function Obs.new()
  return { labels = {}, unnamed = {}, ticks = 0 }
end

--[[ Record one observation.

  label    the move that was live, or nil if the pointer named nothing
  index    frame within that move (1-based)
  inputs   { ["P1 Right"] = true, ... } held on this tick
  verified true if the frame's pieces were confirmed on screen this tick
  ptr      the raw pointer, used only for the unnamed case
]]
function Obs.record(store, label, index, inputs, verified, ptr)
  store.ticks = store.ticks + 1

  if not label then
    if ptr then
      local key = string.format("0x%06X", ptr)
      store.unnamed[key] = (store.unnamed[key] or 0) + 1
    end
    return
  end

  local e = store.labels[label]
  if not e then
    e = { count = 0, verified = 0, frames = {}, inputs = {} }
    store.labels[label] = e
  end
  e.count = e.count + 1
  if verified then e.verified = e.verified + 1 end
  if index then e.frames[tostring(index)] = (e.frames[tostring(index)] or 0) + 1 end
  for k, held in pairs(inputs or {}) do
    if held then e.inputs[k] = (e.inputs[k] or 0) + 1 end
  end
end

--[[ Inputs held for at least `ratio` of a label's observations.

  A move's own button is held for only the first few frames of it, so a high
  threshold would reject the very thing being looked for. The default is
  deliberately low, and the raw counts are kept so the threshold can be
  argued with rather than trusted.
]]
function Obs.signature(entry, ratio)
  ratio = ratio or 0.10
  local out = {}
  for k, n in pairs(entry.inputs or {}) do
    if entry.count > 0 and (n / entry.count) >= ratio then
      out[#out + 1] = k
    end
  end
  table.sort(out)
  return out
end

-- Serialisable snapshot. Sorted so the file diffs cleanly between sessions.
function Obs.summary(store)
  local labels = {}
  for label, e in pairs(store.labels) do
    labels[label] = {
      count = e.count,
      verified = e.verified,
      frames = e.frames,
      inputs = e.inputs,
      signature = Obs.signature(e),
    }
  end
  return { ticks = store.ticks, labels = labels, unnamed = store.unnamed }
end

-- Fold a previous session's file back in, so evidence accumulates across runs
-- instead of each session starting blind.
function Obs.merge(store, prior)
  if type(prior) ~= "table" then return store end
  store.ticks = store.ticks + (prior.ticks or 0)
  for label, p in pairs(prior.labels or {}) do
    local e = store.labels[label]
    if not e then
      e = { count = 0, verified = 0, frames = {}, inputs = {} }
      store.labels[label] = e
    end
    e.count = e.count + (p.count or 0)
    e.verified = e.verified + (p.verified or 0)
    for k, n in pairs(p.frames or {}) do e.frames[k] = (e.frames[k] or 0) + n end
    for k, n in pairs(p.inputs or {}) do e.inputs[k] = (e.inputs[k] or 0) + n end
  end
  for k, n in pairs(prior.unnamed or {}) do
    store.unnamed[k] = (store.unnamed[k] or 0) + n
  end
  return store
end

return Obs
