--- tests/unit/settings/scope/test_global_scope_mutation.lua

--- ==============================================================================
--- MODULE: Global Scope Details
--- DESCRIPTION:
--- Which owners a daemon context registers, one live capability at a time, and
--- how the global request behaves while an earlier one, or its rollback, has not
--- settled yet.
---
--- FEATURES & RATIONALE:
--- 1. The registry cases replace each owner module by one that returns a named
---    participant, so an owner registered under another id is seen.
--- 2. The request cases drive the real shared composition with participants
---    whose continuation the scenario holds, as a layout change does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.settings.module_doubles")

local TAG = "settings.engine.scope.global_scope"
-- Scope id -> its owner module and the context field that enables it.
local OWNERS = {
	global = { module = "settings.engine.scope.script_scope", field = "is_paused", value = function() return false end },
	tap_holds = { module = "tap_hold.engine.scope", field = "tap_holds", value = {} },
	shortcuts = { module = "shortcuts.engine.scope", field = "shortcuts", value = {} },
	llm = { module = "ai.engine.scope", field = "llm", value = {} },
	metrics = { module = "metrics.engine.scope", field = "keystats", value = {} },
}
-- The manifest logs its own load; it happens here, outside the recorded lines.
assert(require("menu.engine.manifest_reader").scopes().global, "the manifest declares the global scope")

--- Runs body with a fresh global scope and owner modules that name themselves.
--- @param body function Receives (module, logger).
local function with_scope(body)
	local logger = Doubles.logger()
	local doubles = { ["core.logger.engine.shim"] = logger, ["settings.engine.scope.composition"] = false,
		["settings.engine.scope.registry"] = false, [TAG] = false,
		["layouts.engine.keyboard_layout_scope"] = { participant = function() return "keyboard_layout owner" end },
		["hotstrings.engine.catalogue.scope"] = { participant = function(ports)
			return { "hotstrings owner", ports.dynamic, ports.preview }
		end } }
	for id, owner in pairs(OWNERS) do
		doubles[owner.module] = { participant = function() return id .. " owner" end }
	end
	Doubles.with(doubles, function() body(require(TAG), logger) end)
end

