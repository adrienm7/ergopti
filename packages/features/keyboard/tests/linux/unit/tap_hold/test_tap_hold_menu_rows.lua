--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_rows.lua

--- ==============================================================================
--- MODULE: Linux Tap-Holds Submenu, what each row says
--- DESCRIPTION:
--- One row per key with its tap, hold and delay: the captions of a configured
--- key, of a native one and of a disabled one, the delays typed or inherited,
--- the timing rows and the two hands.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keyboard.tap_hold_menu_fixture")
local T = Fixture.text

--- The caption rows of one key's submenu.
local function key_rows(world, key_id)
	local row = Fixture.key_row(world, key_id)
	return row, row.menu
end

--- The title of a key's parent row.
local function title_of(world, key_id)
	return (Fixture.key_row(world, key_id).title:gsub("^.-  :  ", ""))
end

--- The rows built over one key configured as `entry`.
local function with_key(entry, body, spec)
	spec = spec or {}
	spec.keys = { escape = entry }
	Fixture.with_menu(spec, body)
end

local function hold_label(id)
	return require("platform.input.keycodes.key_names").combo_label(id, "linux", require("core.i18n.engine.i18n").get)
end

helpers.describe("tap_hold (linux): the submenu's key rows", function()
	helpers.it("shows a configured key's tap and hold, checked, and opens its parts", function()
		with_key({ tap_action = "copy", hold_modifier = "ctrl" }, function(world)
			local parent, rows = key_rows(world, "escape")
			helpers.assert_eq(parent.checked, true)
			local copy = T("sg_actions.copy")
			helpers.assert_eq(title_of(world, "escape"), copy .. "  /  " .. hold_label("ctrl"))
			helpers.assert_eq(rows[3].title, T("tap_hold.picker.tap", copy))
			helpers.assert_eq(rows[4].title, T("tap_hold.picker.hold", hold_label("ctrl")))
		end)
	end)

	helpers.it("shows a key with nothing set as native, unchecked", function()
		with_key(nil, function(world)
			local parent, rows = key_rows(world, "escape")
			helpers.assert_nil(parent.checked)
			helpers.assert_eq(title_of(world, "escape"), "—")
			helpers.assert_eq(rows[3].title, T("tap_hold.picker.tap", T("tap_hold.tap.none")))
			helpers.assert_eq(rows[4].title, T("tap_hold.picker.hold", T("tap_hold.hold.none")))
		end)
	end)

	helpers.it("shows a key switched off as native, whatever it carries", function()
		with_key({ tap_action = "copy", hold_modifier = "ctrl", enabled = false }, function(world)
			helpers.assert_nil(Fixture.key_row(world, "escape").checked)
			helpers.assert_eq(title_of(world, "escape"), "—")
			helpers.assert_eq(Fixture.key_row(world, "escape").menu[3].title,
				T("tap_hold.picker.tap", T("tap_hold.tap.none")))
		end)
	end)

	helpers.it("shows a tap alone and a hold alone as configured", function()
		with_key({ tap_action = "paste" }, function(world)
			helpers.assert_eq(title_of(world, "escape"), T("sg_actions.paste") .. "  /  " .. T("tap_hold.hold.none"))
			helpers.assert_eq(Fixture.key_row(world, "escape").checked, true)
		end)
		with_key({ hold_layer = "nav" }, function(world)
			helpers.assert_eq(title_of(world, "escape"), T("tap_hold.tap.none") .. "  /  " .. T("tap_hold.hold.nav_layer"))
			helpers.assert_eq(Fixture.key_row(world, "escape").checked, true)
		end)
	end)

	helpers.it("reads a layer before a modifier, and an unknown modifier as no hold", function()
		with_key({ hold_modifier = "ctrl", hold_layer = "nav" }, function(world)
			helpers.assert_eq(Fixture.key_row(world, "escape").menu[4].title,
				T("tap_hold.picker.hold", T("tap_hold.hold.nav_layer")))
		end)
		with_key({ hold_modifier = "ctrl", hold_layer = "" }, function(world)
			helpers.assert_eq(Fixture.key_row(world, "escape").menu[4].title, T("tap_hold.picker.hold", hold_label("ctrl")))
		end)
		with_key({ hold_modifier = "nope" }, function(world)
			helpers.assert_eq(title_of(world, "escape"), "—")
		end)
		-- A layer nobody declares is no hold, even beside a modifier.
		with_key({ hold_modifier = "ctrl", hold_layer = "nope" }, function(world)
			helpers.assert_eq(title_of(world, "escape"), "—")
		end)
	end)
end)

