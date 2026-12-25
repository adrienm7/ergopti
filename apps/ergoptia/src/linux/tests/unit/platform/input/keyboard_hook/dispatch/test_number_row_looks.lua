--- tests/unit/platform/input/keyboard_hook/dispatch/test_number_row_looks.lua

--- ==============================================================================
--- MODULE: A Number Row That Looks Again Before Each Write
--- DESCRIPTION:
--- Between two writes of one digit its keyboard may go, its output may be
--- replaced or its Shift may stop being genuine. The row looks again each time:
--- lost before it began the digit is the layout's own key, lost later it is taken
--- back, and it is told to the hotstrings only when every look agreed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_fixture")
local Engines = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_engine")
local Rows = require("tests.support.platform.input.keyboard_hook.keyboard_hook_dispatch_rows")

local assert_eq = helpers.assert_eq
local KEY_1, SHIFT, RIGHT_SHIFT, SPACE = 2, 42, 54, 57
local BOTH = { Dispatch.KEYBOARD, Dispatch.SECOND }
-- More looks than one digit ever takes.
local TOO_MANY = 60

--- Makes the row want its keys without Shift, as symbols on this layout.
local function without_shift(rows)
	rows.on.desired = function(_, plan) return { code = plan.position + 1, shift = false } end
end

--- Runs one digit whose nth look at `port` fails, with every later one or not.
--- @return string stage What was written, then what was told.
--- @return boolean reached Whether there was an nth look.
local function lost_at(port, nth, held, for_good)
	local looks, stage = 0, nil
	Rows.session(nil, function(s, rows)
		if held then
			without_shift(rows)
			s.type({ SHIFT, 1 })
		end
		local from = #s.wire + 1
		s.on.reader[port] = function(base, ...)
			looks = looks + 1
			if looks == nth or for_good and looks > nth then return port ~= "event_view" and false or nil end
			return base(...)
		end
		s.type({ KEY_1, 1 })
		s.heal()
		local ended = s.hook.isRunning() and "" or " ended"
		s.type({ KEY_1, 0 })
		stage = table.concat(s.written(from), " ") .. " > " .. table.concat(s.first(s.chars)) .. ended
		for index = 1, #rows.prepared do
			assert_eq(rows.retired[index] ~= nil, true, "a plan is given back, lost at look " .. nth .. " of " .. port)
		end
	end)
	return stage, looks >= nth
end

