--[[
  Put a real knockdown on the VSAV Timeline strip, then leave the game running
  so the panel can be looked at.

  Not a test -- there is no marker and it never finishes. It exists because a
  panel screenshot taken on a bare `lemalta launch` shows every field as zero
  (no match is loaded), and a zero read outside a match says nothing about what
  a label means inside one. That mistake was made once already.

  Deliberately self-contained: no `require`. A plain `launch --lua` does not
  necessarily get the harness's package.path, and the joypad-key discovery is
  twenty lines, so inlining it removes a failure mode rather than adding one.

    lemalta launch --lua scripts/drive_knockdown_for_panel.lua
]]

local P1, P2 = 0xFF8400, 0xFF8800
local X_POS  = 0x10
local SPEED  = 0xFF8116   -- game_speed; 0 draws every tick, higher skips

-- Same matching rules as scripts/utilities/joypad-keys.lua: the player tag is
-- matched CASE-INSENSITIVELY, because FBNeo names keys "P2 Weak Punch" and a
-- lowercase find silently fell back to P1's pad once.
local function discover(player)
  local keys = {}
  local ok, t = pcall(joypad.get, player)
  if not ok or type(t) ~= "table" then return keys end
  local names = {}
  for k in pairs(t) do names[#names + 1] = k end
  table.sort(names)
  local WANT = {
    up = "Up", down = "Down", left = "Left", right = "Right",
    lp = "Weak Punch", mp = "Medium Punch", hp = "Strong Punch",
    lk = "Weak Kick",  mk = "Medium Kick",  hk = "Strong Kick",
  }
  local tag = "p" .. tostring(player)
  for role, suffix in pairs(WANT) do
    for _, n in ipairs(names) do
      if n:sub(-#suffix) == suffix and n:lower():find(tag, 1, true) then
        keys[role] = n; break
      end
    end
  end
  return keys
end

local function gap()
  return math.abs(memory.readword(P1 + X_POS) - memory.readword(P2 + X_POS))
end
local function toward(k)
  return (memory.readword(P1 + X_POS) <= memory.readword(P2 + X_POS)) and k.right or k.left
end

-- Let the machine come up before touching it.
for _ = 1, 60 do emu.frameadvance() end

local k = discover(1)
print("joypad keys: " .. tostring(k.right) .. " / " .. tostring(k.hk))

-- Load a real match. savestate.library_load is the catalogue accessor, so this
-- lands the same state the Savestates panel would.
if type(savestate.library_load) == "function" then
  local ok, why = savestate.library_load("vsavj_p1_demitri.fs")
  print("library_load -> " .. tostring(ok) .. " " .. tostring(why or ""))
else
  print("savestate.library_load missing -- build is older than step 3")
end
-- PIN NORMAL SPEED. The rig boots at game_speed 6, which is turbo: the game
-- computes logic ticks faster than it renders frames, the recorder samples per
-- RENDERED frame, and the strip legitimately reports a fifth of the ticks as
-- never sampled. Reading the bars under that is reading frameskip, not state -
-- which is exactly what a first pass here did (959 of 5179 ticks unsampled).
local prior_speed = memory.readbyte(SPEED)
memory.writebyte(SPEED, 0)
for _ = 1, 30 do emu.frameadvance() end
print(("after load: P1 char_id=%d  gap=%d  game_speed %d -> %d")
  :format(memory.readbyte(P1 + 0x382), gap(), prior_speed, memory.readbyte(SPEED)))

-- Walk into range. Bounded, so a wrong direction ends rather than hangs.
local walked = 0
while gap() > 34 and walked < 240 do
  joypad.set({ [toward(k)] = true })
  emu.frameadvance()
  walked = walked + 1
end
print(("closed to gap %d in %d ticks"):format(gap(), walked))

-- Sweep: 2HK, the known knockdown. Held for a few ticks, then released.
for i = 1, 6 do
  joypad.set({ [k.down] = true, [k.hk] = true })
  emu.frameadvance()
end

-- Let the whole knockdown and getup play out on the strip.
for _ = 1, 180 do emu.frameadvance() end
print(("knockdown done; P2 +0x140=%d landed=%d")
  :format(memory.readbyte(P2 + 0x140), memory.readbyte(P2 + 0x07)))
print("IDLING -- the strip now holds a real knockdown. Alt+L for the panel.")

-- Idle forever so the panel can be inspected. No marker, no exit.
while true do emu.frameadvance() end