helpers.describe("tap_hold (linux): the names and delays of the key rows", function()
	helpers.it("names an action from the catalogue, the gestures or its own id", function()
		local gestures = { get_action_label = function(id)
			if id == "own_action" then return "Mon action" end
			if id == "blank" then return "" end
			if id == "broken" then error("no label") end
			return 42
		end }
		local function shown(action, with)
			local seen
			with_key({ tap_action = action }, function(world) seen = title_of(world, "escape") end,
				{ ctx = with and { gestures = gestures } or nil })
			return (seen:gsub("  /  .*$", ""))
		end
		helpers.assert_eq(shown("own_action", true), "Mon action")
		helpers.assert_eq(shown("blank", true), "blank")
		helpers.assert_eq(shown("broken", true), "broken")
		helpers.assert_eq(shown("numbered", true), "numbered")
		helpers.assert_eq(shown("own_action", false), "own_action")
		helpers.assert_eq(shown("copy", true), T("sg_actions.copy"), "the catalogue's name comes first")
	end)

	helpers.it("captions a key's delay as the global one until it has its own", function()
		with_key({ tap_action = "copy", time_activation_seconds = 0.35 }, function(world)
			local rows = Fixture.key_row(world, "escape").menu
			helpers.assert_eq(rows[6].title,
				T("menu.tapholds.key_tap_delay", T("menu.tapholds.key_tap_delay_inherited", "200 ms")))
			helpers.assert_eq(rows[7].checked, true)
			helpers.assert_eq(rows[7].disabled, true, "no delay of its own to remove")
			rows[6].fn()
			helpers.assert_eq(world.dialogs.prompts[1].default, "200")
		end)
		with_key({ tap_action = "copy", time_activation_seconds = 0.35 }, function(world)
			local rows = Fixture.key_row(world, "escape").menu
			helpers.assert_eq(rows[6].title, T("menu.tapholds.key_tap_delay", "350 ms"))
			helpers.assert_true(rows[7].checked ~= true)
			helpers.assert_true(rows[7].disabled ~= true, "its own delay can be removed")
			helpers.assert_eq(rows[7].title, T("menu.tapholds.key_tap_delay_use_global", "200 ms"))
			rows[6].fn()
			helpers.assert_eq(world.dialogs.prompts[1].default, "350")
		end, { own_delay = { escape = true } })
		with_key({ tap_action = "copy" }, function(world)
			helpers.assert_eq(Fixture.key_row(world, "escape").menu[6].title,
				T("menu.tapholds.key_tap_delay", "0 ms"), "an own delay that is no number reads as zero")
		end, { own_delay = { escape = true } })
	end)

	helpers.it("rounds seconds to the nearest millisecond", function()
		with_key({ tap_action = "copy", time_activation_seconds = 0.2996 }, function(world)
			helpers.assert_eq(Fixture.key_row(world, "escape").menu[6].title,
				T("menu.tapholds.key_tap_delay", "300 ms"))
			helpers.assert_true(Fixture.find(world.rows, T("menu.tapholds.tap_hold_title", "200 ms")) ~= nil,
				"the global row reads 200 ms")
		end, { own_delay = { escape = true }, global_seconds = 0.1996 })
	end)

	helpers.it("warns on a key often pressed several times in a row only", function()
		local risk = T("menu.tapholds.key_dance_risk")
		Fixture.with_menu({ risky = { escape = true } }, function(world)
			helpers.assert_true(Fixture.find(Fixture.key_row(world, "escape").menu, risk) ~= nil)
			helpers.assert_nil(Fixture.find(Fixture.key_row(world, "tab").menu, risk))
		end)
	end)
end)

