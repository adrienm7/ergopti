--- tests/unit/layouts/engine/test_layout_preferences.lua

--- ==============================================================================
--- MODULE: Layout Preference Modules (Linux)
--- DESCRIPTION:
--- The number-row, pause and emulation settings are each read and written by a
--- module of their own, under one promise: an unreadable file raises instead of
--- reading as defaults, a stale value reads as its default and is named, and a
--- choice is written only over the exact bytes it was read from. Every case
--- that all of them share runs on each.
--- ==============================================================================

local helpers = require("tests.helpers")
local Stage = require("tests.support.layouts.engine.preferences_stage")

local PAUSE = "layouts.engine.emulation.pause_layout_preferences"
local ROWS = "layouts.engine.emulation.number_row_preferences"
local EMULATION = "layouts.engine.registry.emulation_preferences"

-- One accepted write of each module, and the change it makes.
local WRITES = {
	{ PAUSE, function(Preferences) return Preferences.set("on_pause", "xkb:fr") end, { ["layout.on_pause"] = "xkb:fr" } },
	{ ROWS, function(Preferences) return Preferences.set("order", "digits") end, { ["layout.direct_access_digits"] = "digits" } },
	{ EMULATION, function(Preferences) return Preferences.set_switch("layout.ergopti_base", false) end,
		{ ["layout.ergopti_base"] = false } },
}

-- The two modules that resolve their own rows: stale values, the detail each is
-- reported with, a valid file and what it reads as.
local OWN_ROWS = {
	[PAUSE] = {
		stale = { pause_switch_enabled = "true", on_pause = false, on_resume = 3 },
		defaults = { enabled = false, on_pause = "", on_resume = "" },
		valid = { pause_switch_enabled = true, on_pause = "fr", on_resume = "us" },
		source = '[layout]\npause_switch_enabled = true\non_pause = "fr"\non_resume = "us"\n',
		read = { enabled = true, on_pause = "fr", on_resume = "us" },
		roles = { "enabled", "on_pause" }, refused = { enabled = "yes", on_pause = false },
	},
	[ROWS] = {
		stale = { direct_access_digits = "both", number_row_reorder_edges = "yes" },
		defaults = { order = "native", edges = false },
		valid = { direct_access_digits = "symbols", number_row_reorder_edges = true },
		source = '[layout]\ndirect_access_digits = "symbols"\nnumber_row_reorder_edges = true\n',
		read = { order = "symbols", edges = true },
		roles = { "order", "edges" }, refused = { order = "both", edges = "yes" },
	},
}

--- Asserts a call raises with a text.
local function assert_raises(call, expected, message)
	local called, problem = pcall(call)
	helpers.assert_eq(called, false, message)
	helpers.assert_contains(tostring(problem), expected, message)
end

