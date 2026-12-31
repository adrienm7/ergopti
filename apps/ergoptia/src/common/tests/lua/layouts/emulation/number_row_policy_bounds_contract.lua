--- common/tests/lua/layouts/emulation/number_row_policy_bounds_contract.lua

--- ==============================================================================
--- MODULE: Number Row Policy Bounds Contract
--- DESCRIPTION:
--- The bounds the vector contract of layouts/engine/layout/number_row_policy.lua
--- leaves open: the identity and counter limits of a captured snapshot, and the
--- menu rows refused for a renderer, declaration or live owner that cannot carry
--- them.
--- ==============================================================================

local Policy = require("layouts.engine.layout.number_row_policy")
local ConfigKeys = require("settings._generated.keys")

local M = {}

local MAX = 9007199254740991
local UNSUPPORTED = "platform_reason.number_row_override_unsupported"

local function snapshot(field, value)
	local result = { owner = {}, source = {}, native_owner = {}, generation = 2, lifecycle = 3, hkl = 4,
		platform = "ahk", mode = "native", symbols = true, master = true, paused = false, blocked = false, caps = false }
	if field then result[field] = value end
	return result
end

local function snapshot_cases(helpers)
	helpers.it("accepts counters and identities up to the exact integer limit", function()
		for _, case in ipairs({
			{ "generation", 0 }, { "generation", MAX }, { "lifecycle", 0 }, { "lifecycle", MAX },
			{ "hkl", MAX }, { "hkl", -MAX }, { "source", "s" }, { "source", MAX }, { "source", -MAX }, { "source", 1 },
		}) do
			helpers.assert_eq(Policy.ready(snapshot(case[1], case[2]), "digits"), true,
				case[1] .. " " .. tostring(case[2]))
		end
	end)

	helpers.it("refuses anything past those limits or of another type", function()
		for _, case in ipairs({
			{ "generation", -1 }, { "generation", MAX + 1 }, { "generation", 0.5 }, { "generation", "2" },
			{ "lifecycle", MAX + 1 }, { "lifecycle", false }, { "hkl", 0 }, { "hkl", 2.5 }, { "hkl", MAX + 1 },
			{ "hkl", -MAX - 1 }, { "hkl", "4" }, { "source", "" }, { "source", 0 }, { "source", 1.5 },
			{ "source", MAX + 1 }, { "source", -MAX - 1 }, { "source", true }, { "owner", "o" },
			{ "native_owner", 1 }, { "mode", "other" }, { "platform", "other" }, { "caps", "no" },
		}) do
			helpers.assert_eq(Policy.ready(snapshot(case[1], case[2]), "digits"), false,
				case[1] .. " " .. tostring(case[2]))
		end
		helpers.assert_eq(Policy.ready("snapshot", "digits"), false)
		helpers.assert_eq(Policy.ready(snapshot(), "other"), false)
		helpers.assert_eq(Policy.capable("ahk", "other", true), false)
	end)

	helpers.it("retires a capture made on another platform", function()
		local captured = snapshot("platform", "hs")
		local current = {}
		for field, value in pairs(captured) do current[field] = value end
		helpers.assert_eq(Policy.intent(captured, current, "native"), true)
		current.platform = "linux"
		helpers.assert_eq(Policy.intent(captured, current, "native"), false)
	end)

	helpers.it("needs a digit string and a text or dead descriptor to resolve a level", function()
		local digit, symbol = { Kind = "text", Text = "4" }, { Kind = "text", Text = "'" }
		helpers.assert_eq(Policy.symbols_shift("4", digit, symbol), true)
		helpers.assert_eq(Policy.symbols_shift("4", symbol, digit), false)
		for _, case in ipairs({ { 4, digit, symbol }, { "44", digit, symbol }, { "a", digit, symbol },
			{ "x", { Kind = "text", Text = "x" }, symbol },
			{ "4", digit, { Kind = "text", Text = 5 } }, { "4", digit, { Kind = "text", Text = "" } },
			{ "4", digit, { Kind = "dead", Text = "", State = "s", Action = "a" } } }) do
			helpers.assert_nil(Policy.symbols_shift(case[1], case[2], case[3]))
		end
	end)
