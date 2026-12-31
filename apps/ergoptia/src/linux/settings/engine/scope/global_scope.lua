--- settings/engine/scope/global_scope.lua

--- ==============================================================================
--- MODULE: Global Scope (Linux)
--- DESCRIPTION:
--- Restores Ergopti's recommended values, or clears every category to the
--- system's own behavior, by composing the daemon's per-scope owners through
--- the shared composition. The manifest's `[scopes.global]` orders them; each
--- keeps its own backup, conflict detection and runtime acknowledgment, and a
--- refusal reverts every category already committed.
---
--- FEATURES & RATIONALE:
--- 1. Live Owners Only: the registry names the owners this daemon actually
---    runs (a missing touchpad, AI engine or pending owner is skipped and
---    reported), so the restore never fails on a feature the machine lacks.
--- 2. One Retained Composition: a refused rollback stays owned here and is
---    retried before the next request, never silently dropped.
--- 3. Consent: AI and metrics consent stay out of « recommended » through the
---    manifest's scope exclusions, which each owner applies.
--- 4. Hotstrings: their scope owner takes part like every other one, across
---    config.toml and the override file, with the dynamic and preview runtimes
---    the daemon hands the menu.
--- ==============================================================================

local M = {}
local Manifest = require("menu.engine.manifest_reader")
local Composition = require("settings.engine.scope.composition")
local Logger = require("core.logger.engine.shim")
local LOG = "settings.engine.scope.global_scope"
local _composition, _registry, _in_flight = nil, {}, false
require("settings.engine.scope.registry").register("global_scope", function() return _composition ~= nil and _composition.pending() == true end)

--- The composite owner, created once so its debt survives between requests.
--- @return table composition
local function composition()
	if _composition == nil then
		_composition = Composition.new({ manifest = Manifest, scope = "global", logger = Logger, log = LOG,
			participants = function() return _registry end })
	end
	return _composition
end

--- The participants of the owners a menu context runs, keyed by scope id.
--- A new scope owner registers here with the same one-line shape.
--- @param ctx table Menu context (live owners and the live pause getter).
--- @return table registry
function M.participants(ctx)
	assert(type(ctx) == "table", "the global scope needs the menu context")
	local registry = {}
	-- A pause does not refuse a scope: a pause stops typing, not configuration
	-- (EDD-1, maintainer decision 2026-11-12).
	if type(ctx.is_paused) == "function" then
		registry.global = require("settings.engine.scope.script_scope").participant()
	end
	-- The widgets have no row in config.toml: they join the composite's own part.
	local Widgets = require("widgets.engine.widget_service")
	if Widgets.is_bound() then registry.global = registry.global and { registry.global, Widgets.scope_participant() } or Widgets.scope_participant() end
	if ctx.tap_holds then registry.tap_holds = require("tap_hold.engine.scope").participant() end
	if ctx.shortcuts then registry.shortcuts = require("shortcuts.engine.scope").participant() end
	-- Without a touchpad the gestures are skipped and reported: their
	-- « recommended » reader could never start, which would refuse every row.
	if ctx.gestures and type(ctx.gestures.scope_participant) == "function"
		and ctx.gestures.scope_available() == true then
		registry.gestures = ctx.gestures.scope_participant()
	end
	if ctx.config then
		registry.hotstrings = require("hotstrings.engine.catalogue.scope").participant(
			{ dynamic = ctx.dyn_hotstrings, preview = ctx.tooltip_preview })
	end
	-- The layout rows, acknowledged once the session holds the layout that carries them.
	if ctx.config then
		registry.keyboard_layout = require("layouts.engine.keyboard_layout_scope").participant()
	end
	if ctx.llm then registry.llm = require("ai.engine.scope").participant() end
	if ctx.keystats then registry.metrics = require("metrics.engine.scope").participant() end
	return registry
end

--- Applies one mode to every registered category, all or nothing. The layout
--- category settles once the session holds the layout it changed, after a child
--- process answers, so the outcome arrives through on_done.
--- @param mode string "recommended" or "clear".
--- @param registry table Scope id -> participant, from participants().
--- @param on_done function on_done(committed, report) exactly once: the composition
---   report (applied, skipped, failed, detail, and the typed failure point and kind
---   of a refusal).
--- @return boolean accepted False when refused at once (on_done has then been called).
function M.apply(mode, registry, on_done)
	assert(type(registry) == "table", "the global scope needs its participant registry")
	assert(type(on_done) == "function", "the global scope needs its continuation")
	local owner = composition()
	local function refuse(kind, detail)
		Logger.error(LOG, "Global scope %s refused: %s.", tostring(mode), detail)
		on_done(false, { scope = "global", mode = mode, point = "acquire", kind = kind, detail = detail })
		return false
	end
	if _in_flight then return refuse("pending", "a global request is still settling") end
	_in_flight = true
	local function run()
		_registry = registry
		owner.apply(mode, function(ok, report)
			_in_flight = false
			on_done(ok == true, report)
		end)
	end
	if not owner.pending() then
		run()
		return true
	end
	owner.retry_restore(function(settled)
		if settled == true then return run() end
		_in_flight = false
		refuse("rollback_pending", "an earlier rollback is still pending")
	end)
	return true
end

--- Whether a refused rollback of a global request is still retained. The tray's
--- Quit reads it: the macOS menu refuses Quit while its global writer is owned.
--- @return boolean pending
function M.pending()
	return _composition ~= nil and _composition.pending() == true
end

--- Test seam: forgets the composition and its debt.
function M._reset_for_test()
	_composition, _registry, _in_flight = nil, {}, false
end

return M
