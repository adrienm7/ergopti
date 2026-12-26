--- tests/unit/platform/input/synthetic_input/test_system_switcher_sampler_frames.lua

--- ==============================================================================
--- MODULE: System Switcher Sampler Frame Tests
--- DESCRIPTION:
--- What one answer of the read-only helper says of the keyboard, and every
--- malformed answer that says nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.switcher_sampler_world")
local eq = helpers.assert_eq

--- Samples once in a fresh world.
local function sampled(change, receipt)
	local taken, frame
	World.run(function(world) taken, frame = World.sample(world, world.new(World.config()), change, receipt) end)
	return taken, frame
end

--- Asserts that each change of a clean answer gives no frame at all.
local function refuse_all(rows)
	for index, row in ipairs(rows) do
		local taken, frame = sampled(row)
		eq({ taken, frame }, { false }, "malformed answer " .. index)
	end
end

helpers.describe("switcher sampler: a clean answer (system-switcher-sampler)", function()
	helpers.it("reports a keyboard at rest", function()
		local taken, frame = sampled()
		eq(taken, true)
		eq(frame, { hid_clear = true, session_clear = true, session_held = {}, session_flags = 0 })
	end)

	helpers.it("reports each modifier and Tab held on the device or in the session", function()
		for _, key in ipairs({ 54, 55, 56, 60, 58, 61, 59, 62, 48 }) do
			local _, frame = sampled(function(raw) raw.held = { key } end)
			eq(frame, { hid_clear = false, session_clear = true, session_held = {}, session_flags = 0 }, "device key " .. key)
			_, frame = sampled(function(raw) raw.session.held = { key } end)
			eq(frame, { hid_clear = true, session_clear = false, session_held = { [key] = true }, session_flags = 0 },
				"session key " .. key)
		end
		local all = { 54, 55, 56, 60, 58, 61, 59, 62, 48 }
		local _, frame = sampled(function(raw) raw.held, raw.session.held = all, all end)
		eq({ frame.hid_clear, frame.session_clear }, { false, false })
		for _, key in ipairs(all) do eq(frame.session_held[key], true, "held key " .. key) end
	end)

	helpers.it("reads the modifier flags alone, up to the largest exact number", function()
		for _, bit in ipairs({ 0x20000, 0x40000, 0x80000, 0x100000, 0x800000 }) do
			local _, frame = sampled(function(raw) raw.flags, raw.session.flags = bit, bit end)
			eq(frame, { hid_clear = false, session_clear = false, session_held = {}, session_flags = bit })
		end
		for _, bit in ipairs({ 1, 0x100, 0x10000, 0x200000, 0x400000, 0x1000000 }) do
			local _, frame = sampled(function(raw) raw.flags, raw.session.flags = bit, bit end)
			eq(frame, { hid_clear = true, session_clear = true, session_held = {}, session_flags = 0 },
				"Caps Lock and the device bits are no held modifier")
		end
		local _, frame = sampled(function(raw) raw.flags, raw.session.flags = 9007199254740991, 9007199254740991 end)
		eq(frame.session_flags, 0x9E0000)
	end)
end)

helpers.describe("switcher sampler: a malformed answer (system-switcher-sampler)", function()
	helpers.it("refuses a wrong field of the device report", function()
		refuse_all({
			function() return false end, function() return "text" end,
			function(raw) return setmetatable(raw, {}) end,
			function(raw) raw.extra = true end,
			function(raw) raw.version = 2 end, function(raw) raw.version = nil end,
			function(raw) raw.request = raw.request + 1 end, function(raw) raw.source = "combined_session" end,
			function(raw) raw.listen_access = false end, function(raw) raw.post_access = false end,
			function(raw) raw.ax_trusted = false end,
			function(raw) raw.flags = -1 end, function(raw) raw.flags = 0.5 end, function(raw) raw.flags = "0" end,
			function(raw) raw.flags = 9007199254740992 end, function(raw) raw.flags = nil end,
		})
	end)

	helpers.it("refuses a wrong field of the session report", function()
		refuse_all({
			function(raw) raw.session = nil end, function(raw) raw.session = "text" end,
			function(raw) setmetatable(raw.session, {}) end,
			function(raw) raw.session.extra = true end,
			function(raw) raw.session.version = 2 end, function(raw) raw.session.request = raw.request + 1 end,
			function(raw) raw.session.source = "hid_system" end,
			function(raw) raw.session.flags = -1 end, function(raw) raw.session.flags = 0.5 end,
			function(raw) raw.session.flags = "0" end, function(raw) raw.session.flags = nil end,
			function(raw) raw.session.flags = 9007199254740992 end,
		})
	end)

	helpers.it("refuses a list of held keys that is not a plain list of known keys", function()
		local lists = {
			"text", setmetatable({}, {}), { 50 }, { 55, 55 }, { 55, "Tab" },
			{ first = 55 }, { [0] = 55 }, { 54, nil, 56 },
			-- One stray entry beside one hole keeps the count right.
			{ 54, nil, 56, [0] = 55 }, { 54, nil, 56, stray = 55 }, { 54, nil, 56, [1.5] = 55 },
			{ 54, nil, 56, [40] = 55 },
		}
		local rows = {}
		for _, list in ipairs(lists) do
			rows[#rows + 1] = function(raw) raw.held = list end
			rows[#rows + 1] = function(raw) raw.session.held = list end
		end
		rows[#rows + 1] = function(raw) raw.held = nil end
		rows[#rows + 1] = function(raw) raw.session.held = nil end
		refuse_all(rows)
	end)

	helpers.it("refuses an exit that is not clean, and an output over its bound", function()
		local clean, longest = "{}", string.rep("x", 512)
		eq(sampled(nil, { 0, longest, "" }), true)
		local receipts = {
			{ 1, clean, "" }, { nil, clean, "" }, { 0, nil, "" }, { 0, 7, "" }, { 0, longest .. "x", "" },
			{ 0, clean, "denied" }, { 0, clean, nil },
		}
		for index = 1, 7 do
			local taken, frame = sampled(nil, receipts[index])
			eq({ taken, frame }, { false }, "receipt " .. index)
		end
	end)
end)
