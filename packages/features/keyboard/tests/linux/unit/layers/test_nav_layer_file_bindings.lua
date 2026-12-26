--- tests/unit/keyboard/layers/test_nav_layer_file_bindings.lua

--- ==============================================================================
--- MODULE: Navigation Layer Bindings From layers.toml
--- DESCRIPTION:
--- What each line of the user's layers.toml becomes in the Linux engine, what a
--- key the engine cannot drive answers, and how a broken, absent or outdated
--- file is told apart and reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sources = require("tests.unit.keyboard.layers.nav_sources")

local KEY_J, KEY_K, KEY_L, HOME, END, BTN_MIDDLE = 36, 37, 38, 102, 107, 274
local CTRL, ALT, SHIFT, META = 29, 56, 42, 125
local LOG = "keyboard.engine.layers.nav_layer"

local function chord(mods, key) return { mods = mods, keys = { key } } end

--- The message a refused call raises, asserting that it was refused.
local function refusal(run, ...)
	local arguments = { ... }
	local ok, message = pcall(function()
		local result = run(unpack(arguments))
		return result
	end)
	helpers.assert_eq(ok, false, "the call must be refused")
	return message
end

helpers.describe("navigation layer bindings", function()
	helpers.it("compiles every kind of binding to the codes the engine sends", function()
		Sources.with_folder(nil, function(source)
			source.bind({ 'KeyJ = "keystroke:primary+shift+Home,alt+meta+End"', 'KeyK = "up"', 'KeyL = "brighter"',
				'MouseMiddle = "none"', 'WheelUp = "repeat_count:3"' })
			local map = source.load()
			helpers.assert_eq(map, {
				[KEY_J] = { chords = { chord({ CTRL, SHIFT }, HOME), chord({ ALT, META }, END) } },
				[KEY_K] = { chords = { chord({}, HOME) }, counted = true },
				[KEY_L] = chord({}, 225),
				[BTN_MIDDLE] = { mods = {}, keys = {} },
				[require("platform.input.event").wheel_layer_code("vertical", 1)] = { repeat_count = 3 },
			})
			helpers.assert_eq(source.nav.written(map), { KeyJ = "keystroke:primary+shift+Home,alt+meta+End", KeyK = "up",
				KeyL = "brighter", MouseMiddle = "none", WheelUp = "repeat_count:3" }, "the keyboard map shows what the file says")
			helpers.assert_eq(source.nav.written({}), {}, "a layer no file wrote says nothing")
			helpers.assert_eq(#source.warnings + #source.errors, 0)
		end)
	end)
	helpers.it("forgets a layer and its proof once nothing uses them", function()
		Sources.with_folder(nil, function(source)
			source.bind({ 'KeyJ = "up"' })
			local dropped = setmetatable({}, { __mode = "k" })
			for _ = 1, 3 do
				local map, observation = source.load()
				dropped[map], dropped[observation] = true, true
			end
			collectgarbage("collect")
			collectgarbage("collect")
			local kept = 0
			for _ in pairs(dropped) do kept = kept + 1 end
			helpers.assert_true(kept <= 2, "each reload would otherwise keep its layer for good: " .. kept .. " of 6 kept")
		end)
	end)
	helpers.it("binds nothing when the user has no layer file", function()
		Sources.with_folder(nil, function(source)
			local map, observation = source.load()
			helpers.assert_eq(map, {})
			helpers.assert_eq(source.nav.written(map), {})
			helpers.assert_true(source.proof(map, observation).current(), "an absent file is a known state")
			source.write("")
			helpers.assert_eq(source.proof(map, observation).current(), false, "an empty file is no absent file")
			helpers.assert_eq(source.load(), {})
		end)
	end)
	helpers.it("refuses to compile a key the engine cannot intercept or send", function()
		Sources.with_folder(nil, function(source)
			local registry = { keys = { A = { kind = "key", evdev = 30 }, ControlLeft = { kind = "key" },
				Mouse = { kind = "mouse_button" }, Wheel = { kind = "wheel", axis = "diagonal", direction = 1 },
				Text = "key", Lamp = { kind = "lamp", evdev = 4 }, Word = { kind = "key", evdev = "30" } } }
			local none = { kind = "none" }
			local function sends(mods, key) return { kind = "keystroke", chords = { { mods = mods, key = key } } } end
			local cannot = "the native navigation engine cannot intercept or emit "
			for _, case in ipairs({
				{ "Absent", none, cannot .. "Absent" }, { "Text", none, cannot .. "Text" }, { "Lamp", none, cannot .. "Lamp" },
				{ "Word", none, cannot .. "Word" }, { "Mouse", none, cannot .. "Mouse" },
				{ "Wheel", none, "the native navigation engine has no wheel direction for Wheel" },
				{ "A", sends({}, "Mouse"), cannot .. "Mouse" }, { "A", sends({ "ctrl" }, "A"), cannot .. "ControlLeft" },
				{ "A", sends({ "hyper" }, "A"), "unsupported navigation modifier" },
				{ "A", { kind = "keystroke", chords = {} }, "a navigation keystroke needs at least one chord" },
			}) do
				local message = refusal(source.nav.compile, { [case[1]] = case[2] }, registry)
				helpers.assert_true(message:find("/nav_layer.lua:%d+: ") ~= nil, "the compiler is blamed: " .. message)
				helpers.assert_eq(message:match(":%d+: (.*)$"), case[3])
			end
			for label, resolved in pairs({ odd = { kind = "odd" }, call = { kind = "call", handler = "open_menu" },
				["brightness_up"] = { kind = "brightness_up", handler = "brightness_up" } }) do
				local message = refusal(source.nav.compile, { A = resolved }, registry)
				helpers.assert_true(message:find("test_nav_layer_file_bindings.lua:%d+: ") ~= nil, "the caller is blamed: " .. message)
				helpers.assert_eq(message:match(":%d+: (.*)$"), "unsupported native navigation resolution: " .. label)
			end
			helpers.assert_eq(source.nav.compile({ A = none }, registry), { [30] = { mods = {}, keys = {} } })
		end)
	end)
end)




helpers.describe("navigation layer file problems", function()
	helpers.it("refuses a file it cannot read as a whole and says why", function()
		Sources.with_folder(nil, function(source)
			local function check(label, detail)
				local message = refusal(source.load)
				helpers.assert_true(message:find("test_nav_layer_file_bindings.lua:%d+: ") ~= nil, "the caller is blamed: " .. message)
				helpers.assert_eq(message:match(":%d+: (.*)$"), "invalid navigation layer: " .. detail, label)
				helpers.assert_eq(source.load({ boot = true }), {}, label .. ": the first start binds no key")
				local reported = source.errors[#source.errors]
				helpers.assert_eq(reported[1], LOG)
				helpers.assert_eq(reported[2], "'" .. source.user_file .. "' could not be used as a whole: the navigation layer binds no key ("
					.. detail:match("^(%S+) ") .. ").", label)
			end
			source.write("[broken")
			check("no TOML", "toml_invalid|||| (line 1: a table header names bare keys only, like [layers.nav.all])")
			source.write('[layers.nav.all]\nKeyJ = "none"\n')
			check("no version", "schema_version_missing|||| ([_meta].schema_version is required)")
			source.write("[_meta]\nschema_version = 9\n")
			check("another version", "schema_version_unsupported|||| (schema_version 9 is not 1)")
			source.write("layers = 1\n[_meta]\nschema_version = 1\n")
			check("no layer table", 'invalid_value_type|||layers| ("layers" must be a table)')
			helpers.assert_eq(#source.errors, 4)
			helpers.assert_eq(#source.warnings, 0)
			source.bind({ 'KeyJ = "none"' })
			helpers.assert_eq(source.load({ boot = "yes" }), { [KEY_J] = { mods = {}, keys = {} } })
			source.write("[broken")
			refusal(function() return source.load({ boot = "yes" }) end)
		end)
	end)
	helpers.it("reports each entry this build does not run once, by its path, and loads the others", function()
		Sources.with_folder(nil, function(source)
			source.write(table.concat({ "colors = 1", "[_meta]", "schema_version = 1", "retired = 2", "[layers.symbols.all]", 'KeyJ = "none"',
				"[layers.nav]", "speed = 3", "[layers.nav.all]", 'KeyJ = "keystroke:Home"', 'KeyQ = "none"', 'KeyK = "keystroke:hyper+Home,"',
				'KeyL = 4', "" }, "\n"))
			helpers.assert_eq(source.load(), { [KEY_J] = { chords = { chord({}, HOME) } } })
			local found = {}
			for _, line in ipairs(source.warnings) do
				local path, file, detail = line[2]:match("^Outdated entry '([^']+)' in '([^']+)' ignored %((.-)%); the config")
				helpers.assert_eq(file, source.user_file)
				found[path] = detail
			end
			helpers.assert_eq(found, {
				["colors"] = 'top-level "colors" is not a field', ["_meta.retired"] = "[_meta].retired is not a field",
				["layers.symbols"] = "the Linux engine only activates the 'nav' layer",
				["layers.nav.speed"] = '"speed" is not one of all, windows, macos, linux',
				["layers.nav.all.KeyQ"] = '"KeyQ" is not in the physical-key registry',
				["layers.nav.all.KeyK"] = 'empty chord in "hyper+Home,"', ["layers.nav.all.KeyL"] = "a binding must be a string",
			})
			helpers.assert_eq(#source.warnings, 7, "each entry is named once")
		end)
	end)
	helpers.it("keeps the other bindings when one layer is no table", function()
		Sources.with_folder(nil, function(source)
			source.write('[_meta]\nschema_version = 1\n[layers]\nsymbols = 1\n[layers.nav.all]\nKeyJ = "none"\n')
			helpers.assert_eq(source.load(), { [KEY_J] = { mods = {}, keys = {} } })
			helpers.assert_eq(#source.warnings, 1)
			helpers.assert_true(source.warnings[1][2]:find("'layers.symbols'", 1, true) ~= nil)
		end)
	end)
end)




helpers.describe("navigation layer files that are missing or half read", function()
	helpers.it("stops on a shipped file that is missing or unreadable", function()
		for _, name in ipairs({ Sources.REGISTRY, Sources.VOCABULARY }) do
			Sources.with_folder(nil, function(source)
				local path = source.shared_root .. name
				source.remove(path)
				helpers.assert_eq(refusal(source.load, { boot = true }), "navigation shipped file missing: " .. path)
				os.execute("mkdir " .. path)
				local message = refusal(source.load, { boot = true })
				helpers.assert_true(message:find("missing", 1, true) == nil, "an unreadable file is not a missing one: " .. message)
			end)
		end
	end)
	helpers.it("does not take a failed read for an absent or empty layer", function()
		-- What the reader answers for layers.toml, and the reason then given.
		for _, case in ipairs({ { nil, "error", "disk failure", reason = "disk failure" },
			{ nil, "error", nil, reason = "navigation source read did not commit" }, { "text", "absent", "half read", reason = "half read" },
			{ nil, "ok", "no text", reason = "no text" }, { 7, "ok", "a number", reason = "a number" },
			{ "text", "error", "late failure", reason = "late failure" } }) do
			local writer = Sources.copy_of(Sources.PORTS.writer)
			local read = writer.read_classified
			writer.read_classified = function(path)
				if path:sub(-12) == "/layers.toml" then return case[1], case[2], case[3] end
				return read(path)
			end
			Sources.with_folder({ doubles = { [Sources.PORTS.writer] = writer } }, function(source)
				local message = refusal(source.load)
				helpers.assert_eq(message:match(":%d+: (.*)$"), "invalid navigation layer: file_unreadable|||| (" .. case.reason .. ")")
			end)
		end
	end)
end)
