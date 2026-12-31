--- tests/unit/layouts/engine/registry/test_emulation_production.lua

--- ==============================================================================
--- MODULE: Layout Emulation: the Driver's Own Collaborators (macOS)
--- DESCRIPTION:
--- What the running driver gives the emulation: the configuration on disk, the
--- layouts of the registry, the input source's keys with the US positions as a
--- fallback, the two Option keys told apart by their device flags, and the
--- outputs posted after the callback in the order they were typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")
local Fixture = require("tests.support.layouts.emulation_fixture")

-- Hammerspoon's rawFlagMasks (NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK), as the floats it answers.
local LEFT_OPTION, RIGHT_OPTION = 32.0, 64.0

--- The hs surface the collaborators read, over the suite's own stub.
local function hs_stub()
	return setmetatable({
		keycodes = { map = { a = 12 } },
		timer = { absoluteTime = function() return 5000000999999 end },
		eventtap = { event = { properties = { keyboardEventAutorepeat = 8 },
			rawFlagMasks = { deviceLeftAlternate = LEFT_OPTION, deviceRightAlternate = RIGHT_OPTION } } },
	}, { __index = require("tests.stubs.hs") })
end

--- Starts the emulation on recorded modules and hands its collaborators over.
--- @param world table { registry, front, source_id, strokes_fail }
--- @param body function body(deps, world, answer)
local function with_start(world, body)
	world.typed = {}
	world.registry = world.registry or {}
	local reports = {}
	world.reports = reports
	Scope.run(Fixture.MODULE, {
		["layouts.engine.registry.registry"] = setmetatable(world.registry, { __index = {
			composer_settings = function() return { id = "composed" } end,
			snapshot = function() return { installed = {} } end,
		} }),
		["platform.input.keyboard_geometry"] = { event_type = "event_type", physical_code = "physical_code" },
		["platform.focus.window_info"] = { frontmost_application = function() return world.front end },
		["layouts.adapters.keyboard_source_probe"] = { current_source_id = function() return world.source_id end },
		["settings.engine.migration.outdated"] = setmetatable({ report = function(...) reports[#reports + 1] = { ... } end },
			{ __index = require("settings.engine.migration.outdated") }),
		["platform.input.synthetic_input"] = {
			defer_consumed_input_action = function(label, action) world.label = label; action(); return "deferred" end,
			emit_key_strokes = function(text) world.typed[#world.typed + 1] = text; return not world.strokes_fail end,
			emit_key_stroke = function(modifiers, key_code)
				world.typed[#world.typed + 1] = { modifiers, key_code }
				return not world.strokes_fail
			end,
		},
	}, function(emulation, lines)
		emulation.read_config = function() return { layout = world.layout or {} } end
		local init, deps = emulation.init, nil
		emulation.init = function(given)
			deps = given
			-- The geometry stand-ins are names here: the start needs functions.
			local callable = setmetatable({ keyboard_type = function() end, physical_code = function() end }, { __index = given })
			return init(callable)
		end
		local typed_text = function() return "typed" end
		world.typed_text = typed_text
		world.logger = require("core.logger.engine.logger")
		local answer = emulation.start({ is_paused = function() return world.paused end, typed_text = typed_text })
		body(deps, world, answer, emulation, lines)
	end, hs_stub())
end

local function reading_cases()
	helpers.it("starts on the configuration and answers its reload", function()
		with_start({}, function(_, _, answer, emulation)
			helpers.assert_eq({ answer, emulation.status().active }, { true, false })
		end)
		with_start({ layout = { emulated_layout = "missing" }, registry = { shipped_layout = function(id) return nil, "no " .. id end } },
			function(_, _, answer, emulation)
				helpers.assert_eq({ answer, emulation.status().error }, { false, "no missing" })
			end)
	end)

	helpers.it("reads a layout from where it is: installed, composed for the emulation, or shipped", function()
		local entry = { keycode_convention = "iso" }
		local registry = {
			snapshot = function() return { installed = { bepo = entry } } end,
			read_local_copy = function(id) return "installed " .. id end,
			shipped_layout = function(id) return { entry = entry, text = "shipped " .. id } end,
			composer_emulation = function() return { table = "emulation" } end,
			composer_copy = function() return { text = "composed copy", convention = "ansi" } end,
		}
		with_start({ registry = registry }, function(deps)
			helpers.assert_eq(deps.source("bepo").text, "installed bepo")
			helpers.assert_eq(deps.source("ergol").text, "shipped ergol")
			local composed = deps.source("composed")
			helpers.assert_eq({ composed.text, composed.convention, composed.composer, composed.emulation },
				{ "composed copy", "ansi", true, { table = "emulation" } })
			registry.composer_settings = function() return nil, "defaults unreadable" end
			helpers.assert_eq(deps.source("composed").text, "shipped composed", "no composer: a layout like another")
		end)
	end)

	helpers.it("reads config.toml, an absent one as empty and an unreadable one as an error", function()
		local answer, asked
		Scope.run(Fixture.MODULE, {
			["core.text.engine.toml_codec.writer"] = { read_classified = function(path, files)
				asked = { path, files }
				return answer[1], answer[2], answer[3]
			end },
			["settings.engine.paths"] = { get = function(key) return "/config/" .. key end },
			["core.fs.adapters.file_system"] = { name = "files" },
		}, function(emulation)
			answer = { "[layout]\nergopti_base = false\n", "ok" }
			helpers.assert_eq(emulation.read_config().layout, { ergopti_base = false })
			helpers.assert_eq(asked, { "/config/ConfigTomlPath", { name = "files" } })
			answer = { nil, "absent" }
			helpers.assert_eq(emulation.read_config(), {})
			answer = { "[layout]\n", "error", "permission denied" }
			local ok, err = pcall(emulation.read_config)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "config.toml is unreadable: permission denied")
		end)
	end)

	helpers.it("decodes the shared key tables and reports outdated settings through the driver", function()
		with_start({}, function(deps, world)
			helpers.assert_eq(deps.keycodes(), Fixture.KEYCODES)
			helpers.assert_eq(deps.registry().keys.KeyA.hs, 0)
			helpers.assert_true(require("core.text.engine.json").is_null(deps.registry().keys.KeyA.ahk_send),
				"a null stays one: the rows of the emulation are read from it")
			helpers.assert_eq(deps.default_for("layout.ergopti_base"), true)
			helpers.assert_eq({ deps.keyboard_type, deps.physical_code }, { "event_type", "physical_code" })
			helpers.assert_true(deps.typed_text == world.typed_text)
			deps.report_outdated({ "layout", "game_keys" }, "not a choice")
			helpers.assert_eq({ world.reports[1][1], world.reports[1][2] }, { { "layout", "game_keys" }, "not a choice" })
			helpers.assert_true(world.reports[1][3] == world.logger)
		end)
	end)
end

local function shortcut_cases()
	helpers.it("sends the shortcuts of another layout from the shipped table", function()
		local text = Fixture.deps({ keys = {} }).source("composed").text
		local registry = { composer_settings = function() return nil end,
			shipped_layout = function() return { entry = { keycode_convention = "iso" }, text = text } end }
		local key_a, key_q = 0, 12
		with_start({ layout = { emulated_layout = "ergol", shortcut_layout = "azerty" }, registry = registry },
			function(_, _, answer, emulation)
				helpers.assert_eq(answer, true)
				local deleted, e = Fixture.press(emulation, key_a, { cmd = true }, "a")
				helpers.assert_eq({ deleted, e.keycode }, { false, key_q }, "Cmd and the key AZERTY prints Q on is Cmd+Q")
			end)
	end)
end

local function machine_cases()
	helpers.it("finds a character's key on the input source, else on the US layout", function()
		with_start({}, function(deps)
			helpers.assert_eq({ deps.keycode_for_char("a"), deps.keycode_for_char("e") }, { 12, 14 })
			helpers.assert_nil(deps.keycode_for_char("é"))
		end)
	end)

	helpers.it("follows the pause, the front application and the selected Ergopti source", function()
		with_start({}, function(deps, world)
			world.paused = false
			helpers.assert_eq(deps.is_active(), true)
			world.paused = true
			helpers.assert_eq(deps.is_active(), false)
			helpers.assert_nil(deps.frontmost_app(), "no application in front")
			world.front = { bundle_id = "com.example.Game" }
			helpers.assert_eq(deps.frontmost_app(), "com.example.Game")
			for id, expected in pairs({ ["fr.b-hub.Ergopti.v2"] = true, ["ergopti.custom"] = true, ["com.apple.keylayout.ABC"] = false }) do
				world.source_id = id
				helpers.assert_eq(deps.ergopti_source_selected(), expected, id)
			end
			world.source_id = nil
			helpers.assert_eq(deps.ergopti_source_selected(), false)
		end)
	end)

	helpers.it("reads repeats, whole milliseconds and the two Option keys", function()
		with_start({}, function(deps)
			local function event(property, raw)
				return { getProperty = function(_, name) return name == 8 and property or nil end, rawFlags = function() return raw end }
			end
			helpers.assert_eq({ deps.autorepeat(event(1)), deps.autorepeat(event(0)), deps.autorepeat(event(nil)) },
				{ true, false, false })
			helpers.assert_eq(deps.now_ms(), 5000000)
			for raw, sides in pairs({ [0.0] = { left = false, right = false }, [32.0] = { left = true, right = false },
				[64.0] = { left = false, right = true }, [524384.0] = { left = true, right = true } }) do
				helpers.assert_eq(deps.option_sides(event(nil, raw)), sides, tostring(raw))
			end
			for _, unreadable in ipairs({ { LEFT_OPTION, RIGHT_OPTION, 0.5 }, { nil, RIGHT_OPTION, 32.0 }, { LEFT_OPTION, nil, 32.0 } }) do
				hs.eventtap.event.rawFlagMasks = { deviceLeftAlternate = unreadable[1] or 0.5, deviceRightAlternate = unreadable[2] or 0.5 }
				local ok, err = pcall(deps.option_sides, event(nil, unreadable[3]))
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "device Option flags cannot be read")
			end
		end)
	end)

	helpers.it("posts texts and keys in order, without the locks among a key's modifiers", function()
		with_start({}, function(deps, world)
			local outputs = { { type = "text", text = "´" }, { type = "key", key_code = 11,
				flags = { shift = true, cmd = true, alt = false, ctrl = true, capslock = true, fn = true } }, { type = "text", text = "a" } }
			helpers.assert_eq(deps.post(outputs), "deferred")
			helpers.assert_eq(world.typed, { "´", { { "cmd", "ctrl", "shift" }, 11 }, "a" })
			helpers.assert_type(world.label, "string")
			helpers.assert_true(world.label ~= "", "the deferred action is named")
			world.strokes_fail = true
			for _, output in ipairs({ outputs[1], outputs[2] }) do
				local ok, err = pcall(deps.post, { output })
				helpers.assert_eq(ok, false, "a post that failed is an error")
				helpers.assert_contains(tostring(err), "could not be posted")
			end
		end)
	end)
end

helpers.describe("layout emulation in the driver: what it reads", reading_cases)
helpers.describe("layout emulation in the driver: the shortcuts", shortcut_cases)
helpers.describe("layout emulation in the driver: the machine", machine_cases)
