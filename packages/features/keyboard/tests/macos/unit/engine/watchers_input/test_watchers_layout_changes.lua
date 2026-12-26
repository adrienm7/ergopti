--- tests/unit/keyboard/engine/watchers_input/test_watchers_layout_changes.lua

--- ==============================================================================
--- MODULE: Layout Changes the Watcher Reports
--- DESCRIPTION:
--- What the user switched to reaches the caller once, a quarter of a second
--- after the last notification, whichever of the two names macOS gave; a layout
--- that did not move is never reported, and an untouched Mac is not read.
--- ==============================================================================

local helpers = require("tests.helpers")
local Layout = require("tests.unit.keyboard.engine.watchers_input.layout_world")

local NOTIFIED = "debug: Input source notification received — debouncing (250ms)…"





-- ==================================
-- ==================================
-- ======= 1/ Baseline ==============
-- ==================================
-- ==================================

helpers.describe("layout changes: the first name read", function()
	helpers.it("is adopted, then only another name is a change", function()
		Layout.run(function(w)
			w.start()
			w.take()
			w.tick()
			w.answer("Ergopti_v2_2_2_plus")
			w.expect({ "debug: Layout baseline adopted from HIToolbox: 'Ergopti_v2_2_2_plus'." })
			w.tick()
			w.answer("Ergopti_v2_2_2_plus")
			w.expect({})
			helpers.assert_eq(#w.debounces, 0)

			w.tick()
			w.answer("French - PC")
			w.expect({ "info: Layout poll detected change: 'Ergopti_v2_2_2_plus' → 'French - PC'." })
			helpers.assert_eq({ #w.changes, #w.debounces, w.debounces[1].seconds }, { 0, 1, 0.25 })
			w.debounce()
			helpers.assert_eq(w.changes, { "French - PC" })
			w.tick()
			w.answer("French - PC")
			w.expect({}, "the new name is the baseline")
			helpers.assert_eq(#w.debounces, 1)
		end)
	end)

	helpers.it("is a change when a notification came before it", function()
		Layout.run(function(w)
			w.start()
			w.take()
			w.notify()
			w.answer("French")
			w.expect({ NOTIFIED, "info: Layout notification detected change before its baseline: 'ABC' → 'French'." })
			w.localized = "French"
			w.debounce()
			helpers.assert_eq(w.changes, { "French" })
		end)
	end)

	helpers.it("is a change when the notification's own read had failed, once", function()
		Layout.run(function(w)
			w.start()
			w.take()
			w.notify()
			w.reads[1].answer(1, "")
			w.expect({ NOTIFIED })
			w.tick()
			w.answer("French")
			w.expect({ "info: Layout poll detected change before its baseline: 'ABC' → 'French'." })
			w.tick()
			w.answer("French")
			w.expect({ "debug: Layout baseline adopted from HIToolbox: 'French'." },
				"the notification is spent by the change it announced")
		end)
	end)

	helpers.it("a new start forgets the baseline and the notifications of the last one", function()
		Layout.run(function(w)
			w.running("German")
			w.watchers.stop_input_source_watcher()
			w.start()
			w.notify()
			w.reads[#w.reads].answer(1, "")
			w.watchers.stop_input_source_watcher()
			w.start()
			w.take()
			w.tick()
			w.answer("French")
			w.expect({ "debug: Layout baseline adopted from HIToolbox: 'French'." })
		end)
	end)

	helpers.it("is a change when the localized name moved since the start", function()
		Layout.run(function(w)
			w.start()
			w.take()
			w.localized = "French"
			w.tick()
			w.answer("French")
			w.expect({ "info: Layout poll detected change before its baseline: 'ABC' → 'French'." })
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Unreadable Names ==============
-- ==========================================
-- ==========================================

helpers.describe("layout changes: an answer without a name", function()
	helpers.it("a poll reports nothing, whatever the answer", function()
		for _, answer in ipairs({ { 1, Layout.selected("French") }, { 0, "" }, { 0, nil }, { 0, 12 },
			{ 0, '{ "Bundle ID" = "com.apple.keylayout.French"; }' }, { 0, '"KeyboardLayout Name" = ;' } }) do
			Layout.run(function(w)
				w.running()
				w.localized = "French"
				w.tick()
				w.reads[#w.reads].answer(answer[1], answer[2])
				w.expect({})
				helpers.assert_eq(#w.debounces, 0)
			end)
		end
	end)

	helpers.it("both forms `defaults` prints are read", function()
		for printed, name in pairs({
			['"KeyboardLayout Name" = French;'] = "French",
			['"KeyboardLayout Name"=German ;'] = "German",
			['"KeyboardLayout Name"="US Extended";'] = "US Extended",
		}) do
			Layout.run(function(w)
				w.running()
				w.tick()
				w.reads[#w.reads].answer(0, printed)
				w.debounce()
				helpers.assert_eq(w.changes, { name })
			end)
		end
	end)

	helpers.it("a notification falls back on the localized name, compared with its own form", function()
		Layout.run(function(w)
			w.running("Ergopti_v2")
			w.notify()
			w.reads[#w.reads].answer(1, "")
			w.expect({ NOTIFIED }, "the same localized name is no change")

			w.localized = "French"
			w.notify()
			w.reads[#w.reads].answer(1, "")
			w.expect({ NOTIFIED, "info: Layout notification detected change: 'ABC' → 'French'." })
			w.debounce()
			helpers.assert_eq(w.changes, { "French" })
			w.notify()
			w.reads[#w.reads].answer(1, "")
			w.expect({ NOTIFIED }, "the reported name is the one compared next")

			w.localized = nil
			w.notify()
			w.reads[#w.reads].answer(1, "")
			w.expect({ NOTIFIED,
				"warn: Input source notification could not resolve a layout; waiting for poll recovery." })
			helpers.assert_eq(#w.debounces, 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Debounce ==============
-- ==================================
-- ==================================

helpers.describe("layout changes: the debounce", function()
	--- Reads one more name, as a poll does.
	local function reads(w, name)
		w.tick()
		w.answer(name)
	end

	helpers.it("two switches in a row report the last one only", function()
		Layout.run(function(w)
			w.running()
			reads(w, "French")
			reads(w, "German")
			helpers.assert_eq({ w.debounces[1].stops, w.debounces[2].stops }, { 1, 0 })
			w.debounces[1].callback()
			helpers.assert_eq(w.changes, {}, "the first wait is over for nobody")
			w.debounces[2].callback()
			helpers.assert_eq(w.changes, { "German" })
			w.debounces[2].callback()
			helpers.assert_eq(w.changes, { "German" }, "a wait ends once")
		end)
	end)

	helpers.it("a wait that will not stop is named and given back by the stop", function()
		Layout.run(function(w)
			w.running()
			reads(w, "French")
			w.debounces[1].refuses = 2
			w.take()
			reads(w, "German")
			w.expect({ "info: Layout poll detected change: 'ABC' → 'German'.",
				"error: Superseded input-source debounce timer stop failed; retained for retry: false." })
			w.debounce()
			helpers.assert_eq(w.changes, { "German" })
			w.take()
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), false)
			w.expect({ "trace: Stopping input source watcher…",
				"error: Input-source debounce backlog stop failed; retained for retry: false." })
			helpers.assert_eq(w.start(), false, "a live wait bars a new start")
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq(w.watchers.stop_input_source_watcher(), true)
			helpers.assert_eq({ w.debounces[1].stops, w.debounces[2].stops }, { 3, 0 })
		end)
	end)

	helpers.it("a caller that fails is logged, and the change is not repeated", function()
		Layout.run(function(w)
			w.running()
			w.on_change = function() error("the rebuild failed", 0) end
			reads(w, "French")
			w.take()
			w.debounce()
			w.expect({ "error: Input source change handler failed: the rebuild failed." })
			reads(w, "French")
			helpers.assert_eq(#w.debounces, 1)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 4/ Idle Mac ==============
-- ==================================
-- ==================================

helpers.describe("layout changes: a Mac nobody touches", function()
	--- One tick with the last input `idle` seconds ago.
	local function tick(w, idle)
		w.idle = idle
		w.polls[1].callback()
		if #w.reads > 0 and not w.reads[#w.reads].settled then w.answer("ABC") end
		return #w.reads
	end

	helpers.it("is read only for an input newer than the last read", function()
		Layout.run(function(w)
			w.start()
			helpers.assert_eq(tick(w, 2), 0, "an input as old as the watcher")
			helpers.assert_eq(tick(w, 4), 0)
			helpers.assert_eq(tick(w, 5.9), 1, "an input since the start")
			helpers.assert_eq(tick(w, 2), 1, "the count starts again at the read")
			helpers.assert_eq(tick(w, 3.9), 2)
		end)
	end)

	helpers.it("is read every thirty seconds all the same, without asking for the input", function()
		Layout.run(function(w)
			w.start()
			for _ = 1, 14 do helpers.assert_eq(tick(w, 900), 0) end
			helpers.assert_eq(w.idle_reads, 14)
			helpers.assert_eq(tick(w, 900), 1)
			helpers.assert_eq(w.idle_reads, 14)
		end)
	end)

	helpers.it("is read on every tick when macOS hides the last input, said once", function()
		Layout.run(function(w)
			w.start()
			w.take()
			helpers.assert_eq(tick(w, nil), 1)
			w.expect({ "warn: The HID idle time is unreadable; the layout poll reads HIToolbox on every tick.",
				"debug: Layout baseline adopted from HIToolbox: 'ABC'." })
			helpers.assert_eq(tick(w, "0"), 2)
			w.expect({})
		end)
	end)
end)
