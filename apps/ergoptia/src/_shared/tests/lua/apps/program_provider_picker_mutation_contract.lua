--- _shared/tests/lua/apps/program_provider_picker_mutation_contract.lua

--- ==============================================================================
--- MODULE: Program Provider Picker Boundary Contract
--- DESCRIPTION:
--- The picker session's ownership of its discovery providers: labels, capture,
--- automation inventory, confirmation and retirement with retained debt.
--- ==============================================================================

local NAME = "apps.engine.program_provider_picker"
local UNAVAILABLE = { packet = { unavailable = true } }

--- A fresh module: retirement debt is module state.
local function fresh()
	local saved = package.loaded[NAME]
	package.loaded[NAME] = nil
	local module = require(NAME)
	package.loaded[NAME] = saved
	return module
end

--- A provider factory recording every native call.
local function factory(options)
	options = options or {}
	local f = { creates = 0, discovers = 0, invalidations = 0, retired = true, packet = { choices = {} } }
	f.owner = {
		discover = function(callback)
			f.discovers = f.discovers + 1
			f.callback = callback
			if options.discover then return options.discover(f, callback) end
			return f.packet
		end,
		resolve = function(...) f.resolved = { ... }; return f.answer end,
		invalidate = function()
			f.invalidations = f.invalidations + 1
			if f.on_invalidate then f.on_invalidate() end
			return f.retired
		end,
	}
	f.adapter = { create = function()
		f.creates = f.creates + 1
		if options.create then return options.create(f) end
		return f.owner
	end }
	return f
end

local function without(owner, name)
	local copy = {}
	for key, value in pairs(owner) do copy[key] = value end
	copy[name] = nil
	return copy
end

--- The translated labels.
local function label_cases(helpers)
	helpers.it("reads each translated label from its own key", function()
		local labels = fresh().strings(function(key) return "<" .. key .. ">" end)
		local expected = { unavailableBinding = "<platform_reason.program_runner_unavailable>" }
		for _, name in ipairs({ "label", "manual", "hint", "unavailable", "changed", "empty", "truncated" }) do
			expected[name] = "<dialog.action_picker.program_provider_" .. name .. ">"
		end
		helpers.assert_eq(labels, expected)
	end)
end

