--- tests/unit/settings/preferences/test_preferences_sources_mutation.lua

--- ==============================================================================
--- MODULE: Preferences Source Ownership
--- DESCRIPTION:
--- What the preferences owner knows about the bytes of config.toml: how a load
--- classifies them, what a read-only view answers, what the text-encryption
--- gate reads from them and which paths the state takes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH
local OTHER = "/virtual/preferences_mutation/other.toml"
local OFF, ON = "[metrics]\nencrypt = false\n", "[metrics]\nencrypt = true\n"

helpers.describe("loading a configuration file", function()
	helpers.it("classifies an absent file as the defaults", function()
		Fixture.with(nil, function(preferences, run)
			helpers.assert_eq({ preferences.load(PATH) }, { {}, "absent" })
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "absent" })
			helpers.assert_eq(preferences.roi_encryption_requested(), false)
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			helpers.assert_eq(run.lines, {})
			helpers.assert_eq(#run.reads, 1)
		end)
	end)

	helpers.it("keeps the exact bytes of a file it decoded", function()
		Fixture.with(OFF, function(preferences)
			helpers.assert_eq({ preferences.load(PATH) }, { { keystats_encrypt = false }, "ok" })
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = OFF })
			helpers.assert_eq(preferences.source_snapshot(OTHER), nil)
		end)
	end)

	helpers.it("forgets the acknowledged source of a file it can no longer read", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			run.unreadable = true
			helpers.assert_eq({ preferences.load(PATH) }, { {}, "corrupt" })
			helpers.assert_eq(preferences.source_snapshot(PATH), nil)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
			helpers.assert_eq(run.lines, { { level = "error", scope = "preferences",
				text = "config.toml could not be read; treating it as corrupt (failure content withheld)." } })
		end)
	end)

	helpers.it("reports a file that is not TOML and never adopts it", function()
		Fixture.with("[metrics\n", function(preferences, run)
			helpers.assert_eq({ preferences.load(PATH) }, { {}, "corrupt" })
			helpers.assert_eq(preferences.source_snapshot(PATH), nil)
			helpers.assert_eq(#run.lines, 1)
			helpers.assert_eq(run.lines[1].level, "error")
			helpers.assert_contains(run.lines[1].text, "config.toml exists but could not be decoded")
		end)
	end)

	helpers.it("withdraws the previous source when the next load fails, whatever the failure", function()
		for source, prepare in pairs({
			["[metrics\n"] = function() end,
			['[gestures]\ntap_3 = "x"\n'] = function()
				package.loaded["gestures.engine.actions"] = { is_assignable = function() error("broken catalogue") end }
			end,
		}) do
			Fixture.with(OFF, function(preferences, run)
				preferences.load(PATH)
				run.disk[PATH] = source
				prepare()
				helpers.assert_eq({ preferences.load(PATH) }, { {}, "corrupt" })
				helpers.assert_eq(preferences.source_snapshot(PATH), nil)
				helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), false)
			end)
		end
	end)

	helpers.it("reports a file whose reading raised", function()
		Fixture.with('[gestures]\ntap_3 = "x"\n', function(preferences, run)
			package.loaded["gestures.engine.actions"] = { is_assignable = function() error("broken catalogue") end }
			helpers.assert_eq({ preferences.load(PATH) }, { {}, "corrupt" })
			helpers.assert_eq(preferences.source_snapshot(PATH), nil)
			helpers.assert_eq(Fixture.texts(run, "error"),
				{ "config.toml contains an invalid owned setting; keeping its source untouched." })
			helpers.assert_eq({ preferences.current_view(PATH) }, { nil, nil, "raised" })
		end)
	end)
end)

