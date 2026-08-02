--[[
  INVESTIGATION: one move, in full -- Demitri's jumping LP (8jLP).

      lemalta test --needs-render \
        --lua /home/nbee/dev/anita/phobos/scripts/probes/engine/investigate_8jlp.lua \
        --log investigate_8jlp.log --marker EIGHT_JLP_DONE --timeout 300

  WHY ONE MOVE. The live panel shows a composite that is "almost all there,
  just in the wrong order", and the panel cannot settle why: it accumulates
  across frames, holds stale state, and shows one tick at a time. A move with
  six frames and five pieces is small enough to dump ENTIRELY and read.

  8jLP is a good specimen: short, unambiguous to perform (up, then LP in the
  air), and already exercised by hand -- sprite-list 0x1380E4, five pieces,
  including one 4x4 which is where a shape error would show up worst.

  WHAT IT RECORDS, per drawn tick while the move is live:
    * the animation pointer, and which frame of the block it is
    * the ROM descriptor: every piece's tile and size byte
    * EVERY objtap object -- tile, x, y, pal, flip, bx, by, prio -- not just
      the ones that matched. What did not match is the interesting part when
      pieces are in the wrong place.

  It deliberately does NOT compute offsets or draw anything. The panel already
  does that and the answer is in doubt; this captures the raw inputs so the
  arithmetic can be checked offline against a fixed dataset rather than
  against a moving game.

  --needs-render is REQUIRED: Cps2ObjDraw only runs once pBurnDraw is set,
  which needs a mapped window. Without it every objtap capture is silently
  empty and this records nothing while appearing to work.
]]

local Dev       = require 'scripts.dev.harness'
local MemoryMap = require 'scripts.state.memory-map'
local AnimNames = require 'scripts.state.anim-names'

local P1 = MemoryMap.P1_BASE
local TARGET = "8jLP"

local run = Dev.begin{
  title = "capture Demitri's jumping LP in full: ROM descriptor vs drawn objects",
  log = "investigate_8jlp.log",
  marker = "EIGHT_JLP_DONE",
  savestate = "../dev-scripts/savestates/vsavj_p1_demitri.fs",
  require = { in_match = true, inputs = true },
  streams = true,
}
if not run then return end
local log, KEYS = run.log, run.keys
local function key(n) return (KEYS and KEYS[n]) or n end

if objtap and objtap.enable then objtap.enable(1) end

-- Jump straight up, then press LP in the air. Held rather than tapped: the
-- harness drives every tick, and releasing between ticks reads as a tap.
local PHASES = {
  { name = "settle",  ticks = 60,  keys = {} },
  { name = "jump",    ticks = 18,  keys = { "P1 Up" } },
  { name = "jlp",     ticks = 40,  keys = { "P1 Up", "P1 Weak Punch" } },
  { name = "land",    ticks = 40,  keys = {} },
}

local frameskip = require 'scripts.core.frameskip-service'
if frameskip.registerStart then frameskip.registerStart() end

local pi, pframe, done = 1, 0, false
local captured, seen_frames = 0, {}

local function objects()
  if not (objtap and objtap.count) then return {} end
  local n, out = objtap.count() or 0, {}
  for i = 0, n - 1 do
    local o = objtap.get(i)
    if o then out[#out + 1] = o end
  end
  return out
end

frameskip.get_current_frame_frameskip_data():subscribe(function(data)
  if done then return end
  local ph = PHASES[pi]
  if not ph then return end

  local set = {}
  for _, k in ipairs(ph.keys) do set[key(k)] = true end
  pcall(joypad.set, set)

  run.frame = run.frame + 1
  pframe = pframe + 1
  if pframe >= ph.ticks then pi, pframe = pi + 1, 0 end

  -- COMPLETION IS CHECKED HERE, before any of the filters below. Placed
  -- after them it only ran on a tick where the move happened to be live, so
  -- a run that never performed the move -- exactly the failure worth
  -- reporting -- would hang until the timeout instead of saying so.
  if not PHASES[pi] then
    done = true
    log(("# captured %d drawn tick(s) of %s"):format(captured, TARGET))
    local list = {}
    for i = 1, 6 do
      list[#list + 1] = ("%d:%s"):format(i, seen_frames[i] or "-")
    end
    log("# frames seen (index:count): " .. table.concat(list, " "))
    if captured == 0 then
      log("# NOTHING CAPTURED. Either the move never played (check the input")
      log("# phases against this savestate) or objtap is empty -- the latter")
      log("# means --needs-render was omitted, which fails silently.")
    end
    Dev.check(run, captured > 0,
              ("captured drawn ticks of %s"):format(TARGET))
    Dev.finish(run)
    return
  end

  -- Only DRAWN ticks: on a skipped tick objtap still holds the previous
  -- frame's objects, and recording those against this frame is exactly the
  -- mistake being investigated.
  if data and data.last_frame_was_skipped then return end

  local ptr = memory.readdword(P1 + 0x1C)
  local block, index = AnimNames.lookup(ptr)
  if not (block and block.label == TARGET) then return end

  local frame = block.seq[index]
  if not frame then return end

  local tiles, sizes = {}, {}
  for i, t in ipairs(frame.tiles or {}) do tiles[i] = t end
  for i, s in ipairs(frame.sizes or {}) do sizes[i] = s end

  local objs = {}
  for _, o in ipairs(objects()) do
    objs[#objs + 1] = { tile = o.tile, x = o.x, y = o.y, pal = o.pal,
                        flip = o.flip, bx = o.bx, by = o.by, prio = o.prio }
  end

  run.streams:emit("8jlp.frame", {
    ptr = ptr, frame = index, frames = block.frames,
    list = frame.list, tiles = tiles, sizes = sizes,
    objects = objs, object_count = #objs,
  })
  captured = captured + 1
  seen_frames[index] = (seen_frames[index] or 0) + 1
end)
