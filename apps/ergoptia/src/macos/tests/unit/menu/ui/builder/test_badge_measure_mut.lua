--- tests/unit/menu/ui/builder/test_badge_measure_mut.lua

--- ==============================================================================
--- MODULE: Badge Centring Owner Decisions
--- DESCRIPTION:
--- Drives the owner alone, one opening at a time, and states every timer it
--- arms, record it stores, line it logs and observation it answers.
--- ==============================================================================

local helpers = require("tests.helpers")

local json = require("core.text.engine.json")

local Shared = require("tests.support.menu.badge_owner_world_mut")
local KEY = Shared.KEY
local LOG = Shared.LOG
local STOPPED = Shared.STOPPED
local stored = Shared.stored
local with_owner = Shared.with_owner

local STARTED = "info " .. LOG .. "Badge centring started (macOS 26.1, 0 measured content(s))."





-- ============================
-- ============================
-- ======= 1/ Lifecycle =======
-- ============================
-- ============================

helpers.describe("badge centring owner: start and stop", function()
	helpers.it("refuses each incomplete dependency on its own", function()
		with_owner(function(owner, f)
			local refusal = { "error " .. LOG .. "Badge centring refused to start: its dependencies are incomplete." }
			for _, path in ipairs({ { "storage" }, { "storage", "read_exact" }, { "storage", "set" }, { "window" },
				{ "window", "root_menu_frame" }, { "window", "os_version" }, { "menubar" }, { "schedule" },
				{ "schedule", "after" }, { "schedule", "every" }, { "schedule", "cancel" }, { "on_settled" } }) do
				local holder = path[2] and f.deps[path[1]] or f.deps
				local field = path[2] or path[1]
				local kept = holder[field]
				holder[field] = nil
				helpers.assert_eq(owner.start(f.deps), false, table.concat(path, "."))
				helpers.assert_eq(f.take(), refusal, table.concat(path, "."))
				helpers.assert_eq(owner.is_started(), false)
				holder[field] = kept
			end
			helpers.assert_eq(owner.start(nil), false)
			helpers.assert_eq(f.take(), refusal)
		end)
	end)

	helpers.it("starts once, stops and starts again", function()
		with_owner(function(owner, f)
			helpers.assert_eq(owner.STORAGE_KEY, KEY)
			helpers.assert_eq(owner.is_started(), false)
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(f.take(), {}, "nothing to stop")
			helpers.assert_eq(owner.start(f.deps), true)
			helpers.assert_eq(owner.is_started(), true)
			helpers.assert_eq(f.take(), { "read " .. KEY, STARTED })
			helpers.assert_eq(owner.start(f.deps), false)
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "Badge centring is already started; the second start is refused." })
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(f.take(), { STOPPED }, "no timer to cancel")
			helpers.assert_eq(owner.is_started(), false)
			helpers.assert_eq(owner.start(f.deps), true)
		end)
	end)

	helpers.it("refuses to start without a macOS version", function()
		with_owner(function(owner, f)
			f.os = nil
			helpers.assert_eq(owner.start(f.deps), false)
			helpers.assert_eq(owner.is_started(), false)
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "Badge centring refused to start: the macOS version cannot be read." })
		end)
	end)

	helpers.it("counts the stored contents it can use", function()
		with_owner(function(owner, f)
			owner.start(f.deps)
			helpers.assert_eq(f.take(), { "read " .. KEY,
				"info " .. LOG .. "Badge centring started (macOS 26.1, 1 measured content(s))." })
			helpers.assert_eq(owner.placement("sig"), { menu_w = 200, confirmed = true })
			helpers.assert_eq(owner.placement("other"), nil)
			helpers.assert_eq(owner.placement(nil), nil)
			owner.stop()
			helpers.assert_eq(owner.placement("sig"), nil)
		end, stored(200, true))
	end)

	helpers.it("measures everything again when the stored widths are unreadable or malformed", function()
		with_owner(function(owner, f)
			f.readable = false
			helpers.assert_eq(owner.start(f.deps), true)
			helpers.assert_eq(f.take(), { "read " .. KEY,
				"error " .. LOG .. "The stored tray menu widths are discarded (unreadable); each content is measured again.",
				STARTED })
			helpers.assert_eq(owner.placement("sig"), nil)
		end, stored(200, true))
		with_owner(function(owner, f)
			helpers.assert_eq(owner.start(f.deps), true)
			helpers.assert_eq(f.take(), { "read " .. KEY,
				"error " .. LOG .. "The stored tray menu widths are discarded (unknown_format); each content is measured again.",
				STARTED })
		end, json.encode({ v = 2, entries = {} }))
	end)