end

local function unknown_cases(helpers)
	helpers.it("reads an ordering it does not know as the system's own", function()
		helpers.assert_eq(Policy.effective("other", { digits = "", symbols = "" }), { mode = "native", reason = "" })
		local key = { plain = { Kind = "text", Text = "a" }, shift = { Kind = "text", Text = "b" } }
		helpers.assert_eq(Policy.edges_availability({ key, key, key }, "other"), "no_ordering")
		helpers.assert_eq(Policy.edges_availability({ key, key, key }, "digits"), "")
	end)

	helpers.it("names the keys an availability lacks", function()
		for name, needed in pairs({ availability = "the ten digit keys", edges_availability = "the three edge keys" }) do
			local read, reason = pcall(Policy[name], {}, "digits")
			helpers.assert_eq(read, false)
			helpers.assert_contains(tostring(reason), needed)
		end
	end)
end

local function declaration()
	return { { choices = { { value = "native" }, { value = "digits" }, { value = "symbols" } } },
		{ type = "check", path = ConfigKeys.KEY.LAYOUT_NUMBER_ROW_REORDER_EDGES,
			id = ConfigKeys.COMMAND.NUMBER_ROW_EDGES } }
end

--- A renderer drawing three items and one check; over.row / over.check replace them.
local function renderer(over)
	over = over or {}
	local seen = {}
	return {
		get_array = function() return over.declaration or declaration() end,
		choice_row = function(_, id, commands, getters)
			seen.choice = { id = id, commands = commands, getters = getters }
			if over.row ~= nil then return over.row end
			return { items = { { action = 1 }, { action = 2 }, { action = 3 } } }
		end,
		check_row = over.check_row ~= false and function(_, id, commands, getters)
			seen.check = { id = id, commands = commands, getters = getters }
			if over.check ~= nil then return over.check end
			return { action = 1, checked = true }
		end or nil,
	}, seen
end

local function commands()
	return { [ConfigKeys.COMMAND.NUMBER_ROW_MODE] = function() end,
		[ConfigKeys.COMMAND.NUMBER_ROW_EDGES] = function() end }
end

