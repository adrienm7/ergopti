--- _shared/tests/lua/layouts/layers/layer_signals_contract.lua

--- ==============================================================================
--- MODULE: Layer Signals and Observation Contract
--- DESCRIPTION:
--- The modifier tags the remap sends the driver, each read back as exactly
--- itself, and the bookkeeping that lets a navigation layer load vouch for the
--- sources it read.
--- ==============================================================================

local M = {}

local function register_signals(helpers)
	local Signals = require("layouts.engine.layers.control_signals")
	local rows = {
		-- { signal, modifiers sent, flags received }
		{ "one_shot_shift", { "left_control", "left_option" }, { "ctrl", "alt" } },
		{ "capsword_activated", { "left_control", "left_option", "left_shift" }, { "ctrl", "alt", "shift" } },
		{ "capsword_deactivated", { "left_control", "left_option", "left_command" }, { "ctrl", "alt", "cmd" } },
		{ "tap_hold_command", { "left_control", "left_option", "left_command", "left_shift" }, { "ctrl", "alt", "cmd", "shift" } },
	}
	--- @return table flags A flag table of the named flags, all set to `value`.
	local function flags_of(names, value)
		local flags = {}
		for _, name in ipairs(names) do flags[name] = value end
		return flags
	end

	helpers.describe("control signals: each tag", function()
		for _, row in ipairs(rows) do
			helpers.it(row[1], function()
				helpers.assert_eq(Signals.modifiers_for(row[1]), row[2])
				local flags = flags_of(row[3], true)
				helpers.assert_eq({ Signals.decode(flags), Signals.is_one_shot(flags) }, { row[1], row[1] == "one_shot_shift" })
				-- macOS sets Fn on every function-key event, the sentinel's included.
				flags.fn, flags.capslock = true, true
				helpers.assert_eq(Signals.decode(flags), row[1], "Fn and Caps Lock are not part of a tag")
				helpers.assert_nil(Signals.decode(flags_of(row[3], 1)), "a flag is held only when it is true")
			end)
		end
		helpers.it("the one-shot Shift modifiers", function()
			helpers.assert_eq(Signals.one_shot_modifiers(), { "left_control", "left_option" })
		end)
		helpers.it("is handed out as a copy", function()
			local first = Signals.modifiers_for("one_shot_shift")
			first[1] = "changed"
			helpers.assert_eq(Signals.modifiers_for("one_shot_shift"), { "left_control", "left_option" })
		end)
		helpers.it("an unknown one raises", function()
			helpers.assert_contains(tostring(helpers.assert_throws(function() Signals.modifiers_for("nope") end)),
				"unknown remap control signal")
		end)
	end)

	helpers.describe("control signals: other modifiers are no signal", function()
		for name, flags in pairs({
			["none"] = {}, ["Control alone"] = { "ctrl" }, ["Option alone"] = { "alt" }, ["Shift alone"] = { "shift" },
			["Command and Shift"] = { "cmd", "shift" }, ["Control and Shift"] = { "ctrl", "shift" },
			["Option, Command and Shift"] = { "alt", "cmd", "shift" }, ["Control, Command and Shift"] = { "ctrl", "cmd", "shift" },
		}) do
			helpers.it(name, function()
				helpers.assert_nil(Signals.decode(flags_of(flags, true)))
				helpers.assert_eq(Signals.is_one_shot(flags_of(flags, true)), false)
			end)
		end
		helpers.it("an event without flags", function()
			helpers.assert_nil(Signals.decode(nil))
			helpers.assert_eq(Signals.is_one_shot(nil), false)
		end)
	end)
end

local function register_tracker(helpers, Observation)
	helpers.describe("source observation: a load's eligibility", function()
		helpers.it("starts from the ports and passes a call through", function()
			local tracker = Observation.tracker(function() return true end)
			helpers.assert_eq(tracker.eligible, true)
			helpers.assert_eq(tracker.invoke(function(a, b) return a .. b end, "x", "y"), "xy")
			tracker.rejoin()
			helpers.assert_eq(tracker.eligible, true)
			helpers.assert_eq(Observation.tracker(function() return false end).eligible, false)
		end)
		helpers.it("is lost for good once a port is replaced", function()
			local genuine = true
			local tracker = Observation.tracker(function() return genuine end)
			genuine = false
			tracker.rejoin()
			genuine = true
			tracker.rejoin()
			helpers.assert_eq(tracker.eligible, false)
		end)
		helpers.it("is lost when a port is replaced before a call, or during it", function()
			for _, moment in ipairs({ "before", "during" }) do
				local genuine = true
				local tracker = Observation.tracker(function() return genuine end)
				genuine = moment ~= "before"
				-- The call leaves the ports in the opposite state, so only the check
				-- on the right side of it can see the replacement.
				helpers.assert_eq(tracker.invoke(function() genuine = not genuine; return "read" end), "read")
				helpers.assert_eq(tracker.eligible, false, "replaced " .. moment .. " the call")
			end
		end)
	end)
end

local function register_sources(helpers, Observation)
	helpers.describe("source observation: the sources a load read", function()
		local files = { a = { "one", "ok" }, b = { nil, "absent" } }
		local sources = { { path = "a", status = "ok", bytes = "one" }, { path = "b", status = "absent" } }
		--- Compares the sources; the record is sealed for the first `checks` checks.
		local function current(list, checks, field)
			local reads, seen = {}, 0
			local answer = Observation.sources_current(list, function(path)
				reads[#reads + 1] = path
				return files[path][1], files[path][2]
			end, function() seen = seen + 1; return seen <= checks end, field or "bytes")
			return { answer, reads }
		end
		helpers.it("are current while each reads the same inside a sealed record", function()
			helpers.assert_eq(current(sources, 4), { true, { "a", "b" } })
			helpers.assert_eq(current({}, 2), { true, {} })
		end)
		helpers.it("are not once the record is unsealed, at any step", function()
			helpers.assert_eq({ current(sources, 0), current(sources, 1), current(sources, 2), current(sources, 3) },
				{ { false, {} }, { false, { "a" } }, { false, { "a", "b" } }, { false, { "a", "b" } } })
		end)
		helpers.it("are not once a content or a status differs", function()
			helpers.assert_eq(current({ { path = "a", status = "ok", bytes = "two" }, sources[2] }, 9), { false, { "a" } })
			helpers.assert_eq(current({ { path = "a", status = "stale", bytes = "one" }, sources[2] }, 9), { false, { "a" } })
			helpers.assert_eq(current(sources, 9, "content"), { false, { "a" } }, "the content is read from the named field")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Observation = require("layouts.engine.layers.source_observation")
	register_signals(helpers)
	register_tracker(helpers, Observation)
	register_sources(helpers, Observation)
end

return M
