--[[
  investigate_ring_sees_lua -- does the input-history ring record what
  joypad.set presses, or only the physical pad?

  THE QUESTION, and why it needs a control. verify_pk_pair_row held a punch and
  a kick on both pads for 240 frames and margin.layout() reported ZERO rows
  carrying two inline buttons. That has two completely different causes and
  they are indistinguishable from the probe's own output:

    A. joypad.set never reached the machine at all (a key name that resolves to
       nothing, the Lua input path not running in a headless harness, ...)
    B. it reached the machine and the DISPLAY did not see it -- the ring reads
       its input from somewhere the Lua writer does not write.

  So this measures both ends of the same frames:

    THE MACHINE  P1's IS_ATTACKING byte in the game's own RAM. Morrigan with a
                 punch held either starts an attack or she does not, and the
                 game is the authority on that. Nothing about the HUD is
                 involved.
    THE DISPLAY  margin.layout().rows.left.n_inline -- how many buttons the
                 margin actually drew on its newest row.

  A is "0 attacking ticks"; B is "attacking ticks > 0 and 0 drawn buttons".
  Both being zero would mean the run pressed nothing AND is measuring nothing,
  which is why the attack count is reported rather than asserted -- this is an
  investigate_, its job is to tell the two apart, not to pass.

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, see
  phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/investigate_ring_sees_lua.lua \
      --log investigate_ring_sees_lua.log \
      --marker INVESTIGATE_RING_SEES_LUA_DONE --timeout 180

  WHAT THE OUTPUT MEANS -- read the two numbers on the `# result:` line:

    attacking > 0, drawn_btn > 0   the ring sees Lua. The P+K probe's zero was
                                   about the PAIR specifically, not the path.
    attacking > 0, drawn_btn == 0  the machine got the input and the display
                                   did not. The ring reads a different source
                                   from the one joypad.set writes.
    attacking == 0                 nothing was pressed. The key names, or the
                                   Lua input path in a headless run. Do not
                                   read the display number at all.
]]

local Dev       = require('scripts.dev.harness')
local MemoryMap = require('scripts.state.memory-map')

local run = Dev.begin{
  title = "does the input ring see joypad.set, or only the physical pad",
  log = 'investigate_ring_sees_lua.log',
  marker = 'INVESTIGATE_RING_SEES_LUA_DONE',
  savestate = 'morrigan',
  require = { in_match = true, inputs = true, input_player = 1 },
}
if not run then return end
local log, K = run.log, (run.keys or {})

if not K.hp then
  Dev.check(run, false, "P1 hp key resolved")
  Dev.finish(run); return
end
log("# pressing: " .. tostring(K.hp))

local P1 = MemoryMap.P1_BASE
local P  = MemoryMap.Player

local attacking, drawn_btn, samples, max_inline = 0, 0, 0, 0
local dir_seen = {}

for f = 1, 180 do
  -- Held in bursts so the game re-triggers rather than sitting in one recovery.
  local set = {}
  if (f % 30) < 12 then set[K.hp] = true end
  pcall(joypad.set, set)
  emu.frameadvance()

  if memory.readbyte(P1 + P.IS_ATTACKING) ~= 0 then attacking = attacking + 1 end

  local g = margin.layout and margin.layout()
  if type(g) == 'table' and type(g.rows) == 'table' then
    local rg = g.rows.left
    if rg then
      samples = samples + 1
      if (rg.n_inline or 0) > 0 then drawn_btn = drawn_btn + 1 end
      if (rg.n_inline or 0) > max_inline then max_inline = rg.n_inline end
      -- has_dir is always true, but the DIR the row drew is not published; what
      -- is published is whether a cell/count was drawn, which tells us the row
      -- machinery ran at all.
      dir_seen[tostring(rg.has_cell) .. "/" .. tostring(rg.has_count)] = true
    end
  end
end

local shapes = {}
for k in pairs(dir_seen) do shapes[#shapes + 1] = k end
table.sort(shapes)

log(("# result: attacking=%d  drawn_btn=%d  max_inline=%d  row_samples=%d")
    :format(attacking, drawn_btn, max_inline, samples))
log("# row shapes seen (has_cell/has_count): " .. table.concat(shapes, ", "))

Dev.check(run, samples > 0,
  ("non-vacuity: %d frames with a published left-column row"):format(samples))
Dev.check(run, attacking > 0,
  ("the MACHINE received the press: %d frames with IS_ATTACKING set"):format(attacking))
Dev.check(run, drawn_btn > 0,
  ("the DISPLAY drew it: %d frames whose newest row carried a button"):format(drawn_btn))

Dev.finish(run)
