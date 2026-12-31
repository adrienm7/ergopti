--- tests/unit/menu/ui/tap_holds/test_tap_hold_editor_ports.lua

--- ==============================================================================
--- MODULE: What The Tap-Hold Windows Are Given
--- DESCRIPTION:
--- The ports the macOS driver hands the home row window and the keyboards
--- editor, and the tap-dance rows a key's submenu cannot draw: an unreadable
--- tap-hold file stops the window, never reads as an empty one.
--- ==============================================================================

local helpers = require("tests.helpers")

local NEIGHBORS = { "tap_hold.ui.home_row", "tap_hold.ui.keyboards_editor", "tap_hold.ui.dance_rows",
	"core.logger.engine.logger", "core.fs.adapters.file_system", "core.text.engine.toml_codec",
	"settings.engine.paths", "core.ui.ui.session_window", "tap_hold.engine.home_row_editor",
	"tap_hold.engine.keyboards_editor", "keyboard.adapters.connected_keyboards", "tap_hold.engine.file",
	"keyboard.adapters.karabiner.ke_variables", "keyboard.ui.typed_layout", "gestures.engine",
	"tap_hold.ui.slot_picker", "menu.engine.manifest_menu", "keyboard.engine.setting_editors" }

--- Runs `body` with both windows' sessions and the files doubled.
local function run(body)
	return helpers.with_stub_scope(NEIGHBORS, function()
		local world = { files = {}, sent = {}, variables = {}, writes = 0, logs = {}, log_names = {}, windows = {},
			integration = true }
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(name, message, ...)
				world.logs[#world.logs + 1] = level .. " " .. string.format(message, ...)
				world.log_names[#world.log_names + 1] = name
			end
		end })
		package.loaded["core.fs.adapters.file_system"] = {
			read = function() return nil end,
			read_with_status = function(path)
				world.read_path = path
				local file = world.files[path] or { nil, "absent" }
				return file[1], file[2]
			end,
		}
		package.loaded["core.text.engine.toml_codec"] = { decode = function(text) return { decoded = text } end }
		package.loaded["settings.engine.paths"] = { get = function(key) return "/scratch/" .. key end,
			get_config_dir = function() return "/scratch" end }
		package.loaded["core.ui.ui.session_window"] = { new = function(spec)
			world.windows[#world.windows + 1] = spec.name
			return { send = function(_, owner, state) world.sent[#world.sent + 1] = { owner, state } end }
		end }
		local function session(name)
			return { APP_ID = name, BRIDGE_NAME = name, RECEIVE = name, OFF_REASON = "off",
				fingering_path = function(directory) return directory .. "/fingering.json" end,
				open = function(_, ports) world.ports = ports("owner"); return "opened " .. name end }
		end
		package.loaded["tap_hold.engine.home_row_editor"] = session("home")
		package.loaded["tap_hold.engine.keyboards_editor"] = session("keyboards")
		package.loaded["keyboard.adapters.connected_keyboards"] = { list = function(done) done({ "a keyboard" }) end }
		package.loaded["keyboard.adapters.karabiner.ke_variables"] = {
			set = function(name, value) world.variables[#world.variables + 1] = { name, value } end,
		}
		package.loaded["keyboard.ui.typed_layout"] = { now = function() return "typed layout" end }
		package.loaded["tap_hold.engine.file"] = { context = function()
			return { hs_of_action = { shared_name = "own_id" }, shared_of_action = { own_id = "shared_name" },
				hold_of_action = { ctrl = { field = "hold_modifier", value = "control" },
					nav = { field = "hold_layer", value = "nav_layer" }, plain = { field = "hold_modifier", value = "p" } } }
		end }
		package.loaded["gestures.engine"] = { get_action_label = function(id)
			return id == "gesture_only" and "Gesture label" or nil
		end }
		package.loaded["tap_hold.ui.slot_picker"] = { pick_tap = function(_, target, on_picked)
			world.target = target
			return on_picked(target.picks)
		end }
		world.karabiner = {
			AVAILABLE_ACTIONS = { { id = "own_id", label = "Own label" }, { id = "ctrl", label = "Ctrl", holdable = true },
				{ id = "nav", label = "Nav", holdable = true }, { id = "plain", label = "Plain" },
				{ id = "unspelled", label = "Unspelled", holdable = true } },
			edit_document = function(mutate) world.writes = world.writes + 1; return mutate end,
			get_tap_holds_enabled = function() return world.integration end,
			get_lone_modifier_tap_max_ms = function() return 750 end,
		}
		world.commit = function(save) return save() end
		body(world)
	end)
end

local function home(world)
	helpers.assert_eq(require("tap_hold.ui.home_row").open(world.karabiner, world.commit), "opened home")
	return world.ports
end

local function keyboards(world)
	helpers.assert_eq(require("tap_hold.ui.keyboards_editor").open(world.karabiner, world.commit), true)
	return world.ports
end

for name, open in pairs({ ["home row window"] = home, ["keyboards editor"] = keyboards }) do
	helpers.describe("the file the " .. name .. " reads", function()
		helpers.it("is empty when absent, decoded when read, and refused otherwise", function()
			run(function(world)
				local ports = open(world)
				helpers.assert_eq(ports.read(), {})
				helpers.assert_eq(world.read_path, "/scratch/TapHoldConfigPath")
				world.files["/scratch/TapHoldConfigPath"] = { "text", "ok" }
				helpers.assert_eq(ports.read(), { decoded = "text" })
				world.files["/scratch/TapHoldConfigPath"] = { nil, "unreadable" }
				local ok, err = pcall(ports.read)
				helpers.assert_eq(ok, false)
				helpers.assert_eq(err, "the tap-hold file cannot be read: /scratch/TapHoldConfigPath")
			end)
		end)

		helpers.it("is saved through the menu's commit, and the page hears its owner", function()
			run(function(world)
				local ports = open(world)
				helpers.assert_eq(world.windows, { name }, "the log names the window that failed")
				helpers.assert_eq(ports.platform, "macos")
				helpers.assert_eq(ports.write("path", "the change"), "the change")
				helpers.assert_eq(world.writes, 1)
				ports.push("a state")
				helpers.assert_eq(world.sent, { { "owner", "a state" } })
				helpers.assert_eq(ports.layout(), "typed layout")
			end)
		end)
	end)
end

helpers.describe("the home row window's ports", function()
	helpers.it("give the stored fingering only when it can be read", function()
		run(function(world)
			package.loaded["core.fs.adapters.file_system"].read = function() return "{}" end
			local ports = home(world)
			helpers.assert_nil(ports.fingering())
			helpers.assert_eq(world.read_path, "/scratch/fingering.json")
			world.files["/scratch/fingering.json"] = { "profile", "ok" }
			helpers.assert_eq(ports.fingering(), "profile")
		end)
	end)

	helpers.it("stop on a missing shared file", function()
		run(function(world)
			local ports = home(world)
			helpers.assert_eq(pcall(ports.board), false)
		end)
	end)

	helpers.it("set the rules aside, then back, and say why the page is off", function()
		run(function(world)
			local ports = home(world)
			ports.set_aside(true)
			ports.set_aside(false)
			local name = require("tap_hold.engine.home_row_events").name("test_field")
			helpers.assert_eq(world.variables, { { name, 1 }, { name, 0 } })
			helpers.assert_eq(ports.lone_tap_ms(), 750)
			helpers.assert_nil(ports.reason())
			world.integration = false
			helpers.assert_eq(ports.reason(), "off")
		end)
	end)
end)

helpers.describe("the keyboards editor's ports", function()
	helpers.it("name an action by the engine, the gestures, then the file", function()
		run(function(world)
			local ports = keyboards(world)
			helpers.assert_eq(ports.label("shared_name"), "Own label")
			helpers.assert_eq(ports.label("gesture_only"), "Gesture label")
			helpers.assert_eq(ports.label("unknown_name"), "unknown_name")
			helpers.assert_eq(ports.connected(), { "a keyboard" })
		end)
	end)

	helpers.it("offer as holds only the holdable actions the file has a field for", function()
		run(function(world)
			local ports = keyboards(world)
			helpers.assert_eq(ports.holds(), { { kind = "modifier", id = "control", label = "Ctrl" },
				{ kind = "layer", id = "nav_layer", label = "Nav" } })
			world.karabiner.AVAILABLE_ACTIONS = nil
			helpers.assert_eq(ports.holds(), {})
			helpers.assert_eq(ports.label("gesture_only"), "Gesture label")
		end)
	end)

	helpers.it("translate the file's names to the picker and back", function()
		run(function(world)
			local ports = keyboards(world)
			local picked = {}
			local target = { name = "Key", picks = "own_id" }
			package.loaded["tap_hold.ui.slot_picker"].pick_tap = function(_, given, on_picked)
				world.target = given
				on_picked("own_id")
				on_picked("other")
				return true
			end
			helpers.assert_eq(ports.pick(target, "shared_name", function(id) picked[#picked + 1] = id end), true)
			helpers.assert_eq(world.target, { suffix = "Key", current = "own_id", named = "shared_name" })
			helpers.assert_eq(picked, { "shared_name", "other" })
		end)
	end)
end)

helpers.describe("a tap-dance row", function()
	local function build(world, getter)
		local opened = {}
		-- The shared tap-dance defaults are read with the real codec.
		package.loaded["core.text.engine.toml_codec"] = nil
		local rows = require("tap_hold.ui.dance_rows").build({ get_dance_slot = getter }, "tab",
			function(id) return "label " .. id end, function(slot) opened[#opened + 1] = slot end)
		return rows, opened
	end

	helpers.it("opens the tap or the hold picker of its own slot", function()
		run(function(world)
			local rows, opened = build(world, function() return "none" end)
			local count = #require("keyboard.engine.runtime.defaults").tap_dance_fields.all
			helpers.assert_eq(#rows, count)
			rows[1].action()
			rows[#rows].action()
			helpers.assert_eq({ opened[1].slot, opened[1].presentation_id, opened[1].getter, opened[1].setter },
				{ "tap", "tap_hold_action", "get_dance_slot", "set_dance_slot" })
			helpers.assert_eq({ opened[2].slot, opened[2].presentation_id }, { "hold", "tap_hold_hold_action" })
			local editors = require("keyboard.engine.setting_editors")
			local field = require("keyboard.engine.runtime.defaults").tap_dance_fields.taps[2]
			helpers.assert_eq(editors.open({ family = "tap_hold", key = "tab", slot = field }), true)
			helpers.assert_eq({ opened[3].slot, opened[3].field }, { "tap", field })
		end)
	end)

	helpers.it("that cannot be drawn is logged and costs only itself", function()
		run(function(world)
			package.loaded["menu.engine.manifest_menu"] = { command_row = function() return nil end }
			local rows = build(world, function() error("unreadable", 0) end)
			helpers.assert_eq(rows, {})
			local first = require("keyboard.engine.runtime.defaults").tap_dance_fields.taps[2]
			helpers.assert_eq(world.logs[1], "error The tap-dance row '" .. first .. "' of 'tab' cannot be drawn.")
			helpers.assert_eq(world.log_names[1], "menu.tap_holds")
			helpers.assert_eq(require("tap_hold.ui.dance_rows").any_set({ get_dance_slot = function() return 5 end },
				"tab"), false)
			helpers.assert_eq(require("tap_hold.ui.dance_rows").any_set(
				{ get_dance_slot = function() error("unreadable", 0) end }, "tab"), false)
		end)
	end)
end)