--- The different outcomes met as the loss comes later and later.
local function stages(port, held, for_good)
	local met = {}
	for nth = 1, TOO_MANY do
		local stage, reached = lost_at(port, nth, held, for_good)
		if stage ~= met[#met] then met[#met + 1] = stage end
		if not reached then return met end
	end
	error("one digit looked at " .. port .. " too many times")
end

helpers.describe("number row: a keyboard lost between two looks", function()
	helpers.it("types the layout's own key, or takes the digit back from where it was", function()
		for _, port in ipairs({ "event_current", "source_current", "event_view" }) do
			assert_eq(stages(port, false), { "2:1 2:0 > 1", " >  ended", "42:1 42:0 >  ended",
				"42:1 2:1 2:0 42:0 >  ended", "42:1 2:1 42:0 2:0 >  ended", "42:1 2:1 42:0 2:0 > 1" }, port)
		end
	end)

	helpers.it("takes it back under a held Shift too", function()
		for _, port in ipairs({ "event_current", "source_current", "event_view" }) do
			assert_eq(stages(port, true), { "2:1 2:0 > !", "42:0 >  ended", "42:0 42:1 42:0 >  ended",
				"42:0 2:1 2:0 42:1 42:0 >  ended", "42:0 2:1 42:1 2:0 42:0 >  ended", "42:0 2:1 42:1 2:0 > 1" }, port)
		end
	end)

	helpers.it("never presses the held Shift again on a keyboard lost for good", function()
		assert_eq(stages("source_current", true, true), { "2:1 2:0 > !", "42:0 >  ended", "42:0 2:1 2:0 >  ended",
			"42:0 2:1 42:1 2:0 42:0 >  ended", "42:0 2:1 42:1 2:0 > 1" })
	end)

	helpers.it("tells no digit whose keyboard went while the layout recorded it", function()
		Rows.session(nil, function(s, rows)
			rows.on.commit = function(base, ...)
				s.on.reader.event_current = function() return false end
				return base(...)
			end
			s.type({ KEY_1, 1 })
			assert_eq({ s.wire, #s.chars, s.hook.isRunning() }, { { "42:1", "2:1", "42:0", "2:0" }, 0, false })
		end)
	end)

	helpers.it("lifts the digit and ends the capture when it is lost at the release", function()
		Rows.session(nil, function(s)
			s.type({ KEY_1, 1 })
			s.on.reader.event_current = function() return false end
			s.type({ KEY_1, 0 })
			assert_eq({ s.wire[#s.wire], s.hook.isRunning() }, { "2:0", false })
		end)
	end)

	helpers.it("types the layout's own key for an event another device or slot claims", function()
		for field, value in pairs({ source = "/dev/x", slot = "x" }) do
			Rows.session(nil, function(s)
				s.on.reader.event_view = function(base, receipt) local view = base(receipt); view[field] = value; return view end
				s.type({ KEY_1, 1 })
				assert_eq(s.wire, { "2:1" }, field)
			end)
		end
	end)
end)

helpers.describe("number row: an output replaced under it", function()
	-- The first ports are the row's own; the others belong to the output's proof,
	-- without which the row is closed and the keys are the layout's.
	local PORTS = { edge = false, handoff = false, view = true, has_debt = true, output_current = true, output_retired = true }

	--- Gives the output custody another function under one of its names.
	local function replace(s, name)
		local broker = require("platform.input.modifier_broker").for_channel(s.writer)
		local original = broker[name]
		broker[name] = function(...) return original(...) end
	end

	helpers.it("types no digit through it, and none is told", function()
		for name, native in pairs(PORTS) do
			Rows.session(nil, function(s)
				replace(s, name)
				s.type({ KEY_1, 1 })
				assert_eq(s.wire, native and { "2:1" } or {}, name)
				assert_eq({ s.hook.isRunning(), #s.chars }, { native, native and 1 or 0 }, name)
			end)
		end
	end)

	helpers.it("ends the capture of a digit it can no longer release itself", function()
		for _, name in ipairs({ "edge", "handoff" }) do
			Rows.session(nil, function(s)
				s.type({ KEY_1, 1 })
				replace(s, name)
				s.type({ KEY_1, 0 })
				assert_eq(s.hook.isRunning(), false, name)
				assert_eq(s.hook.release_remapped(), false, name .. ": the digit is still owed")
			end)
		end
	end)
end)

helpers.describe("number row: a digit pressed more than once", function()
	helpers.it("is typed once for a second press without a release", function()
		Rows.session(nil, function(s, rows)
			s.type({ KEY_1, 1 }, { KEY_1, 1 })
			assert_eq({ s.wire, s.first(s.chars), s.hook.isRunning() }, { { "42:1", "2:1", "42:0" }, { "1" }, true })
			assert_eq({ #rows.prepared, #rows.retired }, { 2, 1 }, "the second plan is given back unused")
			s.type({ KEY_1, 0 })
			assert_eq({ s.wire[4], #rows.retired }, { "2:0", 2 })
		end)
	end)

	helpers.it("is released for the layout when the last keyboard lets it go", function()
		Rows.session({ keyboards = BOTH }, function(s, rows)
			local released = 0
			rows.on.release = function() released = released + 1; return true end
			local function second(value) s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, KEY_1, value }); s.hook.pump() end
			s.type({ KEY_1, 1 })
			second(1)
			s.type({ KEY_1, 0 })
			assert_eq({ s.wire[#s.wire] == "2:0", released }, { false, 0 }, "the other hand still holds it")
			second(0)
			assert_eq({ s.wire[#s.wire], released, s.hook.isRunning() }, { "2:0", 1, true })
		end)
	end)

	helpers.it("ends the capture when its repeat asks for another key or none", function()
		for name, desired in pairs({ none = function() return nil end, another = function() return { code = 3, shift = true } end }) do
			Rows.session(nil, function(s, rows)
				s.type({ KEY_1, 1 })
				rows.on.desired = desired
				s.type({ KEY_1, 2 })
				assert_eq({ s.wire, s.hook.isRunning() }, { { "42:1", "2:1", "42:0", "2:0" }, false }, name)
				assert_eq({ #s.chars, rows.retired[2] }, { 1, 1 }, name .. ": both plans are given back")
			end)
		end
	end)
end)

helpers.describe("number row: which Shift can be lifted", function()
	--- What a digit wanted without Shift writes once `prepare` pressed one.
	local function under(options, prepare)
		local wire
		Rows.session(options, function(s, rows)
			without_shift(rows)
			prepare(s, rows)
			local from = #s.wire + 1
			s.type({ KEY_1, 1 })
			wire = s.written(from)
			assert_eq(s.hook.isRunning(), true)
		end)
		return wire
	end

	helpers.it("is one its own key holds, even through the engine", function()
		local engine = Engines.new({ process = function(_, code, value)
			if code == SHIFT then return { { code = SHIFT, value = value, holder = "th" } } end
		end }, { has_combinations = false })
		assert_eq(under({ engine = engine }, function(s) s.type({ SHIFT, 1 }) end), { "42:0", "2:1", "42:1" })
	end)

	helpers.it("is none that another key holds", function()
		local engine = Engines.new({ process = function(_, code, value)
			if code == SPACE then return { { code = SHIFT, value = value, holder = "th" } } end
		end }, { has_combinations = false })
		assert_eq(under({ engine = engine }, function(s) s.type({ SPACE, 1 }) end), { "2:1" })
	end)

	helpers.it("is none of a keyboard the row refuses", function()
		assert_eq(under({ keyboards = BOTH }, function(s, rows)
			rows.on.input_allowed = function(_, source) return source ~= Dispatch.SECOND end
			s.queue(Dispatch.SECOND_SLOT, { Dispatch.EV_KEY, SHIFT, 1 })
			s.hook.pump()
		end), { "2:1" })
	end)

	helpers.it("is none whose press was lost and only read again", function()
		assert_eq(under(nil, function(s)
			s.type({ SHIFT, 1 })
			s.keyboard({ Dispatch.EV_SYN, 3, 0 }, { Dispatch.EV_SYN, 0, 0 })
		end), { "2:1" })
	end)

	helpers.it("is not pressed twice when the digit wants the one that is held", function()
		Rows.session(nil, function(s)
			s.type({ RIGHT_SHIFT, 1 }, { KEY_1, 1 }, { KEY_1, 0 }, { RIGHT_SHIFT, 0 })
			assert_eq(s.wire, { "54:1", "2:1", "2:0", "54:0" })
		end)
	end)
end)

helpers.describe("number row: a long line of digits", function()
	helpers.it("leaves nothing behind", function()
		Rows.session({ start = { onChar = false, onKey = false, onPhysical = false, onHold = false } }, function(s, rows)
			local function typed(keys)
				for _ = 1, keys do s.type({ KEY_1, 1 }, { KEY_1, 0 }) end
				s.wire, s.captures, s.logs, s.device.receipts = {}, {}, {}, {}
				rows.prepared, rows.retired = {}, {}
				if type(jit) == "table" then jit.flush() end
				collectgarbage(); collectgarbage()
				return collectgarbage("count")
			end
			local before = typed(200)
			local grown = typed(3000) - before
			helpers.assert_true(grown < 800, "3000 digits left " .. math.floor(grown) .. " KB behind")
		end)
	end)
end)