local function shared_promise()
	helpers.it("raises on a file it cannot read, and takes a missing one for defaults", function()
		for _, case in ipairs(WRITES) do
			local Preferences, stage = Stage.load(case[1], nil)
			local read, source = Preferences.snapshot()
			helpers.assert_eq(source, { status = "absent" }, case[1])
			-- The emulation's module hands the configuration itself to its resolvers.
			helpers.assert_eq(read, case[1] == EMULATION and {} or OWN_ROWS[case[1]].defaults, case[1])
			helpers.assert_eq(stage.read, Stage.PATH, case[1])
			stage.status, stage.detail = "error", "EACCES"
			assert_raises(Preferences.snapshot, "unreadable: EACCES", case[1])
			helpers.assert_eq(case[2](Preferences), false, case[1])
			helpers.assert_eq(#stage.writes, 0, case[1] .. ": nothing is written over unread bytes")
		end
	end)

	helpers.it("writes over the exact bytes it read", function()
		for _, case in ipairs(WRITES) do
			local Preferences, stage = Stage.load(case[1], "[layout]\nfuture = 1\n")
			local _, source = Preferences.snapshot()
			helpers.assert_eq(source, { status = "ok", content = "[layout]\nfuture = 1\n" }, case[1])
			helpers.assert_eq(case[2](Preferences), true, case[1])
			helpers.assert_eq(stage.writes, { { changes = case[3], count = 1, path = Stage.PATH, source = source } }, case[1])
			helpers.assert_eq({ #stage.logged.debug, #stage.logged.error }, { 1, 0 }, case[1])
		end
	end)

	helpers.it("reports a refused write once, with its cause", function()
		for _, case in ipairs(WRITES) do
			for _, refusal in ipairs({ { "raise", "the disk is gone" }, { { false, "the file changed" }, "the file changed" },
				{ { "maybe", "unproved" }, "unproved" } }) do
				local Preferences, stage = Stage.load(case[1], "")
				stage.answer = refusal[1]
				helpers.assert_eq(case[2](Preferences), false, case[1])
				helpers.assert_eq(#stage.logged.error, 1, case[1])
				helpers.assert_contains(stage.logged.error[1], refusal[2], case[1])
			end
		end
	end)
end

local function own_rows()
	helpers.it("reads its rows from the file", function()
		for name, case in pairs(OWN_ROWS) do
			helpers.assert_eq((Stage.load(name, case.source)).settings(), case.read, name)
		end
	end)

	helpers.it("reads a stale value as its default, names it and never marks it as used", function()
		for name, case in pairs(OWN_ROWS) do
			local Preferences, stage = Stage.load(name, "")
			local marked = {}
			local function mark(section, key) marked[section .. "." .. key] = true end
			helpers.assert_eq(Preferences.resolve({ layout = case.stale }, mark), case.defaults, name)
			helpers.assert_eq(marked, {}, name)
			local reported = {}
			for _, entry in ipairs(stage.outdated) do
				reported[entry[1]] = true
				helpers.assert_true(type(entry[2]) == "string" and entry[2] ~= "" and entry[3], entry[1] .. " says why")
			end
			local expected, used = {}, {}
			for key in pairs(case.stale) do expected["layout." .. key] = true end
			for key in pairs(case.valid) do used["layout." .. key] = true end
			helpers.assert_eq(reported, expected, name)
			stage.outdated = {}
			helpers.assert_eq(Preferences.resolve({ layout = case.valid }, mark), case.read, name)
			helpers.assert_eq(marked, used, name)
			helpers.assert_eq({ #stage.outdated }, { 0 }, name)
			helpers.assert_eq(Preferences.resolve({ layout = "not a table" }), case.defaults, name)
			helpers.assert_eq(Preferences.resolve({}, mark), case.defaults, name)
			helpers.assert_eq(stage.outdated, {}, name .. ": an absent setting is not a stale one")
			assert_raises(function() Preferences.resolve("text") end, "malformed TOML", name)
		end
	end)

	helpers.it("refuses a value or a setting it does not know, naming it", function()
		for name, case in pairs(OWN_ROWS) do
			local Preferences, stage = Stage.load(name, "")
			for index, role in ipairs(case.roles) do
				helpers.assert_eq(Preferences.set(role, case.refused[role]), false, name)
				helpers.assert_eq(#stage.logged.error, index, name)
				local line = stage.logged.error[index]
				helpers.assert_contains(line, "invalid", name)
				helpers.assert_contains(line, " " .. role .. ": the ", name .. ": the reason follows the setting")
			end
			helpers.assert_eq(Preferences.set("volume", 3), false, name)
			helpers.assert_contains(stage.logged.error[3], "unknown", name)
			helpers.assert_contains(stage.logged.error[3], ": volume", name)
			helpers.assert_eq(#stage.writes, 0, name)
		end
	end)

	helpers.it("refuses a setting the manifest does not declare", function()
		local Manifest = require("menu.engine.manifest_reader")
		local find = Manifest.find_entry_by_path
		for name, case in pairs(OWN_ROWS) do
			local Preferences, stage = Stage.load(name, "")
			Manifest.find_entry_by_path = function() return nil end
			local called, committed = pcall(Preferences.set, case.roles[1], case.read[case.roles[1]])
			Manifest.find_entry_by_path = find
			helpers.assert_eq({ called, committed }, { true, false }, name)
			helpers.assert_contains(stage.logged.error[1], "does not declare layout.", name)
		end
	end)
end

local STALE_EMULATION = {
	{ "settings", "ergopti_base", "on" }, { "game_keys", "game_keys", "both" },
	{ "game_chat", "game_chat_resync_key", "Nowhere" }, { "game_chat_vision", "game_chat_vision_interval_ms", -1 },
}

local function emulation_reads()
	helpers.it("reads each group from the file, or from a configuration already read", function()
		local Preferences, stage = Stage.load(EMULATION,
			'[layout]\nergopti_variant = "ergopti"\nergopti_base = true\ngame_keys = "letters"\n'
			.. 'game_chat_resync_key = "KeyT"\ngame_chat_vision_interval_ms = 500\n')
		local read = { settings = function(value) return { value.id, value.base } end, game_keys = function(value) return { value.choice } end,
			game_chat = function(value) return { value.resync_key } end, game_chat_vision = function(value) return { value.interval_ms } end }
		for name, expected in pairs({ settings = { "ergopti", true }, game_keys = { "letters" }, game_chat = { "KeyT" },
			game_chat_vision = { 500 } }) do
			helpers.assert_eq(read[name](Preferences[name]()), expected, name)
			stage.read = nil
			local given = read[name](Preferences[name]({ layout = { emulated_layout = "bepo", ergopti_base = false,
				game_keys = "physical", game_chat_resync_key = "KeyY", game_chat_vision_interval_ms = 1000 } }))
			helpers.assert_nil(stage.read, name .. ": the file is not read again")
			helpers.assert_eq(given, ({ settings = { "bepo", false }, game_keys = { "physical" }, game_chat = { "KeyY" },
				game_chat_vision = { 1000 } })[name], name)
		end
		helpers.assert_eq({ Preferences.switch("layout.ergopti_base"), Preferences.switch("layout.ergopti_alt_gr") },
			{ true, Preferences.settings().alt_gr })
	end)

	helpers.it("names each stale value", function()
		for _, case in ipairs(STALE_EMULATION) do
			local Preferences, stage = Stage.load(EMULATION, "")
			Preferences[case[1]]({ layout = { [case[2]] = case[3] } })
			helpers.assert_eq(#stage.outdated, 1, case[1])
			helpers.assert_eq({ stage.outdated[1][1], type(stage.outdated[1][2]), stage.outdated[1][3] },
				{ "layout." .. case[2], "string", true }, case[1])
		end
	end)
end

local function emulation_writes()
	local SOURCE = '[layout]\nergopti_variant = "ergopti"\nemulated_layout_recents = ["bepo"]\n[layout.game_keys_apps]\nunciv = "letters"\n'
	local REF = { image = "unciv.png", x = 0, y = 0, width = 0.5, height = 0.5 }

	helpers.it("writes the leaves of each choice in one batch", function()
		for name, case in pairs({
			layout = { function(Preferences) return Preferences.choose("ergol") end,
				{ ["layout.emulated_layout"] = "ergol", ["layout.emulated_layout_recents"] = { "ergol", "ergopti", "bepo" } } },
			keys = { function(Preferences) return Preferences.set_game_keys(nil, "letters") end, { ["layout.game_keys"] = "letters" } },
			app_keys = { function(Preferences) return Preferences.set_game_keys("Doom", "physical") end,
				{ ["layout.game_keys_apps"] = { unciv = "letters", doom = "physical" } } },
			chat = { function(Preferences) return Preferences.set_game_chat_keys("Doom", { "KeyT" }) end,
				{ ["layout.game_chat_keys"] = { doom = { "KeyT" } } } },
			vision = { function(Preferences) return Preferences.set_game_chat_vision("Unciv", REF) end,
				{ ["layout.game_chat_vision"] = { unciv = REF } } },
		}) do
			local Preferences, stage = Stage.load(EMULATION, SOURCE)
			helpers.assert_eq(case[1](Preferences), true, name)
			helpers.assert_eq(#stage.writes, 1, name)
			helpers.assert_eq(stage.writes[1].changes, case[2], name)
			stage.answer = { false, "the file changed" }
			helpers.assert_eq(case[1](Preferences), false, name)
		end
	end)

	helpers.it("writes nothing for a refused choice", function()
		for name, call in pairs({
			switch = function(Preferences) return Preferences.set_switch("layout.unknown", true) end,
			layout = function(Preferences) return Preferences.choose("Not An Id") end,
			keys = function(Preferences) return Preferences.set_game_keys(nil, "both") end,
			chat = function(Preferences) return Preferences.set_game_chat_keys("Doom", { "Nowhere" }) end,
			vision = function(Preferences) return Preferences.set_game_chat_vision("Doom", { image = "../x.png" }) end,
		}) do
			local Preferences, stage = Stage.load(EMULATION, SOURCE)
			helpers.assert_eq(call(Preferences), false, name)
			helpers.assert_eq(#stage.writes, 0, name)
		end
	end)
end

helpers.describe("layout preferences: the promise they share", shared_promise)
helpers.describe("layout preferences: number row and pause rows", own_rows)
helpers.describe("layout preferences: emulation reads", emulation_reads)
helpers.describe("layout preferences: emulation writes", emulation_writes)
