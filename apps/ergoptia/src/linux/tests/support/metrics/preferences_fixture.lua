--- tests/support/metrics/preferences_fixture.lua

--- ==============================================================================
--- MODULE: Isolated Metrics Preferences Fixture
--- DESCRIPTION:
--- Replaces the canonical preference port for one functional test and restores
--- the exact methods afterward, including when a test throws. Physical TOML
--- persistence is exercised separately by the real-file preference contract.
--- ==============================================================================

local M = {}
local Manifest = require("menu.engine.manifest_reader")

-- The manifest types of the preferences, with the Lua type of their values.
local KINDS = { boolean = "boolean", number = "number", array = "table" }

--- Builds a sparse, in-memory canonical preference port.
--- @param options table|nil Initial values and refused-write switch.
--- @return table preferences
function M.new(options)
	options = options or {}
	local values = {}
	for key, value in pairs(options.initial or {}) do values[key] = value end
	local port = { values = values }
	function port.admit() return true end
	function port.snapshot()
		local snapshot = {}
		for _, entry in ipairs(Manifest.features()) do
			if entry.path:match("^metrics%.[^.]+$") and KINDS[entry.type] then
				local value = values[entry.path]
				assert(value == nil or type(value) == KINDS[entry.type],
					"invalid metrics fixture value")
				if value == nil then value = Manifest.default_for(entry.path) end
				snapshot[entry.path] = value
			end
		end
		return snapshot
	end
	function port.get(key) return values[key] end
	function port.has(key) return values[key] ~= nil end
	function port.keys()
		local keys = {}
		for key in pairs(values) do keys[#keys + 1] = key end
		return keys
	end
	function port.set(key, value)
		if options.writes_fail then return false end
		assert(type(value) == "boolean" or type(value) == "number" or type(value) == "table",
			"metrics fixture requires a boolean, a number or a list")
		assert(port.snapshot()[key] ~= nil, "unknown metrics fixture key")
		if type(value) == "table" then
			values[key] = #value > 0 and value or nil
		elseif value == Manifest.default_for(key) then values[key] = nil else values[key] = value end
		return true
	end
	return port
end

--- Runs a body with isolated methods even for an already loaded collector.
--- @param body function Functional test body.
--- @param options table|nil Initial values and refused-write switch.
function M.with(body, options)
	local preferences = require("metrics.engine.preferences")
	local old_snapshot, old_get, old_set = preferences.snapshot, preferences.get, preferences.set
	local fake = M.new(options)
	preferences.snapshot = fake.snapshot
	preferences.get = function(key) return fake.snapshot()[key] end
	preferences.set = fake.set
	local ok, err = pcall(body, fake)
	preferences.snapshot, preferences.get, preferences.set = old_snapshot, old_get, old_set
	if not ok then error(err, 0) end
end

--- Registers one functional test that cannot read or write user preferences.
--- @param name string Test description.
--- @param body function Functional test body.
function M.it(name, body)
	require("tests.helpers").it(name, function() M.with(body) end)
end

return M
