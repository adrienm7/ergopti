--- tests/unit/platform/input/keyboard_hook/dispatch/test_lost_sources.lua

--- ==============================================================================
--- MODULE: A Source That Fails Or Loses Events
--- DESCRIPTION:
--- A keyboard that is unplugged lifts the keys it held and leaves the others
--- working; the last one puts the hook in recovery and gives every grabbed mouse
--- back. A queue that overflowed is ignored up to its next complete frame, then
--- the real key state is read again. Whatever cannot be released stops the
--- capture.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, CTRL, LEFT = 30, 31, 29, 0x110
local EV_KEY, EV_SYN, EV_REL = Dispatch.EV_KEY, Dispatch.EV_SYN, Dispatch.EV_REL
local KEYBOARD, MOUSE = Dispatch.KEYBOARD_SLOT, Dispatch.MOUSE_SLOT
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
local UNPLUGGED, DROPPED, FRAME = { fatal = "unplugged" }, { EV_SYN, 3, 0 }, { EV_SYN, 0, 0 }

local function watch(s) for _ = 1, s.hook.DEVICE_CHECK_TICKS do s.hook.check_device() end end

helpers.describe("lost keyboard", function()
	helpers.it("lifts its keys and leaves the other keyboard working", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq(s.wire, { "30:1", "30:0" })
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering(), s.logged("error") }, { true, true, 1 })
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, KEY_S, 1 })
			s.hook.pump()
			assert_eq(s.wire[3], "31:1")
		end)
	end)

	helpers.it("lifts the engine's keys that went out on it", function()
		local engine = Engines.new({ process = function(_, code) if code == KEY_A then return { { code = CTRL, value = 1, holder = "a" } } end end },
			{ has_combinations = false })
		Dispatch.session({ keyboards = BOTH, engine = engine }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq(s.wire, { "29:1", "29:0" })
			assert_eq(s.hook.isRunning(), true)
		end)
	end)

	helpers.it("waits for a keyboard once the last one is gone", function()
		Dispatch.session(nil, function(s)
			s.queue(KEYBOARD, UNPLUGGED, { EV_KEY, KEY_A, 1 })
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering(), s.hook.idle_wait(5) }, { false, true, nil })
			watch(s)
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { true, false })
		end)
	end)

	helpers.it("says so when every keyboard was closed behind its back", function()
		Rows.session(nil, function(s, rows)
			s.slots[KEYBOARD] = nil
			local warned = s.logged("warn")
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering(), s.logged("warn") - warned }, { false, true, 1 })
			assert_eq(rows.closes, 1, "the number row goes with its source")
		end)
	end)

	helpers.it("stops when the reader could not close it", function()
		Dispatch.session({ keyboards = BOTH }, function(s)
			s.on.reader.has_native_origin_debt = function() return true end
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, false })
		end)
	end)

	helpers.it("stops when the engine or the output cannot let its keys go", function()
		local engine = Engines.new({ process = function() return {} end, ack_retirement = function() return false end })
		Dispatch.session({ keyboards = BOTH, engine = engine }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, false }, "the engine refused")
			engine.answers = {}
		end)
		Rows.session({ keyboards = BOTH }, function(s, rows)
			rows.on.close = function() return false end
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, false }, "the number row stayed open")
			rows.on.close = nil
		end)
	end)
end)

