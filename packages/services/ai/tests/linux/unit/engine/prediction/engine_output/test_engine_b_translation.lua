--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_translation.lua

--- ==============================================================================
--- MODULE: Selection Translation Data Admission
--- DESCRIPTION:
--- ai/engine/prediction/translation.lua validates the two shared files of the
--- translation action as one unit and reads them once. Each refusal is driven with the shipped files, one
--- field broken at a time, so its reason names the file at fault.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "ai.engine.prediction.translation"
local FILES = { config = "ai/data/translate.json", names = "core/i18n/data/locale_names.json" }
local REPLACED = { MODULE, "core.logger.engine.shim", "core.fs.engine.paths", "core.text.engine.toml_codec.writer" }

--- A small valid set of the two files, decoded, fresh for each call.
--- @return table config, table names
local function valid()
	return { ui_value = "ui", tag = "TRANSLATION:", user_prefix = "TEXT:", prompt = "Into {language}",
		prediction_prompt = "Live {language}", max_tokens = 1, max_language_bytes = 1 },
		{ locales = { fr = { name = "Français", flag = "F" }, de = { name = "Deutsch", flag = "D" } } }
end

--- Parses the valid set after one change.
--- @param change function Receives config and names to alter in place.
--- @return table|nil data
--- @return string|nil reason
local function parse_after(change)
	local config, names = valid()
	change(config, names)
	return require(MODULE).parse(Json.encode(config), Json.encode(names))
end

--- Runs body with a fresh module over scripted file reads.
--- @param opts table { texts?, status?, unresolved? }
--- @param body function Receives the module and the world of recorded calls.
local function with_module(opts, body)
	local restore = helpers.keep_loaded(REPLACED)
	local world = { errors = {}, resolved = {}, reads = {} }
	local config, names = valid()
	world.texts = opts.texts or { [FILES.config] = Json.encode(config), [FILES.names] = Json.encode(names) }
	world.status = opts.status or "ok"
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, format, ...)
		world.errors[#world.errors + 1] = { tag = tag, text = string.format(format, ...) }
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["core.fs.engine.paths"] = { shared = function(relative)
		world.resolved[#world.resolved + 1] = relative
		if opts.unresolved == relative then return nil end
		return "/shared/" .. relative
	end }
	package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = function(path)
		world.reads[#world.reads + 1] = path
		return world.texts[path:gsub("^/shared/", "")], world.status
	end }
	package.loaded[MODULE] = nil
	local ok, err = pcall(body, require(MODULE), world)
	restore()
	if not ok then error(err, 0) end
end

helpers.describe("translation data: what parse admits", function()
	helpers.it("accepts the smallest valid files and returns the two decoded tables", function()
		local data, reason = parse_after(function() end)
		helpers.assert_nil(reason)
		helpers.assert_eq(data.config.tag, "TRANSLATION:")
		helpers.assert_eq(data.names.locales.de.name, "Deutsch")
	end)

	helpers.it("names the file that is missing or is not JSON", function()
		local Translation = require(MODULE)
		local config, names = valid()
		config, names = Json.encode(config), Json.encode(names)
		local cases = {
			{ nil, names, "translate.json is missing or not JSON" },
			{ "not json", names, "translate.json is missing or not JSON" },
			{ "12", names, "translate.json is missing or not JSON" },
			{ config, nil, "locale_names.json is missing or has no locales" },
			{ config, "12", "locale_names.json is missing or has no locales" },
			{ config, "{}", "locale_names.json is missing or has no locales" },
		}
		for index = 1, #cases do
			local case = cases[index]
			local data, reason = Translation.parse(case[1], case[2])
			helpers.assert_nil(data)
			helpers.assert_eq(reason, case[3], "case " .. index)
		end
	end)

	helpers.it("requires every prompt field as a non-empty string", function()
		for _, key in ipairs({ "ui_value", "tag", "user_prefix", "prompt", "prediction_prompt" }) do
			for _, value in ipairs({ "", 4, false }) do
				local data, reason = parse_after(function(config) config[key] = value or nil end)
				helpers.assert_nil(data)
				helpers.assert_eq(reason, "translate.json has no " .. key)
			end
		end
	end)

	helpers.it("requires a whole positive token budget and language byte limit", function()
		for key, expected in pairs({ max_tokens = "translate.json max_tokens is not a positive integer",
			max_language_bytes = "translate.json has no language byte limit" }) do
			for _, value in ipairs({ 0, -3, 1.5, "8" }) do
				local data, reason = parse_after(function(config) config[key] = value end)
				helpers.assert_nil(data)
				helpers.assert_eq(reason, expected, key .. " = " .. tostring(value))
			end
			helpers.assert_not_nil(parse_after(function(config) config[key] = 256 end))
		end
	end)

	helpers.it("refuses a locale without a native name", function()
		local cases = {
			{ function(_, names) names.locales.fr = "Français" end, "locale_names.json has no name for fr" },
			{ function(_, names) names.locales.de.name = 3 end, "locale_names.json has no name for de" },
		}
		for index, case in ipairs(cases) do
			local data, reason = parse_after(case[1])
			helpers.assert_nil(data)
			helpers.assert_eq(reason, case[2], "case " .. index)
		end
	end)
end)

helpers.describe("translation data: reading the shared files", function()
	helpers.it("reads each file once from the shared tree and keeps the result", function()
		with_module({}, function(Translation, world)
			local data = Translation.data()
			helpers.assert_eq(data.config.max_tokens, 1)
			helpers.assert_eq(table.concat(world.resolved, "|"),
				table.concat({ FILES.config, FILES.names }, "|"))
			helpers.assert_eq(world.reads[1], "/shared/" .. FILES.config)
			helpers.assert_eq(Translation.data(), data, "the same decoded tables")
			helpers.assert_eq(#world.reads, 2, "a second call reads nothing")
			helpers.assert_eq(#world.errors, 0)
			Translation._reset_for_test()
			helpers.assert_not_nil(Translation.data())
			helpers.assert_eq(#world.reads, 4, "forgotten files are read again")
		end)
	end)

	helpers.it("logs the installation fault and hands out nothing, then recovers", function()
		with_module({ status = "refused" }, function(Translation, world)
			helpers.assert_nil(Translation.data(), "text read with a failed status is not used")
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_eq(world.errors[1].tag, MODULE)
			helpers.assert_contains(world.errors[1].text, "translate.json is missing or not JSON")
			helpers.assert_eq(Translation.is_valid("fr"), false, "no parameter is valid without the data")
			world.status = "ok"
			helpers.assert_not_nil(Translation.data(), "a repaired installation loads")
		end)
	end)

	helpers.it("a file the shared tree does not hold is not read", function()
		with_module({ unresolved = FILES.names }, function(Translation, world)
			helpers.assert_nil(Translation.data())
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_contains(world.errors[1].text, "locale_names.json is missing or has no locales")
		end)
	end)
end)

helpers.describe("translation data: the llm_language parameter", function()
	helpers.it("a value is valid within the byte limit the file gives", function()
		local config, names = valid()
		config.max_language_bytes = 4
		with_module({ texts = { [FILES.config] = Json.encode(config), [FILES.names] = Json.encode(names) } }, function(Translation)
			helpers.assert_eq(Translation.is_valid("ui"), true)
			helpers.assert_eq(Translation.is_valid("abcd"), true)
			helpers.assert_eq(Translation.is_valid("abcde"), false)
			helpers.assert_eq(Translation.is_valid("a|b"), false)
		end)
	end)
end)
