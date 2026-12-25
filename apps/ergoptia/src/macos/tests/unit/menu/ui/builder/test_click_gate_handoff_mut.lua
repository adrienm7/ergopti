--- tests/unit/menu/ui/builder/test_click_gate_handoff_mut.lua

--- ==============================================================================
--- MODULE: Menubar Click Gate Hand-off
--- DESCRIPTION:
--- The second half of the click gate suite: the hand-off a reload leaves and the
--- one a successor inherits.
--- ==============================================================================

local helpers = require("tests.helpers")

local json = require("core.text.engine.json")

local Shared = require("tests.support.menu.click_gate_world_mut")
local with_gate = Shared.with_gate
local HELD = Shared.HELD

local KEY = "menu_reload_replay"

helpers.describe("click gate: clicks held during a reload", function()
	helpers.it("holds eight clicks and drops the ninth", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A"), f.row("Late") })
			f.terminal = true
			for _ = 1, 8 do f.items[1].fn() end
			helpers.assert_eq(#f.take(), 8)
			f.items[2].fn()
			helpers.assert_eq(f.take(), {
				"warn menu.click_gate: Menu click on 'Late' dropped: 8 clicks already wait for the reload.",
				"warn menu.click_gate: Menu click(s) on Late could not be applied.",
				"notify_lost",
			})
			f.terminal = false
			f.fire()
			helpers.assert_eq(f.take()[1],
				"info menu.click_gate: The reload ended without replacing the driver; 8 held menu click(s) run in place.")
		end)
	end)

	helpers.it("holds a click when the terminal state cannot be read", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A") })
			f.terminal = { raises = "no coordinator" }
			f.items[1].fn()
			helpers.assert_eq(f.take(), {
				"error menu.click_gate: Terminal state could not be read: no coordinator; the click is held.",
				HELD:format("A"),
			})
			helpers.assert_eq(#f.timers, 1)
		end)
	end)

	helpers.it("reports the held clicks lost when the wait timer does not commit", function()
		for _, refusal in ipairs({ "answer", "raise" }) do
			with_gate(function(f)
				f.items = f.gate.wrap({ f.row("A"), f.row("B") })
				f.terminal = true
				f.items[1].fn()
				f.take()
				if refusal == "answer" then f.schedule_answer = false else f.schedule_raises = true end
				f.timers[1]()
				helpers.assert_eq(f.take(), {
					"error menu.click_gate: Held menu clicks cannot wait for the reload: its timer did not commit.",
					"warn menu.click_gate: Menu click(s) on A could not be applied.",
					"notify_lost",
				})
				f.schedule_answer, f.schedule_raises = nil, nil
				f.clock = 1031
				f.items[2].fn()
				helpers.assert_eq(#f.delays, 3, "the next click arms its own timer")
				f.take()
				f.terminal = false
				f.timers[#f.timers]()
				helpers.assert_eq(f.take()[1],
					"info menu.click_gate: The reload ended without replacing the driver; 1 held menu click(s) run in place.")
			end)
		end
	end)

	helpers.it("starts a new wait after a timer refused the previous one", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A") })
			f.terminal, f.schedule_answer = true, false
			f.items[1].fn()
			f.schedule_answer, f.clock, f.timers = nil, 1031, {}
			f.items[1].fn()
			f.take()
			f.fire()
			helpers.assert_eq(f.take(), {}, "the refused click's age is not the new one's")
			helpers.assert_eq(#f.timers, 1)
		end)
	end)
end)

helpers.describe("click gate: clicks held during a reload", function()
	helpers.it("resolves a released click on a refreshed tree when the tree is stale", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A", { checked = false }) })
			f.terminal = true
			f.items[1].fn()
			f.take()
			f.terminal, f.stale = false, true
			f.fresh = f.gate.wrap({ f.row("A", { checked = true }) })
			f.fire()
			helpers.assert_eq(f.take(), {
				"info menu.click_gate: The reload ended without replacing the driver; 1 held menu click(s) run in place.",
				"refresh",
				"info menu.click_gate: Held menu click on 'A' skipped: the row is already checked, the state its click asked for.",
			})
		end)
	end)

	helpers.it("falls back to the current tree when the refresh of a released click fails", function()
		for _, case in ipairs({
			{ stale = true, fresh = { raises = "no build" }, refreshes = true },
			{ stale = true, fresh = false, refreshes = true },
			{ stale = { raises = "unknown" } },
			{ stale = 1 },
		}) do
			with_gate(function(f)
				f.items = f.gate.wrap({ f.row("A") })
				f.stale, f.fresh = case.stale, case.fresh
				f.gate.replay({ { path = { "A" }, args = { n = 0 } } }, "Held")
				local expected = {
					"current_items",
					"info menu.click_gate: Held menu click on 'A' runs on the current menu.",
					"ran A 0",
				}
				if case.refreshes then table.insert(expected, 1, "refresh") end
				helpers.assert_eq(f.take(), expected)
			end)
		end
	end)

	helpers.it("holds a replayed click again when a reload starts meanwhile", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A") })
			f.terminal = true
			f.gate.replay({ { path = { "A" }, args = { n = 0 } } }, "Replayed")
			helpers.assert_eq(f.take(), { HELD:format("A") })
			helpers.assert_eq(#f.timers, 1)
		end)
	end)

	helpers.it("reports the replayed clicks that match no row together", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A") })
			f.gate.replay({ { path = { "Gone", "X" }, args = { n = 0 } }, { path = { "A" }, args = { n = 0 } },
				{ path = { "Lost" }, args = { n = 0 } } }, "Replayed")
			helpers.assert_eq(f.take(), {
				"current_items", "current_items",
				"info menu.click_gate: Replayed menu click on 'A' runs on the current menu.", "ran A 0",
				"current_items",
				"warn menu.click_gate: Menu click(s) on Gone > X, Lost could not be applied.", "notify_lost",
			})
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 4/ Hand-Off =======
-- ===========================
-- ===========================

--- Holds a click on every row of a menu, then clears the transcript.
local function hold_all(f, ...)
	local rows = {}
	for _, title in ipairs({ ... }) do rows[#rows + 1] = f.row(title, { checked = title == "On" or nil }) end
	f.items = f.gate.wrap(rows)
	f.terminal = true
	for _, row in ipairs(f.items) do row.fn("argument") end
	f.take()
end

helpers.describe("click gate: the hand-off a reload leaves", function()
	helpers.it("writes the held clicks once, without their arguments, and nothing when none is held", function()
		with_gate(function(f)
			helpers.assert_eq(f.gate.handoff(), true)
			helpers.assert_eq(f.take(), {})
		end)
		with_gate(function(f)
			hold_all(f, "A", "On")
			f.reloading = true
			helpers.assert_eq(f.gate.handoff(), true)
			helpers.assert_eq(f.take(), {
				"get 2 " .. KEY, "set " .. KEY,
				"info menu.click_gate: 2 held menu click(s) handed to the reloaded menu.",
			})
			helpers.assert_eq(json.decode(f.stored), { schema = 1, at = 1000,
				clicks = { { path = { "A" } }, { path = { "On" }, desired = false } } })
			helpers.assert_eq(f.gate.handoff(), true)
			f.fire()
			helpers.assert_eq(f.take(), {}, "a handed click is no longer held")
		end)
	end)

	helpers.it("hands a click made after the teardown over at once, after the earlier ones", function()
		with_gate(function(f)
			hold_all(f, "A")
			f.reloading = true
			f.gate.handoff()
			f.take()
			f.clock = 1005
			f.items[1].fn()
			helpers.assert_eq(f.take(), {
				"info menu.click_gate: Menu click on 'A' held after the reload hand-off.",
				"get 2 " .. KEY, "set " .. KEY,
				"info menu.click_gate: 1 held menu click(s) handed to the reloaded menu.",
			})
			helpers.assert_eq(json.decode(f.stored), { schema = 1, at = 1005,
				clicks = { { path = { "A" } }, { path = { "A" } } } })
			helpers.assert_eq(#f.delays, 1, "no new wait")
		end)
	end)

	helpers.it("drops the held clicks when the driver quits or its intent cannot be read", function()
		for _, reloading in ipairs({ false, { raises = "unknown" }, 1 }) do
			with_gate(function(f)
				hold_all(f, "A", "B")
				f.reloading = reloading
				helpers.assert_eq(f.gate.handoff(), true)
				helpers.assert_eq(f.take(), {
					"warn menu.click_gate: Held menu click on A dropped: the driver is quitting.",
					"warn menu.click_gate: Held menu click on B dropped: the driver is quitting.",
				})
				helpers.assert_eq(f.stored, nil)
			end)
		end
	end)
end)

helpers.describe("click gate: the hand-off a reload leaves", function()
	helpers.it("joins a hand-off up to sixty seconds old and drops an older, later or malformed one", function()
		local kept = { path = { "Old" }, desired = true }
		for _, case in ipairs({
			{ record = { schema = 1, at = 940, clicks = { kept } }, joined = true },
			{ record = { schema = 1, at = 1000, clicks = { kept } }, joined = true },
			{ record = { schema = 1, at = 939, clicks = { kept } } },
			{ record = { schema = 1, at = 1001, clicks = { kept } } },
			{ record = { schema = 2, at = 1000, clicks = { kept } } },
			{ record = { schema = 1, at = "1000", clicks = { kept } } },
			{ record = { schema = 1, clicks = { kept } } },
			{ record = { schema = 1, at = 1000 } },
			{ record = { schema = 1, at = 1000, clicks = { kept, "text" } } },
			{ record = { schema = 1, at = 1000, clicks = { kept, { path = { 3 } } } } },
			{ record = { schema = 1, at = 1000, clicks = { { path = { "Old" }, desired = "yes" } } } },
			{ record = "text" },
			{ text = "{not json" },
		}) do
			with_gate(function(f)
				hold_all(f, "A")
				f.reloading, f.stored = true, case.text or json.encode(case.record)
				f.gate.handoff()
				local lines = f.take()
				if case.joined then
					helpers.assert_eq(json.decode(f.stored).clicks, { kept, { path = { "A" } } })
					helpers.assert_eq(#lines, 3)
				else
					helpers.assert_eq(json.decode(f.stored).clicks, { { path = { "A" } } })
					helpers.assert_eq(lines, {
						"get 2 " .. KEY,
						"warn menu.click_gate: The previous reload hand-off is invalid or expired; it is not renewed.",
						"set " .. KEY,
						"info menu.click_gate: 1 held menu click(s) handed to the reloaded menu.",
					})
				end
			end)
		end
	end)

	helpers.it("joins an earlier click that asks for no state", function()
		with_gate(function(f)
			hold_all(f, "A")
			f.reloading, f.stored = true, json.encode({ schema = 1, at = 1000, clicks = { { path = { "Old" } } } })
			f.gate.handoff()
			helpers.assert_eq(json.decode(f.stored).clicks, { { path = { "Old" } }, { path = { "A" } } })
		end)
	end)

	helpers.it("reports the clicks lost when the earlier hand-off cannot be read", function()
		with_gate(function(f)
			hold_all(f, "A", "B")
			f.reloading, f.get_raises = true, "no store"
			f.gate.handoff()
			helpers.assert_eq(f.take(), {
				"get 2 " .. KEY,
				"error menu.click_gate: The existing reload hand-off could not be read; it is not overwritten: no store.",
				"warn menu.click_gate: Menu click(s) on A, B could not be applied.", "notify_lost",
			})
		end)
	end)
end)

helpers.describe("click gate: the hand-off a reload leaves", function()
	helpers.it("reports the clicks lost when the hand-off is not stored", function()
		for _, case in ipairs({
			{ set_answer = false, wrote = true },
			{ set_answer = 1, why = "1", wrote = true },
			{ set_raises = "disk full", why = "disk full" },
		}) do
			with_gate(function(f)
				hold_all(f, "A", "B")
				f.reloading, f.set_answer, f.set_raises = true, case.set_answer, case.set_raises
				f.gate.handoff()
				local refusal = "error menu.click_gate: 2 held menu click(s) could not be handed to the reloaded menu: "
				local lines = f.take()
				-- What a plain false answer is reported as is left open.
				local told = lines[case.wrote and 3 or 2]
				helpers.assert_eq(told:sub(1, #refusal), refusal)
				local expected = {
					"get 2 " .. KEY, "set " .. KEY, case.why and refusal .. case.why .. "." or told,
					"warn menu.click_gate: Menu click(s) on A, B could not be applied.", "notify_lost",
				}
				if not case.wrote then table.remove(expected, 2) end
				helpers.assert_eq(lines, expected)
			end)
		end
	end)

	helpers.it("names the encoder's refusal and stores nothing", function()
		with_gate(function(f)
			hold_all(f, "A")
			f.reloading = true
			f.clock = function() end
			f.gate.handoff()
			local lines = f.take()
			helpers.assert_eq(#lines, 4)
			helpers.assert_eq(lines[1], "get 2 " .. KEY)
			helpers.assert_contains(lines[2], "could not be handed to the reloaded menu: ")
			helpers.assert_true(not lines[2]:find("reloaded menu: nil", 1, true), "the refusal names its cause")
			helpers.assert_eq(f.stored, nil)
		end)
	end)
end)





-- ==============================
-- ==============================
-- ======= 5/ Inheritance =======
-- ==============================
-- ==============================

helpers.describe("click gate: the hand-off a successor inherits", function()
	helpers.it("replays the inherited clicks once, in order, without arguments", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A", { checked = false }), f.row("B") })
			f.stored = json.encode({ schema = 1, at = 940,
				clicks = { { path = { "A" }, desired = true }, { path = { "B" } } } })
			helpers.assert_eq(f.gate.inherit(), 2)
			helpers.assert_eq(f.take(), { "get 2 " .. KEY, "delete " .. KEY,
				"info menu.click_gate: 2 menu click(s) inherited from the previous reload." })
			f.gate.replay_inherited()
			helpers.assert_eq(f.take(), {
				"current_items", "info menu.click_gate: Replayed menu click on 'A' runs on the current menu.", "ran A 0",
				"current_items", "info menu.click_gate: Replayed menu click on 'B' runs on the current menu.", "ran B 0",
			})
			f.gate.replay_inherited()
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(f.gate.inherit(), 0)
			helpers.assert_eq(f.take(), {
				"error menu.click_gate: The reload hand-off was already consumed; duplicate inherit refused." })
		end)
	end)

	helpers.it("keeps the state an inherited click asked for", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A", { checked = true }) })
			f.stored = json.encode({ schema = 1, at = 1000, clicks = { { path = { "A" }, desired = true } } })
			f.gate.inherit()
			f.take()
			f.gate.replay_inherited()
			helpers.assert_eq(f.take(), { "current_items",
				"info menu.click_gate: Replayed menu click on 'A' skipped: the row is already checked, the state its click asked for." })
		end)
	end)

	helpers.it("does nothing without a hand-off, before or after the read", function()
		with_gate(function(f)
			f.gate.replay_inherited()
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(f.gate.inherit(), 0)
			helpers.assert_eq(f.take(), { "get 2 " .. KEY })
			f.gate.replay_inherited()
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("replays nothing it could not read or delete", function()
		local record = json.encode({ schema = 1, at = 1000, clicks = { { path = { "A" } } } })
		for _, case in ipairs({
			{ get_raises = "no store", lines = { "get 2 " .. KEY,
				"error menu.click_gate: The reload hand-off could not be read: no store." } },
			{ delete_raises = "locked", lines = { "get 2 " .. KEY, "delete " .. KEY,
				"error menu.click_gate: The reload hand-off could not be deleted; it is not replayed." } },
			{ delete_answer = false, lines = { "get 2 " .. KEY, "delete " .. KEY,
				"error menu.click_gate: The reload hand-off could not be deleted; it is not replayed." } },
		}) do
			with_gate(function(f)
				f.stored = record
				f.get_raises, f.delete_raises, f.delete_answer = case.get_raises, case.delete_raises, case.delete_answer
				helpers.assert_eq(f.gate.inherit(), 0)
				helpers.assert_eq(f.take(), case.lines)
				f.gate.replay_inherited()
				helpers.assert_eq(f.take(), {})
			end)
		end
	end)
end)

helpers.describe("click gate: the hand-off a successor inherits", function()
	helpers.it("rejects a malformed record, whichever field is wrong", function()
		for _, text in ipairs({
			"{not json", json.encode("text"),
			json.encode({ schema = 2, at = 1000, clicks = {} }),
			json.encode({ schema = 1, at = "1000", clicks = {} }),
			json.encode({ schema = 1, at = 1000, clicks = "none" }),
		}) do
			with_gate(function(f)
				f.stored = text
				helpers.assert_eq(f.gate.inherit(), 0, text)
				helpers.assert_eq(f.take(), { "get 2 " .. KEY, "delete " .. KEY,
					"warn menu.click_gate: The reload hand-off is malformed; it is rejected." }, text)
			end)
		end
	end)

	helpers.it("rejects a record from the future or older than sixty seconds", function()
		for at, age in pairs({ [1002] = "-2", [939] = "61" }) do
			with_gate(function(f)
				f.stored = json.encode({ schema = 1, at = at, clicks = { { path = { "A" } } } })
				helpers.assert_eq(f.gate.inherit(), 0)
				helpers.assert_eq(f.take()[3],
					"warn menu.click_gate: The reload hand-off is " .. age .. " s old; it is rejected.")
			end)
		end
		with_gate(function(f)
			f.stored = json.encode({ schema = 1, at = 1000, clicks = { { path = { "A" } } } })
			helpers.assert_eq(f.gate.inherit(), 1, "a record of this very second is valid")
		end)
	end)

	helpers.it("rejects the whole record when one click is malformed", function()
		for _, bad in ipairs({ "text", { path = { 3 } }, { path = { "B" }, desired = "yes" } }) do
			with_gate(function(f)
				f.items = f.gate.wrap({ f.row("A") })
				f.stored = json.encode({ schema = 1, at = 1000, clicks = { { path = { "A" } }, bad } })
				helpers.assert_eq(f.gate.inherit(), 0)
				helpers.assert_eq(f.take()[3],
					"warn menu.click_gate: The reload hand-off holds a malformed click; it is rejected.")
				f.gate.replay_inherited()
				helpers.assert_eq(f.take(), {}, "no click of a rejected record runs")
			end)
		end
	end)
end)
