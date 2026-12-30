--- tests/unit/menu/ui/builder/test_click_gate_failed_ports_mut.lua

--- ==============================================================================
--- MODULE: Menubar Click Gate Failed Ports
--- DESCRIPTION:
--- A port that raises has not answered, even when what it raises looks like an
--- answer: Lua raises any value, so the gate must judge the call before the
--- value. Also states the reports and hand-offs of several clicks at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local Recorder = require("tests.support.menu.builder_recorder_mut")

local MODULE = "menu.ui.builder.click_gate"
local LOG = "menu.click_gate: "
local KEY = "menu_reload_replay"

--- Runs a body over a gate whose ports the test replaces in `ports`.
--- @param body function Receives (fixture, module).
--- @param codec table|nil Double of the JSON module.
local function with_gate(body, codec)
	local recorder = Recorder.new("menu.click_gate")
	local doubles = { ["core.logger.engine.logger"] = recorder.logger }
	if codec then doubles["core.text.engine.json"] = codec end
	Recorder.with_modules({ MODULE }, doubles, function()
		local ClickGate = require(MODULE)
		local f = { take = recorder.take, logger = recorder.logger, terminal = false, stored = nil, timers = {} }
		--- A row whose action notes the menu it was run from.
		function f.row(title, menu_name)
			return { title = title, fn = function(...)
				recorder.note("ran " .. title .. " of " .. menu_name .. " with " .. select("#", ...))
			end }
		end
		f.items = { f.row("A", "current"), f.row("B", "current") }
		f.ports = {
			terminal_pending = function() return f.terminal end,
			is_reloading = function() return true end,
			stale = function() return false end,
			refresh = function() error("no refresh was expected", 0) end,
			current_items = function() return f.items end,
			schedule = function(_, fn)
				f.timers[#f.timers + 1] = fn
				return true
			end,
			notify_lost = function() recorder.note("notify_lost") end,
			now = function() return 1000 end,
			around_click = function(_, run) return run() end,
			store = {
				get = function() return f.stored end,
				set = function(_, text)
					f.stored = text
					return true
				end,
				delete = function() f.stored = nil end,
			},
		}
		f.gate = ClickGate.new(setmetatable({ store = f.ports.store }, { __index = function(_, name)
			-- Read at each call, so a test replaces a port after the gate exists.
			return function(...) return f.ports[name](...) end
		end }))
		f.gate.wrap(f.items)
		body(f, ClickGate)
	end)
end

--- A port that raises this value.
local function raises(value)
	return function() error(value, 0) end
end

--- Clicks these rows of the current menu while a reload is in flight.
local function hold_rows(f, count)
	f.terminal = true
	for index = 1, count do f.items[index].fn() end
	f.take()
end





-- =================================
-- =================================
-- ======= 1/ Clicks Running =======
-- =================================
-- =================================

helpers.describe("click gate: a raised value is no answer", function()
	helpers.it("runs a click as clicked when the staleness check raises true", function()
		with_gate(function(f)
			f.ports.stale = raises(true)
			f.items[1].fn("x")
			helpers.assert_eq(f.take(), { "ran A of current with 1" })
		end)
	end)

	helpers.it("runs a click as clicked when the refresh raises a tree", function()
		with_gate(function(f)
			f.ports.stale = function() return true end
			f.ports.refresh = raises(f.gate.wrap({ f.row("A", "raised") }))
			f.items[1].fn()
			helpers.assert_eq(f.take(), {
				"warn " .. LOG .. "Menu tree could not be refreshed for a click on 'A'; it runs as clicked.",
				"ran A of current with 0",
			})
		end)
	end)

	helpers.it("replays on the current tree when the staleness check raises true", function()
		with_gate(function(f)
			f.ports.stale = raises(true)
			f.ports.refresh = function() return f.gate.wrap({ f.row("A", "refreshed") }) end
			f.gate.replay({ { path = { "A" }, args = { n = 0 } } }, "Held")
			helpers.assert_eq(f.take(), {
				"info " .. LOG .. "Held menu click on 'A' runs on the current menu.",
				"ran A of current with 0",
			})
		end)
	end)

	helpers.it("replays on the current tree when the refresh raises a tree", function()
		with_gate(function(f)
			f.ports.stale = function() return true end
			f.ports.refresh = raises(f.gate.wrap({ f.row("A", "raised") }))
			f.gate.replay({ { path = { "A" }, args = { n = 0 } } }, "Held")
			helpers.assert_eq(f.take(), {
				"info " .. LOG .. "Held menu click on 'A' runs on the current menu.",
				"ran A of current with 0",
			})
		end)
	end)

	helpers.it("names every held click when the wait cannot be armed again", function()
		with_gate(function(f)
			hold_rows(f, 2)
			helpers.assert_eq(#f.timers, 1)
			f.ports.schedule = function() return false end
			f.timers[1]()
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "Held menu clicks cannot wait for the reload: its timer did not commit.",
				"warn " .. LOG .. "Menu click(s) on A, B could not be applied.",
				"notify_lost",
			})
		end)
	end)

	helpers.it("logs a raising action with its cause last", function()
		with_gate(function(f)
			local lines = {}
			f.logger.error = function(...) lines[#lines + 1] = { ... } end
			local tree = f.gate.wrap({ { title = "A", fn = raises("broken row") } })
			f.ports.current_items = function() return tree end
			f.gate.replay({ { path = { "A" }, args = { n = 0 } } }, "Held")
			helpers.assert_eq(#lines, 1)
			helpers.assert_eq({ lines[1][1], lines[1][2], lines[1][3], #lines[1] },
				{ "menu.click_gate", "Menu action '%s' raised: %s", "A", 4 })
			helpers.assert_eq(lines[1][4]:match("^[^\n]*"), "broken row")
		end)
	end)
end)

helpers.describe("click gate: a raised value is no answer", function()
	helpers.it("names its missing dependencies exactly", function()
		with_gate(function(f, ClickGate)
			--- The refusal without the position the runner's assert may put before it.
			local function refusal(deps)
				local ok, err = pcall(ClickGate.new, deps)
				helpers.assert_eq(ok, false)
				return tostring(err):match("click gate.*$")
			end
			helpers.assert_eq(refusal(nil), "click gate dependencies are required")
			f.ports.store = {}
			helpers.assert_eq(refusal(f.ports), "click gate store port is required")
		end)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Hand-off =======
-- ===========================
-- ===========================

--- The record a hand-off holds for these single-row paths.
local function record_of(at, ...)
	local clicks = {}
	for index, title in ipairs({ ... }) do clicks[index] = { path = { title } } end
	return { schema = 1, at = at, clicks = clicks }
end

local INVALID = "warn " .. LOG .. "The previous reload hand-off is invalid or expired; it is not renewed."

helpers.describe("click gate: a hand-off read or written in part", function()
	helpers.it("joins several earlier clicks in their order", function()
		with_gate(function(f)
			f.stored = json.encode(record_of(990, "X", "Y"))
			hold_rows(f, 2)
			helpers.assert_eq(f.gate.handoff(), true)
			helpers.assert_eq(json.decode(f.stored), record_of(1000, "X", "Y", "A", "B"))
			helpers.assert_eq(f.take(), { "info " .. LOG .. "2 held menu click(s) handed to the reloaded menu." })
		end)
	end)

	helpers.it("does not renew a hand-off holding a click that is no record", function()
		with_gate(function(f)
			f.stored = json.encode({ schema = 1, at = 990, clicks = { 5 } })
			hold_rows(f, 1)
			f.gate.handoff()
			helpers.assert_eq(json.decode(f.stored), record_of(1000, "A"))
			helpers.assert_eq(f.take(), { INVALID, "info " .. LOG .. "1 held menu click(s) handed to the reloaded menu." })
		end)
	end)

	helpers.it("does not renew what the decoder raised", function()
		local written
		with_gate(function(f)
			f.stored = "earlier text"
			hold_rows(f, 1)
			f.gate.handoff()
			helpers.assert_eq(written, record_of(1000, "A"))
			helpers.assert_eq(f.stored, "new text")
			helpers.assert_eq(f.take()[1], INVALID)
		end, {
			decode = raises(record_of(990, "X")),
			encode = function(value)
				written = value
				return "new text"
			end,
		})
	end)

	helpers.it("reports the clicks lost when the store raises true", function()
		with_gate(function(f)
			hold_rows(f, 1)
			f.ports.store.set = raises(true)
			f.gate.handoff()
			helpers.assert_eq(f.take(), {
				"error " .. LOG .. "1 held menu click(s) could not be handed to the reloaded menu: true.",
				"warn " .. LOG .. "Menu click(s) on A could not be applied.",
				"notify_lost",
			})
		end)
	end)

	helpers.it("treats a reload intent that raises true as a quit", function()
		with_gate(function(f)
			hold_rows(f, 1)
			f.ports.is_reloading = raises(true)
			f.gate.handoff()
			helpers.assert_eq(f.stored, nil)
			helpers.assert_eq(f.take(), { "warn " .. LOG .. "Held menu click on A dropped: the driver is quitting." })
		end)
	end)

	helpers.it("inherits nothing the decoder raised", function()
		with_gate(function(f)
			f.stored = "earlier text"
			helpers.assert_eq(f.gate.inherit(), 0)
			helpers.assert_eq(f.take(), { "warn " .. LOG .. "The reload hand-off is malformed; it is rejected." })
		end, { decode = raises(record_of(1000, "A")), encode = json.encode })
	end)

	helpers.it("inherits nothing from half a second in the future", function()
		with_gate(function(f)
			f.stored = json.encode(record_of(1000.5, "A"))
			helpers.assert_eq(f.gate.inherit(), 0)
			local lines = f.take()
			helpers.assert_eq(#lines, 1)
			helpers.assert_contains(lines[1], " s old; it is rejected.")
		end)
	end)
end)

helpers.describe("click gate: a hand-off read or written in part", function()
	helpers.it("inherits nothing beside a click that is no record", function()
		with_gate(function(f)
			f.stored = json.encode({ schema = 1, at = 1000, clicks = { { path = { "A" } }, 5 } })
			helpers.assert_eq(f.gate.inherit(), 0)
			helpers.assert_eq(f.take(),
				{ "warn " .. LOG .. "The reload hand-off holds a malformed click; it is rejected." })
			f.gate.replay_inherited()
			helpers.assert_eq(f.take(), {}, "the valid click before it is not replayed either")
			helpers.assert_eq(f.stored, nil, KEY .. " is consumed")
		end)
	end)
end)
