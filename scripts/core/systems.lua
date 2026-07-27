--[[
  System lifecycle contract: a system module may implement
    registerAfter(...)
    guiRegister(...)
  and gets driven from the ordered registry below instead of the
  entrypoint hand-listing each call.

  registerStart and emu.registerbefore are deliberately NOT covered here.
  Both looked like they'd fit the same pattern at a glance, but turned out
  to be real sequential pipelines with data flowing between steps (e.g.
  registerStart's return values get stashed under bespoke globals.* field
  names that later steps depend on; registerbefore threads controller
  input and dummy-neutral output through several later calls). Forcing
  those into a uniform "call every system the same way" registry would
  mean either passing a big mutable context through anyway (no real
  simplification) or risking breaking the sequencing -- so they stay as
  explicit, readable pipelines in vsav_training_master_script.lua.

  registerAfter and guiRegister are the two hooks that actually are just
  "call these independent things," which is what makes them safe to
  collect here.
]]

local Systems = {}

local Safe               = require "scripts.core.safe"
local allocProfiler      = require "scripts.dev.alloc-profiler"
local vsavScriptModule   = require "scripts.legacy.vsavscriptv2"
local cps2HitboxModule   = require "scripts.state.cps2-hitboxes"
local frameDataModule    = require "scripts.trainers.framedata"
local macroLuaModule     = require "scripts.vendor.macro"
local hudModule          = require "scripts.ui.hud"
local timersModule       = require "scripts.trainers.timers"
local menuModule         = require "scripts.ui.menu"
local inpHistoryModule   = require "scripts.ui.inputHistory"

-- Order matches the original hand-written call order exactly.
local registerAfterSystems = {
  { name = "vsavscript:after", module = vsavScriptModule },
  { name = "cps2-hitbox:after", module = cps2HitboxModule },
  { name = "framedata:after", module = frameDataModule, args = function() return globals.config.options.mo_enable_frame_data end },
  { name = "macro:after", module = macroLuaModule },
}

-- vsavScriptModule.runCheats() used to sit between the cps2Hitbox and
-- timers guiRegister calls -- it isn't a guiRegister call itself (no
-- shared "system" contract with the others), so the registry is split in
-- two here and vsav_training_master_script.lua calls runCheats() between
-- them, preserving the exact original order.
local guiRegisterSystemsBeforeCheats = {
  { name = "hud:gui", module = hudModule },
  { name = "vsavscript:gui", module = vsavScriptModule, args = function() return display_hud, display_movelist end },
  { name = "cps2-hitbox:gui", module = cps2HitboxModule, args = function() return globals.config.options.display_hitbox_default end },
}

local guiRegisterSystemsAfterCheats = {
  { name = "timers:gui", module = timersModule },
  { name = "menu:gui", module = menuModule },
  { name = "inputHistory:gui", module = inpHistoryModule, args = function() return globals.state._input end,
    when = function() return globals.config.options.show_scrolling_input == true end },
}

-- Each system is dispatched under Safe.call: an error in one system is
-- isolated (logged once) instead of aborting the rest of the frame's draws.
-- Every dispatched system is also booked against its own name by the
-- allocation profiler (a no-op unless a window is running). This is the
-- one chokepoint every draw/after system passes through, so instrumenting
-- here attributes hud, hitboxes, menu, input history, framedata and macro
-- without touching any of them.
local P = allocProfiler.measure

local function run(systems, hook_name)
  for _, system in ipairs(systems) do
    local fn = system.module[hook_name]
    if fn and (not system.when or system.when()) then
      if system.args then
        P(system.name, Safe.call, system.name, fn, system.args())
      else
        P(system.name, Safe.call, system.name, fn)
      end
    end
  end
end

function Systems.registerAfter()
  run(registerAfterSystems, "registerAfter")
end

function Systems.guiRegisterBeforeCheats()
  run(guiRegisterSystemsBeforeCheats, "guiRegister")
end

function Systems.guiRegisterAfterCheats()
  run(guiRegisterSystemsAfterCheats, "guiRegister")
end

return Systems
