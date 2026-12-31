--- tests/unit/clipboard/engine/test_clipboard_settings.lua

--- ==============================================================================
--- MODULE: Clipboard Settings Tests (Linux)
--- DESCRIPTION:
--- The clipboard section of config.toml, over a real file: a value of another
--- shape is reported and read as its default, a file that cannot be read keeps the
--- history off, and a value the menu does not offer is never written.
--- ==============================================================================

local helpers = require("tests.helpers")
local ConfigOutdated = require("settings.engine.migration.outdated")
local KEY = require("settings._generated.keys").KEY
local Manifest = require("menu.engine.manifest_reader")
local Paths = require("settings.engine.paths")
local PrivateFile = require("core.fs.engine.private_file")
local Settings = require("clipboard.engine.clipboard_settings")

--- Runs a body over a configuration file of its own.
local function with_config(text, body)
	local held, report, path = Paths.config, ConfigOutdated.report, os.tmpname()
	local world = { path = path, outdated = {} }
	assert(PrivateFile.replace(path, text) == true)
	Paths.config = function() return path end
	ConfigOutdated.report = function(segments) world.outdated[#world.outdated + 1] = table.concat(segments, ".") end
	Settings._reset_for_tests()
	local ok, failure = xpcall(function() body(world) end, debug.traceback)
	Paths.config, ConfigOutdated.report = held, report
	Settings._reset_for_tests()
	os.remove(path)
	if not ok then error(failure, 0) end
end

--- The choice of a limit that is not its default.
local function other_choice(key)
	for _, preset in ipairs(Manifest.find_entry_by_path(key).preset_values) do
		if preset ~= Manifest.default_for(key) then return preset end
	end
	error("no other choice for " .. key)
end

helpers.describe("clipboard settings (Linux)", function()
	helpers.it("reports a value of another shape and reads its default", function()
		with_config("[clipboard]\ndays = 12345\nclean_links = \"yes\"\n", function(world)
			helpers.assert_eq(Settings.get(KEY.CLIPBOARD_DAYS), Manifest.default_for(KEY.CLIPBOARD_DAYS))
			helpers.assert_eq(Settings.get(KEY.CLIPBOARD_CLEAN_LINKS), Manifest.default_for(KEY.CLIPBOARD_CLEAN_LINKS))
			table.sort(world.outdated)
			helpers.assert_eq(world.outdated, { "clipboard.clean_links", "clipboard.days" })
		end)
	end)

	helpers.it("keeps the history off while its file cannot be read, whatever the default", function()
		with_config("[clipboard\n", function()
			helpers.assert_eq(Settings.refresh(), false)
			helpers.assert_eq(Settings.get(KEY.CLIPBOARD_HISTORY_ENABLED), false)
			helpers.assert_eq(Settings.get(KEY.CLIPBOARD_DAYS), Manifest.default_for(KEY.CLIPBOARD_DAYS))
		end)
	end)

	helpers.it("writes a choice of the menu, and nothing else", function()
		with_config("", function(world)
			local days = other_choice(KEY.CLIPBOARD_DAYS)
			helpers.assert_eq(Settings.set(KEY.CLIPBOARD_DAYS, days), true)
			helpers.assert_eq(Settings.get(KEY.CLIPBOARD_DAYS), days)
			local text = assert((require("core.fs.adapters.file_system").read_with_status(world.path)))
			for _, case in ipairs({ { KEY.CLIPBOARD_DAYS, 12345 }, { KEY.CLIPBOARD_DAYS, "1" }, { "clipboard.unknown", true } }) do
				helpers.assert_eq((pcall(Settings.set, case[1], case[2])), false)
			end
			helpers.assert_eq((pcall(Settings.get, "clipboard.unknown")), false)
			helpers.assert_eq((require("core.fs.adapters.file_system").read_with_status(world.path)), text, "a refused value is not written")
		end)
	end)

	helpers.it("names to the cleanup what it reads, and only that", function()
		local days, marked = other_choice(KEY.CLIPBOARD_DAYS), {}
		with_config("", function(world)
			Settings.mark_config_reads({ clipboard = { days = days, clean_links = "yes", unknown = 1 } },
				function(section, name) marked[#marked + 1] = section .. "." .. name end)
			helpers.assert_eq(marked, { "clipboard.days" })
			helpers.assert_eq(world.outdated, { "clipboard.clean_links" })
		end)
	end)
end)
