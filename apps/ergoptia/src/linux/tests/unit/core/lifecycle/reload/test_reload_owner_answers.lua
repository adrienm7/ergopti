--- tests/unit/core/lifecycle/reload/test_reload_owner_answers.lua

--- ==============================================================================
--- MODULE: Reload Owner Answers
--- DESCRIPTION:
--- What the reload owner answers its caller, and what its ports are asked, on
--- each path: one restart at a time, a refusal that leaves the driver able to
--- reload again, and calls made from inside a port, before the restart has a
--- receipt.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.reload.restart"
local TIMING = "core.timing.engine.reload_timing"

local function yes() return true end

--- Builds an owner whose stamp, restart and cancel are recorded in order.
--- @param opts table Its `restart` and `cancel` are wrapped.
--- @return table owner { perform, in_flight, abandon, calls }
local function owner(opts)
	local calls = {}
	local merged = { timing = { mark = function() calls[#calls + 1] = "mark" end, clear = function() calls[#calls + 1] = "clear" end } }
	for name, value in pairs(opts) do merged[name] = value end
	merged.restart = function(reason) calls[#calls + 1] = "restart " .. reason; return (opts.restart or yes)(reason) end
	merged.cancel = function() calls[#calls + 1] = "cancel"; return (opts.cancel or yes)() end
	local perform, in_flight, abandon = helpers.fresh_module(MODULE).new(merged)
	return { perform = perform, in_flight = in_flight, abandon = abandon, calls = calls }
end

helpers.describe("reload owner: answers", function()
	helpers.it("starts one restart, which a second request joins", function()
		local reload = owner({})
		helpers.assert_eq(reload.in_flight(), false)
		helpers.assert_eq({ reload.perform("tray"), reload.in_flight(), reload.perform("SIGHUP"), reload.in_flight() }, { true, true, true, true })
		helpers.assert_eq(reload.calls, { "mark", "restart reload" })
	end)

	helpers.it("may be asked again after a refused restart", function()
		for name, refused in pairs({ refused = function() return false end, unknown = function() return 1 end, raised = function() error("raised") end }) do
			local answers = { refused, yes }
			local reload = owner({ restart = function() return table.remove(answers, 1)() end })
			helpers.assert_eq({ { reload.perform("tray") }, reload.in_flight() }, { { false, "failed" }, false }, name)
			helpers.assert_eq({ { reload.perform("tray") }, reload.in_flight() }, { { true }, true }, name)
			helpers.assert_eq(reload.calls, { "mark", "restart reload", "clear", "mark", "restart reload" }, name)
		end
	end)

	helpers.it("is postponed while a cleanup is owed, without a stamp or a restart", function()
		for _, owing in ipairs({ "stop_window_switches", "stop_programs" }) do
			local gestures = { stop_window_switches = yes, stop_programs = yes }
			gestures[owing] = function() return false end
			local reload = owner({ gestures = gestures })
			helpers.assert_eq({ { reload.perform("tray") }, reload.in_flight(), reload.calls }, { { false, "postponed" }, false, {} }, owing)
			gestures[owing] = yes
			helpers.assert_eq(reload.perform("tray"), true)
		end
	end)

	helpers.it("measures with the driver's own stamp when it is given none", function()
		local marks = 0
		local restore = helpers.keep_loaded({ TIMING })
		package.loaded[TIMING] = { mark = function() marks = marks + 1 end, clear = function() end }
		local ok, started = pcall(function() return (helpers.fresh_module(MODULE).new({ restart = yes }))("tray") end)
		restore()
		helpers.assert_eq({ ok, started, marks }, { true, true, 1 })
	end)
end)

helpers.describe("reload owner: a restart that is abandoned", function()
	helpers.it("has nothing to cancel before a reload", function()
		local reload = owner({})
		helpers.assert_eq({ reload.abandon(), reload.calls }, { true, {} })
	end)

	helpers.it("is forgotten once cancelled, and kept when it is not", function()
		local answers = { { false, "job lost" }, { 1 }, { true } }
		local reload = owner({ cancel = function() return unpack(table.remove(answers, 1)) end })
		helpers.assert_eq(reload.perform("tray"), true)
		helpers.assert_eq({ { reload.abandon() }, reload.in_flight() }, { { false, "job lost" }, true })
		helpers.assert_eq({ { reload.abandon() }, reload.in_flight() }, { { false }, true })
		helpers.assert_eq({ { reload.abandon() }, reload.in_flight() }, { { true }, false })
		helpers.assert_eq(reload.calls, { "mark", "restart reload", "cancel", "cancel", "cancel", "clear" })
		helpers.assert_eq({ reload.perform("tray"), reload.in_flight() }, { true, true }, "a later reload is a new one")
	end)
end)

helpers.describe("reload owner: a call from inside a port", function()
	helpers.it("neither joins nor cancels a restart that has no receipt yet", function()
		local reload, inside
		reload = owner({ restart = function()
			inside = { { reload.perform("SIGHUP") }, { reload.abandon() }, reload.in_flight() }
			return true
		end })
		helpers.assert_eq(reload.perform("tray"), true)
		helpers.assert_eq(inside, { { false, "postponed" }, { false, "restart admission in progress" }, true })
		helpers.assert_eq(reload.calls, { "mark", "restart reload" })
	end)
end)
