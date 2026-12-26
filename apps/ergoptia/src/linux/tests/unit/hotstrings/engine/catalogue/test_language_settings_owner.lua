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
local function with_owner(text, body)
	local before = read_config()
	if text == nil then os.remove(config_path()) else write_config(text) end
	local owner = helpers.fresh_module("hotstrings.engine.catalogue.language_settings")
	local ok, problem = pcall(body, owner)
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
