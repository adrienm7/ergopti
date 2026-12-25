--- tests/unit/menu/ui/builder/test_badge_reading_mut.lua

--- ==============================================================================
--- MODULE: Badge Centring Owner Readings
--- DESCRIPTION:
--- The second half of the badge centring owner suite: reading the open menu and
--- what the field check reads.
--- ==============================================================================

local helpers = require("tests.helpers")

local json = require("core.text.engine.json")

local Shared = require("tests.support.menu.badge_owner_world_mut")
local KEY = Shared.KEY
local LOG = Shared.LOG
local STOPPED = Shared.STOPPED
local stored = Shared.stored
local with_owner = Shared.with_owner





-- ==============================
-- ==============================
-- ======= 3/ Measurement =======
-- ==============================
-- ==============================

helpers.describe("badge centring owner: reading the open menu", function()
	helpers.it("arms one read a quarter of a second after the opening", function()
		with_owner(function(owner, f)
			owner.opened()
			helpers.assert_eq(f.armed, {}, "a stopped owner reads nothing")
			f.show()
			owner.opened()
			owner.opened()
			helpers.assert_eq(#f.armed, 1)
			helpers.assert_eq(f.armed[1].kind, "after")
			helpers.assert_eq(f.armed[1].seconds, 0.25)
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("arms nothing for a build that is already confirmed", function()
		with_owner(function(owner, f)
			f.show(200)
			owner.opened()
			helpers.assert_eq(f.armed, {})
		end, stored(200, true))
	end)

	helpers.it("records the first width, waits for the menu to close, then asks for a rebuild once", function()
		with_owner(function(owner, f)
			f.show(nil)
			f.open(260)
			helpers.assert_eq(f.take(), { "set " .. KEY,
				"info " .. LOG .. "Tray menu measured: 260.0 pt wide, header pill -30.0 pt from its middle (placed again at the next build)." })
			helpers.assert_eq(json.decode(f.stored),
				{ v = 1, entries = { { sig = "sig", menu_w = 260, confirmed = false, seq = 1 } } })
			helpers.assert_eq(owner.observation(), { state = "pending" })
			helpers.assert_eq({ #f.armed, f.armed[2].kind, f.armed[2].seconds }, { 2, "every", 0.4 })
			owner.opened()
			helpers.assert_eq(#f.armed, 2, "no read while the close watch lives")
			f.armed[2].fn()
			helpers.assert_eq(f.take(), {}, "the menu is still open")
			f.frame = nil
			f.armed[2].fn()
			helpers.assert_eq(f.take(), { "cancel every",
				"debug " .. LOG .. "Tray menu closed; the header pill is rebuilt.", "settled" })
			owner.opened()
			helpers.assert_eq(#f.armed, 3, "the next opening is read again")
		end)
	end)

	helpers.it("confirms the width a build was placed from and keeps the observation", function()
		with_owner(function(owner, f)
			f.show(200)
			f.open(200.5)
			helpers.assert_eq(f.take(), { "set " .. KEY,
				"info " .. LOG .. "Tray menu measured: 200.5 pt wide, header pill -0.2 pt from its middle (confirmed)." })
			helpers.assert_eq(owner.observation(), { state = "confirmed", offset = -0.25, menu_w = 200.5 })
			helpers.assert_eq(owner.placement("sig"), { menu_w = 200.5, confirmed = true })
			owner.note_build({ signature = "other", placed_from = 200.5 })
			helpers.assert_eq(owner.observation(), { state = "pending" }, "another content was not measured")
		end, stored(200, false))
	end)

	helpers.it("accepts one point off the middle on either side and reports more", function()
		for menu_w, offset in pairs({ [198] = 1, [202] = -1 }) do
			with_owner(function(_, f)
				f.show(menu_w)
				f.open(menu_w)
				helpers.assert_eq(f.take(), { "set " .. KEY, ("info " .. LOG
					.. "Tray menu measured: %.1f pt wide, header pill %.1f pt from its middle (confirmed)."):format(menu_w, offset) })
			end, stored(menu_w, false))
		end
		with_owner(function(_, f)
			f.show(204)
			f.open(204)
			helpers.assert_eq(f.take()[3],
				"error " .. LOG .. "The header pill stands -2.0 pt from the middle of a menu of its measured width.")
		end, stored(204, false))
	end)
end)

helpers.describe("badge centring owner: reading the open menu", function()
	helpers.it("records a width whose pill place is unknown", function()
		with_owner(function(owner, f)
			f.show(200)
			owner.note_build({ signature = "sig", placed_from = 200 })
			f.open(200)
			helpers.assert_eq(f.take(), { "set " .. KEY,
				"info " .. LOG .. "Tray menu measured: 200.0 pt wide, header pill 0.0 pt from its middle (confirmed)." })
			helpers.assert_eq(owner.observation(), { state = "confirmed", menu_w = 200 })
		end, stored(200, false))
	end)

	helpers.it("reports widths it cannot store and still uses them", function()
		with_owner(function(owner, f)
			f.stores = 1
			f.show(nil)
			f.open(200)
			helpers.assert_eq(f.take()[2],
				"error " .. LOG .. "The measured tray menu widths could not be stored; the next session measures again.")
			helpers.assert_eq(owner.placement("sig"), { menu_w = 200, confirmed = false })
		end)
	end)

	helpers.it("leaves a menu rebuilt before its read to the next opening", function()
		for _, build in ipairs({ { signature = "other" }, false }) do
			with_owner(function(owner, f)
				f.show()
				owner.opened()
				owner.note_build(build or nil)
				f.frame = 200
				f.armed[1].fn()
				helpers.assert_eq(f.take(), {
					"debug " .. LOG .. "The tray menu was rebuilt before its read; the next opening is read." })
				f.show()
				owner.opened()
				helpers.assert_eq(#f.armed, 2, "the finished read no longer blocks the next one")
			end)
		end
	end)

	helpers.it("refuses a content after three openings in a row without a menu window", function()
		with_owner(function(owner, f)
			f.show()
			local missed = "warn " .. LOG .. "The tray menu was not open when it was read; it is read at the next opening."
			f.open(nil)
			helpers.assert_eq(f.take(), { missed })
			f.open(nil)
			helpers.assert_eq(f.take(), { missed })
			helpers.assert_eq(owner.observation(), { state = "pending" })
			f.open(nil)
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "The tray menu cannot be measured (not_open); the header pill keeps its estimated place.",
				"settled" })
			helpers.assert_eq(owner.observation(), { state = "refused", reason = "not_open" })
			helpers.assert_eq(owner.wants_open(), false)
			helpers.assert_eq(owner.placement("sig"), nil)
		end)
	end)

	helpers.it("counts missed openings again after a menu was read", function()
		with_owner(function(_, f)
			f.show()
			f.open(nil)
			f.open(nil)
			f.open(200)
			f.frame = nil
			f.armed[2].fn()
			f.take()
			f.open(nil)
			f.open(nil)
			local lines = f.take()
			helpers.assert_eq(#lines, 2)
			helpers.assert_eq(lines[2],
				"warn " .. LOG .. "The tray menu was not open when it was read; it is read at the next opening.")
		end)
	end)
end)

helpers.describe("badge centring owner: reading the open menu", function()
	helpers.it("refuses at once a menu it cannot read, or an implausible width", function()
		with_owner(function(owner, f)
			f.show()
			f.why = "no_window_list"
			f.open(nil)
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "The tray menu cannot be measured (no_window_list); the header pill keeps its estimated place.",
				"settled" })
			helpers.assert_eq(owner.observation(), { state = "refused", reason = "no_window_list" })
		end)
		with_owner(function(owner, f)
			f.show()
			f.open(4001)
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "The tray menu cannot be measured (implausible_width); the header pill keeps its estimated place.",
				"settled" })
			helpers.assert_eq(#f.armed, 1, "no close watch")
			helpers.assert_eq(owner.observation(), { state = "refused", reason = "implausible_width" })
			owner.note_build({ signature = "other" })
			helpers.assert_eq(owner.observation(), { state = "pending" }, "the refusal is that content's alone")
			helpers.assert_eq(f.stored, nil)
		end)
	end)

	helpers.it("refuses a width that never settles at its third measurement", function()
		with_owner(function(owner, f)
			for index, width in ipairs({ 200, 210, 220 }) do
				f.show(index > 1 and ({ 200, 210, 220 })[index - 1] or nil)
				f.open(width)
				local lines = f.take()
				if index < 3 then
					helpers.assert_eq(#lines, 2)
					helpers.assert_eq(owner.observation(), { state = "pending" })
				else
					helpers.assert_eq(lines[3],
						"error " .. LOG .. "The tray menu cannot be measured (unstable_width); the header pill keeps its estimated place.")
				end
				helpers.assert_eq(#f.armed, 2, "the menu is watched until it closes")
				f.frame = nil
				f.armed[2].fn()
			end
			helpers.assert_eq(owner.observation(), { state = "refused", reason = "unstable_width" })
			helpers.assert_eq(owner.placement("sig"), nil, "a refused width places nothing")
		end)
		with_owner(function(owner, f)
			for index, width in ipairs({ 200, 210, 210 }) do
				f.show(index > 1 and ({ 200, 210 })[index - 1] or nil)
				f.open(width)
				f.frame = nil
				f.armed[2].fn()
			end
			helpers.assert_eq(owner.observation().state, "confirmed", "a width that settles at the third is kept")
		end)
	end)

	helpers.it("refuses the content when its read cannot be armed", function()
		with_owner(function(owner, f)
			f.show()
			f.commits = 1
			owner.opened()
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "The tray menu cannot be measured (timer_refused); the header pill keeps its estimated place." })
			helpers.assert_eq(owner.observation(), { state = "refused", reason = "timer_refused" })
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(f.take(), { STOPPED }, "a refused timer is not owned")
		end)
	end)
end)

helpers.describe("badge centring owner: reading the open menu", function()
	helpers.it("reports a close watch that does not start and reads the next opening", function()
		with_owner(function(owner, f)
			f.show()
			owner.opened()
			f.commits, f.frame = false, 200
			f.armed[1].fn()
			helpers.assert_eq(f.take()[3],
				"error " .. LOG .. "The tray menu close watch did not start; the header pill is corrected at the next change.")
			f.commits = true
			owner.opened()
			helpers.assert_eq(#f.armed, 3)
		end)
	end)

	helpers.it("stops watching a menu that stays open at the check number 1500", function()
		with_owner(function(owner, f)
			f.show()
			f.open(200)
			f.take()
			for _ = 1, 1499 do f.armed[2].fn() end
			helpers.assert_eq(f.take(), {})
			f.armed[2].fn()
			helpers.assert_eq(f.take(), { "cancel every",
				"error " .. LOG .. "The tray menu stayed open for ten minutes; the header pill is corrected at the next change." })
			owner.opened()
			helpers.assert_eq(#f.armed, 3)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 4/ Observation =======
-- ==============================
-- ==============================

helpers.describe("badge centring owner: what the field check reads", function()
	helpers.it("names each state", function()
		with_owner(function(owner, f)
			helpers.assert_eq(owner.observation(), { state = "stopped" })
			owner.start(f.deps)
			helpers.assert_eq(owner.observation(), { state = "unbuilt" })
			owner.note_build({ canvas_w = 1 })
			helpers.assert_eq(owner.observation(), { state = "unbuilt" })
			f.show(210)
			helpers.assert_eq(owner.observation(), { state = "pending" }, "placed from another width")
			f.show(202)
			helpers.assert_eq(owner.observation(), { state = "confirmed", menu_w = 202, offset = -1 })
		end, stored(202, true))
		with_owner(function(owner, f)
			f.show(202)
			helpers.assert_eq(owner.observation(), { state = "pending" })
		end, stored(202, false))
	end)
end)
