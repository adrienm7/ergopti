--- _shared/tests/lua/settings_documents/features_manifest_mutation_contract.lua

--- ==============================================================================
--- MODULE: Features Manifest Projection Rows Contract
--- DESCRIPTION:
--- Projects a small hand-written shared table for each driver and compares the
--- whole result, then feeds the projection the malformed rows it must refuse.
--- The real shared data is replayed by features_manifest_contract.lua.
--- ==============================================================================

local MODULE = "settings.engine.features.manifest"
local DATA = "settings.engine.features.manifest_data"

--- Loads the projection over a hand-written shared table.
--- @param data table
--- @return table manifest_module
local function projection_of(data)
	local original_module, original_data = package.loaded[MODULE], package.loaded[DATA]
	package.loaded[MODULE], package.loaded[DATA] = nil, data
	local ok, module = pcall(require, MODULE)
	package.loaded[MODULE], package.loaded[DATA] = original_module, original_data
	assert(ok, module)
	return module
end

local function shared_data(features)
	return {
		version = "9.1.0",
		section_order = { "script", "ui" },
		scopes = { ui = { prefixes = { "ui" } } },
		sections = { script = { platforms = { "hs", "linux" } } },
		features = features,
	}
end

--- The refusal raised at the line that asked for the manifest.
--- @param helpers table
--- @param module table
--- @param platform any
--- @return string message Without its position.
local function refusal(helpers, module, platform)
	local message = helpers.assert_throws(function()
		local manifest = module.for_platform(platform)
		return manifest
	end)
	local text = tostring(message):match("features_manifest_mutation_contract%.lua:%d+: (.*)$")
	helpers.assert_not_nil(text, "the refusal names the caller: " .. tostring(message))
	return text
end

local function register_projection_cases(helpers)
		helpers.it("projects each driver's rows, values and absences", function()
			local data = shared_data({
				{ id = "one", path = "script.one", section = "script", platforms = { "hs", "linux" }, type = "enum",
					enum_values = { "a", "b" }, default_by = { hs = "a", linux = "b" },
					recommended_by = { hs = false, linux = { "x" } }, reason_key = "reason.one" },
				{ id = "two", path = "ui.two", section = "ui", platforms = { "linux" }, default = 2, recommended = 3,
					reason_key = "reason.two" },
				{ path = "ui.three", section = "ui", platforms = { "ahk" } },
			})
			local module = projection_of(data)
			helpers.assert_eq(module.for_platform("hs"), {
				version = "9.1.0",
				section_order = { "script", "ui" },
				scopes = { ui = { prefixes = { "ui" } } },
				sections = { script = { platforms = { "hs", "linux" } } },
				features = {
					{ id = "one", path = "script.one", section = "script", platforms = { "hs", "linux" }, type = "enum",
						enum_values = { "a", "b" }, default = "a", recommended = false },
				},
				unavailable = {
					{ path = "ui.two", section = "ui", platforms = { "linux" }, reason_key = "reason.two" },
					{ path = "ui.three", section = "ui", platforms = { "ahk" }, reason_key = "" },
				},
			})
			local linux = module.for_platform("linux")
			helpers.assert_eq(linux.features, {
				{ id = "one", path = "script.one", section = "script", platforms = { "hs", "linux" }, type = "enum",
					enum_values = { "a", "b" }, default = "b", recommended = { "x" } },
				{ id = "two", path = "ui.two", section = "ui", platforms = { "linux" }, default = 2, recommended = 3 },
			})
			helpers.assert_eq(linux.unavailable,
				{ { path = "ui.three", section = "ui", platforms = { "ahk" }, reason_key = "" } })
		end)

		helpers.it("shares no table with the shared data", function()
			local data = shared_data({
				{ id = "one", path = "a", section = "script", platforms = { "hs" }, default_by = { hs = { "x" } } },
				{ path = "b", section = "ui", platforms = { "ahk" } },
			})
			local manifest = projection_of(data).for_platform("hs")
			for _, pair in ipairs({
				{ manifest.section_order, data.section_order }, { manifest.scopes, data.scopes },
				{ manifest.sections, data.sections }, { manifest.features[1].platforms, data.features[1].platforms },
				{ manifest.features[1].default, data.features[1].default_by.hs },
				{ manifest.unavailable[1].platforms, data.features[2].platforms },
			}) do
				helpers.assert_eq(pair[1], pair[2])
				helpers.assert_eq(rawequal(pair[1], pair[2]), false)
			end
		end)
end

local function register_refusal_cases(helpers)
		helpers.it("refuses a driver the data does not describe, at the caller", function()
			local module = projection_of(shared_data({}))
			helpers.assert_eq(refusal(helpers, module, "ahk"), "settings.engine.features.manifest: unknown driver ahk")
			helpers.assert_eq(refusal(helpers, module, 5), "settings.engine.features.manifest: unknown driver 5")
		end)

		helpers.it("refuses a row that names the driver without its full entry", function()
			local module = projection_of(shared_data({ { path = "a.b", section = "a", platforms = { "hs" } } }))
			helpers.assert_eq(refusal(helpers, module, "hs"), "settings.engine.features.manifest: a.b names hs but has no entry")
			module = projection_of(shared_data({ { section = "a", platforms = { "hs" } } }))
			helpers.assert_eq(refusal(helpers, module, "hs"), "settings.engine.features.manifest: nil names hs but has no entry")
			helpers.assert_eq(#module.for_platform("linux").unavailable, 1, "another driver never needs that entry")
		end)

		helpers.it("refuses a per-driver value missing for the driver", function()
			for _, field in ipairs({ "default_by", "recommended_by" }) do
				local module = projection_of(shared_data({ { id = "x", path = "a.b", section = "a",
					platforms = { "hs", "linux" }, [field] = { hs = false } } }))
				helpers.assert_eq(refusal(helpers, module, "linux"),
					"settings.engine.features.manifest: a.b has no " .. field .. " for linux")
				helpers.assert_eq(#module.for_platform("hs").features, 1, "a false value is a value")
			end
		end)
end

return function(helpers)
	helpers.describe("features manifest rows", function()
		register_projection_cases(helpers)
		register_refusal_cases(helpers)
	end)
end
