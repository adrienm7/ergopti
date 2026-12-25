--- tests/unit/settings/preferences/test_preferences_publication_mutation.lua

--- ==============================================================================
--- MODULE: Preferences Publications Shared With Other Owners
--- DESCRIPTION:
--- A menu scope publishes its own batch through the preferences owner, may take
--- over the native proof of what reached the disk, and asks which personal
--- hotstring choices it may write. A save holding script shortcut parameters
--- commits only while the script slots it judged are still the current ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")

local PATH = Fixture.PATH
local OFF, ON = "[llm]\nenabled = false\n", "[llm]\nenabled = true\n"
local ROW = { { section = "llm", key = "enabled", value = true } }

--- A classified source holding bytes.
local function source(content) return { status = "ok", content = content } end

helpers.describe("a batch published for another owner", function()
	helpers.it("advances the save baseline without counting as a save", function()
		Fixture.with(OFF, function(preferences, run)
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF)), true, "a file never loaded has no baseline to match")
			helpers.assert_eq(run.disk[PATH], ON)
			helpers.assert_eq(preferences.source_snapshot(PATH), source(ON))
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			helpers.assert_eq(preferences.publication_receipt(PATH), { id = 0 })
			helpers.assert_eq(run.lines, {})
		end)
	end)

	helpers.it("is refused from another source than the loaded one", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(ON)), false)
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, { status = "absent" }), false)
			helpers.assert_eq(run.writes, {})
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF)), true)
		end)
	end)

	helpers.it("is refused when the disk moved past the loaded source, even from the disk's own bytes", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			run.disk[PATH] = "[other]\nx = 1\n"
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(run.disk[PATH])), false)
			helpers.assert_eq(run.writes, {})
		end)
	end)

	helpers.it("names the write that failed and frees the file", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			run.refuse_write = "disk full"
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF)), false)
			helpers.assert_eq(run.lines[#run.lines], { level = "error", scope = "preferences",
				text = "Owned preferences were not published: disk full." })
			helpers.assert_eq(preferences.source_snapshot(PATH), source(OFF))
			helpers.assert_eq(preferences.publish_owned(PATH, { "broken" }, source(OFF)), false)
			helpers.assert_eq(run.lines[#run.lines].level, "error")
			run.refuse_write = nil
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF)), true)
		end)
	end)

	helpers.it("names a writer that raised, and tells a private caller the category alone", function()
		Fixture.with(OFF, function(preferences, run)
			local writer = package.loaded["core.text.engine.toml_codec.writer"]
			local real = writer.batch_write
			writer.batch_write = function() error("writer broke", 0) end
			local categories = {}
			local plain = { pcall(preferences.publish_owned, PATH, ROW, source(OFF)) }
			local private = { pcall(preferences.publish_owned, PATH, ROW, source(OFF), function(category) categories[#categories + 1] = category end) }
			local saved = { pcall(preferences.save, PATH, {}, {}, {}) }
			writer.batch_write = real
			helpers.assert_eq({ plain, private, saved }, { { true, false }, { true, false }, { true, false } })
			helpers.assert_eq(categories, { "publication" })
			helpers.assert_eq(Fixture.texts(run, "error"), { "Owned preferences were not published: writer broke.",
				"Cannot atomically replace '" .. PATH .. "' — settings NOT saved: writer broke." })
		end)
	end)
end)

--- Gives the file system a native receipt and a viewer bound to its own call.
local function with_receipt(run, view)
	run.categories, run.views = {}, {}
	run.on_error = function(category) run.categories[#run.categories + 1] = category end
	run.receipt = { matches_source = function() return run.native_matches ~= false and true or "maybe" end }
	run.file_system.publication_receipt_view = function(native, path, expected, candidate, on_error)
		run.views[#run.views + 1] = { native, path, expected, candidate, on_error }
		if run.withdrawn or native ~= run.receipt or path ~= PATH or on_error ~= run.on_error then return nil end
		return view or { published = true, source = source(run.disk[PATH]) }
	end
end

helpers.describe("the native proof handed to a private transaction", function()
	helpers.it("describes exactly this publication", function()
		Fixture.with(OFF, function(preferences, run)
			with_receipt(run)
			local handed, adopted
			helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF), run.on_error, function(proof)
				handed, adopted = proof, preferences.source_snapshot(PATH)
				return true
			end), true)
			helpers.assert_eq(rawequal(handed.native, run.receipt), true)
			helpers.assert_eq({ handed.path, handed.expected, handed.source, handed.published, handed.acknowledged },
				{ PATH, source(OFF), source(ON), true, true })
			helpers.assert_eq(adopted, source(ON), "the source is adopted before the hand-over")
			helpers.assert_eq({ run.views[1][3], run.views[1][4] }, { source(OFF), ON })
			helpers.assert_eq(run.categories, {})
		end)
	end)

	helpers.it("reports an observer that did not accept it", function()
		for _, observer in ipairs({ function() return "yes" end, function() error("refused") end }) do
			Fixture.with(OFF, function(preferences, run)
				with_receipt(run)
				helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF), run.on_error, observer), true)
				helpers.assert_eq(run.categories, { "publication_receipt" })
			end)
		end
	end)

	helpers.it("is kept to itself without an observer, a viewer or a complete view", function()
		local calls = 0
		local function observer() calls = calls + 1; return true end
		for _, case in ipairs({
			{ observer = nil }, { observer = "text" }, { observer = observer, viewer = "absent" }, { observer = observer, withdrawn = true },
			{ observer = observer, view = { published = true, source = "text" } }, { observer = observer, view = "text" },
		}) do
			Fixture.with(OFF, function(preferences, run)
				with_receipt(run, case.view)
				run.withdrawn = case.withdrawn
				if case.viewer then run.file_system.publication_receipt_view = nil end
				helpers.assert_eq(preferences.publish_owned(PATH, ROW, source(OFF), run.on_error, case.observer), true)
				helpers.assert_eq({ calls, run.categories }, { 0, {} })
			end)
		end
	end)

	helpers.it("lets the observer adopt a file that reached the disk although the write was refused", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			with_receipt(run, { published = false, source = source(ON) })
			run.refuse_write, run.native_matches = "cleanup owed", false
			local proof
			local function observe(handed) proof = handed; return true end
			helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}, nil, run.on_error, observe) }, { false })
			helpers.assert_eq({ proof.acknowledged, proof.published }, { false, false })
			helpers.assert_eq(run.categories[#run.categories], "publication")
			helpers.assert_eq(preferences.source_snapshot(PATH), source(OFF), "the native owner did not confirm it")
			helpers.assert_eq(proof.adopt(), false)
			run.native_matches = nil
			run.withdrawn = true
			helpers.assert_eq(proof.adopt(), false, "a withdrawn proof adopts nothing")
			run.withdrawn = nil
			helpers.assert_eq(proof.adopt(), true)
			helpers.assert_eq(preferences.source_snapshot(PATH), source(ON))
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			helpers.assert_eq(proof.adopt(), true, "adopting twice changes nothing")
			helpers.assert_eq(preferences.replace_source(PATH, source(ON), source("x = 1\n")), true)
			helpers.assert_eq(proof.adopt(), false, "another source is acknowledged since")
			helpers.assert_eq(preferences.publication_receipt(PATH), { id = 0 })
		end)
	end)
