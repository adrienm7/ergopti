--- tests/unit/menu/ui/builder/test_click_gate_mut.lua

--- ==============================================================================
--- MODULE: Menubar Click Gate Decisions
--- DESCRIPTION:
--- States the whole transcript of each click gate decision: which port is asked,
--- which row runs with which arguments, what is stored for the successor and
--- what the log tells, limits included.
--- ==============================================================================

local helpers = require("tests.helpers")

local Shared = require("tests.support.menu.click_gate_world_mut")
local with_gate = Shared.with_gate
local HELD = Shared.HELD

local PORTS = { "terminal_pending", "is_reloading", "stale", "refresh", "current_items",
	"schedule", "notify_lost", "now", "around_click" }





-- =======================================
-- =======================================
-- ======= 1/ Ports And Row Gating =======
-- =======================================
-- =======================================

helpers.describe("click gate: ports and gated rows", function()
	helpers.it("names the port it misses", function()
		with_gate(function(f, ClickGate)
			for _, name in ipairs(PORTS) do
				local kept = f.deps[name]
				f.deps[name] = nil
				local ok, err = pcall(ClickGate.new, f.deps)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(tostring(err), "click gate port missing: " .. name)
				f.deps[name] = kept
			end
		end)
	end)

	helpers.it("needs a dependency table and a whole store port", function()
		with_gate(function(f, ClickGate)
			local ok, err = pcall(ClickGate.new, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "click gate dependencies are required")
			for _, name in ipairs({ "get", "set", "delete" }) do
				local kept = f.deps.store[name]
				f.deps.store[name] = nil
				ok, err = pcall(ClickGate.new, f.deps)
				helpers.assert_eq(ok, false, name)
				helpers.assert_contains(tostring(err), "click gate store port is required")
				f.deps.store[name] = kept
			end
			f.deps.store = nil
			ok, err = pcall(ClickGate.new, f.deps)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "click gate store port is required")
		end)
	end)

	helpers.it("keeps the persisted key a successor reads", function()
		with_gate(function(_, ClickGate) helpers.assert_eq(ClickGate.REPLAY_KEY, "menu_reload_replay") end)
	end)

	helpers.it("wraps nested rows once, skips what is no row and survives a cycle", function()
		with_gate(function(f)
			local leaf = f.row("Leaf")
			local raw = leaf.fn
			local tree = { 3, { title = "Folder", menu = { leaf } }, { title = "Plain", fn = "text" } }
			tree[2].menu[2] = { title = "Loop", menu = tree }
			helpers.assert_true(rawequal(f.gate.wrap(tree), tree), "the tree is gated in place")
			helpers.assert_true(leaf.fn ~= raw)
			helpers.assert_eq(tree[3].fn, "text")
			local gated = leaf.fn
			f.gate.wrap(tree)
			helpers.assert_true(rawequal(leaf.fn, gated), "a gated row keeps its gate")
			helpers.assert_eq(f.gate.wrap(nil), nil)
		end)
	end)

	helpers.it("lets a replaced tree be collected", function()
		with_gate(function(f)
			local probe = setmetatable({}, { __mode = "k" })
			do
				local tree = f.gate.wrap({ { title = "Old", fn = function() return f end } })
				probe[tree[1].fn] = true
			end
			collectgarbage("collect")
			collectgarbage("collect")
			helpers.assert_eq(next(probe), nil, "the gate must not pin rows of an old menu")
		end)
	end)

	helpers.it("runs a live click in its scope with its arguments, holes included, and answers it", function()
		with_gate(function(f)
			local tree = f.gate.wrap({ { title = "Folder", menu = { f.row("Leaf") } } })
			helpers.assert_eq({ tree[1].menu[1].fn(nil, "b", nil) }, { "Leaf answered", 2 })
			helpers.assert_eq(f.take(), { "scope Folder/Leaf", "ran Leaf 3 nil b nil" })
		end)
	end)
end)