helpers.describe("lost keyboard with several keys down", function()
	-- The held keys come from a table without an order of its own, so each round
	-- holds another run of keys: one of them alone could be lifted in order by luck.
	helpers.it("lifts its keys in order whichever are held", function()
		for first = 16, 25 do
			for last = first + 3, 28 do
				Dispatch.session({ keyboards = BOTH }, function(s)
					local lifted = {}
					for code = first, last do
						s.type({ code, 1 })
						lifted[#lifted + 1] = code .. ":0"
					end
					s.queue(KEYBOARD, UNPLUGGED)
					s.hook.pump()
					assert_eq(s.written(#lifted + 1), lifted, ("keys %d to %d"):format(first, last))
				end)
			end
		end
	end)
end)

--- Runs a capture whose layer holds the mouse with its left button down.
local function holding(options, body)
	local engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return true end })
	Dispatch.session({ engine = engine, pointers = { Dispatch.MOUSE }, keyboards = options.keyboards,
		start = { onEmitRelative = function() return true end, onPointerEvent = options.reports } }, function(s)
		s.type({ KEY_A, 1 }, { KEY_A, 0 })
		s.mouse({ EV_KEY, LEFT, 1 })
		s.device.grabs, s.wire = {}, {}
		body(s)
	end)
end

helpers.describe("lost keyboard: a mouse the layer holds", function()
	helpers.it("is lifted and given back with the last keyboard, then taken again", function()
		holding({}, function(s)
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.wire, s.device.grabs, s.hook.isRecovering() }, { { "272:0" }, { "ungrab " .. MOUSE }, true })
			watch(s)
			s.device.down, s.device.grabs = {}, {}
			s.type({ KEY_A, 1 })
			assert_eq(s.device.grabs, { "grab " .. MOUSE }, "the next hold takes it anew")
		end)
	end)

	helpers.it("stays held while another keyboard works", function()
		holding({ keyboards = BOTH }, function(s)
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.wire, s.device.grabs, s.hook.isRunning() }, { {}, {}, true })
		end)
	end)

	helpers.it("is not ungrabbed once closed", function()
		holding({}, function(s)
			s.slots[MOUSE], s.slots[KEYBOARD] = nil, nil
			s.hook.pump()
			assert_eq({ s.device.grabs, s.hook.isRecovering() }, { {}, true })
		end)
	end)
end)

helpers.describe("lost keyboard: a held mouse that cannot be given back", function()
	helpers.it("stops the capture when it cannot be given back", function()
		local function raise() error("controlled fault") end
		for name, fault in pairs({
			["ungrab refused"] = { "ungrab", function() return false end }, ["ungrab failed"] = { "ungrab", raise },
			["state unreadable"] = { "is_open", raise },
		}) do
			for _, closed in ipairs({ false, true }) do
				holding({}, function(s)
					if closed then s.slots[KEYBOARD] = nil else s.queue(KEYBOARD, UNPLUGGED) end
					s.hook.pump()
					assert_eq(s.hook.isRecovering(), true, "healthy while nothing is refused")
				end)
				holding({}, function(s)
					-- The pump itself asks once whether the mouse is open, unless no keyboard is.
					local healthy = fault[1] == "is_open" and not closed and 1 or 0
					s.on.reader[fault[1]] = function(base, slot)
						if slot == MOUSE then healthy = healthy - 1 end
						if slot ~= MOUSE or healthy >= 0 then return base(slot) end
						-- One unreadable state is enough: closing the mouse asks for it again.
						if fault[1] == "is_open" then s.on.reader[fault[1]] = nil end
						return fault[2]()
					end
					if closed then s.slots[KEYBOARD] = nil else s.queue(KEYBOARD, UNPLUGGED) end
					s.hook.pump()
					s.heal()
					assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, false }, name)
				end)
			end
		end
	end)

	helpers.it("stops the capture when its button cannot be lifted", function()
		holding({}, function(s)
			s.refuse = function(code) return code == LEFT end
			s.queue(KEYBOARD, UNPLUGGED)
			s.hook.pump()
			assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, false })
		end)
	end)

	helpers.it("leaves a capture that ended or restarted during the hand-back alone", function()
		for _, restart in ipairs({ false, true }) do
			for _, port in ipairs({ "is_open", "ungrab" }) do
				holding({}, function(s)
					s.queue(KEYBOARD, UNPLUGGED)
					local healthy = port == "is_open" and 1 or 0
					s.on.reader[port] = function(base, slot)
						if slot == MOUSE then healthy = healthy - 1 end
						if slot ~= MOUSE or healthy >= 0 then return base(slot) end
						s.heal()
						local answer = base(slot)
						s.hook.stop()
						if restart then s.hook.start(s.start) end
						return answer
					end
					s.hook.pump()
					assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { restart, false }, port)
				end)
			end
		end
	end)
end)

