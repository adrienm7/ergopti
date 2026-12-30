--- tests/unit/platform/input/keyboard_hook/state/test_number_row_currency.lua

--- ==============================================================================
--- MODULE: What Lets The Number Row Be Reordered
--- DESCRIPTION:
--- The hook types the row in another order only while every native owner it was
--- opened with is still in place. When one is missing at the start, or replaced
--- later, the row goes back to the layout's own characters: no key is lost, no
--- key stays down and the native observers are closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_rows")
local Lease = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_lease")

local KEY_1, DOWN, REPEAT, UP = 2, 1, 2, 0
local REORDERED = "42:1 2:1 42:0 2:0"
local FINDER = "hotstrings.engine.device_finder"

--- Taps the first digit key and returns what reached the desktop.
local function tap(s, at_ms)
	s.edge("a", KEY_1, DOWN, at_ms)
	s.edge("a", KEY_1, UP, at_ms + 5)
	return Rows.wire(s)
end

--- Lets a case rewrite what the device inventory says of one keyboard.
local function with_inventory(row)
	local finder = package.loaded[FINDER]
	local original = finder.physical_sources
	finder.physical_sources = function(paths)
		local found = original(paths)
		if #paths == 1 and row.inventory then return row.inventory(found, paths[1]) end
		return found
	end
end

-- A native observer absent or refusing at the start: { name, prepare(row, s), kernel closes }.
local ABSENT = {
	{ "no kernel source on this writer", function(_, s) s.writer.capture_kernel_source = false end, 0 },
	{ "no kernel source ports on this writer", function(_, s) s.writer.kernel_source_ports = false end, 0 },
	{ "a refused kernel source", function(row) row.answer.kernel = function() return nil end end, 0 },
	{ "a failing kernel source", function(row) row.answer.kernel = function() error("no source") end end, 0 },
	{ "a refused layout row", function(row) row.answer.capture_rows = function() return nil end end, 1 },
	{ "a failing layout row", function(row) row.answer.capture_rows = function() error("no row") end end, 1 },
	{ "layout rows without ports", function(row) row.answer.row_ports = function() return nil end end, 1 },
	{ "a keymap that has no rows", function() package.loaded["layouts.adapters.xkb_capture"].capture_receiving_rows = nil end, 0 },
	{ "a keymap that has no row ports", function() package.loaded["layouts.adapters.xkb_capture"].receiving_row_ports = nil end, 0 },
	{ "no device inventory", function() package.loaded[FINDER].physical_sources = nil end, 0 },
}

helpers.describe("keyboard hook: a number row that cannot be reordered", function()

	helpers.it("types natively when a native owner is missing, and closes what it opened", function()
		for _, case in ipairs(ABSENT) do
			Rows.with_rows({ prepare = case[2] }, function(s, row)
				helpers.assert_true(s.hook.isRunning(), case[1] .. ": the keyboard is still captured")
				helpers.assert_eq(tap(s, 10), "2:1 2:0", case[1] .. ": the layout's own key")
				helpers.assert_eq(Rows.typed(row), "&", case[1])
				helpers.assert_eq(row.kernel_closes, case[3], case[1] .. ": the opened kernel source is closed")
			end)
		end
	end)

	helpers.it("types natively without the grab", function()
		Rows.with_rows(nil, function(s, row)
			s.hook.stop()
			local opened = row.opened
			local options = {}
			for name, value in pairs(s.start_options) do options[name] = value end
			options.numberRowMode, options.intercept = "digits", false
			s.hook.start(options)
			helpers.assert_true(s.hook.isRunning())
			helpers.assert_eq(row.opened, opened, "nothing is typed for the user in observe mode")
		end)
	end)

	helpers.it("keeps an unclosed kernel source as a debt that refuses the next start", function()
		local closes = false
		local function prepare(row)
			row.answer.capture_rows = function() return nil end
			row.answer.kernel_ports = function() return { close = function() return closes end } end
		end
		Rows.with_rows({ prepare = prepare }, function(s, row)
			helpers.assert_eq(tap(s, 10), "2:1 2:0")
			helpers.assert_eq(s.hook.release_remapped(), false, "the source is still open")
			helpers.assert_eq(s.hook.isRunning(), true)
			closes = true
			helpers.assert_eq(s.hook.release_remapped(), true, "closed at last")
			row.answer.capture_rows = nil
			helpers.assert_eq(s.hook.set_remapper(nil), true)
			helpers.assert_eq(tap(s, 100), REORDERED, "the row is reordered again once nothing is owed")
		end)
	end)

end)

-- What the inventory may answer for a keyboard whose row must stay native.
local UNFIT = {
	{ "two entries", function(found) return { found[1], found[1] } end },
	{ "no entry", function() return {} end },
	{ "no list", function() return nil end },
	{ "a list with a metatable", function(found) return setmetatable(found, {}) end },
	{ "an entry with a metatable", function(found) setmetatable(found[1], {}); return found end },
	{ "an entry that is no table", function() return { "keyboard" } end },
	{ "another path", function(found) found[1].path = "/dev/input/other"; return found end },
	{ "no name", function(found) found[1].name = nil; return found end },
	{ "an empty name", function(found) found[1].name = ""; return found end },
	{ "the daemon's own keyboard", function(found)
		found[1].name = require("platform.input.device_names").VIRTUAL_KEYBOARD
		return found
	end },
	{ "no sysfs path", function(found) found[1].sysfs = nil; return found end },
	{ "an empty sysfs path", function(found) found[1].sysfs = ""; return found end },
}

