--- tests/unit/platform/input/keyboard_hook/dispatch/test_stop_details.lua

--- ==============================================================================
--- MODULE: What An Emergency Stop Says About Its Cause
--- DESCRIPTION:
--- A capture that ends by itself is the last thing a report shows of it. Each
--- cause therefore has a sentence of its own, naming the key, the device or the
--- callback that failed, and never the sentence of another cause.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local A, CTRL, LEFT, TOUCH = 30, 29, 0x110, 0x14a
local EV_SYN, EV_KEY, EV_REL, EV_ABS = Dispatch.EV_SYN, Dispatch.EV_KEY, Dispatch.EV_REL, Dispatch.EV_ABS
local UNPLUGGED, DROPPED, FRAME = { fatal = "unplugged" }, { EV_SYN, 3, 0 }, { EV_SYN, 0, 0 }
local PLAIN = { has_combinations = false }
local CTRL_DOWN = { code = CTRL, value = 1, holder = "due" }

local function yes() return true end
local function refuse() return false end
local function raise() error("controlled fault", 0) end

--- The end of a capture, as its owner reads it.
local function ended(s)
	local stop = s.hook.last_stop()
	return stop and { stop.reason, stop.detail }
end

local function emergency(detail) return { "emergency_stop", detail } end

--- Runs one capture and returns how it ended.
local function outcome(options, body, open)
	local seen
	open = open or Dispatch.session
	open(options, function(s, rows)
		body(s, rows)
		s.heal()
		seen = ended(s)
		assert_eq({ s.hook.isRunning(), s.hook.isRecovering() }, { false, false }, "an ended capture waits for no keyboard")
		if rows then rows.on = {} end
	end)
	return seen
end

helpers.describe("stop detail: the queues and their recovery", function()
	helpers.it("names the number row that could not follow a lost queue", function()
		assert_eq(outcome(nil, function(s, rows) rows.on.close = refuse; s.keyboard(DROPPED); rows.on.close = nil end, Rows.session),
			emergency("native number-row source desynchronised"))
	end)

	helpers.it("names the reconciliation that was refused", function()
		assert_eq(outcome(nil, function(s) s.on.reader.reconcile_sources = refuse; s.keyboard(DROPPED, FRAME) end),
			emergency("evdev resynchronisation failed: native state reconciliation refused"))
	end)

	helpers.it("names what kept an unplugged keyboard from being let go", function()
		local both = { Dispatch.KEYBOARD, Dispatch.SECOND }
		local function unplug(s) s.queue(Dispatch.KEYBOARD_SLOT, UNPLUGGED); s.hook.pump() end
		assert_eq(outcome({ keyboards = both }, function(s) s.on.reader.has_native_origin_debt = yes; unplug(s) end),
			emergency("native source retirement was not acknowledged"))
		local engine = Engines.new({ process = function() return {} end, ack_retirement = refuse })
		assert_eq(outcome({ keyboards = both, engine = engine }, function(s) s.type({ A, 1 }); unplug(s); engine.answers = {} end),
			emergency("could not retire the failed source remapper"))
		assert_eq(outcome({ keyboards = both }, function(s, rows) rows.on.close = refuse; unplug(s); rows.on.close = nil end, Rows.session),
			emergency("could not release keys from failed source: native number-row cleanup pending"))
		assert_eq(outcome({ keyboards = both }, function(s)
			s.type({ A, 1 })
			s.refuse = function(_, value) return value == 0 end
			unplug(s)
		end), emergency("could not release keys from failed source: owned source retirement refused"))
	end)
end)

