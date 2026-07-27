-- Entry point.
--
-- Everything this used to do -- requires, wiring, hook registration --
-- now lives in scripts/app.lua, which RETURNS. This file exists only to
-- start the loop, so that requiring the application does not trap the
-- caller in it. See app.lua's header for why that mattered.
require('scripts.app').run()