helpers.describe("keyboard hook: a keyboard whose row may be reordered", function()

	helpers.it("is one the inventory names in full, and never the daemon's own", function()
		Rows.with_rows({ prepare = with_inventory }, function(s, row)
			for index, case in ipairs(UNFIT) do
				row.inventory = nil
				helpers.assert_eq(tap(s, index * 100), REORDERED, "before " .. case[1])
				row.inventory = case[2]
				helpers.assert_eq(tap(s, index * 100 + 50), "2:1 2:0", case[1] .. " leaves the key native")
			end
		end)
	end)

	helpers.it("is one that needs no physical proof", function()
		Rows.with_rows({ prepare = with_inventory }, function(s, row)
			row.inventory = function(found) found[1].physical = false; return found end
			helpers.assert_eq(tap(s, 10), REORDERED, "a remapper's virtual keyboard is typed on too")
		end)
	end)

	helpers.it("is refused by the native rows, before or after the inventory", function()
		Rows.with_rows(nil, function(s, row)
			for _, refused_call in ipairs({ 1, 2 }) do
				local calls = 0
				row.answer.input_allowed = function() calls = calls + 1; return calls ~= refused_call end
				helpers.assert_eq(tap(s, refused_call * 100), "2:1 2:0", "refused at look " .. refused_call)
			end
			row.answer.input_allowed = nil
			helpers.assert_eq(tap(s, 900), REORDERED)
		end)
	end)

end)

--- Every function and module the reordered row was opened with.
--- @param s table The session.
--- @return table cases Array of { owner, name, value, message }.
local function replacements(s)
	local cases = {}
	local function add(owner, name, value, message) cases[#cases + 1] = { owner, name, value, message } end
	local capture, finder = package.loaded["layouts.adapters.xkb_capture"], package.loaded[FINDER]
	local lent = {
		{ s.writer, "the writer", { "capture_output", "capture_output_observer", "output_view", "acquire_transaction",
			"transaction_view", "transaction_current", "transaction_emit", "dispatch_transaction", "commit_transaction",
			"retire_transaction", "close_owned", "capture_kernel_source", "kernel_source_ports" } },
		{ capture, "the keymap", { "capture_receiving_rows", "receiving_row_ports" } },
		{ finder, "the inventory", { "physical_sources" } },
		{ s.reader, "the reader", { "event_current", "source_current" } },
		{ require("platform.input.modifier_broker"), "the output custody", { "for_channel" } },
	}
	for _, entry in ipairs(lent) do
		for _, name in ipairs(entry[3]) do add(entry[1], name, Lease.lookalike(entry[1][name]), entry[2] .. "'s " .. name) end
	end
	for _, name in ipairs({ "layouts.adapters.xkb_capture", "platform.input.uinput_writer", FINDER, "platform.input.evdev_reader" }) do
		local copy = {}
		for key, value in pairs(package.loaded[name]) do copy[key] = value end
		add(package.loaded, name, copy, "another copy of " .. name)
	end
	return cases
end

helpers.describe("keyboard hook: a number row whose owners change", function()

	helpers.it("goes back to the layout's own key and closes the native rows", function()
		local total = 0
		Rows.with_rows(nil, function(s) total = #replacements(s) end)
		for index = 1, total do
			Rows.with_rows(nil, function(s, row)
				local owner, name, value, message = unpack(replacements(s)[index])
				helpers.assert_eq(tap(s, 10), REORDERED, "before " .. message)
				Lease.with_field(owner, name, value, function()
					s.edge("a", KEY_1, DOWN, 100)
					helpers.assert_true(Rows.count(row, "close") >= 1, message .. " replaced closes the rows")
					s.edge("a", KEY_1, UP, 110)
				end)
				helpers.assert_true(s.hook.isRunning(), message .. " replaced does not stop the keyboard")
			end)
		end
	end)

	helpers.it("releases a held digit at once and swallows the rest of its press", function()
		Rows.with_rows(nil, function(s)
			s.edge("a", KEY_1, DOWN, 10)
			Rows.wire(s)
			Lease.with_field(s.writer, "output_view", Lease.lookalike(s.writer.output_view), function()
				s.edge("a", KEY_1, REPEAT, 300)
				helpers.assert_eq(Rows.wire(s), "2:0", "the key goes up with its owner")
				s.edge("a", KEY_1, REPEAT, 330)
				s.edge("a", KEY_1, UP, 360)
				helpers.assert_eq(Rows.wire(s), "", "its repeats and its release have nothing left to say")
				helpers.assert_eq(tap(s, 400), "2:1 2:0", "the next press is the layout's own")
			end)
		end)
	end)

	helpers.it("opens the rows again when the desktop's keymap answers refuse", function()
		Rows.with_rows(nil, function(s, row)
			helpers.assert_eq(row.opened, 1)
			local answers = 0
			row.answer.drive = function() answers = answers + 1; return answers ~= 1 end
			s.pump_at(50)
			helpers.assert_eq(row.opened, 2, "a refused look closes the rows and opens fresh ones")
			helpers.assert_eq(Rows.count(row, "close"), 1)
			helpers.assert_eq(tap(s, 100), REORDERED)
			row.answer.drive = function() error("the display is gone") end
			s.pump_at(200)
			helpers.assert_eq(Rows.count(row, "close"), 2, "a failing look counts as a refusal")
		end)
	end)

end)
