--- tests/unit/menu/engine/test_capabilities_probes_mut.lua

--- ==============================================================================
--- MODULE: Menu Capability Probes Contract
--- DESCRIPTION:
--- Registration refusals, owner custody and the tri-state answer of a probe.
--- ==============================================================================

local helpers = require("tests.helpers")
local Capabilities = require("menu.engine.capabilities")

local function yes() return true end
local function no() return false end

--- Registers and returns the refusal text; fails when the call was accepted.
local function refused(name, owner, probe)
	local ok, err = pcall(function() Capabilities.register(name, owner, probe) end)
	helpers.assert_eq(ok, false, "registration should be refused")
	return tostring(err)
end

helpers.describe("menu capabilities: registration", function()

	helpers.before_each(function() Capabilities._reset_for_test() end)

	helpers.it("accepts snake_case names with digits and underscores", function()
		Capabilities.register("a", "owner", yes)
		Capabilities.register("llm_runtime_2", "owner", yes)
		helpers.assert_eq(Capabilities.is_registered("a"), true)
		helpers.assert_eq(Capabilities.is_registered("llm_runtime_2"), true)
		helpers.assert_eq(Capabilities.is_registered("absent"), false)
	end)

	helpers.it("refuses every other name spelling", function()
		for _, name in ipairs({ "", "Upper", "1st", "_lead", "with-dash", "with space", "dot.ted", "aB" }) do
			local err = refused(name, "owner", yes)
			helpers.assert_contains(err, ": menu capability name must be snake_case, got " .. name)
		end
		helpers.assert_contains(refused(12, "owner", yes), "must be snake_case, got 12")
		helpers.assert_contains(refused(nil, "owner", yes), "must be snake_case, got nil")
	end)

	helpers.it("refuses a missing or non-string owner", function()
		helpers.assert_contains(refused("cap", nil, yes), ": menu capability 'cap' needs its owner")
		helpers.assert_contains(refused("cap", "", yes), ": menu capability 'cap' needs its owner")
		helpers.assert_contains(refused("cap", 7, yes), ": menu capability 'cap' needs its owner")
		helpers.assert_eq(Capabilities.is_registered("cap"), false)
	end)

	helpers.it("refuses a probe that is not a function", function()
		helpers.assert_contains(refused("cap", "owner", nil), ": menu capability 'cap' needs a probe function")
		helpers.assert_contains(refused("cap", "owner", true), ": menu capability 'cap' needs a probe function")
		helpers.assert_eq(Capabilities.is_registered("cap"), false)
	end)

	helpers.it("blames the caller of register", function()
		for _, err in ipairs({ refused("Bad", "o", yes), refused("cap", "", yes), refused("cap", "o", 1) }) do
			helpers.assert_contains(err, "test_capabilities_probes_mut.lua")
		end
	end)

	helpers.it("lets the same owner replace its probe and refuses another owner", function()
		Capabilities.register("cap", "first", yes)
		Capabilities.register("cap", "first", no)
		helpers.assert_eq(Capabilities.read("cap"), false)
		local err = refused("cap", "second", yes)
		helpers.assert_contains(err, ": menu capability 'cap' is already probed by first")
		helpers.assert_contains(err, "test_capabilities_probes_mut.lua")
		helpers.assert_eq(Capabilities.read("cap"), false)
	end)

	helpers.it("keeps its registry out of the global table", function()
		Capabilities.register("cap", "first", yes)
		helpers.assert_nil(rawget(_G, "_probes"))
		helpers.assert_nil(rawget(_G, "_owners"))
	end)

	helpers.it("reset forgets probes and owners", function()
		Capabilities.register("cap", "first", yes)
		Capabilities._reset_for_test()
		helpers.assert_eq(Capabilities.is_registered("cap"), false)
		Capabilities.register("cap", "second", no)
		helpers.assert_eq(Capabilities.read("cap"), false)
	end)
end)

helpers.describe("menu capabilities: reading", function()

	helpers.before_each(function() Capabilities._reset_for_test() end)

	--- Returns both results of read as a table.
	local function read(probe)
		Capabilities.register("cap", "owner", probe)
		local value, err = Capabilities.read("cap")
		return { value = value, err = err }
	end

	helpers.it("answers nil without a reason for an unregistered capability", function()
		local value, err = Capabilities.read("absent")
		helpers.assert_nil(value)
		helpers.assert_nil(err)
	end)

	helpers.it("passes true, false and nil through", function()
		helpers.assert_eq(read(yes), { value = true })
		helpers.assert_eq(read(no), { value = false })
		helpers.assert_eq(read(function() return nil end), {})
	end)

	helpers.it("reports a raising probe as unknown with its message", function()
		local result = read(function() error("engine gone", 0) end)
		helpers.assert_eq(result, { err = "engine gone" })
	end)

	helpers.it("reports a non-boolean answer as unknown with its type", function()
		helpers.assert_eq(read(function() return "yes" end),
			{ err = "probe returned string, expected a boolean or nil" })
		helpers.assert_eq(read(function() return 0 end),
			{ err = "probe returned number, expected a boolean or nil" })
	end)

	helpers.it("reads the probe again at every call", function()
		local state = true
		Capabilities.register("cap", "owner", function() return state end)
		helpers.assert_eq(Capabilities.read("cap"), true)
		state = false
		helpers.assert_eq(Capabilities.read("cap"), false)
	end)
end)
