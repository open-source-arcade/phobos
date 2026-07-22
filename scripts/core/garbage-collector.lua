--[[
  Owns the "periodically check Lua heap size, force a full collection
  once it gets big" policy that used to live inline in the main while
  loop of vsav_training_master_script.lua. Pulled into its own service so
  it has one obvious home rather than being another few lines buried in
  the entrypoint's loop body -- and so it's a single place to instrument
  (e.g. log collections) later.
]]

local GarbageCollector = {}

local COLLECTION_THRESHOLD_KB = 15000

-- Returns the measured heap size (KB) and whether a collection was
-- triggered, in case a caller wants to log/track it.
function GarbageCollector.collectIfNeeded()
	local amount_kb = collectgarbage("count")
	local collected = false
	if amount_kb > COLLECTION_THRESHOLD_KB then
		collectgarbage("collect")
		collected = true
	end
	return amount_kb, collected
end

return GarbageCollector
