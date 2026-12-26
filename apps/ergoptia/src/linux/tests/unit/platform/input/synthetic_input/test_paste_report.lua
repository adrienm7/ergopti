--- tests/unit/platform/input/synthetic_input/test_paste_report.lua

--- ==============================================================================
--- MODULE: How Long a Paste Waits
--- DESCRIPTION:
--- The report of what an application took, read from its real file, and each wait
--- of a paste that follows from it.
--- ==============================================================================

local h = require("tests.helpers")
local Report = require("clipboard.adapters.paste_report")

--- A scripted session: every wait is recorded; `refuse` is the wait that fails.
local function session(changes)
	local s = { waits = {}, settle_ms = 30, delay_ms = 10, poll_ms = 4, wanted = { TEXT = true }, wayland = false }
	for name, value in pairs(changes or {}) do s[name] = value end
	s.wait = function(ms)
		s.waits[#s.waits + 1] = ms
		return #s.waits ~= s.refuse
	end
	return s
end

--- A report answering one list of formats per look.
local function report_of(...)
	local looks = { ... }
	return { taken = function() return table.remove(looks, 1) or {} end }
end

h.describe("paste report file", function()
	h.it("loses its name at once and gives each format once", function()
		local path = os.tmpname()
		local writer = assert(io.open(path, "ab"))
		local report = Report.open(path)
		h.assert_nil(io.open(path, "rb"), "nothing is left behind")
		h.assert_eq(report.taken(), {})
		writer:write("TARGETS\nUTF8_STRING\n"); writer:flush()
		h.assert_eq(report.taken(), { "TARGETS", "UTF8_STRING" })
		h.assert_eq(report.taken(), {})
		writer:write("TEXT\n"); writer:flush()
		h.assert_eq(report.taken(), { "TEXT" }, "the file's end was not the last word")
		writer:close()
		report.close()
		h.assert_eq(pcall(report.taken), false, "closed")
	end)

	h.it("says nothing was taken when it cannot be read", function()
		local remove = os.remove
		os.remove = function() end -- The system's own file: it opens, and its first byte cannot be read.
		local ok, report = pcall(Report.open, "/proc/self/mem")
		os.remove = remove
		h.assert_eq({ ok, report.taken() }, { true, {} })
		report.close()
	end)

	h.it("is absent when the owner wrote none", function()
		local path = os.tmpname()
		os.remove(path)
		h.assert_nil(Report.open(path))
	end)

	h.it("forgets what was taken before the paste", function()
		local report = report_of({ "TEXT" }, { "later" })
		Report.discard(report)
		h.assert_eq(report.taken(), { "later" })
		Report.discard(nil)
	end)
end)

h.describe("paste waits", function()
	h.it("the session settles first, but for an X11 owner that already read itself back", function()
		for _, case in ipairs({ { nil, false, { 30 } }, { nil, true, { 30 } }, { report_of(), true, { 30 } }, { report_of(), false, {} } }) do
			local s = session({ wayland = case[2] })
			h.assert_eq(Report.settle(case[1], s), true)
			h.assert_eq(s.waits, case[3])
		end
		h.assert_eq(Report.settle(nil, session({ refuse = 1 })), false)
	end)

	h.it("without a report it lasts the fixed delay", function()
		local s = session()
		h.assert_eq({ Report.wait_taken(nil, s) }, { true, 0 })
		h.assert_eq(s.waits, { 10 })
		h.assert_eq({ Report.wait_taken(nil, session({ refuse = 1 })) }, { false, 0 })
	end)

	h.it("ends as soon as the text is taken, and says what is left", function()
		local cases = {
			{ { { "TEXT" } }, {}, { true, 6 }, { 4 } },
			{ { {}, { "TARGETS", "TEXT" } }, {}, { true, 2 }, { 4, 4 } },
			{ { { "TARGETS" }, {}, { "TEXT" } }, {}, { true, 0 }, { 4, 4, 4 } },
			{ { { "TARGETS" } }, {}, { true, 0 }, { 4, 4, 4 } },
			{ { { "TARGETS" }, {}, {} }, { delay_ms = 8 }, { true, 0 }, { 4, 4 } },
			{ { { "TEXT" } }, { wayland = true, settle_ms = 5 }, { true, 1 }, { 4, 5 } },
			{ { { "TEXT" } }, { wayland = true }, { true, 0 }, { 4, 30 } },
			{ { { "TEXT" } }, { refuse = 1 }, { false, 0 }, { 4 } },
			{ { {}, { "TEXT" } }, { refuse = 2 }, { false, 0 }, { 4, 4 } },
			{ { { "TEXT" } }, { wayland = true, refuse = 2 }, { false, 0 }, { 4, 30 } },
		}
		for index, case in ipairs(cases) do
			local s = session(case[2])
			h.assert_eq({ Report.wait_taken(report_of(unpack(case[1])), s) }, case[3], "case " .. index)
			h.assert_eq(s.waits, case[4], "case " .. index)
		end
	end)
end)