--- A participant whose apply and revert wait for the scenario.
--- @param trace table Shared journal.
--- @param name string
--- @return table participant With `settle_apply` and `settle_revert`.
local function held(trace, name)
	local participant = {}
	function participant.apply(mode, done)
		trace[#trace + 1] = name .. " apply " .. mode
		participant.settle_apply = done
	end
	function participant.revert(done)
		trace[#trace + 1] = name .. " revert"
		participant.settle_revert = done
	end
	function participant.release() trace[#trace + 1] = name .. " release" end
	function participant.pending() return false end
	function participant.retry_restore(done) return done(true) end
	return participant
end

--- A participant that settles at once.
--- @param trace table Shared journal.
--- @param name string
--- @param ok boolean Its answer.
--- @return table participant
local function immediate(trace, name, ok)
	local participant = held(trace, name)
	function participant.apply(mode, done)
		trace[#trace + 1] = name .. " apply " .. mode
		return done(ok, name .. " refused")
	end
	return participant
end

helpers.describe("global scope details: live owners", function()
	helpers.it("needs a menu context and registers nothing for an empty one", function()
		with_scope(function(Scope)
			helpers.assert_eq(Doubles.refusal(Scope.participants), "the global scope needs the menu context")
			helpers.assert_eq(Scope.participants({}), {})
			helpers.assert_eq(Scope.participants({ is_paused = true }), {}, "only the live getter enables the script rows")
		end)
	end)

	for id, owner in pairs(OWNERS) do
		helpers.it("registers " .. id .. " alone for a daemon that runs only it", function()
			with_scope(function(Scope)
				helpers.assert_eq(Scope.participants({ [owner.field] = owner.value }), { [id] = id .. " owner" })
			end)
		end)
	end

	helpers.it("registers the hotstrings and the layout of a configured daemon", function()
		with_scope(function(Scope)
			helpers.assert_eq(Scope.participants({ config = {}, dyn_hotstrings = "dynamic", tooltip_preview = "preview" }),
				{ hotstrings = { "hotstrings owner", "dynamic", "preview" }, keyboard_layout = "keyboard_layout owner" })
		end)
	end)

	helpers.it("registers gestures only when their owner can take part now", function()
		with_scope(function(Scope)
			local function gestures(available)
				return { scope_participant = function() return "gestures owner" end, scope_available = function() return available end }
			end
			helpers.assert_eq(Scope.participants({ gestures = gestures(true) }), { gestures = "gestures owner" })
			helpers.assert_eq(Scope.participants({ gestures = gestures(false) }), {})
			helpers.assert_eq(Scope.participants({ gestures = gestures("starting") }), {})
			helpers.assert_eq(Scope.participants({ gestures = { scope_available = function() return true end } }), {})
		end)
	end)
end)

--- What a request needs, and a second one.
local function admission_cases()
	helpers.it("needs its registry and its continuation", function()
		with_scope(function(Scope)
			helpers.assert_eq(Doubles.refusal(Scope.apply, "clear", nil, function() end), "the global scope needs its participant registry")
			helpers.assert_eq(Doubles.refusal(Scope.apply, "clear", {}), "the global scope needs its continuation")
			helpers.assert_eq(Scope.pending(), false)
			helpers.assert_eq(require("settings.engine.scope.registry").pending_names(), {})
		end)
	end)

	helpers.it("refuses a second request until the first one settles", function()
		with_scope(function(Scope, logger)
			local trace, outcomes = {}, {}
			local first = held(trace, "first")
			helpers.assert_eq(Scope.apply("clear", { tap_holds = first }, function(ok, report)
				outcomes[#outcomes + 1] = { "first", ok, report.applied }
			end), true)
			helpers.assert_eq(outcomes, {})
			helpers.assert_eq(Scope.pending(), true)
			helpers.assert_eq(require("settings.engine.scope.registry").names(), { "global_scope" })
			helpers.assert_eq(require("settings.engine.scope.registry").pending_names(), { "global_scope" })

			local refused = {}
			helpers.assert_eq(Scope.apply("recommended", { tap_holds = held(trace, "second") }, function(...)
				refused[#refused + 1] = { ... }
			end), false)
			helpers.assert_eq(refused, { { false, { scope = "global", mode = "recommended", point = "acquire", kind = "pending",
				detail = "a global request is still settling" } } })
			helpers.assert_eq(logger.lines[#logger.lines],
				"error " .. TAG .. ": Global scope recommended refused: a global request is still settling.")

			first.settle_apply(true)
			helpers.assert_eq(outcomes, { { "first", true, { "tap_holds" } } })
			helpers.assert_eq(Scope.pending(), false)
			helpers.assert_eq(require("settings.engine.scope.registry").pending_names(), {}, "a settled request frees Quit")
			helpers.assert_eq(Scope.apply("clear", { tap_holds = immediate(trace, "third", true) }, function(ok)
				outcomes[#outcomes + 1] = ok
			end), true)
			helpers.assert_eq(outcomes[2], true, "a settled request admits the next one")
			helpers.assert_eq(trace, { "first apply clear", "first release", "third apply clear", "third release" })
		end)
	end)
end

--- Rollbacks, reset and refusals.
local function unsettled_cases()
	helpers.it("runs a new request only once the earlier rollback settles", function()
		with_scope(function(Scope, logger)
			local trace, outcomes = {}, {}
			local function record(...) outcomes[#outcomes + 1] = { ... } end
			local stuck = held(trace, "stuck")
			stuck.apply = function(mode, done) trace[#trace + 1] = "stuck apply " .. mode; return done(true) end
			Scope.apply("clear", { tap_holds = stuck, llm = immediate(trace, "llm", false) }, record)
			stuck.settle_revert(false)
			helpers.assert_eq({ #outcomes, outcomes[1][1], outcomes[1][2].kind }, { 1, false, "rollback_pending" })
			helpers.assert_eq(Scope.pending(), true)

			-- Refused retry: the new owners are never asked, and the slot reopens.
			helpers.assert_eq(Scope.apply("recommended", { tap_holds = immediate(trace, "never", true) }, record), true)
			helpers.assert_eq(#outcomes, 1, "the retry answers later")
			helpers.assert_eq(Scope.apply("recommended", {}, record), false)
			helpers.assert_eq(outcomes[2][2].kind, "pending")
			stuck.settle_revert(false)
			helpers.assert_eq(outcomes[3], { false, { scope = "global", mode = "recommended", point = "acquire",
				kind = "rollback_pending", detail = "an earlier rollback is still pending" } })
			helpers.assert_eq(logger.lines[#logger.lines],
				"error " .. TAG .. ": Global scope recommended refused: an earlier rollback is still pending.")

			helpers.assert_eq(Scope.apply("recommended", { tap_holds = immediate(trace, "fresh", true) }, record), true)
			stuck.settle_revert(true)
			helpers.assert_eq({ #outcomes, outcomes[4][1], outcomes[4][2].applied }, { 4, true, { "tap_holds" } })
			helpers.assert_eq(Scope.pending(), false)
			helpers.assert_eq(trace, { "stuck apply clear", "llm apply clear", "stuck revert", "stuck revert", "stuck revert",
				"fresh apply recommended", "fresh release" })
		end)
	end)

	helpers.it("forgets an unsettled request on reset", function()
		with_scope(function(Scope)
			local trace, settled = {}, nil
			Scope.apply("clear", { tap_holds = held(trace, "first") }, function() end)
			Scope._reset_for_test()
			helpers.assert_eq(Scope.pending(), false)
			helpers.assert_eq(Scope.apply("clear", { tap_holds = immediate(trace, "next", true) }, function(ok) settled = ok end), true)
			helpers.assert_eq(settled, true)
		end)
	end)

	helpers.it("reports a refusal as the composition states it", function()
		with_scope(function(Scope)
			local outcome
			Scope.apply("clear", { llm = immediate({}, "llm", false) }, function(...) outcome = { ... } end)
			helpers.assert_eq({ outcome[1], outcome[2].failed, outcome[2].detail, outcome[2].reverted },
				{ false, "llm", "llm refused", true })
		end)
	end)
end

helpers.describe("global scope details: requests", function()
	admission_cases()
	unsettled_cases()
end)