helpers.describe("tap_hold (linux): the submenu around the keys", function()
	helpers.it("lists the hands under their headers and ends the right one with the Copilot reason", function()
		Fixture.with_menu({}, function(world)
			local at = {}
			for index, row in ipairs(world.rows) do at[row.title] = at[row.title] or index end
			local left = at["— " .. T("menu.tapholds.left_hand_tap_hold") .. " —"]
			local right = at["— " .. T("menu.tapholds.right_hand_tap_hold") .. " —"]
			local reason = at[T("menu.tapholds.copilot_key_linux_reason")]
			helpers.assert_true(left and right and reason, "both headers and the reason")
			local function row_of(key_id)
				local row = Fixture.key_row(world, key_id)
				for index, other in ipairs(world.rows) do if other == row then return index end end
			end
			helpers.assert_true(row_of("escape") > left and row_of("escape") < right, "Escape is a left key")
			helpers.assert_true(row_of("enter") > right and row_of("enter") < reason, "Enter is a right key")
			helpers.assert_eq(world.entry.checked, true, "the parent row ticks while the feature is on")
		end)
		Fixture.with_menu({ feature = false }, function(world)
			helpers.assert_true(world.entry.checked ~= true)
		end)
	end)

	helpers.it("lets the menu context enrich a section header", function()
		Fixture.with_menu({ ctx = { section_label = function(key) return "» " .. key end } }, function(world)
			helpers.assert_true(Fixture.find(world.rows, "— » menu.tapholds.left_hand_tap_hold") ~= nil
				or Fixture.find(world.rows, "» menu.tapholds.left_hand_tap_hold") ~= nil,
				"the context's header wording is used")
		end)
	end)

	helpers.it("captions the global delay, the sticky delay and the lone tap window", function()
		Fixture.with_menu({ global_seconds = 0.25, one_shot_ms = 0, lone_tap_ms = 0 }, function(world)
			helpers.assert_true(Fixture.find(world.rows, T("menu.tapholds.tap_hold_title", "250 ms")) ~= nil)
			helpers.assert_true(Fixture.find(world.rows,
				T("menu.tapholds.sticky_title", T("menu.tapholds.sticky_no_limit"))) ~= nil)
			local lone = Fixture.find(world.rows, T("menu.tapholds.lone_tap_title", T("menu.tapholds.lone_tap_off")))
			helpers.assert_true(lone ~= nil, "Off is said by name")
			helpers.assert_eq(lone.menu[1].title, T("menu.tapholds.lone_tap_off"))
			helpers.assert_eq(lone.menu[1].checked, true)
		end)
		Fixture.with_menu({ one_shot_ms = 1, lone_tap_ms = 750 }, function(world)
			helpers.assert_true(Fixture.find(world.rows, T("menu.tapholds.sticky_title", "1 ms")) ~= nil)
			local lone = Fixture.find(world.rows,
				T("menu.tapholds.lone_tap_title", T("menu.tapholds.lone_tap_up_to", "750 ms")))
			local titles, checked = {}, {}
			for _, choice in ipairs(lone.menu) do
				titles[#titles + 1] = choice.title
				if choice.checked then checked[#checked + 1] = choice.title end
			end
			helpers.assert_eq(titles, { T("menu.tapholds.lone_tap_off"), T("menu.tapholds.lone_tap_up_to", "500 ms"),
				T("menu.tapholds.lone_tap_up_to", "750 ms"), T("menu.tapholds.lone_tap_up_to", "1000 ms"),
				T("menu.tapholds.lone_tap_up_to", "1500 ms") })
			helpers.assert_eq(checked, { T("menu.tapholds.lone_tap_up_to", "750 ms") })
		end)
	end)

	helpers.it("shows the single absent row without a tap-hold manager", function()
		Fixture.with_menu({ doubles = {} }, function(world)
			local entry = require("tap_hold.ui.menu_tap_holds").build({})
			helpers.assert_true(type(entry) == "table" and entry.submenu == nil, "one plain row")
			helpers.assert_eq(entry.disabled, true)
			helpers.assert_true(world.rows ~= nil)
		end)
	end)

	helpers.it("builds nothing without the menu renderer", function()
		Fixture.replacing({ ["menu.engine.manifest_menu"] = true }, function()
			local Menu = require("tap_hold.ui.menu_tap_holds")
			helpers.assert_nil(Menu.build({ tap_holds = Fixture.manager() }))
		end)
	end)
end)
