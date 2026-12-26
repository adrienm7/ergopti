--- tests/unit/settings/preferences/test_legacy_hotstring_refusals.lua

--- ==============================================================================
--- MODULE: Legacy Hotstring Import Refusals
--- DESCRIPTION:
--- What the import names when it leaves a legacy value behind, what it does with
--- an outdated delimiter list, and what stays in storage when nothing could be
--- written.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.legacy_world")
local storage, with_config, imported = World.storage, World.with_config, World.imported

-- The legacy word-delimiter lists and the two separators their records used.
local STATE_KEY = "hotstrings.terminator_state"
local CUSTOM_KEY = "hotstrings.custom_terminators"
local RECORD = "\30"
local FIELD = "\31"

local TAG = " hotstrings.engine.legacy_hotstring_storage "

helpers.describe("legacy import: what is refused is named", function()
	helpers.it("takes a section only from its opt-in entry, and counts each leaf once", function()
		imported("", { ["hotstrings.disabled_categories"] = "autocorrection.caps,+rolls.hc,+rolls.ct" }, nil,
			function(result, hotstrings, logs)
				helpers.assert_eq(result, "true")
				helpers.assert_eq(hotstrings.modules.rolls.ct, true)
				helpers.assert_eq(hotstrings.groups.rolls, true)
				for name in pairs(hotstrings.modules) do helpers.assert_eq(name, "rolls") end
				-- Two sections, one gate and the repeat key.
				helpers.assert_contains(logs, "start" .. TAG .. "Importing 1 legacy hotstring setting(s)")
				helpers.assert_contains(logs, "success" .. TAG .. "Imported 4 leaf(s) from 1 legacy hotstring setting(s).")
			end)
	end)

	helpers.it("warns for every legacy value of another shape", function()
		imported("", { ["hotstrings.disabled_categories"] = 4, [CUSTOM_KEY] = 4, [STATE_KEY] = 4,
			["hotstrings.trigger_char"] = false }, nil, function(result, hotstrings, logs, adapter)
				helpers.assert_eq(result, "true")
				for _, key in ipairs({ "hotstrings.disabled_categories", CUSTOM_KEY, STATE_KEY }) do
					helpers.assert_contains(logs, "warn" .. TAG .. "Legacy '" .. key .. "' is not a list", key)
				end
				helpers.assert_contains(logs, "Legacy 'hotstrings.trigger_char' has the wrong type")
				helpers.assert_nil(hotstrings.trigger_char)
				helpers.assert_nil(hotstrings.terminators)
				helpers.assert_eq(next(adapter.values), nil)
			end)
	end)

	helpers.it("warns for each delimiter record it cannot read", function()
		imported("", {
			[CUSTOM_KEY] = "custom_x" .. FIELD .. "x" .. FIELD .. "x",
			[STATE_KEY] = table.concat({ "space" .. FIELD .. "2", "comma" .. FIELD .. "1" .. FIELD .. "1",
				"slash" }, RECORD),
		}, nil, function(_, hotstrings, logs)
			helpers.assert_contains(logs, "warn" .. TAG .. "An incomplete legacy custom delimiter is not imported.")
			local _, malformed = logs:gsub("A malformed legacy word%-delimiter state is not imported%.", "")
			helpers.assert_eq(malformed, 3)
			helpers.assert_nil(hotstrings.terminators)
			helpers.assert_nil(hotstrings.terminator_states)
		end)
	end)

end)

