--- tests/unit/settings/preferences/test_preferences_commit_mutation.lua

--- ==============================================================================
--- MODULE: Committing A Preferences Save
--- DESCRIPTION:
--- How a save ends: the outdated entries it keeps, each refusal with the state
--- it leaves, what a committed save answers and reports, and what the snapshot
--- it writes collects from the running owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH, EMPTY, decoded = Fixture.PATH, Fixture.EMPTY, Fixture.decoded

helpers.describe("values a load left out", function()
	local SOURCE = table.concat({
		"[gestures]", 'tap_3 = "gone"', "[gestures.modes]", 'swipe_2_left = "incremental"', 'swipe_9 = "x1"', 'swipe_9b = "x1"',
		"[llm]", 'agent_mode = "gone"', "[hotstrings]", "modules = {  }", "[shortcuts]", "keys = {  }", "",
	}, "\n")

	--- Loads the source while the action `gone` is retired.
	local function with_retired(body)
		Fixture.with(SOURCE, function(preferences, run)
			package.loaded["gestures.engine.actions"] = { is_assignable = function(action) return action ~= "gone" end }
			body(preferences, run, preferences.load(PATH))
		end)
	end

	helpers.it("survive a save of the default the state holds instead", function()
		with_retired(function(preferences, run, state)
			state.llm_agent_mode = "off"
			helpers.assert_eq(preferences.save(PATH, state, {}, { gestures = { get_all_actions = function() return { tap_3 = "none" } end } }), true)
			local file = decoded(run)
			helpers.assert_eq(file.gestures, { tap_3 = "gone", modes = { swipe_9 = "x1", swipe_9b = "x1" } })
			helpers.assert_eq(file.llm, { agent_mode = "gone" })
		end)
	end)

	helpers.it("are replaced by a value the user sets, whose default is then saved as usual", function()
		with_retired(function(preferences, run, state)
			local chosen = "script_quit"
			local core = { gestures = { get_all_actions = function() return { tap_3 = chosen } end } }
			helpers.assert_eq(preferences.save(PATH, state, {}, core), true)
			helpers.assert_eq(decoded(run).gestures.tap_3, "script_quit")
			chosen = "none"
			helpers.assert_eq(preferences.save(PATH, state, {}, core), true)
			helpers.assert_eq(decoded(run).gestures.tap_3, nil)
		end)
	end)

	helpers.it("survive a reset of the table around them, which removes the rest", function()
		local source = table.concat({
			"[hotstrings.terminator_states]", "space = false", "tab = false", "gone = true",
			"[hotstrings.modules.rolls]", "hc = true", "wh = 3", "[hotstrings.modules.sfbs]", "a = true", "",
		}, "\n")
		Fixture.with(source, function(preferences, run)
			local state = preferences.load(PATH)
			state.terminator_states = {}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).hotstrings, { terminator_states = { gone = true }, modules = { rolls = { hc = true, wh = 3 } } })
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true, "a second save finds nothing left to remove")
		end)
	end)

	helpers.it("survive a reset that removes every shipped delimiter around them", function()
		local lines = { "[hotstrings.terminator_states]", "gone = true" }
		for _, definition in ipairs(require("layouts.engine.layers.terminators_catalogue")) do
			-- A row without a key only separates two families in the menu.
			if definition.key then lines[#lines + 1] = definition.key .. " = false" end
		end
		helpers.assert_eq(#lines > 12, true, "enough rows for a sort to compare one with itself")
		Fixture.with(table.concat(lines, "\n") .. "\n", function(preferences, run)
			local state = preferences.load(PATH)
			state.terminator_states = {}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).hotstrings.terminator_states, { gone = true })
		end)
	end)

	helpers.it("do not stop a reset when the table holds none", function()
		Fixture.with("[hotstrings.terminator_states]\nspace = false\n[hotstrings.terminator_consume]\ngone = true\n", function(preferences, run)
			local state = preferences.load(PATH)
			state.terminator_states = {}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(decoded(run).hotstrings.terminator_states, {})
			helpers.assert_eq(decoded(run).hotstrings.terminator_consume, { gone = true })
		end)
	end)
end)

