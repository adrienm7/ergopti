--- tests/unit/platform/input/synthetic_input/test_clipboard_stage.lua

--- ==============================================================================
--- MODULE: The Prepared Paste
--- DESCRIPTION:
--- A paste in three steps (prepare, paste, close) whose caller checks its
--- destination between them: what each step refuses, and what the clipboard holds
--- however the paste ends.
--- ==============================================================================

local h = require("tests.helpers")
local with_session = require("tests.support.platform.input.synthetic_input.session_double").run

local CHORD = { "29:1", "47:1", "47:0", "29:0" }
local V = 47
local LOST = "error: The previous clipboard content could not be put back; the clipboard keeps the pasted text."

--- A stage pasting « é » whose destination `s.here` decides.
local function stage_of(clipboard, s, admission)
	s.here = s.here or function() return true end
	return clipboard.new_paste_stage("é", s.sleep, V, admission or function() return s.here() end)
end

--- An owner's report answering one list of formats per look.
local function report_of(...)
	local looks, report = { ... }, { closes = 0 }
	report.taken = function() return table.remove(looks, 1) or {} end
	report.close = function() report.closes = report.closes + 1 end
	return report
end

h.describe("prepared paste", function()
	h.it("borrows, pastes and gives back in three steps", function()
		with_session(nil, function(clipboard, s)
			local stage = stage_of(clipboard, s)
			h.assert_eq({ s.ops, s.text() }, { {}, "mine" })
			h.assert_eq({ stage.prepare(), s.text(), s.waits, s.keys, s.settles }, { true, "é", { 30 }, {}, 1 })
			h.assert_eq({ stage.paste(s.channel), s.keys, s.waits, s.text() }, { true, CHORD, { 30, 120 }, "é" })
			h.assert_eq({ stage.close() }, { true, true })
			h.assert_eq({ s.text(), s.logs, clipboard.restore_failures() }, { "mine", {}, 0 })
			s.copy("later")
			h.assert_eq({ stage.close() }, { true, true })
			h.assert_eq(s.text(), "later", "given back once")
		end)
	end)

	h.it("needs a text and a key", function()
		with_session(nil, function(clipboard, s)
			for _, arguments in ipairs({ { "", V }, { 7, V }, { "x", "v" }, { "x" } }) do
				local ok, err = pcall(clipboard.new_paste_stage, arguments[1], s.sleep, arguments[2])
				h.assert_eq(ok, false)
				h.assert_contains(err, "invalid clipboard preparation")
			end
			h.assert_eq(clipboard.new_paste_stage("x", s.sleep, V).prepare(), true, "a destination is the caller's choice")
		end)
	end)

	h.it("takes its steps in order and once", function()
		with_session(nil, function(clipboard, s)
			local stage = stage_of(clipboard, s)
			h.assert_eq({ stage.paste(s.channel), s.keys, s.ops }, { false, {}, {} })
			h.assert_eq({ stage.prepare(), stage.prepare() }, { true, false })
			stage.close()
			h.assert_eq({ stage.prepare(), stage.paste(s.channel), s.keys }, { false, false, {} })
		end)
		with_session(nil, function(clipboard, s)
			local stage = stage_of(clipboard, s)
			h.assert_eq({ stage.close() }, { true, true })
			h.assert_eq({ stage.prepare(), s.ops }, { false, {} }, "closed before it began")
		end)
	end)

	h.it("refuses to be entered from inside its own steps", function()
		with_session(nil, function(clipboard, s)
			local stage, inside = stage_of(clipboard, s), {}
			s.on.sleep = function() inside[#inside + 1] = { stage.prepare(), stage.paste(s.channel) } end
			h.assert_eq({ stage.prepare(), stage.paste(s.channel) }, { true, true })
			h.assert_eq(inside, { { false, false }, { false, false } })
			h.assert_eq(s.keys, CHORD)
			local nested
			s.on.write = function() nested = nested or { stage.close() } end
			h.assert_eq({ { stage.close() }, nested }, { { true, true }, { false, false } })
			h.assert_eq(s.text(), "mine")
		end)
	end)

	h.it("gives the clipboard back when it is closed while it prepares", function()
		for _, step in ipairs({ "list", "write", "sleep" }) do
			with_session(nil, function(clipboard, s)
				local stage, closing = stage_of(clipboard, s), nil
				s.on[step] = function() if not closing then closing = { stage.close() } end end
				h.assert_eq({ stage.prepare(), closing, s.text() }, { false, { false, false }, "mine" }, step)
			end)
		end
	end)
end)

h.describe("prepared paste: its destination", function()
	h.it("is asked around every step, and nothing is left when it goes away", function()
		local asked = 0
		with_session(nil, function(clipboard, s)
			local stage = stage_of(clipboard, s)
			s.here = function() asked = asked + 1; return true end
			stage.prepare(); stage.paste(s.channel)
		end)
		h.assert_true(asked >= 8, tostring(asked))
		for lost_at = 1, asked do
			with_session(nil, function(clipboard, s)
				local count = 0
				local stage = stage_of(clipboard, s)
				s.here = function() count = count + 1; return count < lost_at end
				local prepared = stage.prepare()
				local pasted = prepared and stage.paste(s.channel)
				h.assert_eq({ prepared and pasted, stage.close(), s.text() }, { false, true, "mine" }, "lost at " .. lost_at)
				h.assert_true(#s.keys <= 1, "never the v: " .. lost_at)
				h.assert_eq(count, lost_at, "it is not asked again")
			end)
		end
	end)

	h.it("must be there exactly", function()
		for _, admission in ipairs({ 7, function() return 1 end, function() error("gone") end }) do
			with_session(nil, function(clipboard, s)
				h.assert_eq({ stage_of(clipboard, s, admission).prepare(), s.ops }, { false, {} })
			end)
		end
	end)
end)

h.describe("prepared paste: failures", function()
	h.it("prepares nothing without a clipboard, a saved copy, a write or its wait", function()
		for name, case in pairs({
			["no tool"] = { { display = "tty" }, nil, "mine" },
			["no saved copy"] = { { kind = "xsel" }, nil, "mine" },
			write = { {}, function(s) s.on.write = function() s.on.write = nil; s.copy("é"); return false end end, "mine" },
			wait = { {}, function(s) s.on.sleep = function() return false end end, "mine" },
			clock = { {}, function(s) s.on.sleep = function() error("clock") end end, "mine" },
		}) do
			with_session(case[1], function(clipboard, s)
				if case[2] then case[2](s) end
				local stage = stage_of(clipboard, s)
				h.assert_eq({ stage.prepare(), stage.paste(s.channel), s.text(), s.keys }, { false, false, case[3], {} }, name)
			end)
		end
	end)

	h.it("stops at the first key or wait that fails", function()
		for failed = 1, 4 do
			with_session(nil, function(clipboard, s)
				local stage = stage_of(clipboard, s)
				stage.prepare()
				s.on.key = function(_, _, count) return count ~= failed and true or 1 end
				h.assert_eq({ stage.paste(s.channel), #s.keys }, { false, failed })
			end)
		end
		with_session(nil, function(clipboard, s)
			local stage = stage_of(clipboard, s)
			stage.prepare()
			s.on.sleep = function() return false end
			h.assert_eq({ stage.paste(s.channel), s.keys }, { false, CHORD })
		end)
	end)

	h.it("pastes only its own text", function()
		for name, change in pairs({ copied = function(s) s.copy("theirs") end, unreadable = function(s) s.on.read = function() return false, "" end end }) do
			with_session(nil, function(clipboard, s)
				local stage = stage_of(clipboard, s)
				stage.prepare()
				change(s)
				h.assert_eq({ stage.paste(s.channel), s.keys }, { false, {} }, name)
			end)
		end
	end)

	h.it("keeps another application's copy", function()
		with_session(nil, function(clipboard, s)
			local stage = stage_of(clipboard, s)
			stage.prepare()
			s.copy("theirs")
			h.assert_eq({ { stage.close() }, s.text(), clipboard.restore_failures() }, { { true, true }, "theirs", 0 })
		end)
	end)

	h.it("gives up a copy it cannot put back, once, and says so", function()
		for name, spoil in pairs({
			unreadable = function(s) s.on.read = function() return false, "" end end,
			unwritten = function(s) s.on.write = function() return false end end,
			raising = function(s) s.on.read = function() error("gone") end end,
		}) do
			with_session(nil, function(clipboard, s)
				local stage = stage_of(clipboard, s)
				stage.prepare()
				spoil(s)
				h.assert_eq({ stage.close() }, { true, false }, name)
				h.assert_eq({ s.logs, clipboard.restore_failures(), stage.restore_failed }, { { LOST }, 1, true }, name)
				s.on = {}
				h.assert_eq({ { stage.close() }, #s.logs, clipboard.restore_failures() }, { { true, false }, 1, 1 }, name)
			end)
		end
	end)
end)

h.describe("prepared paste: the owner's report", function()
	--- Prepares and pastes with a report, until the text is taken.
	local function until_taken(report, body)
		with_session({ owner = { report = report } }, function(clipboard, s)
			clipboard.arm_transient_hint()
			local stage = stage_of(clipboard, s)
			h.assert_eq({ stage.prepare(), stage.paste(s.channel, true) }, { true, true })
			body(stage, s)
		end)
	end

	h.it("gives the clipboard back later when the text was taken early", function()
		local report = report_of({ "UTF8_STRING" }, { "UTF8_STRING" })
		until_taken(report, function(stage, s)
			h.assert_eq(#s.waits, 1, "the X11 owner needs no settle, and what was read before the chord is no paste")
			h.assert_eq({ { stage.close(true) }, s.text(), s.owed.ms, report.closes }, { { true, true }, "é", 120 - s.waits[1], 0 })
			h.assert_eq(s.owed.restore, stage.close)
			h.assert_eq({ { s.owed.restore() }, s.text(), report.closes }, { { true, true }, "mine", 1 })
			s.owed = nil
			h.assert_eq({ { stage.close(true) }, s.owed, report.closes }, { { true, true }, nil, 1 })
		end)
	end)

	h.it("gives it back at once when nothing took it, or the caller does not wait", function()
		until_taken(report_of(), function(stage, s)
			h.assert_eq({ { stage.close(true) }, s.owed, s.text() }, { { true, true }, nil, "mine" })
		end)
		with_session({ owner = { report = report_of({}, { "UTF8_STRING" }) } }, function(clipboard, s)
			clipboard.arm_transient_hint()
			local stage = stage_of(clipboard, s)
			stage.prepare(); stage.paste(s.channel)
			h.assert_eq({ s.waits, { stage.close(true) }, s.owed }, { { 120 }, { true, true }, nil })
		end)
	end)
end)