helpers.describe("legacy import: delimiters and scalars", function()
	helpers.it("reads each field of a custom delimiter, and no section that names a deeper key", function()
		imported("", {
			[CUSTOM_KEY] = "custom_§" .. FIELD .. "§" .. FIELD .. "Section" .. FIELD .. "0",
			["hotstrings.disabled_categories"] = "+rolls.hc,+rolls.a.b,+rolls..x",
		}, nil, function(_, hotstrings, logs)
			helpers.assert_eq(hotstrings.terminators, { { key = "custom_§", char = "§", label = "Section",
				consume = false } })
			local sections = {}
			for name in pairs(hotstrings.modules.rolls) do sections[#sections + 1] = name end
			helpers.assert_eq(sections, { "hc" })
			helpers.assert_true(not logs:find("replace it", 1, true), "there was no list to replace")
		end)
	end)

	helpers.it("names a delimiter the catalogue refuses", function()
		imported("", { [CUSTOM_KEY] = "custom_comma" .. FIELD .. "," .. FIELD .. "," .. FIELD .. "0" }, nil,
			function(_, _, logs)
				helpers.assert_contains(logs, "warn" .. TAG .. "Legacy word delimiter '")
				helpers.assert_contains(logs, "' is not imported: ")
			end)
	end)

	helpers.it("keeps a neutral scalar sparse and ignores a family without both names", function()
		local repeat_key = "hotstrings.repeat_key_enabled"
		local neutral = not AI_PREVIEW_CHOICE
		imported("", { [repeat_key] = false, ["hotstrings.dynamic.datefr"] = true,
			["hotstrings.preview_ai_enabled"] = neutral, ["hotstrings.trigger_char"] = "§" },
			{ { id = 4, section = "datefr" }, { id = "date_fr" } }, function(result, hotstrings)
				helpers.assert_eq(result, "true")
				helpers.assert_nil(hotstrings.repeat_key_enabled, "the stored choice was off")
				helpers.assert_nil(hotstrings.dynamic)
				helpers.assert_nil(hotstrings.preview_ai_enabled, "a neutral choice is not written")
				helpers.assert_eq(hotstrings.trigger_char, "§")
			end)
		imported("", { [repeat_key] = true, ["hotstrings.trigger_char"] = "§" }, nil, function(_, hotstrings)
			helpers.assert_eq(hotstrings.repeat_key_enabled, true)
		end)
	end)
end)

helpers.describe("legacy import: the file it writes into", function()
	local ONE_CUSTOM = "custom_§" .. FIELD .. "§" .. FIELD .. "§" .. FIELD .. "1"

	helpers.it("replaces an outdated delimiter list and keeps a usable one", function()
		for _, source in ipairs({ 'terminators = "all"', "terminators = { space = 1 }" }) do
			imported("[hotstrings]\n" .. source .. '\ntrigger_char = "#"\n',
				{ [CUSTOM_KEY] = ONE_CUSTOM, ["hotstrings.trigger_char"] = "§" }, nil, function(_, hotstrings, logs)
					helpers.assert_eq(hotstrings.terminators[1].key, "custom_§", source)
					helpers.assert_eq(hotstrings.trigger_char, "#", "only the delimiter list is replaced")
					local _, said = logs:gsub("the legacy delimiters replace it", "")
					helpers.assert_eq(said, 1)
				end)
		end
		for _, source in ipairs({ "terminators = []", 'terminators = [{ key = "k", char = "+" }]' }) do
			imported("[hotstrings]\n" .. source .. "\n", { [CUSTOM_KEY] = ONE_CUSTOM }, nil,
				function(_, hotstrings, logs)
					helpers.assert_true((hotstrings.terminators[1] or {}).key ~= "custom_§", source)
					helpers.assert_true(not logs:find("replace it", 1, true))
				end)
		end
	end)

	helpers.it("says why nothing was written and keeps the legacy keys", function()
		imported("[hotstrings\nbroken", { ["hotstrings.trigger_char"] = "§" }, nil,
			function(result, _, logs, adapter)
				helpers.assert_eq(result, "false")
				helpers.assert_contains(logs, "error" .. TAG .. "Legacy hotstring settings were not imported")
				helpers.assert_contains(logs, "configuration is malformed")
				helpers.assert_eq(adapter.values["hotstrings.trigger_char"], "§")
			end)
	end)

	helpers.it("says that only the removal is retried", function()
		imported("[_meta]\nlinux_legacy_storage_imported = true\n", { ["hotstrings.trigger_char"] = "§" }, nil,
			function(result, hotstrings, logs, adapter)
				helpers.assert_eq(result, "true")
				helpers.assert_nil(hotstrings.trigger_char)
				helpers.assert_contains(logs, "info" .. TAG .. "The legacy hotstring settings were already imported")
				helpers.assert_contains(logs, "Imported 0 leaf(s) from 1 legacy")
				helpers.assert_eq(next(adapter.values), nil)
			end)
	end)

	helpers.it("requires a path and a storage adapter", function()
		with_config(nil, function(Import)
			for _, options in ipairs({ false, {}, { path = "x" }, { storage = storage({}) },
				{ path = 4, storage = storage({}) }, { path = "x", storage = "s" } }) do
				local ok, problem = pcall(Import.import, options or nil)
				helpers.assert_true(not ok)
				helpers.assert_contains(tostring(problem), "requires its path and storage")
			end
		end)
	end)
end)

--- Runs body while the folder of config.toml cannot be written.
local function read_only(folder, body)
	assert(os.execute("chmod 500 '" .. folder .. "'"))
	local ok, problem = pcall(body)
	assert(os.execute("chmod 700 '" .. folder .. "'"))
	if not ok then error(problem, 0) end
end

helpers.describe("legacy import: a write that cannot land", function()
	local CHOICE = { ["hotstrings.trigger_char"] = "§" }

	--- One import whose outcome and words are returned.
	local function attempt(content, place)
		local logs = {}
		local logger = helpers.make_logger_stub()
		logger.error = function(_, format, ...) logs[#logs + 1] = format:format(...) end
		local shim = package.loaded["core.logger.engine.shim"]
		package.loaded["core.logger.engine.shim"] = logger
		local result, adapter
		local ok, problem = pcall(with_config, content, function(Import, path)
			adapter = storage({ ["hotstrings.trigger_char"] = CHOICE["hotstrings.trigger_char"] })
			result = place(Import, path, adapter)
		end)
		package.loaded["core.logger.engine.shim"] = shim
		if not ok then error(problem, 0) end
		return result, table.concat(logs, "\n"), adapter
	end

	helpers.it("keeps the keys when the configuration folder cannot be created", function()
		local result, said, adapter = attempt('[other]\n', function(Import, path, adapter)
			local folder, answer = path:match("^(.*)/[^/]+$"), nil
			read_only(folder, function()
				answer = Import.import({ path = folder .. "/absent/config.toml", storage = adapter })
			end)
			return answer
		end)
		helpers.assert_true(result == false)
		helpers.assert_contains(said, "they stay in storage: the configuration folder cannot be created.")
		helpers.assert_eq(adapter.values["hotstrings.trigger_char"], "§")
	end)

	helpers.it("keeps the keys, and says why, when the file refuses the write", function()
		local result, said, adapter = attempt('[other]\n', function(Import, path, adapter)
			local answer
			read_only(path:match("^(.*)/[^/]+$"), function()
				answer = Import.import({ path = path, storage = adapter })
			end)
			return answer
		end)
		helpers.assert_true(result == false)
		helpers.assert_contains(said, "they stay in storage: ")
		helpers.assert_true(not said:find("storage: true", 1, true) and not said:find("storage: nil", 1, true), said)
		helpers.assert_eq(adapter.values["hotstrings.trigger_char"], "§")
	end)

	helpers.it("says that an unreadable configuration stopped it", function()
		local result, said = attempt('[other]\n', function(Import, path, adapter)
			return Import.import({ path = path:match("^(.*)/[^/]+$"), storage = adapter })
		end)
		helpers.assert_true(result == false)
		helpers.assert_contains(said, "configuration is unreadable: ")
	end)

	helpers.it("says that imported keys could not be removed, and refreshes what was read", function()
		local _, said = attempt('[other]\n', function(Import, path, adapter)
			adapter.refuse_delete = true
			local Preferences = require("hotstrings.engine.matcher.preferences")
			helpers.assert_true(Preferences.get("hotstrings.trigger_char") ~= "§")
			local answer = Import.import({ path = path, storage = adapter })
			helpers.assert_eq(Preferences.get("hotstrings.trigger_char"), "§", "the owner reads the import")
			return answer
		end)
		helpers.assert_contains(said, "Imported 2 leaf(s), but legacy keys could not be removed from storage.")
	end)
end)
