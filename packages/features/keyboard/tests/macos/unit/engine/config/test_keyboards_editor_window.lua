--- tests/unit/keyboard/engine/config/test_keyboards_editor_window.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Window Test (macOS)
--- DESCRIPTION:
--- The host between the page and the remap facade: the keyboards are listed
--- before the window opens, the page speaks the file's names while the picker
--- speaks the catalogue's, and a change goes through the menu's commit.
--- ==============================================================================

local helpers = require("tests.helpers")
local PAD = "046d_c31c"
local MODULES = { "tap_hold.ui.keyboards_editor", "keyboard.adapters.connected_keyboards", "core.ui.ui.session_window",
	"shortcuts.ui.action_picker", "keyboard.ui.typed_layout", "core.fs.adapters.file_system", "settings.engine.paths",
	"tap_hold.ui.slot_picker", "gestures.engine", "layouts.ui.menu.keyboard_slots", "shortcuts.ui.menu.utils" }

-- What the shared picker offers on macOS, in short: one action of each kind.
local OFFERED = { { type = "action", id = "lookup", label = "Look up" }, { type = "action", id = "paste_plain", label = "Paste plain" },
	{ type = "action", id = "track_play", label = "Play" }, { type = "action", id = "enter", label = "Enter" },
	{ type = "action", id = "open_url", label = "Open a link" } }

--- Runs body(host) with the editor opened over a document held in memory.
--- `own_action` is one more action of the remap engine.
local function with_editor(document, body, own_action)
	helpers.with_stub_scope(MODULES, function()
		local host = { document = document, commits = 0 }
		local toml = require("core.text.engine.toml_codec")
		package.loaded["keyboard.adapters.connected_keyboards"] = { list = function(done) done({ { id = PAD, name = "Pad" } }) end }
		package.loaded["keyboard.ui.typed_layout"] = { now = function() return "Test", { base = {} } end }
		package.loaded["settings.engine.paths"] = { get = function() return "/tap_hold.toml" end }
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function() return toml.encode(host.document), "ok" end }
		package.loaded["shortcuts.ui.action_picker"] = { open = function(options, confirm)
			host.picker = { options = options, confirm = confirm }
			return true
		end }
		package.loaded["core.ui.ui.session_window"] = { new = function(spec)
			host.spec = spec
			return { open = function(_, create) host.owner = create(); return true end, send = function(_, _, state) host.pushed = state end }
		end }
		package.loaded["gestures.engine"] = {
			get_action_parameter_spec = function(id) return id == "open_url" and "url" or nil end,
			get_action_label = function(id) return "gesture " .. id end,
		}
		package.loaded["layouts.ui.menu.keyboard_slots"] = { build_action_items = function()
			local items = {}
			for index, item in ipairs(OFFERED) do items[index] = { type = item.type, id = item.id, label = item.label } end
			return items
		end }
		package.loaded["shortcuts.ui.menu.utils"] = { picker_parameter_fields = function() return {} end }
		package.loaded["tap_hold.ui.keyboards_editor"], package.loaded["tap_hold.ui.slot_picker"] = nil, nil
		local karabiner = {
			AVAILABLE_ACTIONS = { { id = "none", label = "None" }, { id = "return", label = "Enter" }, { id = "copy", label = "Copy" },
				{ id = "ctrl", label = "Control", tappable = false, holdable = true }, { id = "layer", label = "Navigation", tappable = false, holdable = true } },
			edit_document = function(mutate) mutate(host.document) return true end,
		}
		table.insert(karabiner.AVAILABLE_ACTIONS, own_action)
		require("tap_hold.ui.keyboards_editor").open(karabiner, function(mutate)
			host.commits = host.commits + 1
			return mutate()
		end)
		host.first = host.owner.session:handle("ready")
		function host.send(message)
			message.session = host.first.session
			return (host.owner.session:handle(message))
		end
		body(host)
	end)
end

