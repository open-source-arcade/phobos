#!/usr/bin/env bash
# PreToolUse/Bash safety check. Two things this catches, both from real
# incidents in this repo (see CLAUDE.md):
#
# 1. A bare `lemalta ... launch/play/training/versus` with no --alongside.
#    Its default auto-teardown-before-launch kills EVERY instance of this
#    checkout on ANY display, not just the target - --target/--display do
#    NOT scope it. This killed another live session's instance on :1 three
#    times in one day because the rule was only ever written down, never
#    mechanically enforced.
# 2. A bare `lemalta ... nuke` with no --on <display>/--all/pid. Same root
#    cause: nuke's default instance selection is scoped to the checkout,
#    not the display.
#
# Both are downgraded to a permission "ask" (not a silent block) so a real,
# intentional bare-nuke/bare-launch can still go through - it just can't
# slip past the exact automatic-pilot mistake that already happened.
cmd="$(jq -r '.tool_input.command // empty')"

is_lemalta() { printf '%s' "$cmd" | grep -qE '(^|[^A-Za-z0-9_.-])lemalta([^A-Za-z0-9_.-]|$)'; }
has_word() { printf '%s' "$cmd" | grep -qE "(^|[^A-Za-z0-9_.-])$1([^A-Za-z0-9_.-]|\$)"; }

if is_lemalta && (has_word launch || has_word play || has_word training || has_word versus) && ! has_word --alongside; then
	jq -n --arg cmd "$cmd" '{
		systemMessage: "Heads up: this lemalta launch has no --alongside. Its default auto-teardown kills EVERY instance of this checkout on ANY display, not just the target - --target/--display do not scope it. This has actually killed someone elses running session three times in one day. Confirm this is what you want, or add --alongside.",
		hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "ask",
			permissionDecisionReason: "Bare lemalta launch without --alongside can kill another running instance on any display."
		}
	}'
	exit 0
fi

if is_lemalta && has_word nuke && ! has_word --on && ! has_word --all; then
	jq -n --arg cmd "$cmd" '{
		systemMessage: "Heads up: this is a bare lemalta nuke with no --on <display> and no --all. It kills EVERY instance of this checkout, on every display, regardless of --target. Confirm nothing else is running (lemalta status) or narrow it with --on/a pid.",
		hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "ask",
			permissionDecisionReason: "Bare nuke with no --on/pid narrowing can kill another running instance on any display."
		}
	}'
	exit 0
fi

if printf '%s' "$cmd" | grep -qE '(^|[^A-Za-z0-9_.-])(xdotool|i3-msg|wine)([^A-Za-z0-9_.-]|$)'; then
	jq -n --arg cmd "$cmd" '{
		systemMessage: "Heads up: this looks like a raw xdotool/i3-msg/wine call. This repo prefers the lemalta harness (launch/status/screenshot/nuke) over one-offs - see CLAUDE.md. Raw i3-msg in particular can silently talk to your real desktop session instead of an offscreen rig ($I3SOCK overrides $DISPLAY unless stripped).",
		hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "allow",
			permissionDecisionReason: "Nudge only: prefer lemalta over raw xdotool/i3-msg/wine.",
			additionalContext: "Reminder (CLAUDE.md): prefer lemalta subcommands over raw xdotool/i3-msg/wine; if you must call i3-msg directly against a non-default display, strip $I3SOCK/$SWAYSOCK first or it may silently talk to the wrong session."
		}
	}'
fi