helpers.describe("a save that is refused", function()
	helpers.it("needs a destination and a function to transform the snapshot", function()
		Fixture.with(nil, function(preferences, run)
			for _, path in ipairs({ "", 3 }) do helpers.assert_eq({ preferences.save(path, {}, {}, {}) }, { false }) end
			helpers.assert_eq(Fixture.texts(run, "error"),
				{ "Cannot save preferences without a destination path.", "Cannot save preferences without a destination path." })
			Fixture.blames_caller(function() preferences.save(PATH, {}, {}, {}, "text") end, "snapshot_view must be a function")
			Fixture.blames_caller(function() preferences.save(PATH, {}, {}, {}, function() return 3 end) end, "snapshot_view must return a table")
			helpers.assert_eq(run.writes, {})
		end)
	end)

	helpers.it("names a file this session must not write", function()
		local path = "/virtual/preferences_mutation/refused.toml"
		Fixture.with(nil, function(preferences, run)
			require("core.text.engine.toml_codec.writer").refuse_writes(path, "a newer schema")
			helpers.assert_eq({ preferences.save(path, { llm_enabled = true }, {}, {}) }, { false })
			helpers.assert_eq(Fixture.texts(run, "error"),
				{ "Preferences NOT saved: writes to '" .. path .. "' are refused for this session (a newer schema)." })
			helpers.assert_eq(#run.reads, 0)
			local categories = {}
			preferences.save(path, {}, {}, {}, nil, function(category) categories[#categories + 1] = category end)
			preferences.save("", {}, {}, {}, nil, function(category) categories[#categories + 1] = category end)
			helpers.assert_eq(categories, { "admission", "validation" })
		end)
	end)

	helpers.it("cannot classify an unreadable file", function()
		Fixture.with(EMPTY, function(preferences, run)
			run.unreadable = true
			helpers.assert_eq({ preferences.save(PATH, {}, {}, {}) }, { false })
			helpers.assert_eq(Fixture.texts(run, "error"), { "Cannot classify '" .. PATH .. "' before saving preferences." })
			local categories = {}
			local function on_error(category) categories[#categories + 1] = category end
			preferences.save(PATH, {}, {}, {}, nil, on_error)
			helpers.assert_eq(categories, { "read" })
			helpers.assert_eq(rawequal(run.reads[#run.reads].on_error, on_error), true)
		end)
	end)

	helpers.it("reports settings it cannot prepare", function()
		Fixture.with(EMPTY, function(preferences, run)
			preferences.load(PATH)
			helpers.assert_eq({ preferences.save(PATH, { llm_debounce = 1e306 }, {}, {}) }, { false })
			helpers.assert_eq(#run.lines, 1)
			helpers.assert_contains(run.lines[1].text, "Cannot prepare preferences — settings NOT saved: ")
			helpers.assert_contains(run.lines[1].text, "configuration duration overflows its canonical units.")
			local categories = {}
			preferences.save(PATH, { llm_debounce = "x" }, {}, {}, nil, function(category) categories[#categories + 1] = category end)
			helpers.assert_eq(categories, { "preparation" })
			helpers.assert_eq(run.disk[PATH], EMPTY)
		end)
	end)

	helpers.it("adopts an external edit, so that the next save starts from it", function()
		for _, edited in ipairs({ "[other]\nx = 1\n", false }) do
			Fixture.with(EMPTY, function(preferences, run)
				preferences.load(PATH)
				run.disk[PATH] = edited or nil
				helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}) }, { false })
				helpers.assert_eq(preferences.source_snapshot(PATH), { status = edited and "ok" or "absent", content = edited or nil })
				helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
				helpers.assert_eq(Fixture.texts(run, "warn"), { "Preferences changed externally; the stale save was refused. "
					.. "Review the external edit, then repeat the setting change to save it." })
				helpers.assert_eq(preferences.publication_receipt(PATH), { id = 0 })
				helpers.assert_eq(preferences.save(PATH, { llm_enabled = true }, {}, {}), true)
				helpers.assert_eq(decoded(run).other, edited and { x = 1 } or nil)
				helpers.assert_eq(decoded(run).llm, { enabled = true })
			end)
		end
	end)
end)

helpers.describe("a save whose write fails", function()
	helpers.it("never adopts an edit that is not TOML or cannot be read", function()
		for _, break_file in ipairs({ function(run) run.disk[PATH] = "[broken\n" end, function(run) run.unreadable = true end }) do
			Fixture.with(EMPTY, function(preferences, run)
				preferences.load(PATH)
				break_file(run)
				local categories = {}
				helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}, nil,
					function(category) categories[#categories + 1] = category end) }, { false })
				helpers.assert_eq(categories[#categories], "publication")
				helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = EMPTY })
			end)
		end
	end)

	helpers.it("remembers the file it read for a first save that failed", function()
		Fixture.with(EMPTY, function(preferences, run)
			run.refuse_write = "disk full"
			helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}) }, { false })
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = EMPTY })
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
		end)
	end)

	helpers.it("names the write that failed and keeps its source", function()
		Fixture.with(EMPTY, function(preferences, run)
			preferences.load(PATH)
			run.refuse_write = "disk full"
			helpers.assert_eq({ preferences.save(PATH, { llm_enabled = true }, {}, {}) }, { false })
			helpers.assert_eq(run.lines[#run.lines], { level = "error", scope = "preferences",
				text = "Cannot atomically replace '" .. PATH .. "' — settings NOT saved: disk full." })
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = EMPTY })
			helpers.assert_eq(preferences.publication_receipt(PATH), { id = 0 })
		end)
	end)
end)

