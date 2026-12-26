--- tests/unit/hotstrings/engine/catalogue/test_language_settings_owner.lua

--- ==============================================================================
--- MODULE: Typed languages and applications without hotstrings (Linux)
--- DESCRIPTION:
--- Drives the owner over the run's own config.toml: what is read, what is
--- written, what the shared gate blocks in the application in front, and what
--- the menu offers to turn off after an expansion.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("settings.engine.paths")
local AppGate = require("hotstrings.engine.matcher.app_gate")

local ENTRY = "magic_key/words/btw"

--- A mapping of a bundled file that conflicts with English, and one of the user's.
local BUNDLED = { conflicts = { "en" }, category = "magic_key" }

local function config_path() return Paths.config("config.toml") end

local function write_config(text)
	local path = config_path()
	assert(os.execute("mkdir -p '" .. path:match("^(.*)/") .. "'"))
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

local function read_config()
	local file = io.open(config_path(), "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs body over a fresh owner and the given config.toml, then restores it.
--- body receives the owner and what it logged, one « level message » per line.
local function with_owner(text, body)
	local before = read_config()
	if text == nil then os.remove(config_path()) else write_config(text) end
	local logs = {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(source, format, ...)
			logs[#logs + 1] = level .. " " .. source .. " " .. format:format(...)
		end
	end
	local shim = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = logger
	-- A private reporter: an outdated entry is named once per run otherwise.
	local reporter = package.loaded["settings.engine.migration.outdated"]
	package.loaded["settings.engine.migration.outdated"] = nil
	local owner = helpers.fresh_module("hotstrings.engine.catalogue.language_settings")
	package.loaded["core.logger.engine.shim"] = shim
	package.loaded["settings.engine.migration.outdated"] = reporter
	local ok, problem = pcall(body, owner, function() return table.concat(logs, "\n") end)
	owner._reset_for_tests()
	if before == nil then os.remove(config_path()) else write_config(before) end
	if not ok then error(problem, 0) end
end

helpers.describe("typed languages (linux-language-settings)", function()
	helpers.it("defaults to nothing excluded when there is no file", function()
		with_owner(nil, function(owner)
			helpers.assert_eq(#owner.current().languages, 0)
			helpers.assert_eq(#owner.disabled_apps(), 0)
			helpers.assert_eq(#owner.personal_only_apps(), 0)
			helpers.assert_true(not owner.personal_only())
			helpers.assert_true(not owner.app_disabled("gimp"))
			helpers.assert_true(not owner.is_disabled("magic_key", "words", "btw"))
		end)
	end)

	helpers.it("blocks the languages typed in the application in front", function()
		with_owner('[hotstrings]\ntyped_languages = ["en"]\n', function(owner)
			helpers.assert_true(owner.refresh())
			helpers.assert_true(AppGate.blocks(BUNDLED))
			helpers.assert_true(owner.set_app_languages("slack", {}))
			owner.follow_focus("slack")
			helpers.assert_eq(owner.current_app(), "slack")
			helpers.assert_true(not AppGate.blocks(BUNDLED), "no other language is typed there")
			owner.follow_focus("gimp")
			helpers.assert_true(AppGate.blocks(BUNDLED))
			helpers.assert_true(owner.set_app_languages("slack", nil))
			owner.follow_focus("slack")
			helpers.assert_true(AppGate.blocks(BUNDLED), "the application follows the global list again")
		end)
	end)

	helpers.it("switches one language and sets the whole list", function()
		with_owner("", function(owner)
			helpers.assert_true(owner.toggle_language("en"))
			helpers.assert_eq(table.concat(owner.current().languages, ","), "en")
			helpers.assert_contains(read_config(), "typed_languages")
			helpers.assert_true(owner.toggle_language("en"))
			helpers.assert_eq(#owner.current().languages, 0)
			helpers.assert_true(owner.set_languages({ "en" }))
			helpers.assert_eq(table.concat(owner.current().languages, ","), "en")
			local kept = read_config()
			helpers.assert_true(not owner.toggle_language("klingon"))
			helpers.assert_true(not owner.set_languages({ "klingon" }))
			helpers.assert_true(not owner.set_app_languages("slack", { "klingon" }))
			helpers.assert_true(not owner.set_app_languages("", { "en" }))
			helpers.assert_eq(read_config(), kept, "a refused choice writes nothing")
		end)
	end)

	helpers.it("turns hotstrings off, or keeps only the user's own, per application", function()
		with_owner("", function(owner)
			helpers.assert_true(owner.set_disabled_apps({ "gimp" }))
			helpers.assert_true(owner.app_disabled("gimp"))
			helpers.assert_true(not owner.app_disabled("vim"))
			helpers.assert_eq(owner.disabled_apps()[1], "gimp")
			helpers.assert_true(owner.set_personal_only_apps({ "vim" }))
			helpers.assert_eq(owner.personal_only_apps()[1], "vim")
			owner.follow_focus("vim")
			helpers.assert_true(owner.personal_only())
			helpers.assert_true(AppGate.blocks(BUNDLED))
			owner.follow_focus("gimp")
			helpers.assert_true(not owner.personal_only())
			helpers.assert_true(not AppGate.blocks(BUNDLED))
		end)
	end)
end)

helpers.describe("typed languages: applications and entries (linux-language-settings)", function()
	helpers.it("refuses a list of applications that is none", function()
		with_owner("", function(owner)
			for _, list in ipairs({ "gimp", { "" }, { 4 }, { name = "gimp" }, { "gimp", x = "y" } }) do
				helpers.assert_true(not owner.set_disabled_apps(list))
				helpers.assert_true(not owner.set_personal_only_apps(list))
			end
			helpers.assert_eq(read_config(), "")
		end)
	end)

	helpers.it("reads an unusable application list as none", function()
		with_owner('[hotstrings]\ndisabled_apps = [""]\npersonal_only_apps = "vim"\n', function(owner)
			helpers.assert_eq(#owner.disabled_apps(), 0)
			helpers.assert_eq(#owner.personal_only_apps(), 0)
		end)
	end)

	helpers.it("turns one bundled entry off and back on", function()
		with_owner("", function(owner)
			helpers.assert_true(owner.set_entry_disabled(ENTRY, true))
			helpers.assert_true(owner.is_disabled("magic_key", "words", "btw"))
			helpers.assert_true(owner.set_entry_disabled(ENTRY, false))
			helpers.assert_true(not owner.is_disabled("magic_key", "words", "btw"))
			helpers.assert_true(not owner.set_entry_disabled("btw", true))
		end)
	end)

	helpers.it("offers the last bundled entry fired, never one of the user's own", function()
		with_owner("", function(owner)
			helpers.assert_nil(owner.last_entry())
			owner.note_fired({ group = "magic_key", section = "words", source_trigger = "btw" })
			helpers.assert_eq(owner.last_entry().key, ENTRY)
			owner.note_fired({ group = "personal", section = "a", source_trigger = "zz", personal_source_id = "p" })
			owner.note_fired({ group = "Pack 1", section = "a", source_trigger = "zz" })
			helpers.assert_eq(owner.last_entry().trigger, "btw")
		end)
	end)

	helpers.it("keeps its settings when the file stops being readable", function()
		with_owner('[hotstrings]\ntyped_languages = ["en"]\n', function(owner)
			helpers.assert_true(owner.refresh())
			write_config("[hotstrings\n")
			helpers.assert_true(not owner.refresh())
			helpers.assert_eq(owner.current().languages[1], "en")
			helpers.assert_true(not owner.set_languages({}), "a file that cannot be read is not written over")
			helpers.assert_eq(read_config(), "[hotstrings\n")
		end)
	end)

	helpers.it("excludes nothing while the file has never been readable", function()
		with_owner("[hotstrings\n", function(owner)
			helpers.assert_eq(#owner.current().languages, 0)
			helpers.assert_eq(#owner.disabled_apps(), 0)
		end)
	end)

	helpers.it("marks the leaves it reads, and no leaf it could not use", function()
		with_owner("", function(owner)
			local marked = {}
			owner.mark_config_reads({ hotstrings = { typed_languages = { "en" }, typed_languages_apps = {},
				disabled_entries = {}, disabled_apps = { "gimp" }, personal_only_apps = "vim" } },
				function(_, leaf) marked[#marked + 1] = leaf end)
			table.sort(marked)
			helpers.assert_eq(table.concat(marked, ","),
				"disabled_apps,disabled_entries,typed_languages,typed_languages_apps")
		end)
	end)
end)

local TAG = " hotstrings.language_settings "

helpers.describe("what the owner of the typed languages says (linux-language-settings)", function()
	helpers.it("names every refused choice", function()
		with_owner("", function(owner, logs)
			helpers.assert_true(owner.refresh())
			helpers.assert_eq(logs(), "")
			owner.toggle_language("klingon")
			owner.set_languages({ "klingon" })
			owner.set_app_languages("slack", { "klingon" })
			owner.set_entry_disabled("btw", true)
			owner.set_disabled_apps({ "" })
			owner.set_personal_only_apps({ "" })
			local said = logs()
			for _, part in ipairs({ "Unknown typed language 'klingon'", "Typed languages refused: ",
				"Typed languages refused for an application: ", "Disabled entry refused: ",
				"Applications without hotstrings refused", "Applications with personal hotstrings only refused" }) do
				helpers.assert_contains(said, "warn" .. TAG .. part, part)
			end
		end)
	end)

	helpers.it("accepts a folder with no file yet, and says why a file is unusable", function()
		with_owner(nil, function(owner, logs)
			helpers.assert_true(owner.refresh())
			helpers.assert_eq(logs(), "")
			assert(os.execute("mkdir -p '" .. config_path() .. "'"))
			helpers.assert_true(not owner.refresh())
			os.execute("rmdir '" .. config_path() .. "'")
			helpers.assert_contains(logs(), "hotstring language configuration is unreadable: ")
		end)
		with_owner("[hotstrings\n", function(owner, logs)
			owner.current()
			helpers.assert_contains(logs(), "error" .. TAG .. "Hotstring language configuration refresh refused: ")
			helpers.assert_contains(logs(), "hotstring language configuration is malformed")
			helpers.assert_contains(logs(), "nothing is excluded until a refresh succeeds")
		end)
	end)

	helpers.it("reports each value it cannot use and leaves it unmarked", function()
		with_owner("", function(owner, logs)
			local marked = {}
			owner.mark_config_reads({ hotstrings = { typed_languages = { "klingon" }, disabled_apps = { "" } } },
				function(_, leaf) marked[#marked + 1] = leaf end)
			helpers.assert_eq(#marked, 0)
			helpers.assert_contains(logs(), "'hotstrings.typed_languages'")
			helpers.assert_contains(logs(), "'hotstrings.disabled_apps'")
			helpers.assert_contains(logs(), "the value is not a list of applications")
			owner.mark_config_reads({ hotstrings = "off" }, function(_, leaf) marked[#marked + 1] = leaf end)
			helpers.assert_eq(#marked, 0)
			helpers.assert_contains(logs(), "'hotstrings'")
		end)
	end)

	helpers.it("forgets the cached choices, the application and the gate between cases", function()
		with_owner("", function(owner)
			owner._adopt_for_tests({ languages = { "en" }, apps = {}, disabled_apps = {},
				personal_only_apps = { "vim" }, disabled_set = {} })
			helpers.assert_true(AppGate.blocks(BUNDLED))
			owner.follow_focus("vim")
			owner.note_fired({ group = "magic_key", section = "words", source_trigger = "btw" })
			owner._reset_for_tests()
			helpers.assert_nil(owner.current_app())
			helpers.assert_nil(owner.last_entry())
			helpers.assert_true(not owner.personal_only())
			helpers.assert_true(not AppGate.blocks(BUNDLED))
			helpers.assert_true(not AppGate.blocks({ category = "magic_key" }))
			helpers.assert_eq(#owner.current().languages, 0, "the file is read again")
		end)
	end)
end)