helpers.describe("lost mouse", function()
	helpers.it("is forgotten without disturbing the keyboard, and heard again when it returns", function()
		local kinds = {}
		Dispatch.session({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function(kind) kinds[#kinds + 1] = kind end } }, function(s)
			s.mouse(DROPPED, UNPLUGGED)
			assert_eq(kinds, { "dropped", "reset" })
			s.type({ KEY_A, 1 })
			assert_eq({ s.wire, s.hook.isRunning(), s.hook.isRecovering() }, { { "30:1" }, true, false })
			watch(s)
			s.mouse({ EV_REL, 0, 1 })
			assert_eq(kinds[3], "motion", "its overflow went with it")
			assert_eq(s.reports[2], { n = 4, "reset", [4] = MOUSE })
		end)
	end)

	helpers.it("stops the capture when the layer held it", function()
		holding({}, function(s)
			s.mouse(UNPLUGGED)
			assert_eq({ s.hook.isRunning(), s.hook.last_stop().reason }, { false, "emergency_stop" })
		end)
	end)

	helpers.it("leaves a capture restarted by its loss alone", function()
		local restart
		holding({ reports = function(kind) if kind == "reset" and restart then local run = restart; restart = nil; run() end end }, function(s)
			restart = function() s.hook.stop(); s.hook.start(s.start) end
			s.mouse(UNPLUGGED)
			assert_eq(s.hook.isRunning(), true)
		end)
	end)
end)

helpers.describe("keyboard queue overflow", function()
	helpers.it("tells the text owner once and ignores the leftovers up to the next frame", function()
		local told = 0
		Dispatch.session({ keyboards = BOTH, start = { onDesync = function() told = told + 1 end } }, function(s)
			s.keyboard(DROPPED, DROPPED, { EV_KEY, KEY_A, 1 }, { EV_SYN, 1, 0 })
			assert_eq({ told, s.wire }, { 1, {} })
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, KEY_S, 1 }, { EV_KEY, KEY_S, 0 })
			s.hook.pump()
			assert_eq(s.wire, { "31:1", "31:0" }, "the other keyboard's queue is whole")
			s.device.down[KEYBOARD] = {}
			s.keyboard(FRAME, { EV_KEY, KEY_A, 1 })
			assert_eq(s.wire[3], "30:1")
			s.keyboard({ EV_KEY, KEY_A, 0 }, DROPPED)
			assert_eq(told, 2, "each overflow is told")
		end)
	end)

	helpers.it("reads the real key state again at the frame", function()
		Dispatch.session(nil, function(s)
			s.type({ KEY_A, 1 })
			s.keyboard(DROPPED)
			s.device.down[KEYBOARD] = { [KEY_S] = true }
			s.keyboard(FRAME)
			table.sort(s.wire)
			assert_eq(s.wire, { "30:0", "30:1", "31:1" }, "the lost release and the lost press are both written")
		end)
	end)

	helpers.it("does not read it again for an ordinary frame", function()
		Dispatch.session(nil, function(s)
			local reads = 0
			s.on.reader.reconcile_sources = function(base, ...) reads = reads + 1; return base(...) end
			s.keyboard(FRAME, { EV_SYN, 1, 0 })
			assert_eq(reads, 0)
			s.keyboard(DROPPED, { EV_SYN, 1, 0 }, FRAME, FRAME)
			assert_eq(reads, 1)
		end)
	end)

	helpers.it("stops the capture when that state cannot be read", function()
		Dispatch.session(nil, function(s)
			s.on.reader.reconcile_sources = function() return false end
			s.keyboard(DROPPED, FRAME)
			assert_eq(s.hook.isRunning(), false)
		end)
	end)

	helpers.it("needs no text owner, and stops with one that fails", function()
		Dispatch.session(nil, function(s)
			s.keyboard(DROPPED, FRAME)
			assert_eq(s.hook.isRunning(), true)
		end)
		Dispatch.session({ start = { onDesync = function() error("owner died") end } }, function(s)
			s.keyboard(DROPPED)
			assert_eq(s.hook.isRunning(), false)
		end)
	end)

	helpers.it("retires the number row, then builds it again", function()
		Rows.session(nil, function(s, rows)
			s.keyboard(DROPPED)
			assert_eq({ rows.closes, rows.builds }, { 1, 1 })
			s.keyboard(FRAME)
			assert_eq(rows.builds, 2)
		end)
		Rows.session(nil, function(s, rows)
			rows.on.close = function() return false end
			s.keyboard(DROPPED)
			assert_eq(s.hook.isRunning(), false, "a row that cannot be closed ends the capture")
			rows.on.close = nil
		end)
	end)
end)