--- Runs one save on a clock whose readings advance by the given milliseconds.
--- @param steps table Milliseconds before each reading.
--- @param body function Receives (run, readings).
--- @param failing number|nil The reading that answers no number.
local function timed_save(steps, body, failing)
	Fixture.with(EMPTY, function(preferences, run)
		preferences.load(PATH)
		local reading, now = 0, 5000000
		hs.timer.absoluteTime = function()
			reading = reading + 1
			now = now + (steps[reading] or 0) * 1000000
			return reading ~= failing and now or "stopped"
		end
		local real, heap = collectgarbage, { 2048, 5120 }
		_G.collectgarbage = function(option, ...)
			if option ~= "count" then return real(option, ...) end
			return table.remove(heap, 1) or 0
		end
		local ok, detail = pcall(preferences.save, PATH, { llm_enabled = true, update_channel = "dev" }, {}, {})
		_G.collectgarbage = real
		helpers.assert_eq({ ok, detail }, { true, true })
		body(run, reading)
	end, function()
		local commands = { { 3, 10.6 }, { 8, 35.9 } }
		package.loaded["diagnostics.adapters.metadata_command_stats"] = { snapshot = function()
			return table.unpack(table.remove(commands, 1))
		end }
	end)
end

helpers.describe("a save that commits", function()
	helpers.it("answers what it wrote beside what memory held, and counts its publications", function()
		Fixture.with(nil, function(preferences, run)
			local state = { llm_enabled = true, nested = { 1 } }
			local seen
			local committed, persisted, runtime = preferences.save(PATH, state, {}, {}, function(view)
				seen = view
				view.llm_enabled = false
				view.update_channel = "dev"
				view.nested[1] = 2
				return view
			end)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(rawequal(persisted, seen), true)
			helpers.assert_eq({ runtime.llm_enabled, runtime.update_channel, runtime.nested }, { true, nil, { 1 } })
			helpers.assert_eq(decoded(run).llm, nil)
			helpers.assert_eq(decoded(run).updater, { channel = "dev" })
			helpers.assert_eq(preferences.source_snapshot(PATH), { status = "ok", content = run.disk[PATH] })
			helpers.assert_eq(preferences.capture_disk_agreement_guard(PATH)(), true)
			helpers.assert_eq(preferences.publication_receipt(PATH), { id = 1, source = { status = "ok", content = run.disk[PATH] } })
			preferences.publication_receipt(PATH).source.content = "changed"
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			helpers.assert_eq(preferences.publication_receipt(PATH), { id = 2, source = { status = "ok", content = run.disk[PATH] } })
			helpers.assert_eq(preferences.publication_receipt("/elsewhere"), { id = 0 })
			helpers.assert_eq(#run.reads < 9, true)
			helpers.assert_eq(run.lines, {})
		end)
	end)

	helpers.it("names each phase of a slow save", function()
		timed_save({ 0, 10.9, 20, 30, 40, 50, 60, 70, 80, 90, 100, 5, 7 }, function(run, readings)
			helpers.assert_eq(readings, 13)
			helpers.assert_eq(run.lines, { { level = "warn", scope = "preferences",
				text = "Slow preferences save 562 ms (prepare=555 write=7 ms; operations=4; prepare: snapshot=10 decode=20 models=30 sparse=40 "
					.. "wrap=50 rows=60 gestures=70 llm=80 shortcuts=90 hotstrings=100 ms; proposed=7; metadata_commands=5 in 25 ms; "
					.. "lua_heap=2->5 MB)." } })
		end)
	end)

	helpers.it("reports from a quarter of a second, not before", function()
		timed_save({ 0, 249 }, function(run) helpers.assert_eq(run.lines, {}) end)
		timed_save({ 0, 250 }, function(run) helpers.assert_eq(#run.lines, 1) end)
	end)

	helpers.it("reports nothing when the clock fails at the start, before the write or after it", function()
		for _, failing in ipairs({ 1, 12, 13 }) do
			timed_save({ 0, 400 }, function(run, readings) helpers.assert_eq({ readings, run.lines }, { 13, {} }) end, failing)
		end
	end)

	helpers.it("counts nothing for the phases a failing clock did not measure", function()
		timed_save({ 0, 400 }, function(run) helpers.assert_contains(run.lines[1].text, "snapshot=400 decode=0 models=0 sparse=0 ") end, 3)
	end)

	helpers.it("saves without a usable clock", function()
		for _, clock in ipairs({ "text", {}, { absoluteTime = function() error("no clock") end }, { absoluteTime = function() return "now" end } }) do
			Fixture.with(EMPTY, function(preferences, run)
				hs.timer = clock
				helpers.assert_eq(preferences.save(PATH, { llm_enabled = true }, {}, {}), true)
				helpers.assert_eq(run.lines, {})
			end)
		end
	end)
end)

helpers.describe("the snapshot of the running settings", function()
	helpers.it("collects the hotstring, gesture and shortcut owners", function()
		Fixture.with(nil, function(preferences)
			local modes = { swipe_2_left = "x1" }
			local core = {
				keymap = {
					is_repeat_feature_enabled = function() return false end,
					get_sections = function(name)
						if name == "rolls" then return { { name = "hc" }, { name = "-" }, { name = "wh" }, { name = "ph", is_module_placeholder = true } } end
						return nil
					end,
					is_section_enabled = function(group, section) return group == "rolls" and section == "wh" end,
				},
				gestures = {
					get_all_actions = function() return { tap_3 = "a" } end, get_all_modes = function() return modes end,
					get_all_sensitivities = function() return { swipe_2_left = 4 } end,
					get_all_action_parameters = function() return { tap_3__a = "p" } end,
				},
				shortcuts_mod = { list_shortcuts = function()
					return { { id = "at_hash", enabled = true }, { id = "layer_scroll", enabled = false }, "text", { id = 3, enabled = true } }
				end },
			}
			local state = { repeat_key_enabled = true, kept = { 1 }, section_states = "replaced", shortcut_keys = "replaced" }
			local snapshot = preferences.snapshot(state, { "/h/rolls.toml", "/h/none.toml" }, core)
			helpers.assert_eq(snapshot, {
				repeat_key_enabled = false, kept = { 1 }, section_states = { rolls = { hc = false, wh = true } },
				gesture_actions = { tap_3 = "a" }, gesture_modes = { swipe_2_left = "x1" }, gesture_sensitivities = { swipe_2_left = 4 },
				gesture_action_parameters = { tap_3__a = "p" }, shortcut_keys = {},
			})
			modes.swipe_2_left, state.kept[1] = "changed", 2
			helpers.assert_eq({ snapshot.gesture_modes, snapshot.kept }, { { swipe_2_left = "x1" }, { 1 } })
			helpers.assert_eq(state.section_states, "replaced", "the state is not written to")
		end)
	end)

	helpers.it("records the shortcuts the manifest declares", function()
		Fixture.with(nil, function(preferences)
			local declared
			for _, entry in ipairs(require("menu.engine.manifest_reader").declared_section_entries("shortcuts.keys")) do
				declared = declared or entry.id
			end
			helpers.assert_type(declared, "string")
			local function shortcuts(list) return preferences.snapshot({}, {}, { shortcuts_mod = { list_shortcuts = list } }).shortcut_keys end
			helpers.assert_eq(shortcuts(function() return { { id = "not_declared", enabled = true }, { id = declared, enabled = false } } end),
				{ [declared] = false })
			helpers.assert_eq(shortcuts(function() error("not ready") end), {})
			helpers.assert_eq(shortcuts(function() error({ { id = declared, enabled = true } }) end), {}, "an error is no list")
			helpers.assert_eq(shortcuts(function() return "none" end), {})
			helpers.assert_eq(shortcuts(function() end), {})
		end)
	end)

	helpers.it("needs no owner at all", function()
		Fixture.with(nil, function(preferences)
			local empty = { section_states = {}, gesture_actions = {}, gesture_modes = {}, gesture_sensitivities = {},
				gesture_action_parameters = {}, shortcut_keys = {} }
			helpers.assert_eq(preferences.snapshot(nil, nil, nil), empty)
			helpers.assert_eq(preferences.snapshot("text", "text", "text"), empty)
			helpers.assert_eq(preferences.snapshot({}, { "rolls.toml" }, { keymap = {}, gestures = {}, shortcuts_mod = {} }), empty)
			helpers.assert_eq(preferences.snapshot({}, { "rolls.toml" }, { keymap = { get_sections = function() return { { name = "a" } } end } }).section_states,
				{ rolls = { a = false } })
		end)
	end)
end)