end)

helpers.describe("the native proof after a save", function()
	helpers.it("leaves an external edit alone when the native owner already took the file over", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			with_receipt(run, { published = true, source = source(OFF) })
			run.refuse_write = "cleanup owed"
			run.on_write = function() run.disk[PATH] = "[other]\nx = 1\n" end
			helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}, nil, run.on_error, function() return true end) }, { false })
			helpers.assert_eq(run.categories[#run.categories], "publication")
			helpers.assert_eq(preferences.source_snapshot(PATH), source(OFF))
		end)
	end)

	helpers.it("leaves the ordinary recovery to a save whose proof does not hold", function()
		for _, view in ipairs({ false, { published = true, source = "text" } }) do
			Fixture.with(OFF, function(preferences, run)
				preferences.load(PATH)
				with_receipt(run, view)
				run.withdrawn = view == false
				run.refuse_write = "source changed"
				run.on_write = function() run.disk[PATH] = "[other]\nx = 1\n" end
				helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}, nil, run.on_error, function() return true end) }, { false })
				helpers.assert_eq(run.categories[#run.categories], "source_changed")
				helpers.assert_eq(preferences.source_snapshot(PATH), source("[other]\nx = 1\n"))
			end)
		end
	end)

	helpers.it("follows a save like any other publication", function()
		Fixture.with(OFF, function(preferences, run)
			with_receipt(run)
			local proof
			helpers.assert_eq(preferences.save(PATH, { llm_enabled = true }, {}, {}, nil, run.on_error, function(handed) proof = handed; return true end), true)
			helpers.assert_eq({ proof.acknowledged, proof.source }, { true, source(run.disk[PATH]) })
			helpers.assert_eq(preferences.publication_receipt(PATH).id, 1)
		end)
	end)
