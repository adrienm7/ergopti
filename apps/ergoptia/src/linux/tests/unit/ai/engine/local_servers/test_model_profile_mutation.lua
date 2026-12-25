--- tests/unit/ai/engine/local_servers/test_model_profile_mutation.lua

--- ==============================================================================
--- MODULE: Model Profile Size Sources And Shared Reads
--- DESCRIPTION:
--- Which size decides a recommendation, which names match a catalogue entry,
--- and how often the two shared files are read.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.model_profile"
local READER = "core.fs.engine.regular_file_reader"
local LOGGER = "core.logger.engine.shim"
local Doubles = require("tests.support.ai.engine.module_doubles").new(MODULE)
local eq = helpers.assert_eq
local POLICY = { advanced_min_parameters_b = 1, batch_min_parameters_b = 8 }

--- Runs a scenario over a fresh module, a recording logger and optional files.
local function run(scenario, reader)
	local tags = {}
	local function record(tag) tags[#tags + 1] = tag end
	Doubles.replace(LOGGER, { warn = record, error = record, info = record, debug = record })
	if reader then Doubles.replace(READER, reader) end
	package.loaded[MODULE] = nil
	local ok, err = xpcall(function() scenario(require(MODULE), tags) end, debug.traceback)
	Doubles.restore()
	if not ok then error(err, 0) end
end

local function catalogue(...)
	return { { families = { { models = { ... } } } } }
end

--- A reader double over `files[basename]`, counting each open.
local function reader(files, opened)
	return { open_source = function(path)
		local name = path:match("[^/]+$")
		opened[name] = (opened[name] or 0) + 1
		local body = files[name]
		return {
			read = function()
				if files.broken == name then error(body, 0) end
				return body
			end,
			close = function() return true end,
		}
	end }
end

local function shared(size, advanced)
	return {
		["models.json"] = '[{"families":[{"models":[{"name":"shared","parameters":{"total":"' .. size .. '"}}]}]}]',
		["inference.json"] = '{"profile_recommendation":{"advanced_min_parameters_b":' .. advanced
			.. ',"batch_min_parameters_b":8}}',
	}
end





-- =================================
-- =================================
-- ======= 1/ Deciding Facts =======
-- =================================
-- =================================

helpers.describe("Model profile: the size that decides", function()
	helpers.it("takes the size in the name when the catalogue size is unreadable", function()
		run(function(Profile)
			local models = catalogue({ name = "odd:9b", parameters = { total = "unknown" } },
				{ name = "opaque", parameters = { total = "unknown" } })
			eq(Profile.recommend_from("odd:9b", models, POLICY), "batch_advanced")
			eq(Profile.recommend_from("opaque", models, POLICY), "basic")
		end)
	end)
	helpers.it("keeps a catalogue size of one billion over total and name", function()
		run(function(Profile)
			local policy = { advanced_min_parameters_b = 2, batch_min_parameters_b = 8 }
			local models = catalogue({ name = "small:70b", parameters = { active = 1, total = "30B" } },
				{ name = "tiny:70b", parameters = { total = "1B" } })
			eq(Profile.recommend_from("small:70b", models, policy), "basic")
			eq(Profile.recommend_from("tiny:70b", models, policy), "basic")
		end)
	end)
	helpers.it("matches no nameless entry when no name is asked", function()
		run(function(Profile)
			local models = catalogue({ parameters = { total = "9B" } })
			eq(Profile.recommend_from(nil, models, POLICY), "basic")
			eq(Profile.recommend_from("", models, POLICY), "basic")
		end)
	end)
	helpers.it("recommends basic without any policy", function()
		run(function(Profile)
			eq(Profile.recommend_from("m:9b", catalogue(), nil), "basic")
			eq(Profile.recommend_from("m:9b", catalogue(), 5), "basic")
		end)
	end)
	helpers.it("reports under its own module name", function()
		run(function(Profile, tags)
			Profile.recommend_from("m", "not a catalogue", POLICY)
			eq(tags, { MODULE })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Shared Files =======
-- ===============================
-- ===============================

helpers.describe("Model profile: shared reads", function()
	helpers.it("reads each shared file once", function()
		local opened = {}
		run(function(Profile)
			eq(Profile.recommend("shared"), "advanced")
			eq(Profile.recommend("shared"), "advanced")
			eq(opened, { ["models.json"] = 1, ["inference.json"] = 1 })
		end, reader(shared("2B", 1), opened))
	end)
	helpers.it("reads both files again after a reset", function()
		local files = shared("2B", 1)
		run(function(Profile)
			eq(Profile.recommend("shared"), "advanced")
			files["models.json"] = shared("9B", 1)["models.json"]
			Profile._reset()
			eq(Profile.recommend("shared"), "batch_advanced")
			files["models.json"] = shared("2B", 1)["models.json"]
			files["inference.json"] = shared("2B", 4)["inference.json"]
			Profile._reset()
			eq(Profile.recommend("shared"), "basic")
		end, reader(files, {}))
	end)
	for _, name in ipairs({ "models.json", "inference.json" }) do
		helpers.it("never takes the bytes carried by a failed read of " .. name, function()
			local files = shared("2B", 1)
			files.broken = name
			run(function(Profile, tags)
				eq(Profile.recommend("shared"), "basic")
				eq(tags, { MODULE })
			end, reader(files, {}))
		end)
	end
end)