local function live(available)
	local state = { order = "digits", edges = false, calls = {} }
	return {
		available = available, reason_key = "why",
		get_order = function() return state.order end,
		get_edges = function() return state.edges end,
		set_order = function(value) state.calls[#state.calls + 1] = value end,
		set_edges = function(value) state.calls[#state.calls + 1] = value end,
	}, state
end

local function native_cases(helpers)
	helpers.it("greys the native rows with the reason, the edge keys unchecked", function()
		local drawn, seen = renderer()
		local rows = Policy.native_rows(drawn, commands())
		helpers.assert_eq(#rows, 2)
		for index, item in ipairs(rows[1].items) do
			helpers.assert_nil(item.action)
			helpers.assert_eq(item.disabled, true)
			helpers.assert_eq(item.disabled_reason_key, index > 1 and UNSUPPORTED or nil)
		end
		helpers.assert_nil(rows[2].action)
		helpers.assert_eq(rows[2].checked, false)
		helpers.assert_eq(rows[2].disabled, true)
		helpers.assert_eq(rows[2].disabled_reason_key, UNSUPPORTED)
		helpers.assert_eq(seen.check.getters.number_row_edges_enabled(), false)
		helpers.assert_eq(seen.choice.getters[ConfigKeys.KEY.LAYOUT_DIRECT_ACCESS_DIGITS](), "native")
	end)

	helpers.it("draws nothing from a renderer, commands or declaration it cannot use", function()
		local function none(drawn, given, label)
			helpers.assert_eq(#Policy.native_rows(drawn, given or commands()), 0, label)
		end
		none("renderer", nil, "renderer")
		for _, key in ipairs({ "choice_row", "get_array" }) do
			local drawn = renderer()
			drawn[key] = nil
			none(drawn, nil, key)
		end
		none(renderer(), "commands", "commands")
		for _, key in ipairs({ ConfigKeys.COMMAND.NUMBER_ROW_MODE, ConfigKeys.COMMAND.NUMBER_ROW_EDGES }) do
			local given = commands()
			given[key] = nil
			none(renderer(), given, key)
		end
		local spoils = {
			function(d) d[2] = nil end, function(d) d[3] = {} end, function(d) d[2] = "check" end,
			function(d) d[2].type = "other" end, function(d) d[2].path = "p" end, function(d) d[2].id = "i" end,
			function(d) d[1] = "row" end, function(d) d[1].choices = "c" end,
			function(d) d[1].choices[3] = nil end, function(d) d[1].choices[4] = { value = "native" } end,
			function(d) d[1].choices[2] = "digits" end, function(d) d[1].choices[2].value = "symbols" end,
		}
		for index, spoil in ipairs(spoils) do
			local spoiled = declaration()
			spoil(spoiled)
			none(renderer({ declaration = spoiled }), nil, "declaration " .. index)
		end
	end)

	helpers.it("draws nothing when the renderer draws another shape", function()
		for index, over in ipairs({
			{ row = "row" }, { row = { items = "items" } }, { row = { items = "abc" } }, { row = { items = { {}, {} } } },
			{ row = { items = { {}, "item", {} } } }, { check = "check" }, { check_row = false },
		}) do
			local drawn = renderer(over)
			helpers.assert_eq(#Policy.native_rows(drawn, commands()), 0, "shape " .. index)
			local owner = live(true)
			if over.check_row ~= false then
				helpers.assert_eq(#Policy.native_rows(drawn, commands(), owner), 0, "live shape " .. index)
			end
		end
	end)
end

local function live_cases(helpers)
	helpers.it("writes the order and toggles the edge keys through the live owner", function()
		local drawn, seen = renderer()
		local owner, state = live(true)
		local rows = Policy.native_rows(drawn, commands(), owner)
		helpers.assert_eq(rows[1].items[2].action, 2)
		helpers.assert_nil(rows[1].items[2].disabled)
		helpers.assert_eq(rows[2].action, 1)
		helpers.assert_eq(seen.choice.commands[ConfigKeys.COMMAND.NUMBER_ROW_MODE]("symbols"), true)
		helpers.assert_eq(seen.check.commands.number_row_edges(), true)
		helpers.assert_eq(state.calls[1], "symbols")
		helpers.assert_eq(state.calls[2], true)
		helpers.assert_true(seen.choice.getters[ConfigKeys.KEY.LAYOUT_DIRECT_ACCESS_DIGITS] == owner.get_order)
		helpers.assert_true(seen.check.getters.number_row_edges_enabled == owner.get_edges)
	end)

	helpers.it("greys the live rows where the options cannot be applied", function()
		local rows = Policy.native_rows(renderer(), commands(), (live(false)))
		for index, item in ipairs(rows[1].items) do
			helpers.assert_nil(item.action)
			helpers.assert_eq(item.disabled, true)
			helpers.assert_eq(item.disabled_reason_key, index > 1 and "why" or nil)
		end
		helpers.assert_nil(rows[2].action)
		helpers.assert_eq(rows[2].disabled, true)
		helpers.assert_eq(rows[2].disabled_reason_key, "why")
		helpers.assert_eq(rows[2].checked, true, "the stored choice is still shown")
	end)

	helpers.it("draws nothing for a live owner missing a port or a reason", function()
		for _, key in ipairs({ "get_order", "get_edges", "set_order", "set_edges" }) do
			local owner = live(true)
			owner[key] = nil
			helpers.assert_eq(#Policy.live_rows(renderer(), declaration()[1].choices, owner), 0, key)
		end
		local silent = live(false)
		silent.reason_key = nil
		helpers.assert_eq(#Policy.live_rows(renderer(), declaration()[1].choices, silent), 0)
		local ready = live(true)
		ready.reason_key = nil
		helpers.assert_eq(#Policy.live_rows(renderer(), declaration()[1].choices, ready), 2)
		helpers.assert_eq(#Policy.live_rows(renderer(), declaration()[1].choices, "live"), 0)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("number-row policy bounds: snapshots (shared contract)", function()
		unknown_cases(helpers)
		snapshot_cases(helpers)
	end)
	helpers.describe("number-row policy bounds: menu rows (shared contract)", function()
		native_cases(helpers)
		live_cases(helpers)
	end)
end

return M
