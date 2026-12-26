--- tests/unit/ai/engine/runtime/serving/test_model_profile_source_outcomes.lua

--- ==============================================================================
--- MODULE: Model Profile Recommendation, Its Sources
--- DESCRIPTION:
--- A shared file whose read or close did not acknowledge recommends nothing
--- better than basic, the two files are read once, and a catalogue entry without
--- a usable name or size never decides for the model.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.model_profile"
local READER, LOGGER = "core.fs.engine.regular_file_reader", "core.logger.engine.shim"
local POLICY = { advanced_min_parameters_b = 4, batch_min_parameters_b = 8 }

--- Runs body(profile, world) over a reader of the real files changed by `change`.
local function with_profile(change, body)
	local saved = {}
	for _, name in ipairs({ MODULE, READER, LOGGER }) do saved[name] = package.loaded[name] end
	local real = require(READER)
	local world = { opened = 0, errors = {} }
	package.loaded[LOGGER] = { warn = function() end, info = function() end, debug = function() end,
		error = function(tag, message) world.errors[#world.errors + 1] = tag .. " " .. message end }
	package.loaded[READER] = { open_source = function(path)
		world.opened = world.opened + 1
		local file = assert(real.open_source(path))
		local handle = {
			read = function(_, how) return file:read(how) end,
			close = function() return file:close() end,
		}
		if change then change(handle) end
		return handle
	end }
	local ok, err = pcall(function() body(helpers.load_module(MODULE), world) end)
	for _, name in ipairs({ MODULE, READER, LOGGER }) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

local function catalogue(model) return { { families = { { models = { model } } } } } end

helpers.describe("Model profile shared files", function()
	for label, change in pairs({
		["a read that raises"] = function(handle) handle.read = function() error("refused") end end,
		["a read that answers no text"] = function(handle) handle.read = function() return {} end end,
		["a close that raises"] = function(handle)
			local close = handle.close
			handle.close = function() close(); error("refused") end
		end,
		["a close that is not acknowledged"] = function(handle)
			local close = handle.close
			handle.close = function() close(); return false end
		end,
	}) do
		helpers.it("recommends basic and says why after " .. label, function()
			with_profile(change, function(profile, world)
				helpers.assert_eq(profile.recommend("qwen:70b"), "basic")
				helpers.assert_eq(world.errors[1],
					"ai.engine.local_servers.model_profile Shared model catalogue or profile policy is unavailable.")
			end)
		end)
	end

	helpers.it("reads each shared file once, and again after a reset", function()
		with_profile(nil, function(profile, world)
			profile.recommend("qwen:2b")
			profile.recommend("qwen:2b")
			helpers.assert_eq(world.opened, 2)
			profile._reset()
			profile.recommend("qwen:2b")
			helpers.assert_eq(world.opened, 4)
		end)
	end)
end)

helpers.describe("Model profile recommendation inputs", function()
	local function recommend(name, model, policy)
		local result
		with_profile(nil, function(profile) result = profile.recommend_from(name, catalogue(model), policy) end)
		return result
	end

	helpers.it("recommends basic without a policy", function()
		helpers.assert_eq(recommend("m:70b", { name = "other" }, nil), "basic")
	end)

	helpers.it("never matches an entry without a name", function()
		helpers.assert_eq(recommend("mutated", { type = "completion" }, POLICY), "basic")
		helpers.assert_eq(recommend("", { type = "completion" }, POLICY), "basic")
	end)

	helpers.it("falls back to the name when the catalogue size says nothing", function()
		helpers.assert_eq(recommend("m:70b", { name = "m:70b", parameters = { total = "unknown" } }, POLICY),
			"batch_advanced")
	end)

	helpers.it("trusts a catalogue size of one billion over the name", function()
		helpers.assert_eq(recommend("m:70b", { name = "m:70b", parameters = { active = 1, total = "30B" } }, POLICY),
			"basic")
		helpers.assert_eq(recommend("m:70b", { name = "m:70b", parameters = { total = 1 } }, POLICY), "basic")
	end)

	helpers.it("trusts a catalogue size over the name's", function()
		helpers.assert_eq(recommend("m:70b", { name = "m:70b", parameters = { active = 4 } }, POLICY), "advanced")
	end)
end)
