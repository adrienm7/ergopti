--- tests/unit/platform/input/keyboard_hook/state/test_small_promises.lua

--- ==============================================================================
--- MODULE: Small Promises Of The Keyboard Hook
--- DESCRIPTION:
--- An event is forgotten once it is typed, the devices are looked for on the
--- announced tick, a key taken from the application is taken out of its Compose
--- sequence too, and a key the engine makes is never called physical.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")

local assert_eq = helpers.assert_eq
local A, S = 30, 31

--- Collects everything nothing holds any more.
local function collect()
	-- Compiled traces hold what they inlined, whoever dropped it.
	if type(jit) == "table" then jit.flush() end
	collectgarbage(); collectgarbage()
end

helpers.describe("keyboard hook: what it keeps of a typed key", function()
	helpers.it("is nothing once the key is up", function()
		Dispatch.session({ engine = Engines.new({ process = function(_, code, value) return { { code = code, value = value } } end }) }, function(s)
			local kept = setmetatable({}, { __mode = "v" })
			s.on.reader.capture_event = function(base, event, slot) kept[#kept + 1] = event; return base(event, slot) end
			for round = 1, 6 do s.type({ A, round % 2 }) end
			-- The controlled reader keeps every receipt; the real one does not.
			s.device.receipts = {}
			collect()
			local alive = 0
			for _ in pairs(kept) do alive = alive + 1 end
			helpers.assert_true(alive <= 1, "at most the last event may still be referred to, not " .. alive)
		end)
	end)
end)

helpers.describe("keyboard hook: what it keeps of a long text", function()
	helpers.it("does not grow with the keys typed", function()
		Dispatch.session({ start = { onChar = false, onKey = false, onPhysical = false, onHold = false } }, function(s)
			local function typed(keys)
				for _ = 1, keys do s.type({ A, 1 }, { A, 0 }) end
				s.wire, s.captures, s.logs, s.device.receipts = {}, {}, {}, {}
				collect()
				return collectgarbage("count")
			end
			local before = typed(200)
			local grown = typed(3000) - before
			helpers.assert_true(grown < 800, "3000 keys left " .. math.floor(grown) .. " KB behind")
		end)
	end)
end)

helpers.describe("keyboard hook: looking for the devices", function()
	helpers.it("happens on every eighth tick, no sooner and no later", function()
		Dispatch.session({}, function(s)
			local looked = 0
			s.on.finder.find_devices = function(base) looked = looked + 1; return base() end
			for tick = 1, 16 do
				s.hook.check_device()
				assert_eq(looked, math.floor(tick / 8), "tick " .. tick)
			end
		end)
	end)
end)

helpers.describe("keyboard hook: a key its consumer keeps", function()
	--- Consumes one press whose layout answered `mark`, under one restore answer.
	local function consumed(mark, restore, body)
		local repeats = 0
		Dispatch.session({ start = { onConsume = function()
			return { consume = true, repeat_callback = function() repeats = repeats + 1; return true end }
		end }, before = function(s)
			s.on.layout.process = function(_, _, value)
				if value == 0 then return nil end
				return "a", "a", nil, nil, mark
			end
			if restore then s.on.layout.restore_compose = restore end
		end }, function(s)
			s.type({ A, 1 }, { A, 2 }, { A, 0 })
			assert_eq(s.wire, {}, "the application gets none of it")
			body(s, repeats)
		end)
	end

	helpers.it("is taken out of the pending dead-key sequence, when there is one", function()
		consumed("mark", nil, function(s, repeats) assert_eq({ s.restored, repeats }, { { "mark", "mark" }, 1 }) end)
		consumed(nil, nil, function(s, repeats) assert_eq({ s.restored, repeats, s.logged("error") }, { {}, 1, 0 }) end)
	end)

	helpers.it("repeats no more when it could not be taken out, which is said once", function()
		consumed("mark", function() return false, "no state" end, function(s, repeats)
			assert_eq({ repeats, s.logged("error"), s.hook.isRunning() }, { 0, 1, true })
		end)
	end)

	helpers.it("is physical only when a finger pressed it", function()
		local seen = {}
		local engine = Engines.new({ process = function(_, code, value)
			if code == A then return { { code = S, value = value } } end
		end })
		Dispatch.session({ engine = engine, start = { onConsume = function(detail)
			seen[#seen + 1] = { detail.code, detail.physical }
			return false
		end } }, function(s)
			s.type({ A, 1 }, { A, 0 }, { S, 1 })
		end)
		assert_eq(seen, { { S, false }, { S, true } })
	end)
end)