helpers.describe("loading without the schema owner", function()
	for _, owner in ipairs({ "core.text.engine.toml_codec.writer", "settings.engine.migration.migrate" }) do
		helpers.it("reads nothing once " .. owner .. " was replaced", function()
			Fixture.with(OFF, function(preferences, run)
				preferences.load(PATH)
				local real, reads = package.loaded[owner], #run.reads
				package.loaded[owner] = {}
				local loaded = { pcall(preferences.load, PATH) }
				local view = { pcall(preferences.current_view, PATH) }
				package.loaded[owner] = real
				helpers.assert_eq(loaded, { true, {}, "corrupt" })
				helpers.assert_eq(view, { true, nil, nil, "schema_owner_unavailable" })
				helpers.assert_eq(#run.reads, reads)
				helpers.assert_eq(preferences.source_snapshot(PATH), nil)
				helpers.assert_eq(Fixture.texts(run, "error"),
					{ "config.toml schema reader owner is unavailable; keeping its source untouched." })
			end)
		end)
	end

	helpers.it("reads nothing once the schema owner's factory was replaced", function()
		Fixture.with(OFF, function(preferences, run)
			local owner = package.loaded["settings.engine.migration.migrate"]
			local factory = rawget(owner, "writer_admission_factory")
			rawset(owner, "writer_admission_factory", function() end)
			local loaded = { pcall(preferences.load, PATH) }
			rawset(owner, "writer_admission_factory", factory)
			helpers.assert_eq(loaded, { true, {}, "corrupt" })
			helpers.assert_eq(#run.reads, 0)
		end)
	end)
end)

helpers.describe("the read-only view of the configuration", function()
	helpers.it("refuses a path that is not one", function()
		Fixture.with(OFF, function(preferences)
			helpers.assert_eq({ preferences.current_view("") }, { nil, nil, "invalid_path" })
			helpers.assert_eq({ preferences.current_view(nil) }, { nil, nil, "invalid_path" })
			helpers.assert_eq({ preferences.current_view(4) }, { nil, nil, "invalid_path" })
		end)
	end)

	helpers.it("answers the values with their exact source and adopts nothing", function()
		Fixture.with(ON, function(preferences, run)
			helpers.assert_eq({ preferences.current_view(PATH) }, { { keystats_encrypt = true }, { status = "ok", content = ON } })
			helpers.assert_eq(preferences.source_snapshot(PATH), nil)
			run.disk[PATH] = nil
			helpers.assert_eq({ preferences.current_view(PATH) }, { {}, { status = "absent" } })
			run.unreadable = true
			helpers.assert_eq({ preferences.current_view(PATH) }, { nil, nil, "unreadable" })
			run.unreadable, run.disk[PATH] = nil, "[broken\n"
			helpers.assert_eq({ preferences.current_view(PATH) }, { nil, nil, "undecodable" })
		end)
	end)

	helpers.it("names the first outdated key, or leaves the outdated keys out when asked", function()
		local source = "[llm]\nenabled = true\nagent_mode = \"gone\"\n[hotstrings]\nenabled = 3\n"
		Fixture.with(source, function(preferences)
			helpers.assert_eq({ preferences.current_view(PATH) }, { nil, nil, "outdated_keys", "hotstrings.enabled" })
			helpers.assert_eq({ preferences.current_view(PATH, "yes") }, { nil, nil, "outdated_keys", "hotstrings.enabled" })
			helpers.assert_eq({ preferences.current_view(PATH, true) }, { { llm_enabled = true }, { status = "ok", content = source } })
		end)
	end)
end)

--- Installs a cipher counting how often it is asked to close plain text.
local function with_cipher(run, answer)
	run.closed = 0
	package.loaded["metrics.engine.privacy.text_cipher"] = {
		prepare_roi_encryption = function()
			run.closed = run.closed + 1
			if answer == "raise" then error("cipher failure") end
			return answer
		end,
	}
end

helpers.describe("the text-encryption gate", function()
	helpers.it("reads only a strict boolean, and an absent one as off", function()
		for source, expected in pairs({
			[ON] = { true }, [OFF] = { false }, ["[metrics]\nenabled = true\n"] = { false }, ["[llm]\nenabled = true\n"] = { false },
			['[metrics]\nencrypt = "yes"\n'] = {}, ["metrics = 3\n"] = {}, ["metrics = [1]\n"] = {}, ["metrics = []\n"] = {},
		}) do
			Fixture.with(source, function(preferences)
				helpers.assert_eq(preferences.roi_encryption_requested(), nil, "nothing is known before a load")
				preferences.load(PATH)
				helpers.assert_eq({ preferences.roi_encryption_requested() }, expected, source)
			end)
		end
	end)

	helpers.it("closes plain text for an unknown or requested encryption, never for a proved off", function()
		for source, closings in pairs({ [OFF] = 1, [ON] = 2, ["metrics = 3\n"] = 2 }) do
			Fixture.with(source, function(preferences, run)
				with_cipher(run, true)
				preferences.load(PATH)
				helpers.assert_eq(run.closed, closings, source)
				helpers.assert_eq(Fixture.texts(run, "error"), {})
			end)
		end
	end)

	helpers.it("reports a cipher that did not settle", function()
		for _, answer in ipairs({ false, "raise", "maybe" }) do
			Fixture.with(OFF, function(preferences, run)
				with_cipher(run, answer)
				preferences.load(PATH)
				helpers.assert_eq(Fixture.texts(run, "error"),
					{ "Canonical encryption policy closed textual ROI while prior journal work remains pending." })
			end)
		end
	end)

	helpers.it("works without a usable cipher", function()
		for _, cipher in ipairs({ "text", {} }) do
			Fixture.with(ON, function(preferences, run)
				package.loaded["metrics.engine.privacy.text_cipher"] = cipher
				preferences.load(PATH)
				helpers.assert_eq(preferences.roi_encryption_requested(), true)
				helpers.assert_eq(run.lines, {})
			end)
		end
	end)

	helpers.it("lets a read-only view turn the gate on or unknown, never off", function()
		Fixture.with(OFF, function(preferences, run)
			with_cipher(run, true)
			preferences.load(PATH)
			preferences.current_view(PATH)
			helpers.assert_eq({ preferences.roi_encryption_requested(), run.closed }, { false, 1 })
			run.disk[PATH] = ON
			preferences.current_view(PATH)
			helpers.assert_eq({ preferences.roi_encryption_requested(), run.closed }, { true, 2 })
			run.disk[PATH] = OFF
			preferences.current_view(PATH)
			helpers.assert_eq({ preferences.roi_encryption_requested(), run.closed }, { true, 2 })
			run.unreadable = true
			preferences.current_view(PATH)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
		end)
	end)
end)

helpers.describe("the text-encryption gate of another file", function()
	helpers.it("keeps the gate of the active file apart from every other file", function()
		Fixture.with(OFF, function(preferences, run)
			with_cipher(run, true)
			run.disk[OTHER] = ON
			preferences.load(PATH)
			preferences.current_view(OTHER)
			local other = { status = "ok", content = ON }
			helpers.assert_eq(preferences.publish_owned(OTHER, { { section = "llm", key = "enabled", value = true } }, other), true)
			helpers.assert_eq({ preferences.roi_encryption_requested(), run.closed }, { false, 1 })
		end)
	end)
end)

helpers.describe("walks over a decoded document", function()
	helpers.it("marks exactly the paths the state takes", function()
		Fixture.with(nil, function(preferences)
			local source = table.concat({
				"[llm]", "enabled = true", "future = 1", "[llm.profiles]", 'active = "gone"', "[llm.trigger]", "debounce_ms = 5",
				"[hotstrings.groups]", "rolls = true", "[hotstrings.modules.rolls]", "hc = true", "wh = 3",
				"[hotstrings.terminator_states]", "space = true", "[hotstrings.terminator_consume]", "tab = true",
				"[hotstrings.delays]", "star = 1", "[hotstrings.dynamic]", "enabled = true", "[hotstrings.dynamic.date]", "enabled = true", "later = 1",
				"[gestures]", "enabled = true", 'tap_3 = "a"', 'nothing = "a"', "[gestures.modes]", 'swipe_2_left = "x1"',
				"[gestures.action_parameters]", 'tap_3__a = "v"', "[llm.profiles.shortcuts]", "basic = {}",
				"[shortcuts.wrap_symbols.states]", "star = true", "[future]", "x = 1", "",
			}, "\n")
			local document, shapes = require("core.text.engine.toml_codec.leaf_rows").decode_source(source)
			local marks = {}
			preferences.mark_config_reads(document, function(...) marks[table.concat({ ... }, "/")] = true end, shapes)
			helpers.assert_eq(marks, {
				["llm/enabled"] = true, ["llm/trigger/debounce_ms"] = true, ["llm/profiles/shortcuts/basic"] = true,
				["hotstrings/groups/rolls"] = true, ["hotstrings/modules/rolls/hc"] = true,
				["hotstrings/terminator_states/space"] = true, ["hotstrings/terminator_consume/tab"] = true,
				["hotstrings/delays/star"] = true, ["hotstrings/dynamic/enabled"] = true, ["hotstrings/dynamic/date/enabled"] = true,
				["gestures/enabled"] = true, ["gestures/tap_3"] = true, ["gestures/modes/swipe_2_left"] = true,
				["gestures/action_parameters/tap_3__a"] = true, ["shortcuts/wrap_symbols/states/star"] = true,
			})
		end)
	end)

	helpers.it("refuses a call without its mark function or its document", function()
		Fixture.with(nil, function(preferences)
			Fixture.blames_caller(function() preferences.mark_config_reads({}, nil) end, "Preferences.mark_config_reads needs a mark function")
			Fixture.blames_caller(function() preferences.flatten_document("text") end, "Preferences.flatten_document needs a decoded document")
			helpers.assert_eq(preferences.flatten_document({ llm = { enabled = true } }), { llm_enabled = true })
			preferences.mark_config_reads("text", function() error("nothing to mark") end)
		end)
	end)
end)

return true