end)

helpers.describe("badge centring owner: start and stop", function()
	helpers.it("cancels the armed read, and the close watch, when it stops", function()
		with_owner(function(owner, f)
			f.show()
			owner.opened()
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(f.take(), { "cancel after", STOPPED })
			f.armed[1].fn()
			helpers.assert_eq(f.take(), {}, "a late read finds no owner")
			f.show()
			f.open(200)
			f.take()
			helpers.assert_eq(owner.stop(), true)
			helpers.assert_eq(f.take(), { "cancel every", STOPPED })
			f.frame = nil
			f.armed[2].fn()
			helpers.assert_eq(f.take(), {}, "a late check finds no owner")
			owner.start(f.deps)
			f.take()
			f.armed[2].fn()
			helpers.assert_eq(f.take(), {}, "a check of the previous owner is not the new one's")
		end)
	end)

	helpers.it("reports a timer that refuses its cancellation", function()
		with_owner(function(owner, f)
			f.show()
			owner.opened()
			f.cancel_answer = false
			helpers.assert_eq(owner.stop(), false)
			helpers.assert_eq(f.take(), { "cancel after",
				"error " .. LOG .. "Badge centring stopped, but a timer refused its cancellation." })
			helpers.assert_eq(owner.is_started(), false)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Build Interface =======
-- ==================================
-- ==================================

helpers.describe("badge centring owner: the builds it is told of", function()
	helpers.it("signs a content with its own macOS version and every part", function()
		with_owner(function(owner, f)
			helpers.assert_eq({ owner.signature({ caption = "C", rows = {} }) }, { nil, "not_started" })
			owner.start(f.deps)
			helpers.assert_eq({ owner.signature(3) }, { nil, "incomplete_signature" })
			helpers.assert_eq({ owner.signature({ rows = {} }) }, { nil, "incomplete_signature" })
			local base = { caption = "C", rows = { { title = "A" } }, submenu = false }
			local signature = owner.signature(base)
			helpers.assert_eq(type(signature), "string")
			local seen = { [signature] = true }
			for _, parts in ipairs({
				{ caption = "D", rows = { { title = "A" } }, submenu = false },
				{ caption = "C", rows = { { title = "B" } }, submenu = false },
				{ caption = "C", rows = { { title = "A" } }, submenu = true },
				{ caption = "C", rows = { { title = "A" } }, submenu = false, font = { name = "F", size = 14 } },
			}) do
				local other = owner.signature(parts)
				helpers.assert_eq(type(other), "string")
				helpers.assert_nil(seen[other], "another content has another signature")
				seen[other] = true
			end
			owner.stop()
			f.os = "26.2"
			owner.start(f.deps)
			helpers.assert_true(owner.signature(base) ~= signature, "another macOS version measures again")
		end)
	end)

	helpers.it("wants an opening until the shown build stands on a confirmed width", function()
		with_owner(function(owner, f)
			owner.note_build({ signature = "sig" })
			helpers.assert_eq(owner.wants_open(), false)
			owner.start(f.deps)
			helpers.assert_eq(owner.wants_open(), false, "no build is shown yet, one noted before the start included")
			owner.note_build({ canvas_w = 1 })
			helpers.assert_eq(owner.wants_open(), false, "a build without an identity cannot be measured")
			f.show(nil)
			helpers.assert_eq(owner.wants_open(), true)
			f.show(199)
			helpers.assert_eq(owner.wants_open(), true)
			f.show(200)
			helpers.assert_eq(owner.wants_open(), false)
			owner.note_build(nil)
			helpers.assert_eq(owner.wants_open(), false)
		end, stored(200, true))
		with_owner(function(owner, f)
			f.show(200)
			helpers.assert_eq(owner.wants_open(), true, "an unconfirmed width is measured once more")
		end, stored(200, false))
		with_owner(function(owner, f)
			f.show(200)
			helpers.assert_eq(owner.wants_open(), true, "an unknown content is measured")
		end)
	end)
end)