--- Capturing an owner and retiring a failed one.
local function capture_cases(helpers)
	helpers.it("keeps the owner and its packet", function()
		local Picker, f = fresh(), factory()
		local state = Picker.capture(f.adapter)
		helpers.assert_true(rawequal(state.owner, f.owner))
		helpers.assert_true(rawequal(state.packet, f.packet))
		helpers.assert_eq({ f.creates, f.discovers, f.invalidations }, { 1, 1, 0 })
	end)

	helpers.it("shows discovery unavailable without a usable factory or owner", function()
		local Picker = fresh()
		helpers.assert_eq(Picker.capture(nil), UNAVAILABLE)
		helpers.assert_eq(Picker.capture({ create = "no" }), UNAVAILABLE)
		helpers.assert_eq(Picker.capture("adapter"), UNAVAILABLE)
		local broken = {
			function() error("native") end,
			function() return "owner" end,
		}
		for _, name in ipairs({ "discover", "resolve", "invalidate" }) do
			local f = factory()
			broken[#broken + 1] = function() return without(f.owner, name) end
		end
		for _, create in ipairs(broken) do
			helpers.assert_eq(Picker.capture({ create = create }), UNAVAILABLE)
		end
		for _, name in ipairs({ "discover", "resolve" }) do
			local f = factory()
			Picker.capture({ create = function() return without(f.owner, name) end })
			helpers.assert_eq({ f.discovers, f.invalidations }, { 0, 0 }, "a rejected owner is never called")
		end
	end)

	helpers.it("calls only a factory that is a function", function()
		local Picker, f = fresh(), factory()
		local create = setmetatable({}, { __call = f.adapter.create })
		helpers.assert_eq(Picker.capture({ create = create }), UNAVAILABLE)
		helpers.assert_eq(f.creates, 0)
	end)

	helpers.it("never adopts what a factory raised, even shaped like an owner", function()
		local Picker, f = fresh(), factory()
		helpers.assert_eq(Picker.capture({ create = function() error(f.owner) end }), UNAVAILABLE)
		helpers.assert_eq({ f.discovers, f.invalidations }, { 0, 0 })
	end)

	helpers.it("retires an owner whose discovery failed", function()
		for _, discover in ipairs({ function() error("native") end, function() return nil end,
			function() return "packet" end }) do
			local Picker, f = fresh(), factory({ discover = discover })
			helpers.assert_eq(Picker.capture(f.adapter), UNAVAILABLE)
			helpers.assert_eq(f.invalidations, 1)
		end
	end)

	helpers.it("creates no successor until a refused retirement is acknowledged", function()
		for _, refusal in ipairs({ false, "yes", "throw" }) do
			local Picker, first = fresh(), factory()
			local state = Picker.capture(first.adapter)
			first.retired = refusal
			if refusal == "throw" then first.on_invalidate = function() error("native") end end
			helpers.assert_eq(Picker.close(state), false)
			local second = factory()
			helpers.assert_eq(Picker.capture(second.adapter), UNAVAILABLE)
			helpers.assert_eq({ second.creates, first.invalidations }, { 0, 2 })
			first.on_invalidate, first.retired = nil, true
			helpers.assert_true(rawequal(Picker.capture(second.adapter).owner, second.owner))
			helpers.assert_eq(first.invalidations, 3)
			Picker.capture(second.adapter)
			helpers.assert_eq(first.invalidations, 3, "a settled debt is not retried")
		end
	end)
end

--- Reentrancy and recovery of a capture.
local function capture_guard_cases(helpers)
	helpers.it("refuses a capture from inside a capture or a retirement", function()
		local Picker = fresh()
		local other = factory()
		local nested
		local f = factory({ discover = function(f)
			nested = { Picker.capture(other.adapter), Picker.capture_automation({ packet = {} }, other.adapter,
				function() end) }
			return f.packet
		end })
		local state = Picker.capture(f.adapter)
		helpers.assert_eq(nested, { UNAVAILABLE, false })
		f.on_invalidate = function()
			nested = { Picker.capture(other.adapter), Picker.capture_automation({ packet = {} }, other.adapter,
				function() end) }
		end
		nested = nil
		Picker.close(state)
		helpers.assert_eq(nested, { UNAVAILABLE, false })
		helpers.assert_eq(other.creates, 0)
		helpers.assert_true(rawequal(Picker.capture(other.adapter).owner, other.owner))
	end)

	helpers.it("owes nothing after an accepted retirement", function()
		local Picker, f = fresh(), factory()
		Picker.close(Picker.capture(f.adapter))
		local next_one = factory()
		helpers.assert_eq(Picker.capture_automation({ packet = {} }, factory({
			discover = function() return true end }).adapter, function() end), true)
		helpers.assert_true(rawequal(Picker.capture(next_one.adapter).owner, next_one.owner))
		helpers.assert_eq(f.invalidations, 1)
	end)

	helpers.it("publishes and creates nothing while any retirement runs", function()
		local Picker = fresh()
		for round = 1, 3 do
			local f, other = factory(), factory()
			local state = Picker.capture(f.adapter)
			local published, nested = 0, nil
			f.on_invalidate = function()
				nested = { Picker.capture(other.adapter), Picker.capture_automation({ packet = {} }, other.adapter,
					function() published = published + 1 end) }
			end
			Picker.close(state)
			helpers.assert_eq(nested, { UNAVAILABLE, false }, "retirement " .. round)
			helpers.assert_eq({ published, other.creates }, { 0, 0 }, "retirement " .. round)
		end
	end)

	helpers.it("refuses a capture from inside an automation capture", function()
		local Picker, other = fresh(), factory()
		local nested
		local f = factory({ discover = function() return true end, create = function(made)
			nested = Picker.capture(other.adapter)
			return made.owner
		end })
		helpers.assert_eq(Picker.capture_automation({ packet = {} }, f.adapter, function() end), true)
		helpers.assert_eq(nested, UNAVAILABLE)
		helpers.assert_eq(other.creates, 0)
	end)

	helpers.it("stays usable after a native answer that raises", function()
		local Picker = fresh()
		local hostile = setmetatable({}, { __index = function() error("native") end })
		helpers.assert_eq(Picker.capture(hostile), UNAVAILABLE)
		local f = factory()
		helpers.assert_true(rawequal(Picker.capture(f.adapter).owner, f.owner))
	end)
end

	local function inventory(options)
		local Picker, f = fresh(), factory(options or { discover = function() return true end })
		local state, seen = { packet = {} }, {}
		local function changed(packet) seen[#seen + 1] = packet end
		return Picker, f, state, seen, changed
	end
	local EMPTY = { title = "Apple Shortcuts", choices = {}, truncated = false }

--- What an inventory publishes and when.
local function automation_delivery_cases(helpers)
	helpers.it("publishes an empty inventory, then each delivered one as unavailable choices", function()
		local Picker, f, state, seen, changed = inventory()
		helpers.assert_eq(Picker.capture_automation(state, f.adapter, changed), true)
		helpers.assert_eq(seen, { EMPTY })
		helpers.assert_true(rawequal(state.automation.owner, f.owner))
		f.callback({ truncated = true, choices = {
			{ key = "a", provider = "p", label = "L", available = true },
			{ key = "b", provider = "q", label = "M" },
		} })
		helpers.assert_eq(seen[2], { title = "Apple Shortcuts", truncated = true, choices = {
			{ key = "automation:a", provider = "p", label = "L", available = false },
			{ key = "automation:b", provider = "q", label = "M", available = false },
		} })
		helpers.assert_true(rawequal(state.automation_packet, seen[2]))
		f.callback({ choices = {} })
		helpers.assert_eq(seen[3], EMPTY)
		f.callback(nil)
		helpers.assert_eq(seen[4], EMPTY)
	end)

	helpers.it("ignores a delivery for a replaced session or owner", function()
		local Picker, f, state, seen, changed = inventory()
		Picker.capture_automation(state, f.adapter, changed)
		local automation = state.automation
		automation.owner = {}
		f.callback({ choices = {} })
		helpers.assert_eq(#seen, 1)
		automation.owner = f.owner
		state.automation = {}
		f.callback({ choices = {} })
		helpers.assert_eq(#seen, 1)
	end)

	helpers.it("refuses a session that cannot receive one", function()
		local Picker, f, _, seen, changed = inventory()
		for _, state in ipairs({ "state", {}, { packet = "p" }, { packet = {}, automation = {} } }) do
			helpers.assert_eq(Picker.capture_automation(state, f.adapter, changed), false)
		end
		helpers.assert_eq(Picker.capture_automation(nil, f.adapter, changed), false)
		helpers.assert_eq(Picker.capture_automation({ packet = {} }, f.adapter, "changed"), false)
		helpers.assert_eq({ f.creates, #seen }, { 0, 0 })
	end)

	helpers.it("publishes emptiness and refuses without a factory", function()
		for _, adapter in ipairs({ "adapter", {}, { create = 1 } }) do
			local Picker, _, state, seen, changed = inventory()
			helpers.assert_eq(Picker.capture_automation(state, adapter, changed), false)
			helpers.assert_eq(seen, { EMPTY })
			helpers.assert_nil(state.automation)
		end
	end)

	helpers.it("creates nothing while a retirement is owed", function()
		local Picker, f, state, seen, changed = inventory()
		local first = factory()
		local captured = Picker.capture(first.adapter)
		first.retired = false
		Picker.close(captured)
		helpers.assert_eq(Picker.capture_automation(state, f.adapter, changed), false)
		helpers.assert_eq({ f.creates, #seen }, { 0, 1 })
	end)
end

--- Owners and publications that fail.
local function automation_refusal_cases(helpers)
	helpers.it("refuses an owner it cannot discover from or retire", function()
		local cases = {
			function() error("native") end,
			function() return "owner" end,
			function() return 5 end,
			function(f) return without(f.owner, "discover") end,
			function(f) return without(f.owner, "invalidate") end,
		}
		for _, create in ipairs(cases) do
			local Picker, f, state, seen, changed = inventory({ create = create })
			helpers.assert_eq(Picker.capture_automation(state, f.adapter, changed), false)
			helpers.assert_eq(seen, { EMPTY, EMPTY })
			helpers.assert_nil(state.automation.owner)
		end
	end)

	helpers.it("publishes emptiness again when discovery does not start", function()
		for _, discover in ipairs({ function() error("native") end, function() return "yes" end,
			function() return false end }) do
			local Picker, f, state, seen, changed = inventory({ discover = discover })
			helpers.assert_eq(Picker.capture_automation(state, f.adapter, changed), false)
			helpers.assert_eq(seen, { EMPTY, EMPTY })
			helpers.assert_eq(Picker.capture_automation({ packet = {} }, f.adapter, changed), false)
			helpers.assert_eq(f.creates, 2, "a refusal releases the capture guard")
		end
	end)

	helpers.it("stops when the first publication closed the session", function()
		local Picker, f, state = inventory()
		helpers.assert_eq(Picker.capture_automation(state, f.adapter, function() Picker.close(state) end), false)
		helpers.assert_eq(f.creates, 0)
	end)

	helpers.it("retires an owner created for a session closed meanwhile", function()
		local Picker, f, state, seen, changed
		Picker, f, state, seen, changed = inventory({ create = function(made)
			Picker.close(state)
			return made.owner
		end })
		helpers.assert_eq(Picker.capture_automation(state, f.adapter, changed), false)
		helpers.assert_eq({ f.invalidations, f.discovers, #seen }, { 1, 0, 1 })
	end)

	helpers.it("releases the capture guard when a publication raises", function()
		local Picker, f, state = inventory()
		helpers.assert_eq(Picker.capture_automation(state, f.adapter, function() error("page") end), false)
		helpers.assert_eq(Picker.capture_automation({ packet = {} }, f.adapter, function() end), true)
	end)
end

--- Confirming a manual value or a provider key.
local function confirmation_cases(helpers)
	local function captured()
		local Picker, f = fresh(), factory()
		return Picker, f, Picker.capture(f.adapter)
	end

	helpers.it("passes a manual value through, only when it is text", function()
		local Picker = fresh()
		helpers.assert_eq({ Picker.confirm(nil, "any", { parameter = "p" }) }, { true, "p" })
		helpers.assert_eq({ Picker.confirm(nil, "any", { parameter = 3 }) }, { true })
		helpers.assert_eq({ Picker.confirm(nil, "any", {}) }, { true })
	end)

	helpers.it("resolves a provider key against the captured owner", function()
		local Picker, f, state = captured()
		f.answer = "scalar"
		local arguments = { "a" }
		helpers.assert_eq({ Picker.confirm(state, "run_program",
			{ providerKey = "1:1", programArguments = arguments, parameter = "manual" }) }, { true, "scalar" })
		helpers.assert_eq(f.resolved, { "1:1", arguments })
		f.answer = nil
		helpers.assert_eq({ Picker.confirm(state, "run_program", { providerKey = "1:1" }) }, { false })
		f.answer = 4
		helpers.assert_eq({ Picker.confirm(state, "run_program", { providerKey = "1:1" }) }, { false, 4 })
		state.owner.resolve = function() error("native", 0) end
		helpers.assert_eq({ Picker.confirm(state, "run_program", { providerKey = "1:1" }) }, { false })
	end)

	helpers.it("refuses a forged, foreign or ownerless provider key", function()
		local Picker, f, state = captured()
		f.answer = "scalar"
		for _, case in ipairs({
			{ state, "open_app", "1:1" }, { state, "run_program", 3 }, { state, "run_program", "" },
			{ nil, "run_program", "1:1" }, { {}, "run_program", "1:1" },
			{ state, "run_program", "automation:x" }, { state, "run_program", "automation:" },
		}) do
			helpers.assert_eq({ Picker.confirm(case[1], case[2], { providerKey = case[3] }) }, { false })
		end
		helpers.assert_nil(f.resolved)
		helpers.assert_eq({ Picker.confirm(state, "run_program", { providerKey = "automation" }) },
			{ true, "scalar" })
	end)
end

--- Retiring the session.
local function close_cases(helpers)
	helpers.it("retires the owner once and drops it from the state", function()
		local Picker, f = fresh(), factory()
		local state = Picker.capture(f.adapter)
		helpers.assert_eq(Picker.close(state), true)
		helpers.assert_nil(state.owner)
		helpers.assert_eq(Picker.close(state), true)
		helpers.assert_eq(f.invalidations, 1)
		helpers.assert_eq(Picker.close(nil), true)
		helpers.assert_eq(Picker.close({}), true)
	end)

	helpers.it("keeps an owner it cannot retire", function()
		local Picker = fresh()
		local owner = {}
		local state = { owner = owner }
		helpers.assert_eq(Picker.close(state), false)
		helpers.assert_true(rawequal(state.owner, owner))
	end)

	helpers.it("retires the automation owner with the session and reports its refusal", function()
		for _, case in ipairs({ { true, true, true }, { false, true, false }, { true, false, false } }) do
			local Picker = fresh()
			local files = factory()
			local automation = factory({ discover = function() return true end })
			local state = Picker.capture(files.adapter)
			Picker.capture_automation(state, automation.adapter, function() end)
			automation.retired, files.retired = case[1], case[2]
			helpers.assert_eq(Picker.close(state), case[3])
			helpers.assert_nil(state.automation)
			helpers.assert_eq({ automation.invalidations, files.invalidations }, { 1, 1 })
		end
	end)

	helpers.it("reports the automation outcome when there is no file owner", function()
		local Picker = fresh()
		local retired = false
		local state = { automation = { owner = { invalidate = function() return retired end } } }
		helpers.assert_eq(Picker.close(state), false)
		state = { automation = { owner = { invalidate = function() return true end } } }
		helpers.assert_eq(Picker.close(state), true)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("program picker labels", function()
		label_cases(helpers)
	end)

	helpers.describe("program picker capture", function()
		capture_cases(helpers)
		capture_guard_cases(helpers)
	end)

	helpers.describe("program picker automation inventory", function()
		automation_delivery_cases(helpers)
		automation_refusal_cases(helpers)
	end)

	helpers.describe("program picker confirmation", function()
		confirmation_cases(helpers)
	end)

	helpers.describe("program picker close", function()
		close_cases(helpers)
	end)
end
