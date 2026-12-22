--- tests/unit/menu/shortcuts/test_tap_hold_menu_holds.lua

--- ==============================================================================
--- MODULE: The Linux Tap-Holds Tray Menu
--- DESCRIPTION:
--- The menu Windows has: the feature switch, reset and disable-all, and one row
--- per key with its tap picker, hold picker and delay. Before, this driver had
--- a « Kanata » submenu whose tap prompt took free text that broke kanata's
--- whole configuration, whose hold rows could not clear a default hold, and
--- which started a process the daemon never supervised.
--- ==============================================================================

package.loaded["tests.support.menu.ui.tap_hold_menu_fixture"] = nil
local Fixture = require("tests.support.menu.ui.tap_hold_menu_fixture")
local helpers, DEFAULTS, WRITER, build, restore, key_rows, find =
	Fixture.helpers, Fixture.DEFAULTS, Fixture.WRITER, Fixture.build, Fixture.restore, Fixture.key_rows, Fixture.find
local MAX_TAPS = require("tap_hold.engine.loader").tap_dance_fields().max_count
-- One tap row and one hold row per count past the first (shared_file.toml [tap_dance]).
local DANCE_ROWS = 2 * (MAX_TAPS - 1)




helpers.describe("Linux Tap-Holds menu", function()

	helpers.it("has the Windows rows: switch, restore, clear, and one row per key", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			helpers.assert_true(section ~= nil, "a Tap-Holds section in the tray")
			local engine_keys = 0
			for _ in pairs(require("tap_hold.engine.engine").KEY_CODES) do engine_keys = engine_keys + 1 end
			helpers.assert_eq(#key_rows(section), engine_keys, "every key the engine can remap has its row")
			local i18n = require("core.i18n.engine.i18n")
			local reset = find(section.menu, i18n.get("common.restore_recommended"))
			local disable = find(section.menu, i18n.get("common.clear_to_system"))
			local toggle = find(section.menu, i18n.get("menu.tapholds.enable"))
			helpers.assert_not_nil(reset, "the recommended restore row")
			helpers.assert_not_nil(disable, "the clear-to-system row")
			helpers.assert_not_nil(toggle, "the feature switch")
			-- The maintainer's first group (2026-09-30): switch, restore, clear,
			-- then a separator, and no scope row below it.
			helpers.assert_eq(section.menu[1], toggle)
			helpers.assert_eq(section.menu[2], reset)
			helpers.assert_eq(section.menu[3], disable)
			helpers.assert_eq(section.menu[4].title, "-")
			for index = 5, #section.menu do
				local title = section.menu[index].title
				helpers.assert_true(title ~= reset.title and title ~= disable.title,
					"no scope row may follow the first group")
			end
			local asked = {}
			local execute = os.execute
			os.execute = function(command)
				if command:find("dialog_host.lua", 1, true) then
					asked[#asked + 1] = command
					return 1
				end
				return execute(command)
			end
			local ran, raised = pcall(function()
				reset.fn()
				disable.fn()
			end)
			os.execute = execute
			if not ran then error(raised, 0) end
			toggle.fn()
			-- Both apply at once, after the scope's backups: the restore since
			-- restore-recommended-no-confirm, the clear since 2026-09-30.
			helpers.assert_eq(#asked, 0, "no scope row asks")
			helpers.assert_eq(calls[1], { "scope", "recommended", 0 })
			helpers.assert_eq(calls[2], { "scope", "clear", 0 })
			helpers.assert_eq(calls[3][1], "set_enabled")
			helpers.assert_eq(calls[3][2], false, "the switch was on, a click turns it off")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	-- The maintainer's decision of 2026-10-22: the hold opens the shared action
	-- picker, as the tap does, never a submenu of the hold options.
	helpers.it("sets a hold from the shared picker, the navigation layer included (tap-hold-hold-action-picker)", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local caps = find(key_rows(section), i18n.get("key_name.caps_lock"))
			helpers.assert_true(caps ~= nil, "a CapsLock row")
			local hold = find(caps.menu, string.format(i18n.get("tap_hold.picker.hold"), ""):sub(1, 4))
			helpers.assert_true(hold ~= nil, "a hold row")
			helpers.assert_nil(hold.menu, "the hold row opens no submenu")
			helpers.assert_type(hold.fn, "function", "the hold row is a command")
			helpers.assert_eq(hold.fn(), true, "the hold row opens the picker")
			helpers.assert_eq(picked.opts.presentation_id, "tap_hold_hold_action")
			helpers.assert_eq(picked.opts.presentation_suffix, i18n.get("key_name.caps_lock"))
			helpers.assert_nil(picked.opts.allow_native, "the picker's own none row clears the hold")
			helpers.assert_eq(picked.opts.current, "ctrl", "CapsLock holds Ctrl by default")
			local nav
			for _, item in ipairs(picked.opts.items) do
				if item.id == "nav" then nav = item end
			end
			helpers.assert_not_nil(nav, "the navigation layer is offered")
			helpers.assert_eq(nav.label, i18n.get("tap_hold.hold.nav_layer"))
			helpers.assert_eq(#calls, 0, "opening the picker writes nothing")
			helpers.assert_eq(picked.confirm("nav"), true)
			helpers.assert_eq(calls[1], { "set_hold", "caps_lock", "layer", "nav" })
			helpers.assert_eq(picked.confirm("none"), true, "the picker's none row clears the hold")
			helpers.assert_eq(calls[2], { "set_hold", "caps_lock", "none", "" })
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	helpers.it("lists only the hold options, in their shared order (tap-hold-hold-action-picker)", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local HoldOptions = require("tap_hold.engine.hold_options")
			local options = Manager.hold_options()
			local shift = find(key_rows(section), i18n.get("key_name.left_shift"))
			find(shift.menu, string.format(i18n.get("tap_hold.picker.hold"), ""):sub(1, 4)).fn()
			helpers.assert_eq(#picked.opts.items, #options - 1, "every option but the none row the picker draws")
			for index, item in ipairs(picked.opts.items) do
				local option = options[index + 1]
				helpers.assert_eq(item.type, "action")
				helpers.assert_eq(item.id, option.id)
				helpers.assert_eq(item.label, HoldOptions.label(option, i18n.get, "linux"))
				helpers.assert_true(item.id ~= "copy" and item.id ~= "paste", "no tap action is offered for a hold")
			end
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	-- Field report of 2026-12-15 on v1.1.5: « on Right Ctrl I get the hold
	-- choices but not the tap; on AltGr I can set holds but not Shift ». The
	-- checks above read CapsLock and Left Shift only: every key of both hands,
	-- the right hand's included, opens its tap and its hold picker, and each
	-- hold offers every modifier the engine holds, Shift included
	-- (right-hand-rows-complete).
	helpers.it("offers every key a tap and every holdable modifier, right hand included (right-hand-rows-complete)", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local KeyNames = require("platform.input.keycodes.key_names")
			local modifiers = {}
			for name in pairs(require("tap_hold.engine.engine").MODIFIER_CODES) do modifiers[#modifiers + 1] = name end
			helpers.assert_true(#modifiers >= 5, "the engine holds the shared modifiers")
			local tap_prefix = string.format(i18n.get("tap_hold.picker.tap"), ""):sub(1, 4)
			local hold_prefix = string.format(i18n.get("tap_hold.picker.hold"), ""):sub(1, 4)
			local checked = 0
			for _, entry in ipairs(Manager.key_catalog()) do
				local row = find(key_rows(section), KeyNames.label(entry.key, "linux", i18n.get) .. "  :")
				helpers.assert_not_nil(row, entry.key .. " has its row")
				local tap = find(row.menu, tap_prefix)
				local hold = find(row.menu, hold_prefix)
				helpers.assert_type(tap and tap.fn, "function", entry.key .. " opens its tap picker")
				helpers.assert_type(hold and hold.fn, "function", entry.key .. " opens its hold picker")
				picked.opts = nil
				helpers.assert_eq(hold.fn(), true, entry.key .. ": the hold picker opens")
				local offered = {}
				for _, item in ipairs(picked.opts.items) do offered[item.id] = true end
				for _, modifier in ipairs(modifiers) do
					helpers.assert_true(offered[modifier], entry.key .. "'s hold offers " .. modifier)
				end
				checked = checked + 1
			end
			helpers.assert_eq(checked, #Manager.key_catalog(), "every key was checked")
			helpers.assert_eq(#calls, 0, "opening the pickers writes nothing")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	for _, receipt in ipairs({ "unoffered", "false", "nil", "throw" }) do
		helpers.it("keeps the hold picker open on a refused pick: " .. receipt .. " (tap-hold-hold-action-picker)", function()
			local calls, picked = {}, {}
			local section, Manager = build(calls, picked)
			local writer = package.loaded[WRITER]
			local set_hold = writer.set_hold
			local execute = os.execute
			local ok, err = pcall(function()
				local i18n = require("core.i18n.engine.i18n")
				if receipt == "false" then writer.set_hold = function() return false end
				elseif receipt == "nil" then writer.set_hold = function() return nil end
				elseif receipt == "throw" then writer.set_hold = function() error("controlled write failure") end end
				os.execute = function(command)
					if command:find("dialog_host.lua", 1, true) then return 1 end
					return execute(command)
				end
				local caps = find(key_rows(section), i18n.get("key_name.caps_lock"))
				find(caps.menu, string.format(i18n.get("tap_hold.picker.hold"), ""):sub(1, 4)).fn()
				helpers.assert_eq(picked.confirm(receipt == "unoffered" and "copy" or "shift"), false,
					"a refused pick returns false, so the bridge keeps the picker open")
				helpers.assert_eq(#calls, 0, "nothing is written")
			end)
			os.execute = execute
			writer.set_hold = set_hold
			restore(Manager)
			if not ok then error(err, 0) end
		end)
	end

	helpers.it("picks a tap from the catalogue, with the key itself as an option", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local shift = find(key_rows(section), i18n.get("key_name.left_shift"))
			local tap = find(shift.menu, string.format(i18n.get("tap_hold.picker.tap"), ""):sub(1, 4))
			tap.fn()
			helpers.assert_true(picked.opts.allow_native, "the key itself is offered")
			helpers.assert_eq(picked.opts.current, "copy", "Shift taps copy by default")
			local ids = {}
			for _, item in ipairs(picked.opts.items) do ids[item.id] = true end
			for _, id in ipairs({ "copy", "paste", "enter", "one_shot_shift", "open_url" }) do
				helpers.assert_true(ids[id], id .. " can be chosen")
			end
			picked.confirm("paste")
			picked.confirm("__native__")
			helpers.assert_eq(calls[1][3], "paste")
			helpers.assert_eq(calls[2][3], "", "the native pick is the empty tap")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	helpers.it("names every hold by its translated label, never by its stored id", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local alt_gr = find(key_rows(section), i18n.get("key_name.alt_gr"))
			helpers.assert_true(alt_gr ~= nil, "an AltGr row")
			helpers.assert_contains(alt_gr.title, "  /  " .. i18n.get("key_name.alt_gr"),
				"the row shows the hold's label")
			helpers.assert_nil(alt_gr.title:find("alt_gr", 1, true), "not the id the file stores")
			find(alt_gr.menu, string.format(i18n.get("tap_hold.picker.hold"), ""):sub(1, 4)).fn()
			local combo = i18n.get("key_name.ctrl") .. " + " .. i18n.get("key_name.shift")
			local offered = false
			for _, item in ipairs(picked.opts.items) do offered = offered or item.label == combo end
			helpers.assert_true(offered, "the picker offers '" .. combo .. "'")
			helpers.assert_true(#picked.opts.items > 30, "every hold option is an item")
			for _, item in ipairs(picked.opts.items) do
				helpers.assert_true(type(item.label) == "string", "every hold item has a label")
				helpers.assert_nil(item.label:find("[%w_]%+[%w_]"), "raw combination id: " .. item.label)
				helpers.assert_nil(item.label:find("_", 1, true), "raw modifier id: " .. item.label)
			end
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	helpers.it("shows a reordered combination as the hold it is, not as none", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked, '[tap_hold.keys.caps_lock]\nhold_modifier = "Shift + Ctrl"\n')
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local combo = i18n.get("key_name.ctrl") .. " + " .. i18n.get("key_name.shift")
			local caps = find(key_rows(section), i18n.get("key_name.caps_lock"))
			helpers.assert_contains(caps.title, "  /  " .. combo)
			find(caps.menu, string.format(i18n.get("tap_hold.picker.hold"), ""):sub(1, 4)).fn()
			helpers.assert_eq(picked.opts.current, "ctrl+shift", "the picker marks the option in force")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	helpers.it("has a label for every modifier of every hold in all 21 locales", function()
		local HoldOptions = require("tap_hold.engine.hold_options")
		local Json = require("core.text.engine.json")
		local Paths = require("core.fs.engine.paths")
		local picker = require("tap_hold.engine.loader").load(DEFAULTS, nil).hold_picker
		local options = HoldOptions.build(picker)
		helpers.assert_true(#options > #picker.modifiers, "the shipped picker must be read, or this proves nothing")
		local order_fh = assert(io.open(Paths.shared("core/i18n/data/locale_order.json"), "r"))
		local locales = Json.decode(order_fh:read("*a")).order
		order_fh:close()
		helpers.assert_eq(#locales, 21, "every shipped locale")
		for _, code in ipairs(locales) do
			local fh = assert(io.open(Paths.shared("core/i18n/data/locales/" .. code .. ".json"), "r"))
			local strings = Json.decode(fh:read("*a"))
			fh:close()
			local function translate(key)
				local value = strings[key]
				if type(value) ~= "string" or value == "" then error(code .. ".json lacks " .. key, 0) end
				return value
			end
			for _, option in ipairs(options) do
				local label = HoldOptions.label(option, translate, "linux")
				if option.kind == "modifier" then
					local expected = {}
					for modifier in option.id:gmatch("[^+]+") do
					expected[#expected + 1] = translate(require("platform.input.keycodes.key_names").i18n(modifier, "linux"))
				end
					helpers.assert_true(#expected >= 1, code .. ": " .. option.id .. " names at least one modifier")
					helpers.assert_eq(label, table.concat(expected, " + "), code .. ": " .. option.id)
				end
			end
		end
	end)

	helpers.it("makes a key native again from its first row", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local ctrl = find(key_rows(section), i18n.get("key_name.left_ctrl"))
			helpers.assert_true(ctrl.checked, "a configured key is ticked")
			find(ctrl.menu, i18n.get("tap_hold.action.disable")).fn()
			helpers.assert_eq(calls[1][1], "set_native")
			helpers.assert_eq(calls[1][2], "left_ctrl")
			local escape = find(key_rows(section), i18n.get("key_name.escape"))
			helpers.assert_true(not escape.checked, "an unconfigured key is not ticked")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	-- The keys sat in one undivided list in the Windows order (Engine.KEY_ORDER),
	-- with no hand; the shared key catalogue now decides the hand of each.
	helpers.it("lists the keys by hand, with a separator after Space and AltGr opening the right hand", function()
		local calls, picked = {}, {}
		local section, Manager = build(calls, picked)
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local rows = section.menu
			local function index_of(title)
				for index, row in ipairs(rows) do
					if row.title == title then return index end
				end
				return nil
			end
			local function key_index(label_key)
				local prefix = i18n.get(label_key) .. "  :"
				for index, row in ipairs(rows) do
					if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return index end
				end
				return nil
			end
			local left = index_of(i18n.section("menu.tapholds.left_hand_tap_hold"))
			local right = index_of(i18n.section("menu.tapholds.right_hand_tap_hold"))
			helpers.assert_not_nil(left, "the « Main gauche (tap / hold) » header")
			helpers.assert_not_nil(right, "the « Main droite (tap / hold) » header")
			local space = key_index("key_name.space")
			helpers.assert_true(space ~= nil and space > left and space < right, "Space is a left-hand key")
			helpers.assert_eq(space, right - 2, "Space is the last left-hand key")
			helpers.assert_true(rows[space + 1].title == "-" or rows[space + 1].separator == true,
				"a separator follows the last left-hand key")
			helpers.assert_eq(key_index("key_name.alt_gr"), right + 1, "AltGr is the first right-hand key")
			helpers.assert_true(key_index("key_name.enter") > right, "Enter is a right-hand key")
			-- The Menu key follows Right Ctrl, its place on the keyboard
			-- (copilot-key-row), and the right hand ends with why the Copilot key
			-- is no key here (copilot-key-reason): it arrives as Super, Shift and
			-- F23, and this engine resolves one evdev key per tap-hold.
			helpers.assert_eq(key_index("key_name.context_menu"), key_index("key_name.right_ctrl") + 1,
				"the Menu key follows Right Ctrl")
			helpers.assert_nil(key_index("key_name.copilot"), "the Copilot key has no row on Linux")
			local hint = index_of(i18n.get("menu.tapholds.copilot_key_linux_reason"))
			helpers.assert_not_nil(hint, "the Copilot key reason is listed")
			helpers.assert_true(hint > key_index("key_name.delete"), "after the last right-hand key")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)

end)




-- The expected captions and visibility are handwritten in the independent corpus.
helpers.describe("declared per-key native command", function()
	for _, configured in ipairs({ true, false }) do
		helpers.it("keeps configured=" .. tostring(configured) .. " availability (tap-hold-key-native)", function()
			local calls, picked = {}, {}
			local section, Manager = build(calls, picked)
			local ok, err = pcall(function()
				local i18n = require("core.i18n.engine.i18n")
				local key = configured and "left_ctrl" or "escape"
				local parent = assert(find(key_rows(section), i18n.get("key_name." .. key)))
				local row = parent.menu[1]
				helpers.assert_eq(row.title, i18n.get("tap_hold.action.disable"))
				helpers.assert_eq(row.disabled == true, not configured)
				helpers.assert_eq(parent.menu[2].title, "-", "the native separator retains its position")
				helpers.assert_eq(#calls, 0, "building does not mutate")
				row.fn()
				helpers.assert_eq(#calls, configured and 1 or 0, "disabled callbacks do not mutate")
				if configured then helpers.assert_eq(calls[1], { "set_native", "left_ctrl" }) end
			end)
			restore(Manager)
			if not ok then error(err, 0) end
		end)
	end

	helpers.it("reads its actual shared caption and retains its selected key (tap-hold-key-native)", function()
		local definition = require("menu.engine.manifest_menu").get_array("tap_hold_key_native_commands")
		local previous = definition[1].i18n
		definition[1].i18n = "menu.shortcuts.title"
		local Manager
		local ok, err = pcall(function()
			local calls, picked = {}, {}
			local section
			section, Manager = build(calls, picked)
			local i18n = require("core.i18n.engine.i18n")
			local ctrl = assert(find(key_rows(section), i18n.get("key_name.left_ctrl")))
			helpers.assert_eq(ctrl.menu[1].title, i18n.get("menu.shortcuts.title"))
			ctrl.menu[1].fn()
			helpers.assert_eq(calls[1], { "set_native", "left_ctrl" })
		end)
		definition[1].i18n = previous
		if Manager then restore(Manager) end
		if not ok then error(err, 0) end
	end)

	helpers.it("replays the independent platform captions and states in all 21 locales (tap-hold-key-native)", function()
		local Json = require("core.text.engine.json")
		local Paths = require("core.fs.engine.paths")
		local function read_json(relative)
			local file = assert(io.open(Paths.shared(relative), "r"))
			local text = file:read("*a")
			file:close()
			return Json.decode(text)
		end
		local corpus = read_json("tests/corpus/menus/tap_hold_key_native.json")
		local locales = read_json("core/i18n/data/locale_order.json").order
		helpers.assert_eq(#locales, 21)
		for _, code in ipairs(locales) do
			local strings = read_json("core/i18n/data/locales/" .. code .. ".json")
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				local renderer = assert(require("menu.engine.renderer").new({
					platform = platform,
					manifest_path = function() return Paths.shared("menu/data/menu_manifest.json") end,
					json_decode = Json.decode,
					i18n = { get = function(key) return assert(strings[key], code .. ": " .. key) end,
						section = function(key) return assert(strings[key], code .. ": " .. key) end },
					logger = { error = function() end, warn = function() end, debug = function() end },
				}))
				for _, state in ipairs(corpus.states) do
					local calls = {}
					local rows = renderer.build(corpus.section, "TapHolds", {}, {}, {
						commands = {
							tap_hold_key_native = function() calls[#calls + 1] = "tap_hold_key_native"; return true end,
							tap_hold_key_no_action = function() calls[#calls + 1] = "tap_hold_key_no_action"; return true end,
						},
						state_getters = { tap_hold_key_configured = function() return state.configured end },
					})
					local expected = corpus.variants[platform == "hs" and 2 or 1]
					helpers.assert_eq(#rows, 1, code .. ": " .. platform .. " hides the other platform variant")
					helpers.assert_eq(rows[1].title, strings[expected.label_key])
					helpers.assert_true(type(strings[expected.label_key]) == "string" and strings[expected.label_key] ~= "")
					helpers.assert_eq(rows[1].disabled == true, state.disabled)
					helpers.assert_eq(#calls, 0)
				end
			end
		end
	end)
end)




helpers.describe("tap-dance rows derive from the shared maximum (tap-dance-max)", function()
	helpers.it("draws one tap row per count and one hold row per number of taps before it", function()
		local section, Manager = build({}, {})
		local ok, err = pcall(function()
			local i18n = require("core.i18n.engine.i18n")
			local rows = assert(find(key_rows(section), i18n.get("key_name.left_shift"))).menu
			local function caption(key, taps)
				return i18n.get(key):gsub("%%s", function() return tostring(taps) end, 1):gsub("%%s.*$", "")
			end
			local first = #rows - DANCE_ROWS
			for count = 2, MAX_TAPS do
				local tap, hold = rows[first + count - 1], rows[first + MAX_TAPS - 1 + count - 1]
				local tap_text, hold_text = caption("menu.tapholds.key_dance_tap", count), caption("menu.tapholds.key_dance_hold", count - 1)
				helpers.assert_eq(tap.title:sub(1, #tap_text), tap_text)
				helpers.assert_eq(hold.title:sub(1, #hold_text), hold_text)
				helpers.assert_type(tap.fn, "function", "the row opens the picker of its slot")
				helpers.assert_type(hold.fn, "function", "the row opens the picker of its slot")
			end
			helpers.assert_eq(#rows, 9 + DANCE_ROWS, "no warning on a key pressed once at a time")
			local space = assert(find(key_rows(section), i18n.get("key_name.space"))).menu
			helpers.assert_eq(#space, 10 + DANCE_ROWS)
			helpers.assert_eq(space[10].title, i18n.get("menu.tapholds.key_dance_risk"), "the warning stands above the choice")
			helpers.assert_true(space[10].disabled == true, "and is no command")
		end)
		restore(Manager)
		if not ok then error(err, 0) end
	end)
end)




helpers.describe("declared native command reaches the actual Linux writer", function()
	helpers.it("preserves classified refusal and retries through its retained native owner (tap-hold-key-native)", function()
		local _, Manager = build({}, {})
		package.loaded[WRITER] = nil
		local Writer = require(WRITER)
		local path = os.tmpname()
		local reloads, refreshes, notices = 0, 0, 0
		local previous_execute = os.execute
		local function write(text)
			local file = assert(io.open(path, "w"))
			file:write(text)
			file:close()
		end
		local function read()
			local file = assert(io.open(path, "r"))
			local text = file:read("*a")
			file:close()
			return text
		end
		local ok, err = pcall(function()
			Writer.init({ path = path,
				reload = function() reloads = reloads + 1; return true end,
				is_tap_action = function() return true end,
				canonical_hold = function() return nil end })
			os.execute = function(command)
				if command:find("dialog_host.lua' --error", 1, true) then notices = notices + 1; return 1 end
				return previous_execute(command)
			end
			local items = helpers.load_module("menu.ui.builder.builder").build({
				_version = "test", on_quit = function() end, tap_holds = Manager,
				on_menu_changed = function() refreshes = refreshes + 1 end,
			})
			local i18n = require("core.i18n.engine.i18n")
			local section = assert(find(items, i18n.get("menu.tapholds.title")))
			local ctrl = assert(find(key_rows(section), i18n.get("key_name.left_ctrl")))
			local callback = ctrl.menu[1].fn
			local malformed = "[tap_hold.keys.left_ctrl\n"
			write(malformed)
			helpers.assert_nil(callback(), "the original Linux notification callback has no owner receipt")
			helpers.assert_eq(read(), malformed, "actual classified refusal preserves source bytes")
			helpers.assert_eq(reloads, 0, "refusal cannot reach reload")
			helpers.assert_eq(refreshes, 1, "existing refresh behavior survives refusal")
			helpers.assert_eq(notices, 1, "native refusal still reaches its error owner")
			write('[tap_hold]\nenabled = true\n[tap_hold.keys.left_ctrl]\ntap_action = "copy"\nhold_modifier = "ctrl"\n[tap_hold.keys.left_shift]\ntap_action = "paste"\nhold_modifier = "shift"\n[future]\nkeep = "neighbour"\n')
			helpers.assert_nil(callback(), "success retains the original callback return policy")
			local document = assert(require("core.text.engine.toml_codec").decode(read()))
			helpers.assert_eq(document.tap_hold.keys.left_ctrl.tap_action, "")
			helpers.assert_eq(document.tap_hold.keys.left_ctrl.hold_modifier, "")
			helpers.assert_eq(document.tap_hold.keys.left_shift.tap_action, "paste", "other key remains untouched")
			helpers.assert_eq(document.future.keep, "neighbour", "future neighbour remains untouched")
			helpers.assert_eq(reloads, 1, "retry reaches the configured reload owner once")
			helpers.assert_eq(refreshes, 2)
			helpers.assert_eq(notices, 1)
		end)
		os.execute = previous_execute
		Writer._reset_for_test()
		restore(Manager)
		os.remove(path)
		if not ok then error(err, 0) end
	end)
end)




helpers.describe("declared complete per-key head", function()
	local function with_head(mutate, body)
		local declaration = require("menu.engine.manifest_menu").get_array("tap_hold_key_head")
		local saved = {}
		for index, row in ipairs(declaration) do
			saved[index] = {}
			for key, value in pairs(row) do saved[index][key] = value end
		end
		local Manager
		local ok, err = pcall(function()
			if mutate then mutate(declaration) end
			local calls, picked, section = {}, {}, nil
			section, Manager = build(calls, picked)
			local i18n = require("core.i18n.engine.i18n")
			local key = assert(find(key_rows(section), i18n.get("key_name.left_shift")))
			body(key.menu, calls, picked, i18n)
		end)
		for index = #declaration, 1, -1 do declaration[index] = nil end
		for index, row in ipairs(saved) do declaration[index] = row end
		if Manager then restore(Manager) end
		if not ok then error(err, 0) end
	end

	helpers.it("retains actual picker and hold writer behind shared order (tap-hold-key-head)", function()
		with_head(nil, function(rows, calls, picked, i18n)
			helpers.assert_eq(#rows, 9 + DANCE_ROWS, "four declared head rows, a separator, the delay row and its reset, then the tap-dance separator, header and slots")
			helpers.assert_eq(rows[1].title, i18n.get("tap_hold.action.disable"))
			helpers.assert_eq(rows[2].title, "-")
			helpers.assert_true(type(rows[3].fn) == "function" and rows[3].menu == nil)
			helpers.assert_true(type(rows[4].fn) == "function" and rows[4].menu == nil)
			rows[3].fn()
			helpers.assert_eq(picked.opts.current, "copy")
			picked.confirm("paste")
			helpers.assert_eq(calls[1], { "set_tap", "left_shift", "paste" })
			rows[4].fn()
			helpers.assert_eq(picked.opts.presentation_id, "tap_hold_hold_action")
			helpers.assert_eq(picked.opts.current, "shift")
			picked.confirm("nav")
			helpers.assert_eq(calls[2], { "set_hold", "left_shift", "layer", "nav" })
		end)
	end)

	helpers.it("follows declared Tap/Hold order with original payload (tap-hold-key-head)", function()
		with_head(function(rows) rows[3], rows[4] = rows[4], rows[3] end, function(rows, calls, picked)
			helpers.assert_eq(rows[2].title, "-")
			helpers.assert_type(rows[3].fn, "function")
			helpers.assert_type(rows[4].fn, "function")
			rows[3].fn()
			helpers.assert_eq(picked.opts.presentation_id, "tap_hold_hold_action", "the hold row comes first")
			rows[4].fn()
			helpers.assert_eq(picked.opts.current, "copy")
			helpers.assert_eq(#calls, 0, "opening a picker does not write")
		end)
	end)

	helpers.it("reads declared caption and selected getter without redirecting callback (tap-hold-key-head)", function()
		with_head(function(rows)
			rows[3].i18n, rows[3].caption_getter = "tap_hold.picker.hold", "tap_hold_key_hold_caption"
		end, function(rows, _, picked, i18n)
			helpers.assert_eq(rows[3].title, string.format(i18n.get("tap_hold.picker.hold"), i18n.get("key_name.shift")))
			rows[3].fn()
			helpers.assert_eq(picked.opts.current, "copy")
		end)
	end)

	helpers.it("hides declared tap row without dropping hold payload (tap-hold-key-head)", function()
		with_head(function(rows) rows[3].platforms = { "ahk" } end, function(rows, calls, picked, i18n)
			helpers.assert_eq(#rows, 8 + DANCE_ROWS)
			helpers.assert_eq(rows[2].title, "-")
			helpers.assert_eq(rows[3].title, string.format(i18n.get("tap_hold.picker.hold"), i18n.get("key_name.shift")))
			rows[3].fn()
			picked.confirm("nav")
			helpers.assert_eq(calls[1], { "set_hold", "left_shift", "layer", "nav" })
		end)
	end)

	helpers.it("replays full platform projection and literal captions in all 21 locales (tap-hold-key-head)", function()
		local Json, Paths = require("core.text.engine.json"), require("core.fs.engine.paths")
		local function read(relative)
			local file = assert(io.open(Paths.shared(relative), "r"))
			local text = file:read("*a"); file:close()
			return Json.decode(text)
		end
		local corpus, locales = read("tests/corpus/menus/tap_hold_key_head.json"), read("core/i18n/data/locale_order.json").order
		helpers.assert_eq(#locales, 21)
		for _, code in ipairs(locales) do
			local strings = read("core/i18n/data/locales/" .. code .. ".json")
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				local renderer = assert(require("menu.engine.renderer").new({ platform = platform,
					manifest_path = function() return Paths.shared("menu/data/menu_manifest.json") end,
					json_decode = Json.decode, i18n = { get = function(key) return assert(strings[key]) end,
						section = function(key) return assert(strings[key]) end },
					logger = { error = function() end, warn = function() end, debug = function() end } }))
				for _, configured in ipairs({ false, true }) do
					local calls = {}
					local rows = renderer.template_rows(corpus.section, {
						tap_hold_key_native = function() calls[#calls + 1] = "native"; return true end,
						tap_hold_key_no_action = function() calls[#calls + 1] = "none"; return true end,
						tap_hold_key_tap = function() calls[#calls + 1] = "tap"; return true end,
						tap_hold_key_hold_action = function() calls[#calls + 1] = "hold"; return true end,
					}, { tap_hold_key_configured = function() return configured end,
						tap_hold_key_tap_caption = function() return "copy 100%" end,
						tap_hold_key_hold_caption = function() return "Ctrl / {}" end }, {})
					local expected = corpus.platforms[platform]
					helpers.assert_eq(#rows, 4, code .. ": " .. platform)
					helpers.assert_eq(rows[1].label, strings[platform == "hs" and "menu.tapholds.nothing_tap_hold" or "tap_hold.action.disable"])
					helpers.assert_eq(rows[1].disabled == true, not configured)
					helpers.assert_true(rows[2].separator)
					helpers.assert_eq(rows[3].label, string.format(strings[expected.tap_label], "copy 100%"))
					helpers.assert_eq(rows[4].label, string.format(strings[expected.hold_label], "Ctrl / {}"))
					helpers.assert_eq(type(rows[3][expected.tap_kind]), expected.tap_kind == "action" and "function" or "table")
					helpers.assert_eq(type(rows[4][expected.hold_kind]), expected.hold_kind == "action" and "function" or "table")
					helpers.assert_eq(#calls, 0)
					configured = false
					helpers.assert_eq(rows[1].action(), false, "included retained callback rechecks the original gate")
					helpers.assert_eq(#calls, 0)
				end
			end
		end
	end)

	for _, mutation in ipairs({ "missing include", "cyclic include", "missing caption getter", "non-callable caption getter", "non-string caption", "missing hold command" }) do
		helpers.it("refuses " .. mutation .. " as a complete template (tap-hold-key-head)", function()
			local renderer = require("menu.engine.manifest_menu")
			local head = renderer.get_array("tap_hold_key_head")
			local include, getter = head[1].section, head[3].caption_getter
			local commands = { tap_hold_key_native = function() end, tap_hold_key_tap = function() end,
				tap_hold_key_hold_action = function() end }
			local getters = { tap_hold_key_configured = function() return true end,
				tap_hold_key_tap_caption = function() return "Tap" end, tap_hold_key_hold_caption = function() return "Hold" end }
			local children = {}
			if mutation == "missing include" then head[1].section = "absent_child_template" end
			if mutation == "cyclic include" then head[1].section = "tap_hold_key_head" end
			if mutation == "missing caption getter" then head[3].caption_getter = "absent_getter" end
			if mutation == "non-callable caption getter" then getters.tap_hold_key_tap_caption = 42 end
			if mutation == "non-string caption" then getters.tap_hold_key_tap_caption = function() return 42 end end
			if mutation == "missing hold command" then commands.tap_hold_key_hold_action = nil end
			local ok, err = pcall(function()
				helpers.assert_nil(renderer.template_rows("tap_hold_key_head", commands, getters, children))
			end)
			head[1].section, head[3].caption_getter = include, getter
			if not ok then error(err, 0) end
		end)
	end
end)




helpers.describe("declared complete per-key delay tail", function()
	helpers.it("replays handwritten delay projection and inherited state in all 21 locales (tap-hold-key-delay)", function()
		local Json, Paths = require("core.text.engine.json"), require("core.fs.engine.paths")
		local function read(relative)
			local file = assert(io.open(Paths.shared(relative), "r"))
			local value = Json.decode(file:read("*a")); file:close(); return value
		end
		local corpus = read("tests/corpus/menus/tap_hold_key_delay.json")
		local locales = read("core/i18n/data/locale_order.json").order
		helpers.assert_eq(#locales, 21)
		for _, code in ipairs(locales) do
			local strings = read("core/i18n/data/locales/" .. code .. ".json")
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				for _, inherited in ipairs({ false, true }) do
					local renderer = assert(require("menu.engine.renderer").new({ platform = platform,
						manifest_path = function() return Paths.shared("menu/data/menu_manifest.json") end,
						json_decode = Json.decode, i18n = { get = function(key) return assert(strings[key]) end,
							section = function(key) return assert(strings[key]) end },
						logger = { error = function() end, warn = function() end, debug = function() end } }))
					local calls = {}
					local commands = {
						tap_hold_key_native = function() return true end,
						tap_hold_key_no_action = function() return true end,
						tap_hold_key_tap = function() return true end,
						tap_hold_key_hold_action = function() return true end,
						tap_hold_key_delay = function() calls[#calls + 1] = "set" end,
						tap_hold_key_delay_use_global = function() calls[#calls + 1] = "reset"; return true end,
					}
					local getters = {
						tap_hold_key_configured = function() return true end,
						tap_hold_key_tap_caption = function() return "copy 100%" end,
						tap_hold_key_hold_caption = function() return "Ctrl / {}" end,
						tap_hold_key_delay_caption = function() return "1,5 s" end,
						tap_hold_key_global_delay_caption = function() return "200 ms" end,
						tap_hold_key_delay_is_global = function() return inherited end,
						tap_hold_key_delay_has_override = function() return not inherited end,
						tap_hold_key_takes_dance = function() return true end,
						tap_hold_key_lacks_dance = function() return false end,
						tap_hold_key_dance_is_risky = function() return false end,
					}
					local rows = assert(renderer.template_rows(corpus.complete_section, commands, getters, {
						tap_hold_key_hold = {},
						-- The driver draws the tap-dance slots after the delay; no row
						-- here, so the corpus counts only the declared ones.
						tap_hold_key_dance_slots = function() return {} end,
					}))
					local expected = corpus.platforms[platform]
					helpers.assert_eq(#rows, expected.key_rows, code .. ": " .. platform)
					helpers.assert_eq(#calls, 0, "construction never invokes native mutations")
					local row = rows[expected.delay_index]
					helpers.assert_eq(row.label, string.format(strings["menu.tapholds.key_tap_delay"], "1,5 s"))
					helpers.assert_nil(row.items, "the delay row opens no submenu")
					helpers.assert_nil(row.submenu, "the delay row opens no submenu")
					helpers.assert_type(row.action, "function", "clicking the delay row opens the prompt")
					helpers.assert_nil(row.action(), "original notification callback has no receipt")
					helpers.assert_eq(calls, { "set" })
					do
						helpers.assert_true(rows[5].separator, "a separator precedes the delay on every platform")
						local reset = rows[expected.delay_index + 1]
						helpers.assert_eq(reset.label, string.format(strings["menu.tapholds.key_tap_delay_use_global"], "200 ms"))
						helpers.assert_eq(reset.checked == true, inherited)
						helpers.assert_eq(reset.disabled == true, inherited)
						inherited = true
						helpers.assert_eq(reset.action(), false, "retained reset rechecks declared readiness")
						helpers.assert_eq(calls, { "set" })
						inherited = false
						helpers.assert_eq(reset.action(), true, "the same native callback can retry")
						helpers.assert_eq(calls, { "set", "reset" })
					end
				end
			end
		end
	end)

	helpers.it("actual Linux provider follows delay caption and platform mutations (tap-hold-key-delay)", function()
		local declaration = require("menu.engine.manifest_menu").get_array("tap_hold_key_delay_tail")
		local group = declaration[2]
		local caption, getter, platforms = group.i18n, group.caption_getter, group.platforms
		local Manager
		local ok, err = pcall(function()
			group.i18n, group.caption_getter = "tap_hold.picker.hold", "tap_hold_key_hold_caption"
			local section, current = build({}, {})
			Manager = current
			local i18n = require("core.i18n.engine.i18n")
			local key = assert(find(key_rows(section), i18n.get("key_name.left_shift")))
			helpers.assert_eq(key.menu[6].title, string.format(i18n.get("tap_hold.picker.hold"), i18n.get("key_name.shift")))
			helpers.assert_nil(key.menu[6].menu, "the delay row is a command, not a submenu")
			helpers.assert_type(key.menu[6].fn, "function", "caption retains original dialog owner")
			restore(Manager); Manager = nil
			group.platforms = { "hs" }
			section, Manager = build({}, {})
			key = assert(find(key_rows(section), i18n.get("key_name.left_shift")))
			helpers.assert_eq(#key.menu, 8 + DANCE_ROWS, "shared absence policy hides the delay row, not the separator and the reset")
		end)
		group.i18n, group.caption_getter, group.platforms = caption, getter, platforms
		if Manager then restore(Manager) end
		if not ok then error(err, 0) end
	end)

	helpers.it("actual delay callback preserves malformed-source refusal and retry (tap-hold-key-delay)", function()
		local _, Manager = build({}, {})
		package.loaded[WRITER] = nil
		local Writer = require(WRITER)
		local path = Manager.user_path()
		local reloads, refreshes, notices = 0, 0, 0
		local TextPrompt = require("core.ui.ui.text_prompt")
		local previous_ask, previous_ask_async, previous_execute = TextPrompt.ask, TextPrompt.ask_async, os.execute
		local answer, prompts, during_prompt, outcome = "375", {}, nil, nil
		local function write(text) local file = assert(io.open(path, "w")); file:write(text); file:close() end
		local function read() local file = assert(io.open(path, "r")); local text = file:read("*a"); file:close(); return text end
		local ok, err = pcall(function()
			Writer.init({ path = path, reload = function() reloads = reloads + 1; return Manager.reload() end,
				is_tap_action = function() return true end, canonical_hold = function() return nil end })
			-- The delay prompt is asynchronous (own-fields-async-prompts): the row
			-- opens it, and the answer's continuation reports the commit.
			TextPrompt.ask = function() error("the delay prompt must not block the daemon's loop", 0) end
			TextPrompt.ask_async = function(title, prompt, initial, _, _, on_answer)
				prompts[#prompts + 1] = { title, prompt, initial }
				if during_prompt then write(during_prompt); during_prompt = nil end
				outcome = on_answer(answer)
				return true
			end
			os.execute = function(command)
				if command:find("dialog_host.lua' --error", 1, true) then notices = notices + 1; return 1 end
				return previous_execute(command)
			end
			local items = helpers.load_module("menu.ui.builder.builder").build({ _version = "test",
				on_quit = function() end, tap_holds = Manager, is_paused = function() return false end,
				on_menu_changed = function() refreshes = refreshes + 1 end })
			local i18n = require("core.i18n.engine.i18n")
			local section = assert(find(items, i18n.get("menu.tapholds.title")))
			local ctrl = assert(find(key_rows(section), i18n.get("key_name.left_ctrl")))
			helpers.assert_nil(ctrl.menu[6].menu, "the delay row opens the prompt itself")
			local row_callback = ctrl.menu[6].fn
			local function callback()
				helpers.assert_eq(row_callback(), true, "the row opens the dialog")
				return outcome
			end
			local malformed = "[tap_hold.keys.left_ctrl\n"
			during_prompt = malformed
			helpers.assert_eq(callback(), false, "refused native duration has an explicit refusal receipt")
			helpers.assert_eq(read(), malformed, "native classification refuses before publication")
			helpers.assert_eq(reloads, 0)
			helpers.assert_eq(refreshes, 1, "existing refusal refresh is retained")
			helpers.assert_eq(notices, 1)
			write('[tap_hold]\nenabled = true\n[tap_hold.keys.left_ctrl]\ntime_activation_seconds = 0.2\n[tap_hold.keys.left_shift]\ntime_activation_seconds = 0.4\n[future]\nkeep = "neighbour"\n')
			helpers.assert_eq(Manager.reload(), true, "the repaired source is the current editable configuration")
			helpers.assert_eq(callback(), true, "only durable native acceptance acknowledges the chosen delay")
			local document = assert(require("core.text.engine.toml_codec").decode(read()))
			helpers.assert_eq(document.tap_hold.keys.left_ctrl.time_activation_seconds, 0.375)
			helpers.assert_eq(document.tap_hold.keys.left_shift.time_activation_seconds, 0.4)
			helpers.assert_eq(document.future.keep, "neighbour")
			helpers.assert_eq(reloads, 1)
			helpers.assert_eq(refreshes, 2)
			helpers.assert_eq(#prompts, 2)
			local stable = read()
			answer = nil; callback()
			helpers.assert_eq(read(), stable, "cancellation is side-effect free")
			answer = "-1"; callback()
			helpers.assert_eq(read(), stable, "invalid delay is side-effect free")
			helpers.assert_eq(reloads, 1)
			helpers.assert_eq(refreshes, 2)
			helpers.assert_eq(notices, 2)
			-- A blank answer removes the key's own delay, so the global delay
			-- applies again (maintainer decision of 2026-11-22, PCK-13 for overrides).
			local global_ms = tostring(math.floor(Manager.global_seconds() * 1000 + 0.5))
			helpers.assert_true(prompts[#prompts][2]:find(global_ms, 1, true) ~= nil, "the hint names the global delay")
			answer = "  "
			helpers.assert_eq(callback(), true, "a blank answer removes the key's own delay")
			document = assert(require("core.text.engine.toml_codec").decode(read()))
			local own = document.tap_hold.keys.left_ctrl
			helpers.assert_nil(own and own.time_activation_seconds, "the key keeps no delay of its own")
			helpers.assert_eq(document.tap_hold.keys.left_shift.time_activation_seconds, 0.4)
			helpers.assert_eq(document.future.keep, "neighbour")
			helpers.assert_eq(notices, 2, "a blank answer is no refusal")
		end)
		TextPrompt.ask, TextPrompt.ask_async, os.execute = previous_ask, previous_ask_async, previous_execute
		Writer._reset_for_test(); os.remove(path); restore(Manager)
		if not ok then error(err, 0) end
	end)
end)