helpers.describe("stop detail: the engine's answers", function()
	--- Presses A, answered with a frame of these fields; buffered when they say so.
	local function framed(fields)
		local engine = Engines.buffering(A, function(token)
			local frame = Engines.step(fields.buffered == nil and token or fields.buffered, {}, fields)
			frame.owned, frame.buffered = true, fields.buffered == nil and token or fields.buffered
			return {}, nil, nil, frame
		end)
		return outcome({ engine = engine }, function(s) s.type({ A, 1 }) end)
	end

	helpers.it("tells a foreign press from one whose keyboard is gone", function()
		assert_eq(framed({ buffered = {} }), emergency("buffered input source refused"))
		assert_eq(framed({ admit = refuse }), emergency("buffered input terminal source refused"))
	end)

	--- Lets the engine owe one batch as the queues empty after a press of A.
	local function due(build, on_tap)
		local token, owed
		local engine = Engines.new({ process = function(engine, code, value, at_ms)
			if value == 1 then token, owed = package.loaded["platform.input.keyboard_hook"].capture_buffered_input(engine, code, at_ms), build end
			return {}
		end, tick = function()
			if not owed then return {} end
			local batch, again = owed(token)
			if not again then owed = nil end
			return batch
		end })
		return outcome({ engine = engine, on_tap = on_tap and function() on_tap(engine) end }, function(s) s.type({ A, 1 }) end)
	end
	local function journal(token) return { { owned_rows = {}, frame = Engines.journal({ Engines.step(token, {}) }) } } end

	helpers.it("names each due batch it cannot settle", function()
		assert_eq(due(function(token) return journal(token), true end), emergency("ordered remap timer did not settle"))
		assert_eq(due(function(token) local batch = journal(token); batch[2] = CTRL_DOWN; return batch end),
			emergency("ordered remap timer returned an ambiguous batch"))
		local function owned(fields)
			return due(function(token) return { { owned_rows = {}, frame = Engines.step(token, {}, fields) } } end)
		end
		assert_eq(owned({ buffered = {} }), emergency("buffered deadline source refused"))
		assert_eq(owned({ admit = refuse }), emergency("buffered deadline terminal source refused"))
	end)

	helpers.it("names an engine that changed inside its own batch, be it the same one again", function()
		local hook_name = "platform.input.keyboard_hook"
		for name, successor in pairs({ removed = function() return nil end, reinstalled = function(engine) return engine end }) do
			assert_eq(due(function() return { { tap = "swap" }, CTRL_DOWN } end, function(engine)
				assert(package.loaded[hook_name].set_remapper(successor(engine)))
			end), emergency("remapper issuer changed during output delivery"), name)
		end
	end)
end)

helpers.describe("stop detail: the mouse", function()
	--- Runs a capture whose layer holds the mouse, or is about to.
	local function layered(body, options)
		options = options or {}
		local bound = { value = true }
		local engine = Engines.new({}, { has_combinations = false, pointer_bound = function() return bound.value end })
		return outcome({ engine = engine, pointers = { Dispatch.MOUSE }, start = {
			onEmitRelative = options.relay or yes, onPointerEvent = options.reports } }, function(s, rows)
			s.bound = bound
			if not options.fresh then s.type({ A, 1 }, { A, 0 }) end
			body(s, rows)
		end, options.open)
	end
	local KEPT = emergency("navigation layer could not release pointer " .. Dispatch.MOUSE)

	helpers.it("names the mouse the layer could not give back", function()
		assert_eq(layered(function(s)
			local reads = 0
			s.on.reader.pressed_keys = function() reads = reads + 1; return reads > 1 and { [LEFT] = true } or {} end
			s.on.reader.ungrab = refuse
			s.type({ A, 1 })
		end, { fresh = true }), KEPT, "taken while a button went down")
		assert_eq(layered(function(s) s.bound.value = false; s.on.reader.ungrab = refuse; s.type({ A, 1 }) end), KEPT, "after the layer")
	end)

	helpers.it("names a report it could not relay and a queue it lost", function()
		assert_eq(layered(function(s) s.mouse({ EV_REL, 0, 1 }) end, { relay = refuse }), emergency("grabbed mouse relative output failed"))
		assert_eq(layered(function(s) s.mouse(DROPPED) end), emergency("grabbed pointer queue desynchronised"))
	end)

	helpers.it("names a held mouse that failed, whether its reports are heard or not", function()
		for _, reports in ipairs({ false, function() end }) do
			assert_eq(layered(function(s) s.mouse(UNPLUGGED) end, { reports = reports or nil }), emergency("grabbed pointer reader failed"))
		end
	end)

	helpers.it("names what kept the mouse when the last keyboard was lost", function()
		local function lost(prepare, open)
			return layered(function(s, rows)
				prepare(s, rows)
				s.slots[Dispatch.KEYBOARD_SLOT] = nil
				s.hook.pump()
			end, { open = open })
		end
		assert_eq(lost(function(_, rows) rows.on.close = refuse end, Rows.session),
			emergency("could not retire pointer output during keyboard recovery"))
		assert_eq(lost(function(s) s.on.reader.ungrab = refuse end), emergency("could not release pointer during keyboard recovery"))
		assert_eq(lost(function(s)
			local asked = 0
			s.on.reader.is_open = function(base, slot)
				if slot == Dispatch.MOUSE_SLOT then asked = asked + 1; if asked == 1 then raise() end end
				return base(slot)
			end
		end), emergency("could not inspect pointer during keyboard recovery"))
	end)
end)