helpers.describe("click gate: ports and gated rows", function()
	helpers.it("runs Quit at once during a reload, outside any scope", function()
		with_gate(function(f)
			local tree = f.gate.wrap({ f.row("Quit", { bypasses_reload = true }) })
			f.terminal = true
			helpers.assert_eq({ tree[1].fn("x", nil) }, { "Quit answered", 2 })
			helpers.assert_eq(f.take(), {
				"info menu.click_gate: Menu click on 'Quit' runs at once; it wins over a reload in flight.",
				"ran Quit 2 x nil",
			})
			helpers.assert_eq(#f.timers, 0)
		end)
	end)

	helpers.it("joins a Reload click to the reload in flight only", function()
		with_gate(function(f)
			local tree = f.gate.wrap({ f.row("Reload", { joins_reload = true }) })
			f.terminal = true
			helpers.assert_eq(select("#", tree[1].fn()), 1)
			helpers.assert_eq(f.take(), {
				"info menu.click_gate: Menu click on 'Reload' joined the reload in flight; no second reload.",
			})
			helpers.assert_eq(#f.timers, 0)
			f.terminal = false
			tree[1].fn()
			helpers.assert_eq(f.take(), { "scope Reload", "ran Reload 0" })
		end)
	end)

	helpers.it("reads a truthy flag or state that is not true as absent", function()
		with_gate(function(f)
			local tree = f.gate.wrap({ f.row("Row", { joins_reload = 1, bypasses_reload = 1 }) })
			f.terminal, f.stale = 1, 1
			tree[1].fn()
			helpers.assert_eq(f.take(), { "scope Row", "ran Row 0" })
			f.terminal = true
			tree[1].fn()
			helpers.assert_eq(f.take(), {
				"info menu.click_gate: Menu click on 'Row' held: a reload is in progress; it runs once the reload ends.",
			})
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Stale Tree =======
-- =============================
-- =============================

helpers.describe("click gate: a click on a stale tree", function()
	helpers.it("runs on the refreshed tree, outside the clicked tree's scope", function()
		with_gate(function(f)
			local old = f.gate.wrap({ { title = "Folder", menu = { f.row("Leaf", { checked = false }) } } })
			f.fresh = f.gate.wrap({ { title = "Folder", menu = { f.row("Leaf", { checked = false }) } } })
			f.stale = true
			helpers.assert_eq(select("#", old[1].menu[1].fn(nil, "b")), 1)
			helpers.assert_eq(f.take(), {
				"refresh",
				"info menu.click_gate: Stale menu click on 'Folder > Leaf' runs on the current menu.",
				"ran Leaf 2 nil b",
			})
		end)
	end)

	helpers.it("skips a row that already shows the state asked for, either way", function()
		with_gate(function(f)
			local old = f.gate.wrap({ f.row("Row", { checked = false }), f.row("Other", { checked = true }) })
			f.fresh = f.gate.wrap({ f.row("Row", { checked = true }), f.row("Other", { checked = false }) })
			f.stale = true
			old[1].fn()
			old[2].fn()
			helpers.assert_eq(f.take(), {
				"refresh",
				"info menu.click_gate: Stale menu click on 'Row' skipped: the row is already checked, the state its click asked for.",
				"refresh",
				"info menu.click_gate: Stale menu click on 'Other' skipped: the row is already unchecked, the state its click asked for.",
			})
		end)
	end)

	helpers.it("reports the click lost when its row left the refreshed tree or has no gated action", function()
		with_gate(function(f)
			local old = f.gate.wrap({ f.row("Row") })
			f.stale = true
			for _, fresh in ipairs({ {}, { f.row("Row") }, { { title = "Row" } } }) do
				f.fresh = fresh
				old[1].fn()
				helpers.assert_eq(f.take(), {
					"refresh",
					"warn menu.click_gate: Menu click(s) on Row could not be applied.",
					"notify_lost",
				})
			end
		end)
	end)

	helpers.it("runs as clicked when the refresh fails or answers no tree", function()
		with_gate(function(f)
			local old = f.gate.wrap({ f.row("Row") })
			f.stale = true
			for _, fresh in ipairs({ false, { raises = "no build" } }) do
				f.fresh = fresh
				old[1].fn("x")
				helpers.assert_eq(f.take(), {
					"refresh",
					"warn menu.click_gate: Menu tree could not be refreshed for a click on 'Row'; it runs as clicked.",
					"scope Row", "ran Row 1 x",
				})
			end
		end)
	end)

	helpers.it("runs as clicked when the staleness cannot be read", function()
		with_gate(function(f)
			local old = f.gate.wrap({ f.row("Row") })
			f.stale = { raises = "unknown" }
			old[1].fn()
			helpers.assert_eq(f.take(), { "scope Row", "ran Row 0" })
		end)
	end)
end)

helpers.describe("click gate: a click on a stale tree", function()
	helpers.it("logs an action that raises on the refreshed tree and does not call it lost", function()
		with_gate(function(f)
			local old = f.gate.wrap({ f.row("Row") })
			f.fresh = f.gate.wrap({ { title = "Row", fn = function() error("broken action", 0) end } })
			f.stale = true
			old[1].fn()
			helpers.assert_eq(f.take(), {
				"refresh",
				"info menu.click_gate: Stale menu click on 'Row' runs on the current menu.",
				"error menu.click_gate: Menu action 'Row' raised: broken action",
			})
		end)
	end)

	helpers.it("logs a lost click notice that raises", function()
		with_gate(function(f)
			local old = f.gate.wrap({ f.row("Row") })
			f.stale, f.fresh, f.notify_raises = true, {}, "no notifier"
			old[1].fn()
			helpers.assert_eq(f.take(), {
				"refresh",
				"warn menu.click_gate: Menu click(s) on Row could not be applied.",
				"notify_lost",
				"error menu.click_gate: Lost menu click notice failed: no notifier.",
			})
		end)
	end)
end)

helpers.describe("click gate: clicks held during a reload", function()
	helpers.it("polls four times a second with one timer and runs the clicks in order once released", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A"), f.row("B") })
			f.terminal = true
			helpers.assert_eq(select("#", f.items[1].fn("x", nil)), 1)
			f.items[2].fn()
			helpers.assert_eq(f.take(), { HELD:format("A"), HELD:format("B") })
			helpers.assert_eq(f.delays, { 0.25 }, "one timer waits for every held click")
			f.fire()
			helpers.assert_eq(f.delays, { 0.25, 0.25 }, "still pending: armed again")
			helpers.assert_eq(f.take(), {})
			f.terminal = false
			f.fire()
			helpers.assert_eq(f.take(), {
				"info menu.click_gate: The reload ended without replacing the driver; 2 held menu click(s) run in place.",
				"current_items",
				"info menu.click_gate: Held menu click on 'A' runs on the current menu.",
				"ran A 2 x nil",
				"current_items",
				"info menu.click_gate: Held menu click on 'B' runs on the current menu.",
				"ran B 0",
			})
			helpers.assert_eq(#f.delays, 2)
			f.fire()
			helpers.assert_eq(f.take(), {})
		end)
	end)

	helpers.it("waits thirty seconds from the first held click, that second included, then reports all lost", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A"), f.row("B") })
			f.terminal = true
			f.items[1].fn()
			f.clock = 1010
			f.items[2].fn()
			f.take()
			f.clock = 1030
			f.fire()
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(#f.timers, 1, "thirty seconds are still waited for")
			f.clock = 1030.5
			f.fire()
			helpers.assert_eq(f.take(), {
				"warn menu.click_gate: The reload is still pending after 30 s; 2 held menu click(s) dropped.",
				"warn menu.click_gate: Menu click(s) on A, B could not be applied.",
				"notify_lost",
			})
			helpers.assert_eq(#f.timers, 0)
			f.items[1].fn()
			f.clock = 1060
			f.take()
			f.fire()
			helpers.assert_eq(f.take(), {}, "a later click has its own wait")
			helpers.assert_eq(#f.timers, 1)
		end)
	end)

	helpers.it("measures a new wait after the held clicks ran", function()
		with_gate(function(f)
			f.items = f.gate.wrap({ f.row("A") })
			f.terminal = true
			f.items[1].fn()
			f.terminal = false
			f.fire()
			f.clock, f.terminal = 2000, true
			f.items[1].fn()
			f.take()
			f.fire()
			helpers.assert_eq(f.take(), {})
			helpers.assert_eq(#f.timers, 1)
		end)
	end)
end)
