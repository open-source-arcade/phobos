--[[
  Frame-indexed history of dummy-state snapshots, behind a query API.

  This replaces the bare `last_dummy_dict` global (a table keyed by frame
  number that hooks/register-before.lua wrote and guardCancel.lua indexed
  directly). Two reasons it is worth owning:

  1. ALLOCATION. The old shape stored a BRAND NEW 99-key table every
     frame and dropped the 100-frames-ago one. That table measures at
     5.06 KB, and dummyState builds it about twice per displayed frame --
     ~600 KB/s of garbage, which is the sawtooth-to-3MB the profiler
     shows. Here the ring's tables are allocated ONCE and refilled in
     place (dummyState.get_dummy_state(out)), so a frame costs nothing.
     Retained memory is unchanged: the same DEPTH snapshots stay live,
     they are just the same tables over and over.

  2. LIFETIME. Recycling is only safe if nobody holds a snapshot longer
     than the window, and that contract has to live somewhere it can be
     stated and tested. It is stated here:

       A snapshot returned by at()/back() is valid until DEPTH more
       frames have been recorded, at which point its table is recycled
       and refilled. Read the fields you need now; do not stash the
       table. (Need to keep one? Copy it.)

     Today's deepest read is 2 frames back (guardCancel.lua), against a
     DEPTH of 100 -- a 50x margin.

  Also note get_dummy_state() assigns every one of its keys
  unconditionally, so a refilled slot never carries a stale value from
  its previous life. A future conditional key would need clear-on-reuse
  here; there is a spec covering exactly that expectation.

  WARMUP: the ring's tables are created lazily, so the first DEPTH frames
  after a reset still allocate one snapshot each (~5 KB) before settling
  to zero. That is one-time and equal to what the old code held anyway --
  but it does mean an alloc_profile() window opened in the first ~100
  frames of a match measures warmup, not steady state. Profile after the
  match has been running a moment.
]]

local SnapshotHistory = {}

-- Matches the old globals.stats.dummy_snapshot_history_max default, so
-- the retained window is byte-for-byte the behaviour this replaced.
local DEPTH = 100

local slots  = {}   -- ring of reusable snapshot tables
local stamps = {}   -- stamps[i] = the frame number slots[i] holds
local head   = 0    -- ring index of the most recent snapshot
local count  = 0    -- how many slots are populated (<= DEPTH)

-- Resize the ring. Drops all history (the old tables no longer line up
-- with the new modulus), so this is startup/config-time only.
function SnapshotHistory.configure(depth)
  if type(depth) ~= "number" or depth < 3 then
    -- 3 is the floor: guardCancel reads current, -1 and -2.
    return nil, "snapshot-history: depth must be a number >= 3"
  end
  DEPTH = math.floor(depth)
  SnapshotHistory.reset()
  return DEPTH
end

function SnapshotHistory.reset()
  slots, stamps, head, count = {}, {}, 0, 0
end

function SnapshotHistory.depth() return DEPTH end
function SnapshotHistory.count() return count end

-- Claim the slot for `frame` and hand back its table for the caller to
-- fill in place. The table is whatever occupied that ring position
-- DEPTH frames ago (or a fresh one while the ring is still filling).
function SnapshotHistory.slot(frame)
  if type(frame) ~= "number" then return nil, "snapshot-history: frame must be a number" end
  head = (head % DEPTH) + 1
  if not slots[head] then slots[head] = {} end
  if count < DEPTH then count = count + 1 end
  stamps[head] = frame
  return slots[head]
end

-- The snapshot recorded for an absolute frame number, or nil if that
-- frame is outside the retained window. O(1): frames are consecutive, so
-- the index follows from the distance back -- but the stamp is still
-- checked, so a frame gap (savestate load, counter reset) returns nil
-- rather than a confidently wrong neighbour.
function SnapshotHistory.at(frame)
  if count == 0 or type(frame) ~= "number" then return nil end
  local back = stamps[head] - frame
  if back < 0 or back >= count then return nil end
  local i = ((head - 1 - back) % DEPTH) + 1
  if stamps[i] ~= frame then return nil end
  return slots[i]
end

-- n frames back from the most recent recorded frame (0 = most recent).
function SnapshotHistory.back(n)
  if count == 0 then return nil end
  return SnapshotHistory.at(stamps[head] - (n or 0))
end

-- The most recent recorded frame number, or nil if nothing recorded yet.
function SnapshotHistory.current_frame()
  if count == 0 then return nil end
  return stamps[head]
end

-- True when every one of `frames` (absolute numbers) is in the window --
-- the "do I have enough history to diff yet?" guard consumers used to
-- spell out as a chain of nil checks against the raw table.
function SnapshotHistory.has(...)
  local n = select("#", ...)
  for i = 1, n do
    if not SnapshotHistory.at((select(i, ...))) then return false end
  end
  return n > 0
end

return SnapshotHistory