helpers.describe("stop detail: a callback that failed", function()
	--- Ends a capture by the pointer callback failing on its `nth` report of `kind`.
	local function failing(kind, ...)
		local events = { ... }
		return outcome({ pointers = { Dispatch.MOUSE }, start = { onPointerEvent = function(heard)
			if heard == kind then raise() end
		end } }, function(s) s.mouse(unpack(events)) end)
	end

	helpers.it("names the pointer's report callback for every kind of report", function()
		local reports = {
			["a press"] = { "press", { EV_KEY, LEFT, 1 } }, ["a landing"] = { "contact", { EV_KEY, TOUCH, 1 } },
			["a landing's press"] = { "press", { EV_KEY, TOUCH, 1 } }, ["a lift"] = { "contact", { EV_KEY, TOUCH, 0 } },
			["a movement"] = { "motion", { EV_REL, 0, 1 } }, ["a coordinate"] = { "contact", { EV_ABS, 0, 5 } },
			["a changed coordinate"] = { "absolute_motion", { EV_ABS, 0, 5 }, { EV_ABS, 0, 9 } },
			["a frame"] = { "frame", FRAME }, ["a lost queue"] = { "dropped", DROPPED }, ["a lost mouse"] = { "reset", UNPLUGGED },
		}
		for name, report in pairs(reports) do
			assert_eq(failing(unpack(report)), emergency("pointer event callback failed"), name)
		end
	end)

	helpers.it("names the click's and the lost queue's callbacks", function()
		assert_eq(outcome({ pointers = { Dispatch.MOUSE }, start = { onClick = raise } }, function(s) s.mouse({ EV_KEY, LEFT, 1 }) end),
			emergency("pointer callback failed"))
		assert_eq(outcome({ start = { onDesync = raise } }, function(s) s.keyboard(DROPPED) end), emergency("input-desync callback failed"))
	end)

	helpers.it("names the engine's action, wherever it runs", function()
		local function action(answer, fields, tick)
			local owed = tick
			local engine = Engines.new({ process = function(_, code, value) if code == A and value == 1 then return unpack(answer) end end,
				tick = function(self) if not self.pressed then self.pressed = true; return {} end; local batch = owed or {}; owed = nil; return batch end },
				fields or PLAIN)
			return outcome({ engine = engine, on_tap = raise }, function(s) s.type({ A, 1 }) end)
		end
		local frame = Engines.step(nil, {}, { fresh = false })
		frame.owned = true
		local failed = emergency("tap action callback failed")
		assert_eq(action({ { { tap = "copy" } } }), failed, "among the keys")
		assert_eq(action({ {}, "copy" }), failed, "after the keys")
		assert_eq(action({ { { tap = "copy" } }, nil, nil, frame }, {}), failed, "in an owned frame")
		assert_eq(action({ nil }, nil, { { tap = "copy" } }), failed, "as time passes")
	end)
end)
