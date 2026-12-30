--- tests/unit/platform/input/keyboard_hook/dispatch/test_owned_frame.lua

--- ==============================================================================
--- MODULE: One Owned Frame Of The Engine
--- DESCRIPTION:
--- An engine may hand the hook one owned frame: rows to write, their
--- acknowledgement, an action and a restoration. The hook writes the rows on the
--- keyboard of the press that caused them and tells the engine whether the
--- desktop took them; a refused frame runs no action.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local KEY_A, KEY_S, CTRL = 30, 31, 29
local CTRL_DOWN, CTRL_UP = { code = CTRL, value = 1, holder = "pair" }, { code = CTRL, value = 0, holder = "pair" }
local EV_KEY = Dispatch.EV_KEY

--- A frame every hook call satisfies, its calls noted in `log`.
local function frame(log, fields)
	local built = Engines.step(nil, log, fields)
	built.owned = true
	return built
end

--- Runs one press of A answered by `rows`, `tap` and an owned frame.
--- @param options table { rows?, tap?, fields?, buffered?, answers?, start?, before?, after?(s, seen) }
--- @return table seen { wire, log, taps, running, engine }
local function run(options)
	local seen = { log = {}, taps = {} }
	local function build(token)
		seen.frame = frame(seen.log, options.fields)
		seen.frame.buffered = options.buffered and token or seen.frame.buffered
		seen.frame.tap, seen.frame.binding = options.tap, "pair"
		return options.rows or {}, options.tap, "pair", seen.frame
	end
	local engine = Engines.buffering(KEY_A, build, options.answers)
	Dispatch.session({ engine = engine, start = options.start, before = options.before,
		on_tap = function(action, binding) seen.taps[#seen.taps + 1] = action .. "/" .. binding end }, function(s)
		s.type({ KEY_A, 1 })
		seen.wire, seen.running, seen.engine = s.written(), s.hook.isRunning(), engine
		if options.after then options.after(s, seen) end
	end)
	return seen
end

helpers.describe("owned frame: delivery", function()
	helpers.it("writes the rows, acknowledges them, then runs the action and the restoration", function()
		for _, buffered in ipairs({ false, true }) do
			local seen = run({ rows = { CTRL_DOWN }, tap = "copy", buffered = buffered,
				fields = { fresh = false, delivery_current = function() return true end } })
			local expected = { "ack true", "run " .. Dispatch.KEYBOARD, "restore " .. Dispatch.KEYBOARD }
			if buffered then table.insert(expected, 2, "admit " .. Dispatch.KEYBOARD) end
			assert_eq(seen.log, expected, "buffered " .. tostring(buffered))
			assert_eq({ seen.wire, seen.taps, seen.running }, { { "29:1" }, { "copy/pair" }, true })
		end
	end)

	helpers.it("writes the restoration and acknowledges it", function()
		local seen = run({ rows = { CTRL_DOWN }, fields = { restore = function() return { CTRL_UP },
			{ ack = function(accepted) CTRL_UP.seen = accepted; return true end } end } })
		assert_eq(seen.wire, { "29:1", "29:0" })
		assert_eq(CTRL_UP.seen, true)
		CTRL_UP.seen = nil
	end)

	helpers.it("writes an unowned frame's rows as plain ones", function()
		local seen = run({ rows = { CTRL_DOWN }, tap = "copy", fields = { owned = false }, after = function(s, seen)
			seen.owned = seen.frame.owned
		end, answers = { begin_delivery = function() return {} end } })
		assert_eq(seen.log, { "fresh", "fresh", "ack true", "run " .. Dispatch.KEYBOARD, "restore " .. Dispatch.KEYBOARD })
	end)

	helpers.it("replays the key through the engine when the frame asks for it", function()
		local seen = run({ fields = { replay = true }, buffered = true, after = function(s, seen) s.type({ KEY_A, 0 }); seen.wire = s.written() end })
		assert_eq(seen.wire, { "30:1", "30:0" }, "the replayed key is itself")
		assert_eq(seen.log[#seen.log], "admit " .. Dispatch.KEYBOARD, "a replay has no restoration")
	end)

	helpers.it("answers for the press of the other keyboard on that keyboard", function()
		local log, token = {}, nil
		local engine = Engines.new({ process = function(engine, code, value, at_ms)
			if value ~= 1 then return {} end
			if code == KEY_A then
				token = package.loaded["platform.input.keyboard_hook"].capture_buffered_input(engine, code, at_ms)
				return {}
			end
			return { CTRL_DOWN }, nil, nil, frame(log, { buffered = token })
		end })
		Dispatch.session({ engine = engine, keyboards = { Dispatch.KEYBOARD, Dispatch.SECOND } }, function(s)
			s.type({ KEY_A, 1 })
			s.queue(Dispatch.SECOND_SLOT, { EV_KEY, KEY_S, 1 })
			s.hook.pump()
			assert_eq(s.wire, { "29:1" })
			assert_eq(log[4], "admit " .. Dispatch.KEYBOARD)
			assert_eq(s.physical[1][5]:sub(-#Dispatch.KEYBOARD), Dispatch.KEYBOARD, "Ctrl belongs to the first keyboard")
		end)
	end)
end)

helpers.describe("owned frame: refusals", function()
	local function refused_ack(options)
		options.fields = options.fields or {}
		local seen
		options.fields.ack = function(accepted) options.accepted = accepted; return accepted end
		options.rows, options.tap = options.rows or { CTRL_DOWN }, "copy"
		seen = run(options)
		assert_eq(options.accepted, false, "the engine hears its rows were not delivered")
		assert_eq(seen.taps, {}, "a refused frame runs no action")
		return seen
	end

	helpers.it("runs nothing when the engine cannot open or close the delivery", function()
		assert_eq(refused_ack({ answers = { begin_delivery = function() return nil end } }).wire, {})
		assert_eq(refused_ack({ answers = { end_delivery = function() return false end } }).wire, { "29:1" })
	end)

	helpers.it("runs nothing when a consumer took the engine's key", function()
		local seen = refused_ack({ rows = { { code = KEY_S, value = 1, holder = "pair" } }, start = { onConsume = function() return true end } })
		assert_eq({ seen.wire, seen.running }, { {}, true })
	end)

	helpers.it("runs nothing when the frame is stale before or after a row", function()
		for allowed = 0, 1 do
			local checks = 0
			local seen = refused_ack({ fields = { fresh = function() checks = checks + 1; return checks <= allowed end } })
			assert_eq(seen.wire, allowed == 0 and {} or { "29:1" }, allowed .. " fresh checks")
		end
		assert_eq(refused_ack({ fields = { fresh = function() error("engine fault") end } }).wire, {})
	end)

	helpers.it("runs nothing when its buffered press is no longer deliverable", function()
		for allowed = 0, 2 do
			local checks = 0
			local seen = refused_ack({ buffered = true, fields = {
				delivery_current = function() checks = checks + 1; return checks <= allowed end } })
			assert_eq(seen.wire, allowed < 2 and {} or { "29:1" }, allowed .. " currency checks")
		end
	end)

	helpers.it("keeps the capture when a frame is only refused", function()
		assert_eq(run({ tap = "copy", fields = { ack = function() return false end } }).running, true)
	end)

	helpers.it("stops on a press it did not buffer, or one no longer admitted", function()
		assert_eq(run({ fields = { buffered = {} } }).running, false, "a foreign press")
		local seen = run({ tap = "copy", buffered = true, fields = { admit = function() return false end } })
		assert_eq({ seen.running, seen.taps }, { false, {} }, "a press whose keyboard is refused")
	end)

	helpers.it("runs no action when a press it retires is not one of the hook's", function()
		local seen = run({ tap = "copy", fields = { orphans = { {} } } })
		assert_eq({ seen.taps, seen.running }, { {}, true })
	end)

	helpers.it("swallows the rest of the presses it retires", function()
		local orphans = {}
		local engine = Engines.buffering(KEY_A, function(token)
			orphans[1] = token
			return {}, nil, nil, frame({}, { orphans = orphans })
		end)
		Dispatch.session({ engine = engine }, function(s)
			s.type({ KEY_A, 1 }, { KEY_A, 2 }, { KEY_A, 0 })
			assert_eq({ s.wire, Engines.count(engine, "process") }, { {}, 1 }, "the engine hears of the press only")
			s.type({ KEY_A, 1 })
			assert_eq(Engines.count(engine, "process"), 2, "the next press is the engine's again")
		end)
	end)
end)

helpers.describe("owned frame: an output that failed", function()
	helpers.it("lets the engine go once the failed output is closed", function()
		local acknowledged = {}
		local seen = run({ buffered = true, rows = { CTRL_DOWN }, fields = { ack = function() return false end },
			answers = Engines.holding({ CTRL_UP }, acknowledged),
			before = function(s) s.refuse = function(code) return code == CTRL end end,
			after = function(s, seen) seen.replaced = s.hook.set_remapper(nil) end })
		assert_eq({ seen.running, seen.replaced }, { false, true })
		assert_eq(acknowledged, { true }, "the closed output settles the keys the engine still held")
	end)

	helpers.it("keeps the engine's keys on a live output after a plain refusal", function()
		local acknowledged = {}
		local seen = run({ buffered = true, fields = { ack = function() return false end },
			answers = Engines.holding({ CTRL_UP }, acknowledged),
			after = function(s, seen) seen.replaced = s.hook.set_remapper(nil) end })
		assert_eq({ seen.running, seen.replaced, acknowledged }, { true, true, { true } })
	end)
end)

helpers.describe("owned frame: actions among its rows", function()
	helpers.it("runs an action in its place between two rows", function()
		local order = {}
		local engine = Engines.buffering(KEY_A, function()
			return { CTRL_DOWN, { tap = "copy", binding = "dance" }, CTRL_UP }, nil, nil, frame({})
		end)
		Dispatch.session({ engine = engine, on_tap = function(action, binding) order[#order + 1] = action .. "/" .. binding end }, function(s)
			s.on_wire = function(code, value) order[#order + 1] = code .. ":" .. value end
			s.type({ KEY_A, 1 })
			assert_eq(order, { "29:1", "copy/dance", "29:0" })
		end)
	end)

	helpers.it("writes nothing after an action that replaced the engine", function()
		local accepted
		local engine = Engines.buffering(KEY_A, function()
			return { { tap = "copy" }, CTRL_DOWN }, nil, nil, frame({}, { ack = function(value) accepted = value; return true end })
		end)
		Dispatch.session({ engine = engine, on_tap = function()
			package.loaded["platform.input.keyboard_hook"].set_remapper(nil)
		end }, function(s)
			s.type({ KEY_A, 1 })
			assert_eq({ s.wire, accepted }, { {}, false })
		end)
	end)
end)
