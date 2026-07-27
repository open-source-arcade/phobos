--[[
  The ImGui panel for the hitbox-sync playground.

  Split out of scripts/playground_hitbox_sync.lua so it can be exercised
  off-emulator against scripts/tests/fake-emulator.lua's imgui stub. That
  is not ceremony: writing this panel produced two bugs that only reading
  the binding caught -- imgui.TextColored takes 0-255 components in this
  binding rather than ImGui's native floats (floats render near-black),
  and imgui.Checkbox returns (changed, new_value), so assigning its FIRST
  return makes every toggle snap back the next frame. A spec now covers
  both.

  Draws nothing but the panel; owns no state. The probe and a small `ui`
  table are passed in, and the caller applies whatever the panel returns.
]]

local SyncPanel = {}

-- ---- the panel -------------------------------------------------------
-- 0-255 components: imgui.TextColored in this binding takes bytes, not
-- ImGui's native 0.0-1.0 floats (per its @luadoc). Passing floats renders
-- everything very nearly black, which reads as a broken panel.
local GREEN = { 143, 227, 136, 255 }
local AMBER = { 255, 200,  87, 255 }
local RED   = { 255, 107, 107, 255 }
local DIM   = { 154, 160, 166, 255 }

function SyncPanel.draw(probe, live, note, ui, pipeline)
  imgui.SetNextWindowSize(420, 380)
  if not imgui.Begin("Hitbox sync") then imgui.End() return end

  imgui.Text(string.format("logic %d   anim %d   skipflag %s   emu %d",
    live.logic or -1, live.anim or -1, tostring(live.skip), live.emu or -1))
  imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4],
    "the game's own counters, read live")
  imgui.Separator()

  if note then
    -- Never render a blank or a zero here: "no reading" and "perfectly in
    -- sync" would look identical, which is how an instrument lies.
    imgui.TextColored(RED[1], RED[2], RED[3], RED[4], "no reading")
    imgui.Text(note)
  else
    local s = probe.last
    if s then
      local c = (s.logic_lag <= 1) and GREEN or AMBER
      imgui.TextColored(c[1], c[2], c[3], c[4], string.format(
        "drawn boxes are %d logic frames behind", s.logic_lag))
      imgui.Text(string.format("anim %s   emu %s   DRAW_DELAY %s",
        tostring(s.anim_lag), tostring(s.emu_lag), tostring(s.draw_delay)))
    else
      imgui.Text("waiting for a sample...")
    end
  end

  imgui.Separator()
  local d = probe:distribution()
  imgui.Text(string.format("samples %d   rejected %d", d.total, d.skipped))
  if d.total > 0 then
    imgui.Text(string.format("logic lag  mode %s   range %s..%s",
      tostring(d.mode), tostring(d.min), tostring(d.max)))
    for _, r in ipairs(d.rows) do
      imgui.Text(string.format("   %d frames : %6d   %5.1f%%", r.lag, r.n, r.pct))
    end
    imgui.Separator()
    imgui.Text("by frameskip flag")
    for _, r in ipairs(probe:cycle_table()) do
      imgui.Text(string.format("   %-4s mean %.2f   range %d..%d   n %d",
        tostring(r.cycle), r.mean, r.min, r.max, r.n))
    end
    imgui.Separator()
    if probe:varies_by_cycle() then
      imgui.TextColored(RED[1], RED[2], RED[3], RED[4],
        "tick-lag varies with skip state")
      imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4],
        "expected: fixed frame delay, 4 logic ticks per 3 frames")
    elseif d.stable and d.total > 60 then
      imgui.TextColored(GREEN[1], GREEN[2], GREEN[3], GREEN[4],
        string.format("stable at %d logic frame(s) behind", d.mode))
    end
  end

  -- Pipeline offset: does the overlay paint with RAM in the state that
  -- produced the picture? This is the floor under every figure above --
  -- a non-zero here cannot be fixed by any DRAW_DELAY, because the error
  -- is in the render path rather than the script.
  if pipeline then
    imgui.Separator()
    imgui.Text("pipeline: draw vs end-of-frame")
    local pr = pipeline:report()
    if pr.samples == 0 then
      imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4], "   no samples yet")
    else
      imgui.Text(string.format("   emu %s   anim %s   logic %s   n %d",
        tostring(pr.emu.mode), tostring(pr.anim.mode), tostring(pr.logic.mode),
        pr.samples))
      local inframe = pipeline:draws_in_frame()
      local c = inframe and GREEN or RED
      imgui.TextColored(c[1], c[2], c[3], c[4], "   " .. pipeline:verdict())
    end
  end

  imgui.Separator()
  -- The panel owns no state: it REQUESTS a reset and the caller performs
  -- it. Rebuilding the probe here would only rebind a local and silently
  -- do nothing to the caller's copy.
  if imgui.Button("Reset stats") then ui.reset_requested = true end
  imgui.SameLine()
  local _, paused = imgui.Checkbox("Pause", ui.paused); ui.paused = paused
  imgui.SameLine()
  local _, overlay = imgui.Checkbox("Game overlay", ui.overlay); ui.overlay = overlay

  local _, rec = imgui.Checkbox("Record to NDJSON", ui.recording); ui.recording = rec
  if ui.recording and ui.stream_path then
    imgui.TextColored(DIM[1], DIM[2], DIM[3], DIM[4], "-> " .. ui.stream_path)
  end
  if ui.stream_err then
    imgui.TextColored(RED[1], RED[2], RED[3], RED[4], "stream: " .. ui.stream_err)
  end

  imgui.End()
  return ui
end


return SyncPanel
