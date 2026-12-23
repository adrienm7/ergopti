--- tests/unit/menu/ui/tray/test_badge_measure.lua

--- ==============================================================================
--- MODULE: Badge Centring Owner Tests
--- DESCRIPTION:
--- The owner that reads the open tray menu's width and feeds it back to the
--- header pill: its paired lifecycle, the measurement at opening, the rebuild
--- once the menu has closed, the confirmation that returns the tray to its
--- static form, persistence across sessions and its loud refusals.
---
--- ROOT CAUSE ENCODED: the pill was placed from an estimate of the menu and
--- nothing ever compared it with the menu AppKit drew, so each drift stayed
--- silent until a photo (2026-12-19: 13 points left of the middle). The
--- canvas badge is driven through the real owner with the field numbers: the
--- second build must stand within a point of the measured middle.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local OWNED = { "menu.ui.builder.badge_measure", "menu.ui.builder.canvas_badge", "core.logger.engine.logger" }

-- The field photo of 2026-12-19: menu 1075 px at about 3.45 px a point.
local FIELD_MENU_POINTS = 1075 / 3.45

--- A scheduler whose timers the test fires by hand.
--- @return table schedule { after, every, cancel, fire_after, fire_every, pending }
local function make_schedule()
	local schedule = { afters = {}, everies = {} }
	function schedule.after(_, fn)
		local handle = { fn = fn }
		schedule.afters[#schedule.afters + 1] = handle
		return handle, true
	end
	function schedule.every(_, fn)
		local handle = { fn = fn, live = true }
		schedule.everies[#schedule.everies + 1] = handle
		return handle, true
	end
	function schedule.cancel(handle)
		handle.live = false
		handle.cancelled = true
		return true
	end
	function schedule.fire_after()
		local handle = table.remove(schedule.afters, 1)
		assert(handle, "no one-shot timer is armed")
		if not handle.cancelled then handle.fn() end
	end
	function schedule.fire_every()
		for _, handle in ipairs(schedule.everies) do
			if handle.live then handle.fn() end
		end
	end
	return schedule
end

--- Storage over a table, as core.fs.adapters.storage answers.
--- @param initial any Stored value.
--- @return table storage
local function make_storage(initial)
	local storage = { values = { menu_badge_centring_v1 = initial }, writes = 0 }
	function storage.read_exact(key) return true, storage.values[key] end
	function storage.set(key, value)
		storage.writes = storage.writes + 1
		storage.values[key] = value
		return true
	end
	return storage
end

--- The window adapter: the menu is open with `world.width` points, closed when nil.
--- @param world table { width = number|nil, refusal = string|nil }
--- @return table window
local function make_window(world)
	return {
		os_version = function()
			if world.os == false then return nil end
			return world.os or "26.7.0"
		end,
		root_menu_frame = function()
			if world.refusal then return nil, world.refusal end
			if world.width == nil then return nil, "not_open" end
			return { x = 900, y = 30, w = world.width, h = 600 }, nil
		end,
	}
end

--- A logger stub that records errors.
--- @return table logger, table errors
local function make_logger()
	local logger = helpers.make_logger_stub()
	local errors = {}
	logger.error = function(_, message, ...)
		errors[#errors + 1] = select("#", ...) > 0 and string.format(message, ...) or message
	end
	return logger, errors
end

--- Runs a body with a fresh owner and canvas badge over controlled native seams.
--- @param body function Receives (owner, badge, fixture).
local function with_owner(body, initial_storage)
	return helpers.with_stub_scope(OWNED, function()
		local logger, errors = make_logger()
		package.loaded["core.logger.engine.logger"] = logger
		local fixture = {
			world = { width = nil }, schedule = make_schedule(), storage = make_storage(initial_storage),
			errors = errors, settled = 0, elements = nil,
		}
		local badge = helpers.load_with_stubs("menu.ui.builder.canvas_badge", {
			canvas = { new = function(frame)
				local canvas = {}
				function canvas.appendElements(_, ...) fixture.elements = { ... }; fixture.canvas_w = frame.w end
				function canvas.imageFromCanvas() return {} end
				function canvas.delete() end
				return canvas
			end },
			drawing = { getTextDrawingSize = function(text, attrs)
				-- The estimate of the field menu: the hinted row measures 217
				-- points, AppKit draws a column about 27 points wider.
				if attrs.font == "Helvetica-Bold" then return { w = 58 } end
				return { w = text == "Suspend    Opt + Return" and 217 or 150 }
			end },
		})
		-- The owner instance the badge itself requires.
		local owner = require("menu.ui.builder.badge_measure")
		fixture.start = function()
			return owner.start({
				storage = fixture.storage, window = make_window(fixture.world), menubar = {},
				schedule = fixture.schedule, on_settled = function() fixture.settled = fixture.settled + 1 end,
			})
		end
		fixture.build = function()
			local rows = { { title = "Layouts", menu = {} }, { title = "Suspend    Opt + Return" } }
			local published = badge.prepend_to(rows, {}, function() end)
			assert(published ~= false, "the badge was not published: " .. table.concat(fixture.errors, " | "))
			local rect = fixture.elements[1].frame
			return { pill_x = rect.x, pill_w = rect.w, canvas_w = fixture.canvas_w }
		end
		fixture.offset = function(drawn, menu_w)
			return badge.menu_columns().left + drawn.pill_x + drawn.pill_w / 2 - menu_w / 2
		end
		fixture.open = function(width)
			owner.opened()
			fixture.world.width = width
			fixture.schedule.fire_after()
		end
		fixture.close = function()
			fixture.world.width = nil
			fixture.schedule.fire_every()
		end
		local ok, err = xpcall(body, debug.traceback, owner, badge, fixture)
		owner.stop()
		if not ok then error(err, 0) end
	end)
end





-- ============================
-- ============================
-- ======= 1/ Lifecycle =======
-- ============================
-- ============================

helpers.describe("badge measure: one owner, paired lifecycle", function()
	helpers.it("refuses a second start and incomplete dependencies", function()
		with_owner(function(owner, _, fixture)
			helpers.assert_true(fixture.start())
			helpers.assert_true(not fixture.start(), "a second start is refused")
			helpers.assert_true(#fixture.errors >= 1, "the refusal is logged")
			helpers.assert_true(owner.stop())
			helpers.assert_true(not owner.is_started())
			helpers.assert_true(not owner.start({ storage = fixture.storage }), "incomplete dependencies are refused")
		end)
	end)

	helpers.it("refuses to start without the macOS version", function()
		with_owner(function(owner, _, fixture)
			fixture.world.os = false
			helpers.assert_true(not fixture.start())
			helpers.assert_true(not owner.is_started())
		end)
	end)

	helpers.it("logs and discards a stored record it cannot read", function()
		with_owner(function(owner, _, fixture)
			helpers.assert_true(fixture.start())
			helpers.assert_true(#fixture.errors == 1, "the discarded record is an error")
			helpers.assert_true(owner.is_started())
		end, "{ not a record")
	end)
end)





-- =========================================
-- =========================================
-- ======= 2/ Measured, Then Centred =======
-- =========================================
-- =========================================

helpers.describe("badge measure: the pill follows the menu AppKit draws", function()
	helpers.it("(menu-pill-centre-2026-12-19) centres the second build on the measured field menu", function()
		with_owner(function(owner, _, fixture)
			helpers.assert_true(fixture.start())
			local first = fixture.build()
			helpers.assert_true(owner.wants_open(), "an unmeasured content asks for the callback form")
			-- The estimate's pill stood about 13 points left of the field menu's middle.
			helpers.assert_true(fixture.offset(first, FIELD_MENU_POINTS) < -12, "the estimate reproduces the field photo")
			fixture.open(FIELD_MENU_POINTS)
			helpers.assert_eq(fixture.settled, 0, "nothing is rebuilt while the menu is open")
			fixture.close()
			helpers.assert_eq(fixture.settled, 1, "the closed menu asks for the corrected build")
			local second = fixture.build()
			helpers.assert_eq(second.canvas_w, first.canvas_w, "the image keeps its width, so the menu keeps its width")
			helpers.assert_true(math.abs(fixture.offset(second, FIELD_MENU_POINTS)) <= 1,
				"the corrected pill stands within a point of the middle")
			helpers.assert_true(owner.wants_open(), "the corrected build is measured once more")
			helpers.assert_eq(owner.observation().state, "pending")
			fixture.open(FIELD_MENU_POINTS)
			fixture.close()
			helpers.assert_eq(fixture.settled, 2)
			local observation = owner.observation()
			helpers.assert_eq(observation.state, "confirmed")
			helpers.assert_true(math.abs(observation.offset) <= 1)
			fixture.build()
			helpers.assert_true(not owner.wants_open(), "a confirmed content goes back to the static form")
			helpers.assert_eq(#fixture.errors, 0)
		end)
	end)

	helpers.it("keeps a confirmed width across sessions and for that content only", function()
		local stored
		with_owner(function(_, _, fixture)
			fixture.start()
			fixture.build()
			fixture.open(FIELD_MENU_POINTS); fixture.close()
			fixture.build()
			fixture.open(FIELD_MENU_POINTS); fixture.close()
			stored = fixture.storage.values.menu_badge_centring_v1
		end)
		helpers.assert_true(type(stored) == "string" and Json.decode(stored) ~= nil, "the widths are stored as JSON")
		with_owner(function(owner, _, fixture)
			fixture.start()
			local drawn = fixture.build()
			helpers.assert_true(math.abs(fixture.offset(drawn, FIELD_MENU_POINTS)) <= 1, "the next session starts centred")
			helpers.assert_true(not owner.wants_open(), "and opens the static form at once")
		end, stored)
		with_owner(function(owner, _, fixture)
			fixture.world.os = "26.8.0"
			fixture.start()
			fixture.build()
			helpers.assert_true(owner.wants_open(), "another macOS version measures again")
		end, stored)
	end)

	helpers.it("waits for an opening when AppKit asked for the menu without showing it", function()
		with_owner(function(owner, _, fixture)
			fixture.start()
			fixture.build()
			fixture.open(nil)
			helpers.assert_eq(fixture.settled, 0)
			helpers.assert_true(owner.wants_open(), "the next opening is read")
			helpers.assert_eq(#fixture.errors, 0, "one missed read is a warning")
		end)
	end)

	helpers.it("refuses loudly a menu it cannot read and returns to the static form", function()
		with_owner(function(owner, _, fixture)
			fixture.start()
			fixture.build()
			fixture.world.refusal = "no_window_list"
			fixture.open(nil)
			helpers.assert_eq(#fixture.errors, 1, "the refusal is an error")
			helpers.assert_eq(fixture.settled, 1, "the tray is republished")
			helpers.assert_true(not owner.wants_open())
			local observation = owner.observation()
			helpers.assert_eq(observation.state, "refused")
			helpers.assert_eq(observation.reason, "no_window_list")
		end)
	end)

	helpers.it("refuses a width that never settles", function()
		with_owner(function(owner, _, fixture)
			fixture.start()
			for _, width in ipairs({ 300, 320, 340 }) do
				fixture.build()
				fixture.open(width); fixture.close()
			end
			helpers.assert_eq(owner.observation().state, "refused")
			helpers.assert_true(#fixture.errors >= 1)
			helpers.assert_true(not owner.wants_open())
		end)
	end)

	helpers.it("never arms a read while the measured menu is still open", function()
		with_owner(function(owner, _, fixture)
			fixture.start()
			fixture.build()
			fixture.open(FIELD_MENU_POINTS)
			owner.opened()
			helpers.assert_eq(#fixture.schedule.afters, 0, "a single read per opening")
			fixture.schedule.fire_every()
			helpers.assert_eq(fixture.settled, 0, "the menu is still open")
		end)
	end)
end)
