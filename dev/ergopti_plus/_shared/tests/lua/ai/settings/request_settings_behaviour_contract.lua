--- _shared/tests/lua/ai/settings/request_settings_behaviour_contract.lua

--- ==============================================================================
--- MODULE: Request Settings Behaviour Contract
--- DESCRIPTION:
--- A request keeps a detached copy of the settings it was sent with; a change of
--- the backend, API entry, provider, model, endpoint or key is reported by the
--- first such field, in that order, so the in-flight request can be retired.
--- ==============================================================================

local M = {}
local Settings = require("ai.engine.settings.request_settings")

local ORDER = { "backend", "entry", "provider", "model", "endpoint", "key" }

--- A full set of settings.
--- @return table values
local function full()
	return { backend = "api", entry = "e1", provider = "openai", model = "m1", endpoint = "https://a", key = "k1" }
end

--- Asserts that a call raised, naming the problem and blaming this contract.
--- @param helpers table
--- @param ok boolean
--- @param message any
--- @param needle string
local function blamed_here(helpers, ok, message, needle)
	helpers.assert_eq(ok, false, needle .. " must raise")
	helpers.assert_contains(tostring(message), needle)
	local here = debug.getinfo(1, "S").short_src
	helpers.assert_eq(tostring(message):sub(1, #here), here, "the error blames the caller")
end

--- Registers the snapshot cases.
--- @param helpers table
local function snapshot_cases(helpers)
	helpers.it("a snapshot is a detached copy of the given settings", function()
		local values = full()
		values.entry = nil
		values.key = false
		local snapshot = Settings.snapshot(values)
		helpers.assert_eq(snapshot == values, false, "a copy, not the source table")
		values.model = "changed"
		helpers.assert_eq(snapshot.model, "m1")
		helpers.assert_eq(snapshot.backend, "api")
		helpers.assert_eq(snapshot.provider, "openai")
		helpers.assert_eq(snapshot.endpoint, "https://a")
		helpers.assert_eq(snapshot.key, false)
		helpers.assert_eq(snapshot.entry, nil)
	end)

	helpers.it("a snapshot of no table or of an unknown setting is the caller's error", function()
		local ok, message = pcall(function() local result = Settings.snapshot(nil) return result end)
		blamed_here(helpers, ok, message, "request_settings.snapshot requires a table")
		ok, message = pcall(function() local result = Settings.snapshot({ temperature = 1 }) return result end)
		blamed_here(helpers, ok, message, "unknown field temperature")
		ok, message = pcall(function() local result = Settings.snapshot({ "api" }) return result end)
		blamed_here(helpers, ok, message, "unknown field 1")
	end)
end

--- Registers the comparison cases.
--- @param helpers table
local function change_cases(helpers)
	helpers.it("the retiring fields are exactly these, in report order", function()
		helpers.assert_eq(Settings.FIELDS, ORDER)
	end)

	helpers.it("identical settings report no change", function()
		helpers.assert_eq(Settings.change(full(), full()), nil)
		helpers.assert_eq(Settings.change({}, {}), nil)
	end)

	helpers.it("each field alone is reported, as is its removal or arrival", function()
		for _, field in ipairs(ORDER) do
			local now = full()
			now[field] = "other"
			helpers.assert_eq(Settings.change(full(), now), field, field .. " changed")
			now[field] = nil
			helpers.assert_eq(Settings.change(full(), now), field, field .. " removed")
			helpers.assert_eq(Settings.change(now, full()), field, field .. " added")
		end
		helpers.assert_eq(Settings.change({}, { key = false }), "key", "false is not absent")
	end)

	helpers.it("the first differing field in order wins", function()
		for index = 1, #ORDER - 1 do
			local now = full()
			for later = index, #ORDER do now[ORDER[later]] = "other" end
			helpers.assert_eq(Settings.change(full(), now), ORDER[index], ORDER[index])
		end
	end)

	helpers.it("comparing without two snapshots is the caller's error", function()
		for _, pair in ipairs({ { nil, {} }, { {}, nil }, { "api", {} }, { {}, 1 } }) do
			local ok, message = pcall(function() local result = Settings.change(pair[1], pair[2]) return result end)
			blamed_here(helpers, ok, message, "requires two snapshots")
		end
	end)
end

--- Registers every case of the contract.
--- @param helpers table Driver assertions and case registration.
function M.run(helpers)
	helpers.describe("Shared request settings", function()
		snapshot_cases(helpers)
		change_cases(helpers)
	end)
end

return M