helpers.describe("the window of the keyboards editor (keyboards-editor-window)", function()
	helpers.it("opens the page with the keyboards, the actions' names and the holds of the file", function()
		with_editor({ keyboards = { [PAD] = { keys = { KeyA = { tap_action = "enter" } } } } }, function(host)
			helpers.assert_eq({ host.spec.app_id, host.spec.bridge, host.spec.receive },
				{ "keyboards_editor", "keyboards_editor_bridge", "receiveKeyboards" })
			helpers.assert_eq(host.first.platform, "macos")
			helpers.assert_eq(host.first.keyboards[1].keys[1].label, "Enter")
			helpers.assert_eq(host.first.holds, { { kind = "modifier", id = "ctrl", label = "Control" }, { kind = "layer", id = "nav", label = "Navigation" } })
		end)
	end)

	helpers.it("offers every shared action, the ones Karabiner has no keys for included (keyboards-editor-every-action)", function()
		with_editor({ keyboards = { [PAD] = { keys = { KeyA = { tap_action = "track_play" } } } } }, function(host)
			helpers.assert_eq(host.first.keyboards[1].keys[1].label, "gesture track_play")
			host.send({ action = "assign", keyboard = PAD, key = "KeyA" })
			local by_id, place = {}, {}
			for index, item in ipairs(host.picker.options.items) do
				if item.type == "action" then
					helpers.assert_nil(by_id[item.id], item.id .. " is listed twice")
					by_id[item.id], place[item.id] = item, index
				end
			end
			helpers.assert_eq(host.picker.options.current, "track_play")
			helpers.assert_true(not by_id.track_play.disabled)
			helpers.assert_true(not by_id.copy.disabled, "Karabiner copies, though no shortcut slot can")
			helpers.assert_true(place.copy < place.paste_plain, "at its place in the shared order")
			helpers.assert_nil(by_id["return"], "Enter is listed once, under the shared name")
			helpers.assert_true(by_id.open_url.disabled and by_id.open_url.hint ~= nil)
			helpers.assert_true(by_id.app_switcher.disabled and #by_id.app_switcher.hint > 0, "an action of the other systems says why")
			helpers.assert_eq(host.picker.confirm("app_switcher"), false)
			helpers.assert_eq(host.picker.confirm("open_url"), false)
			helpers.assert_eq(host.picker.confirm("track_play"), true)
			helpers.assert_eq(host.picker.confirm("enter"), true)
			helpers.assert_eq(host.document.keyboards[PAD].keys.KeyA.tap_action, "enter")
		end)
	end)

	helpers.it("writes the file's name of what the picker returns, through the menu's commit", function()
		with_editor({ keyboards = { [PAD] = { keys = { KeyA = { tap_action = "enter" } } } } }, function(host)
			host.send({ action = "assign", keyboard = PAD, key = "KeyA" })
			helpers.assert_eq(host.picker.options.current, "enter")
			helpers.assert_eq(host.picker.confirm("ctrl"), false, "a hold is no tap")
			helpers.assert_eq(host.picker.confirm("copy"), true)
			host.send({ action = "assign", keyboard = PAD, key = "ctrl_KeyB" })
			helpers.assert_eq(host.picker.confirm("enter"), true)
			helpers.assert_eq(host.document.keyboards[PAD], { keys = { KeyA = { tap_action = "copy" } }, chords = { ctrl_KeyB = "enter" } })
			helpers.assert_eq(host.commits, 2)
			helpers.assert_eq(host.pushed.notice, "saved")
		end)
	end)

	helpers.it("lists what only the remap engine has last, under its own heading", function()
		with_editor({ keyboards = { [PAD] = { keys = {} } } }, function(host)
			host.send({ action = "assign", keyboard = PAD, key = "KeyA" })
			local items = host.picker.options.items
			helpers.assert_eq({ items[#items - 1].type, items[#items - 1].text }, { "heading", "Engine" })
			helpers.assert_eq({ items[#items].id, items[#items].label }, { "engine_only", "Only here" })
			helpers.assert_eq(host.picker.confirm("engine_only"), true)
		end, { id = "engine_only", label = "Only here", category = "Engine" })
	end)
end)