end)

helpers.describe("a save holding script shortcut parameters", function()
	local NAMESPACE = "keyboard.engine.layers.script_chord_catalogue"
	local PARAMETERS = { gestures = { get_all_action_parameters = function() return { script__reload__open_url = "https://a.example" } end } }

	--- Saves while the script slots change just before the write.
	--- @param setup function Receives (publish), called before the save.
	--- @param change function|nil Runs between the capture and the write.
	--- @return boolean committed, table run
	local function saved(setup, change, core, content)
		local committed, record
		Fixture.with(content, function(preferences, run)
			setup(function(catalogue)
				local slot = { value = catalogue }
				local owner = { published_binding_catalogue = function() return slot.value end }
				package.loaded[NAMESPACE] = owner
				require("settings.engine.publication.binding_publication").register("script", NAMESPACE, owner, owner.published_binding_catalogue)
				return slot, owner
			end)
			run.before_admission = change
			committed, record = preferences.save(PATH, {}, {}, core or PARAMETERS), run
		end)
		return committed, record
	end

	--- A complete catalogue of slots.
	local function slots(...)
		local set = {}
		for _, id in ipairs({ ... }) do set[id] = true end
		return { prefix = "script__", slots = set }
	end

	helpers.it("commits while the slots stay the ones it judged", function()
		local slot
		local committed, run = saved(function(publish) slot = publish(slots("reload", "quit")) end, function() slot.value = slots("quit", "reload") end)
		helpers.assert_eq({ committed, run.admissions }, { true, 1 })
		committed, run = saved(function() end)
		helpers.assert_eq({ committed, run.admissions }, { true, 1 }, "no published slots, before and after")
	end)

	helpers.it("refuses when a slot appears, disappears or can no longer be judged", function()
		for _, later in ipairs({ slots("reload", "quit", "new"), slots("reload"), false, slots() }) do
			local slot
			local committed, run = saved(function(publish) slot = publish(slots("reload", "quit")) end, function() slot.value = later or nil end)
			helpers.assert_eq({ committed, run.admissions, #run.writes }, { false, 1, 0 })
		end
		local slot
		helpers.assert_eq(saved(function(publish) slot = publish(nil) end, function() slot.value = slots("reload") end), false,
			"slots published in between were never judged")
	end)

	helpers.it("refuses when the slots' owner or its accessor was replaced", function()
		helpers.assert_eq(saved(function(publish) publish(slots("reload")) end, function() package.loaded[NAMESPACE] = nil end), false)
		helpers.assert_eq(saved(function() end, function() package.loaded[NAMESPACE] = {} end), false)
		local owner
		helpers.assert_eq(saved(function(publish) owner = select(2, publish(slots("reload"))) end,
			function() owner.published_binding_catalogue = function() return slots("reload") end end), false)
		local stranger = { published_binding_catalogue = function() end }
		helpers.assert_eq(saved(function() package.loaded[NAMESPACE] = stranger end,
			function() stranger.published_binding_catalogue = nil end), false)
	end)

	helpers.it("refuses to judge a malformed catalogue at all", function()
		Fixture.raises(function() saved(function(publish) publish({ prefix = "other__", slots = { reload = true } }) end) end,
			"invalid published script catalogue")
	end)

	helpers.it("asks for the slots only when a script parameter is stored or saved", function()
		local function admissions(parameters, content)
			local committed, run = saved(function() end, nil, { gestures = { get_all_action_parameters = function() return parameters end } }, content)
			helpers.assert_eq({ committed, Fixture.texts(run, "error") }, { true, {} })
			return run.admissions
		end
		helpers.assert_eq(admissions({ tap_3__open_url = "x", script_x = "y" }), nil)
		helpers.assert_eq(admissions({ script__a = "x" }), 1)
		helpers.assert_eq(admissions({}, '[gestures.action_parameters]\nscript__reload__open_url = "x"\n'), 1)
		helpers.assert_eq(admissions({}, '[gestures.action_parameters]\ntap_3__open_url = "x"\n'), nil)
		helpers.assert_eq(admissions({}, "[gestures]\naction_parameters = 3\n"), nil)
		helpers.assert_eq(admissions("none"), nil)
	end)
end)

helpers.describe("personal hotstring choices a scope may write", function()
	local ID = PersonalFiles.describe({ "mine.toml" }).id
	local OWNER, PATHS = "hotstrings.engine.catalogue.personal_hotstrings", "settings.engine.paths"

	--- Asks for the changes over a file and an adoption record.
	local function available(changes, options)
		options = options or {}
		local answer
		Fixture.with(options.content or "", function(preferences, run)
			package.loaded[PATHS] = { get = function(name)
				if options.path ~= nil then return options.path end
				return name == "ConfigTomlPath" and PATH or nil
			end }
			package.loaded[OWNER] = { adoption = function(name) return name == ID and options.record or nil end,
				adoption_current = function(record) return record == options.record and options.current end }
			if options.before then options.before(preferences, run) end
			answer = preferences.personal_choices_available(changes)
		end)
		return answer
	end
	local ADMITTED = { record = { admitted = true }, current = true }

	helpers.it("are the group and section switches of an admitted, unchanged file", function()
		helpers.assert_eq(available({ { group = ID, enabled = true }, { group = ID, section = "a.b", enabled = false }, { group = "rolls" } }, ADMITTED), true)
		helpers.assert_eq(available({ { group = "rolls", enabled = "not judged here" } }), true, "a bundled category has another owner")
		helpers.assert_eq(available({}), true)
	end)

	helpers.it("are refused for a malformed change", function()
		for _, change in ipairs({ { group = ID }, { group = ID, enabled = "yes" }, { group = ID, enabled = true, section = "" },
			{ group = ID, enabled = true, section = 4 } }) do
			helpers.assert_eq(available({ change }, ADMITTED), false)
		end
		helpers.assert_eq(available("text", ADMITTED), false)
		helpers.assert_eq(available({}, { path = false }), false)
	end)

	helpers.it("are refused for a file that is unknown, refused or changed since", function()
		local change = { { group = ID, enabled = true } }
		helpers.assert_eq(available(change, { current = true }), false)
		helpers.assert_eq(available(change, { record = { admitted = false }, current = true }), false)
		helpers.assert_eq(available(change, { record = { admitted = "yes" }, current = true }), false)
		helpers.assert_eq(available(change, { record = { admitted = true }, current = false }), false)
	end)

	helpers.it("are refused while config.toml is unreadable or not the loaded one", function()
		helpers.assert_eq(available({}, { before = function(_, run) run.unreadable = true end }), false)
		helpers.assert_eq(available({}, { content = OFF, before = function(preferences, run) preferences.load(PATH); run.disk[PATH] = ON end }), false)
		helpers.assert_eq(available({}, { content = OFF, before = function(preferences) preferences.load(PATH) end }), true)
		helpers.assert_eq(available({ { group = ID, enabled = true } }, { record = ADMITTED.record, current = true,
			before = function(_, run) run.disk[PATH] = nil end }), true, "an absent file holds no other spelling")
	end)

	helpers.it("are refused when the same choice is spelled in another case", function()
		helpers.assert_eq(available({ { group = ID, enabled = true } },
			{ content = '[hotstrings.Groups]\n"' .. ID .. '" = true\n', record = ADMITTED.record, current = true }), false)
		helpers.assert_eq(available({ { group = ID, enabled = true } },
			{ content = '[hotstrings.groups]\n"' .. ID:upper() .. '" = true\n', record = ADMITTED.record, current = true }), false)
		local section = '[hotstrings.modules."' .. ID .. '"]\nNames = true\n'
		helpers.assert_eq(available({ { group = ID, section = "names", enabled = true } },
			{ content = section, record = ADMITTED.record, current = true }), false)
		helpers.assert_eq(available({ { group = ID, section = "Names", enabled = true } },
			{ content = section, record = ADMITTED.record, current = true }), true)
	end)
end)

helpers.describe("hotstring preferences over the loaded inventory", function()
	local ID = PersonalFiles.describe({ "mine.toml" }).id
	local OWNER = "hotstrings.engine.catalogue.personal_hotstrings"

	--- Projects saved values over an inventory of groups and their sections.
	local function project(saved, inventory, record)
		local groups, result = {}, nil
		for name in pairs(inventory) do groups[name] = true end
		Fixture.with(nil, function(preferences)
			package.loaded[OWNER] = { adoption = function(name) return name == ID and record or nil end }
			result = preferences.project_hotstring_preferences(saved, groups, function(name) return inventory[name] or nil end)
		end)
		return result
	end

	helpers.it("fills what is not saved with the default and leaves out what is not loaded", function()
		helpers.assert_eq(project({ hotstrings = { rolls = true, gone = true }, section_states = { rolls = { hc = true, gone = true }, gone = {} } }, {
			rolls = { { name = "hc" }, { name = "wh" }, { name = "-" }, { name = "ph", is_module_placeholder = true } }, sfbs = false,
		}), { hotstrings = { rolls = true, sfbs = false }, section_states = { rolls = { hc = true, wh = false }, sfbs = {} } })
		helpers.assert_eq(project({}, { rolls = { { name = "hc" } } }), { hotstrings = { rolls = false }, section_states = { rolls = { hc = false } } })
		helpers.assert_eq(project({ hotstrings = { rolls = false }, section_states = { rolls = { hc = false } } }, { rolls = { { name = "hc" } } }),
			{ hotstrings = { rolls = false }, section_states = { rolls = { hc = false } } })
	end)

	helpers.it("runs a personal file only while its source is admitted", function()
		local inventory = { [ID] = { { name = "a.b" }, { name = "c" } } }
		local saved = { hotstrings = { [ID] = true }, section_states = { [ID] = { ["a.b"] = true, c = false } } }
		local admitted = { admitted = true, owner = ID }
		helpers.assert_eq(project(saved, inventory, admitted), { hotstrings = { [ID] = true }, section_states = { [ID] = { ["a.b"] = true, c = false } } })
		local off = { hotstrings = { [ID] = false }, section_states = { [ID] = { ["a.b"] = false, c = false } } }
		helpers.assert_eq(project(saved, inventory, nil), off)
		helpers.assert_eq(project(saved, inventory, { admitted = false, owner = ID }), off)
		helpers.assert_eq(project({}, inventory, admitted), { hotstrings = { [ID] = true }, section_states = { [ID] = { ["a.b"] = true, c = true } } },
			"a new personal file and its sections run by default")
		helpers.assert_eq(project({ hotstrings = { old = true }, section_states = { old = { c = false } } }, inventory,
			{ admitted = true, owner = ID, legacy_name = "old" }),
			{ hotstrings = { [ID] = true }, section_states = { [ID] = { ["a.b"] = true, c = false } } }, "older choices of the same file follow it")
	end)

	helpers.it("names what is malformed", function()
		local rolls = { rolls = { { name = "hc" } } }
		Fixture.with(nil, function(preferences)
			local message = "hotstring projection needs canonical preferences and a registered inventory"
			local function none() end
			Fixture.raises(function() preferences.project_hotstring_preferences("x", {}, none) end, message)
			Fixture.raises(function() preferences.project_hotstring_preferences({}, "x", none) end, message)
			Fixture.raises(function() preferences.project_hotstring_preferences({}, {}, "x") end, message)
			for _, name in ipairs({ "", 4 }) do
				Fixture.raises(function() preferences.project_hotstring_preferences({}, { [name] = true }, none) end,
					"hotstring group identity is invalid")
			end
		end)
		for message, case in pairs({
			["hotstring groups must be a table"] = { { hotstrings = 3 }, rolls },
			["hotstring sections must be a table"] = { { section_states = 3 }, rolls },
			["hotstring group preference must be boolean"] = { { hotstrings = { rolls = "on" } }, rolls },
			["hotstring section preferences must be a table"] = { { section_states = { rolls = true } }, rolls },
			["hotstring section inventory is malformed"] = { {}, { rolls = "text" } },
			["hotstring section descriptor is invalid"] = { {}, { rolls = { "text" } } },
			["hotstring section preference must be boolean"] = { { section_states = { rolls = { hc = 1 } } }, rolls },
		}) do
			Fixture.raises(function() project(case[1], case[2]) end, message)
		end
		Fixture.raises(function() project({}, { rolls = { { title = "nameless" } } }) end, "hotstring section descriptor is invalid")
	end)
end)
