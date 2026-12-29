--- tests/unit/shortcuts/engine/sequences/test_sequences_editor_ports.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Ports (macOS)
--- DESCRIPTION:
--- What the sequence editor's session gets from this host: a conditional write
--- that reports its refusal, one picker answer, the claimed modifiers and the
--- page push.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = {
	"shortcuts.ui.sequences_editor", "core.logger.engine.logger", "shortcuts.engine.sequences.editor",
	"shortcuts.engine.sequences", "shortcuts.engine.sequences.driver", "shortcuts.engine.actions.every_action",
	"shortcuts.engine.sequences.display", "menu.engine.manifest_reader", "core.i18n.engine.i18n",
	"core.ui.ui.session_window", "settings.engine.preferences.preferences", "settings.engine.paths",
	"gestures.engine", "layouts.ui.menu.keyboard_slots", "shortcuts.ui.menu.utils", "shortcuts.ui.action_picker",
	"keyboard.engine", "tap_hold.ui.menu_tap_holds",
}

--- Loads the host over recorded owners and hands the ports of one session.
--- @param options table { publish?, taps?, spec?, opened? }
--- @param body function body(ports, seen)
local function session(options, body)
	local saved = {}
	for _, name in ipairs(OWNED) do saved[name] = package.loaded[name] end
	local seen = { reloads = 0, errors = {}, sent = {}, publishes = {} }
	local ok, failure = xpcall(function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local function set(name, module) package.loaded[name] = module end
		set("core.logger.engine.logger", { error = function(module, message, ...)
			seen.errors[#seen.errors + 1] = { module = module, text = string.format(message, ...) }
		end })
		set("shortcuts.engine.sequences.editor", { APP_ID = "editor_app", BRIDGE_NAME = "editor_bridge",
			open = function(window, ports) seen.window, seen.factory = window, ports; return "opened" end })
		set("shortcuts.engine.sequences", {
			read_config = function() return { decoded = true }, "source bytes" end,
			reload = function() seen.reloads = seen.reloads + 1 end,
			modifiers = function() return { "mods" } end,
		})
		set("shortcuts.engine.sequences.driver", {
			editor_ports = function(driver, sequences, manifest)
				seen.driver_ports = { driver, sequences, manifest }
				return { slots = "slot port" }
			end,
			claimed_modifiers = function(modifiers, claims, label)
				seen.claim = { modifiers = modifiers, claims = claims, label = label }
				return "claimed", "free"
			end,
		})
		set("shortcuts.engine.actions.every_action", { grey_valued = function(items, spec, translate)
			seen.greyed = { items = items, spec = spec, translated = translate("key") }
		end })
		set("shortcuts.engine.sequences.display", { trigger = function(driver, trigger, translate)
			return driver .. ":" .. trigger .. ":" .. translate("key")
		end })
		set("menu.engine.manifest_reader", { "manifest" })
		set("core.i18n.engine.i18n", { get = function(key) return "t " .. key end })
		set("core.ui.ui.session_window", { new = function(spec)
			seen.spec = spec
			return { send = function(_, owner, state) seen.sent[#seen.sent + 1] = { owner, state } end }
		end })
		set("settings.engine.preferences.preferences", {
			prepare_shortcut_updates = function(source, updates) return { source = source, updates = updates } end,
			publish_owned = function(path, content, expected)
				seen.publishes[#seen.publishes + 1] = { path = path, content = content, expected = expected }
				return options.publish()
			end,
		})
		set("settings.engine.paths", { get = function(name) return "/config/" .. name end })
		seen.spec_of = function(action) if action == "valued" then return "url" end end
		set("gestures.engine", { get_action_parameter_spec = seen.spec_of,
			get_action_label = function(action) return "label " .. action end })
		set("layouts.ui.menu.keyboard_slots", { build_action_items = function(gestures)
			seen.items_for = gestures
			return { "items" }
		end })
		set("shortcuts.ui.menu.utils", { picker_parameter_fields = function(gestures, items)
			seen.marked = { gestures = gestures, items = items }
		end })
		set("shortcuts.ui.action_picker", { open = function(opts, confirm)
			seen.picker, seen.confirm = opts, confirm
			return options.opened
		end })
		set("keyboard.engine", { claims_tap = "claims port",
			get_tap_action = function(key) return (options.taps or {})[key] or "none" end })
		set("tap_hold.ui.menu_tap_holds", { action_label = function(keyboard, tap)
			return keyboard.claims_tap .. " " .. tap
		end })
		local host = require("shortcuts.ui.sequences_editor")
		seen.opened = host.open()
		body(seen.factory("owner"), seen)
	end, debug.traceback)
	for _, name in ipairs(OWNED) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end





-- ===================================
-- ===================================
-- ======= 1/ Window and Write =======
-- ===================================
-- ===================================

helpers.describe("sequence editor host ports", function()
	helpers.it("declares its page and opens the shared session on it", function()
		session({}, function(ports, seen)
			helpers.assert_eq(seen.opened, "opened")
			helpers.assert_eq(seen.spec, { app_id = "editor_app", bridge = "editor_bridge",
				receive = "receiveShortcutSequences", name = "shortcut sequence editor" })
			helpers.assert_eq(ports.slots, "slot port")
			helpers.assert_eq(seen.driver_ports[1], "macos")
			helpers.assert_eq(ports.read(), { decoded = true })
			helpers.assert_eq(select("#", ports.read()), 1)
			helpers.assert_eq(ports.label("copy"), "label copy")
			ports.push("state")
			helpers.assert_eq(seen.sent, { { "owner", "state" } })
		end)
	end)

	helpers.it("writes over the bytes it read, then has the shortcuts read them", function()
		session({ publish = function() return true end }, function(ports, seen)
			helpers.assert_eq(ports.write("rows"), true)
			helpers.assert_eq(seen.publishes, { { path = "/config/ConfigTomlPath",
				content = { source = "source bytes", updates = "rows" }, expected = "source bytes" } })
			helpers.assert_eq(seen.reloads, 1)
			helpers.assert_eq(#seen.errors, 0)
		end)
	end)

	helpers.it("reports a refused or failed write and reloads nothing", function()
		for name, publish in pairs({ refused = function() return false end, unclear = function() return "yes" end,
			raised = function() error("disk gone") end }) do
			session({ publish = publish }, function(ports, seen)
				helpers.assert_eq(ports.write("rows"), false, name)
				helpers.assert_eq(seen.reloads, 0, name)
				helpers.assert_eq(seen.errors[1].module, "editor_app", name)
				helpers.assert_true(seen.errors[1].text:find("could not be saved", 1, true) ~= nil, name)
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Picker and Claims =======
-- ====================================
-- ====================================

helpers.describe("sequence editor picker and claimed taps", function()
	helpers.it("opens the picker for the trigger with valued actions grayed", function()
		session({ opened = true }, function(ports, seen)
			helpers.assert_eq(ports.pick("a a", "copy", function() end), true)
			helpers.assert_eq(seen.picker, { title = "macos:a a:t key", current = "copy", items = { "items" } })
			helpers.assert_eq(seen.marked.items, { "items" })
			helpers.assert_eq(seen.marked.gestures, seen.items_for)
			helpers.assert_eq(seen.greyed.items, { "items" })
			helpers.assert_eq(seen.greyed.spec, seen.spec_of)
			helpers.assert_eq(seen.greyed.translated, "t key")
		end)
		for _, opened in ipairs({ false, "yes" }) do
			session({ opened = opened }, function(ports)
				helpers.assert_eq(ports.pick("a a", "none", function() end), false)
			end)
		end
	end)

	helpers.it("hands over only a picked action that needs no value", function()
		session({ opened = true }, function(ports, seen)
			local picked = {}
			ports.pick("a a", "none", function(action) picked[#picked + 1] = action; return "settled" end)
			helpers.assert_eq(seen.confirm(nil), false)
			helpers.assert_eq(seen.confirm(3), false)
			helpers.assert_eq(seen.confirm("valued"), false)
			helpers.assert_eq(#picked, 0)
			helpers.assert_eq(seen.confirm("copy"), "settled")
			helpers.assert_eq(picked, { "copy" })
		end)
	end)

	helpers.it("names the tap each claimed modifier already runs", function()
		session({ taps = { left_shift = "copy" } }, function(ports, seen)
			local claimed, free = ports.claimed()
			helpers.assert_eq({ claimed, free }, { "claimed", "free" })
			helpers.assert_eq(seen.claim.modifiers, { "mods" })
			helpers.assert_eq(seen.claim.claims, "claims port")
			helpers.assert_eq(seen.claim.label("left_shift"), "claims port copy")
			helpers.assert_nil(seen.claim.label("left_ctrl"), "a key with no single tap has no label")
		end)
	end)
end)
