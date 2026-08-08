--[[
  verify_margin_drop_reason -- when the shell does NOT draw a margin, does it
  say why, and does it say the same thing scripts/ui/margin-layout.lua would?

  WHAT THIS IS FOR, and it was paid for on 2026-08-07. A live session had
  `margin_shrink_game = 3` (Never Shrink Game) on a window the game already
  filled, so there was no pillarbox slack to spend, no side could reach its
  minimum, and margin_panels.cpp's ComputeLayout dropped all four. The report
  was "there's a bug and the margins are totally gone". There was no bug. The
  shell knew exactly why it had dropped every side and threw the reason away --
  while a CLAMPED side had been printing "narrowed" in its own corner since the
  margins landed.

  So a drop reason is published now (MarginGeometry.drop_reason /
  MarginDropReasonText, src/burner/margin_publish.h) and comes back through
  `margin.layout().regions.<side>.reason`. This is the check on it. Without a
  read-back the only witness for a dropped margin is a photograph of an absence,
  which is not a witness at all.

  WHAT IT ASSERTS. Four things, and the last two are the ones that can catch a
  renderer that publishes a plausible-looking constant:

    1. AGREEMENT. For every side, the shell's `reason` equals the reason
       MarginLayout.compute() gives for the same avail/aspect/want, run from
       margin.publishedconfig(). Same vocabulary on both sides -- the three
       strings are MarginLayout.REASON_*, pinned in margin_layout_spec and
       mirrored verbatim in MarginDropReasonText(). This is a real comparison
       because the two answers come from different languages and different code
       paths; nothing here re-reads the shell's own number and agrees with it.
    2. `want` AND `clamped` AGREE TOO, on the same terms. `clamped` is what the
       renderer draws "narrowed" for and nothing could assert on it before.
    3. THE BIDIRECTIONAL INVARIANT. A side that is SHOWN must carry no reason at
       all -- absent, not an empty string -- and a side that is NOT shown must
       carry one. Half of that is what a renderer forgetting to publish looks
       like; the other half is what a renderer publishing a stale reason over a
       margin that came back looks like. Neither is visible in a screenshot.
    4. `want > 0` on every side dropped for want of room. A drop that cannot say
       what it was refused is barely better than a silent one -- "asked 129 px,
       got nothing" is the sentence the user needed.

  NON-VACUITY, and it is the check that matters most here. A healthy window
  drops nothing, so "0 disagreements" is exactly what a probe reading a field
  the shell never fills would also report. Two floors:

    - N >= 30 frames with BOTH a published geometry and a published config, so
      the comparison actually ran.
    - at least one side seen carrying a NON-NIL reason. In the default
      placement `top` holds no panel, so it reports "not requested" on every
      frame and this floor is met on any rig. If it is not met, the `reason`
      channel is empty and every agreement above is vacuous.

  WHAT THIS PROBE CANNOT REACH ON A HEALTHY RIG, said plainly rather than
  implied by a green line. The `no room` / `no room (game locked)` branches only
  fire on a config that cannot be satisfied, and the settings that produce one
  are phobos's (`margin_shrink_game`, `margin_thick_*`) and are NOT writable
  from here -- the training menu owns them. So a default run exercises the
  "not requested" branch and the agreement machinery, and reports which reasons
  it saw. To reach the branch this whole change exists for, reproduce it:

      training menu (Alt+1) > Margins > Game May Shrink -> "Never Shrink Game"
      training menu (Alt+1) > Margins > Bottom Band Thickness -> "300 px"

    then size the shell window near the game's own 384x224 aspect so there is
    no letterbox to spend. Shell > Margins then lists every side with its
    reason, and this probe reports them under "reasons seen".

  RUN IT (the whole line; --alongside is not optional -- without it the harness
  tears down every instance of this checkout on every display, including the
  game you have open, see phobos/CLAUDE.md gate 4):

    lemalta test vsavj --alongside \
      --lua scripts/probes/engine/verify_margin_drop_reason.lua \
      --log verify_margin_drop_reason.log \
      --marker VERIFY_MARGIN_DROP_REASON_DONE --timeout 240

  The --log is a BARE filename on purpose: lemalta resolves it beside the
  script, which is where FBNeo's chdir() puts it. A --log carrying any other
  directory points the poller at a file nothing writes and reports a HANG on a
  run that succeeded.

  A PASS looks like:

    non-vacuity: N >= 30 frames with a published geometry and config
    non-vacuity: saw at least one side carrying a reason
    reasons seen: top='not requested' bottom=nil left=nil right=nil
    reason: 0 sides disagreeing with MarginLayout.compute()
    want/clamped: 0 sides disagreeing
    invariant: 0 shown sides carrying a reason
    invariant: 0 hidden sides carrying no reason
    invariant: 0 sides dropped for room that could not say what they asked for
    VERIFY_MARGIN_DROP_REASON_DONE ok=true

  A WRONG result is recognisable as one:

    - "reasons seen: top=nil bottom=nil left=nil right=nil" fails the second
      non-vacuity floor. The shell is publishing no reason at all -- an old
      build, or lua_margin.cpp not pushing the field -- and every other line
      above would have passed by saying nothing.
    - a disagreement NAMES the side and both answers, e.g.
      `bottom.reason: shell 'no room' vs module 'no room (game locked)'`.
      That one specifically means the two ComputeLayouts disagree about
      allow_shrink, which is the distinction the whole reason exists to draw --
      fix margin_panels.cpp, not this probe.
    - "3 shown sides carrying a reason" means the shell left a stale reason on
      a margin that came back. Nothing on screen would look wrong.

  `[OPEN]` NOT YET RUN. Written against a build that links (lemalta build, exit
  0, MarginPanelsSideStatus / MarginDropReasonText present in the linked
  fbneods.exe) but not executed: the user had a training instance open for the
  whole of this task and every live run was forbidden, so the numbers above are
  the EXPECTATION and not a measurement. The offline half -- that
  MarginLayout.compute() gives these reasons for these configs, including all
  three sides dropped at exactly-aspect with the game locked -- IS measured, in
  scripts/tests/margin_layout_spec.lua ("drop reason: 'the margins are totally
  gone'"), and it fails when settle() stops distinguishing the lock.

  ON A TIMEOUT: read the last log line. This probe advances real frames and the
  emulator has an intermittent stall that is NOT this check -- the diagnosis
  table in verify_margin_geometry.lua's header applies verbatim.
]]

local Dev = require('scripts.dev.harness')
local MarginLayout = require('scripts.ui.margin-layout')

local TOL_PX = 0.5          -- half a pixel; the shell publishes float, Lua doubles
local MIN_SAMPLES = 30
local REGIONS = { 'top', 'bottom', 'left', 'right' }

local run = Dev.begin{
  log = 'verify_margin_drop_reason.log',
  marker = 'VERIFY_MARGIN_DROP_REASON_DONE',
}

local samples = 0
local reason_bad, geom_bad, invariant_shown, invariant_hidden, invariant_want = {}, {}, {}, {}, {}
-- What each side was last seen reporting, so the log says which branches this
-- run actually visited rather than leaving the reader to assume.
local seen = {}
local saw_any_reason = false

local MAX_REPORTED = 6
local function push(list, fmt, ...)
  if #list >= MAX_REPORTED then return end
  list[#list + 1] = string.format(fmt, ...)
end

local function compare()
  if type(margin) ~= 'table' or type(margin.layout) ~= 'function' then return end
  local g = margin.layout()
  if not g or not g.avail or not (g.avail.w > 0) or type(g.regions) ~= 'table' then return end

  local cfg = margin.publishedconfig and margin.publishedconfig() or nil
  if not cfg then return end

  -- Rebuild the module's answer from what the shell says it was GIVEN, never
  -- from what it says it produced. Predicting from the output would be the
  -- check-that-cannot-fail this repo opens its own instructions with.
  local want = {}
  for _, r in ipairs(REGIONS) do
    want[r] = (cfg[r] and cfg[r].content ~= 'none') and (cfg[r].want_px or 0) or 0
  end
  -- The layout's other two inputs, read from the shell for the same reason
  -- `want` is: a mirror missing one does not compute a slightly wrong layout,
  -- it computes a different one, and every reason it derives is then about a
  -- window nobody was looking at.
  local fill = {}
  for _, r in ipairs(REGIONS) do
    fill[r] = (cfg[r] and cfg[r].fill) and true or false
  end
  local mine = MarginLayout.compute{
    avail_w = g.avail.w, avail_h = g.avail.h, aspect = 384 / 224,
    want = want, fill = fill, allow_shrink = cfg.allow_shrink,
    game_w = g.commit and g.commit.w or nil,
    game_h = g.commit and g.commit.h or nil,
  }

  samples = samples + 1

  for _, r in ipairs(REGIONS) do
    local sr, mr = g.regions[r], mine.regions[r]
    if type(sr) == 'table' then
      seen[r] = sr.reason
      if sr.reason ~= nil then saw_any_reason = true end

      -- 1. the reason itself.
      if sr.reason ~= mr.reason then
        push(reason_bad, "%s.reason: shell %s vs module %s (avail %.0fx%.0f, allow_shrink=%s)",
          r, sr.reason and ("'" .. sr.reason .. "'") or 'nil',
          mr.reason and ("'" .. mr.reason .. "'") or 'nil',
          g.avail.w, g.avail.h, tostring(cfg.allow_shrink))
      end

      -- 2. what was asked for, and whether what arrived was narrowed.
      if sr.want == nil then
        push(geom_bad, '%s.want: shell published nothing -- an old build?', r)
      elseif math.abs(sr.want - (mr.want or 0)) > TOL_PX then
        push(geom_bad, '%s.want: shell %.2f vs module %.2f', r, sr.want, mr.want or 0)
      end
      local sc = sr.clamped and true or false
      local mc = mr.clamped and true or false
      if sc ~= mc then
        push(geom_bad, '%s.clamped: shell %s vs module %s (want %.1f, got %.1f)',
          r, tostring(sc), tostring(mc), sr.want or -1,
          (r == 'left' or r == 'right') and sr.w or sr.h)
      end

      -- 3. the bidirectional invariant. Neither half is visible on screen.
      if sr.shown and sr.reason ~= nil then
        push(invariant_shown, "%s is on screen but carries reason '%s'", r, tostring(sr.reason))
      end
      if not sr.shown and sr.reason == nil then
        push(invariant_hidden, '%s is not on screen and gives no reason', r)
      end

      -- 4. a room-drop has to name what it was refused.
      if sr.reason == MarginLayout.REASON_NO_ROOM
         or sr.reason == MarginLayout.REASON_NO_ROOM_LOCKED then
        if not sr.want or sr.want <= 0 then
          push(invariant_want, '%s dropped for room but reports want=%s',
            r, tostring(sr.want))
        end
      end
    end
  end
end

-- LIVE FRAMES: the shell publishes a geometry only when it has actually drawn
-- the game view, so a rollout would measure nothing. The layout is static, so
-- every frame past the non-vacuity floor repeats one measurement and buys only
-- exposure to the emulator stall -- hence the floor plus a small margin for
-- frames where nothing has published yet.
local FRAMES = tonumber(os.getenv('VSAV_HOLD') or '') or (MIN_SAMPLES + 10)
for frame_i = 1, FRAMES do
  Dev.hold(run)
  pcall(joypad.set, {})
  compare()
  print(string.format('# frame %d/%d sampled, advancing', frame_i, FRAMES))
  emu.frameadvance()
end

Dev.check(run, samples >= MIN_SAMPLES,
  string.format('non-vacuity: %d >= %d frames with a published geometry and config',
    samples, MIN_SAMPLES))
Dev.check(run, saw_any_reason,
  'non-vacuity: saw at least one side carrying a reason')

print(string.format("# reasons seen: top=%s bottom=%s left=%s right=%s",
  seen.top and ("'" .. seen.top .. "'") or 'nil',
  seen.bottom and ("'" .. seen.bottom .. "'") or 'nil',
  seen.left and ("'" .. seen.left .. "'") or 'nil',
  seen.right and ("'" .. seen.right .. "'") or 'nil'))

-- Dev.check takes a CONDITION and a DESCRIPTION and nothing else, so the
-- offending lines go INTO the description. A list passed as a fourth argument
-- is silently dropped, and a failure that names nothing is a failure nobody can
-- act on -- which is the shape this whole change is about.
local function detail(list)
  return (#list > 0) and ('\n  ' .. table.concat(list, '\n  ')) or ''
end

Dev.check(run, #reason_bad == 0,
  string.format('reason: %d sides disagreeing with MarginLayout.compute()%s',
    #reason_bad, detail(reason_bad)))
Dev.check(run, #geom_bad == 0,
  string.format('want/clamped: %d sides disagreeing%s', #geom_bad, detail(geom_bad)))
Dev.check(run, #invariant_shown == 0,
  string.format('invariant: %d shown sides carrying a reason%s',
    #invariant_shown, detail(invariant_shown)))
Dev.check(run, #invariant_hidden == 0,
  string.format('invariant: %d hidden sides carrying no reason%s',
    #invariant_hidden, detail(invariant_hidden)))
Dev.check(run, #invariant_want == 0,
  string.format('invariant: %d sides dropped for room that could not say what they asked for%s',
    #invariant_want, detail(invariant_want)))

Dev.finish(run)
