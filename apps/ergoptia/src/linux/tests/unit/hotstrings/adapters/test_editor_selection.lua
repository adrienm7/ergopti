--- tests/unit/hotstrings/adapters/test_editor_selection.lua

--- ==============================================================================
--- MODULE: Selected Text Capture (Linux driver)
--- DESCRIPTION:
--- What the capture answers for one state of the focused field and of PRIMARY,
--- what it asks its owners for, what it leaves alone once it has answered, and
--- what it says in the log without ever writing the text there.
--- ==============================================================================

local helpers = require("tests.helpers")
local Timings = require("core.timing.engine.timings")

local OBJECT = "\239\191\188"
local ADAPTER = "hotstrings.adapters.editor_selection"
local LOGGER = "core.logger.engine.shim"





-- =====================================
-- =====================================
-- ======= 1/ One desktop state ========
-- =====================================
-- =====================================

--- Loads an adapter of its own, whose log lines are recorded.
--- @param logs table Receives { module, line } for each debug line.
--- @return table adapter
local function fresh_adapter(logs)
	local restore = helpers.keep_loaded({ ADAPTER, LOGGER })
	package.loaded[ADAPTER] = nil
	package.loaded[LOGGER] = {
		debug = function(module, format, ...) logs[#logs + 1] = { module = module, line = format:format(...) } end,
	}
	local ok, adapter = pcall(require, ADAPTER)
	restore()
	assert(ok, adapter)
	return adapter
end

--- The daemon owners of one desktop state. The field answers at once with
--- `desktop.field`, or keeps its callback in `seen.reply` when there is none.
--- @param desktop table { primary, read_failed, no_reader, field = { ok, text, reason }, around, focus, blocked, owns }
--- @param seen table What the owners were asked.
--- @return table daemon
local function daemon_of(desktop, seen)
	return {
		read = function(_, _, callback)
			seen.reads = seen.reads + 1
			seen.reply = callback
			local field = desktop.field
			if field then callback(field[1], field[2], field[3], nil, desktop.around) end
		end,
		cancel = function() seen.cancelled = seen.cancelled + 1 end,
		focus_id = function() if desktop.focus ~= false then return "atspi:field" end end,
		blocks_text = function() return desktop.blocked == true end,
		clipboard = {
			has_primary_reader = function() return not desktop.no_reader end,
			read_primary = function()
				seen.primary_reads = seen.primary_reads + 1
				return not desktop.read_failed, desktop.primary or ""
			end,
		},
		owns_primary = function() seen.owner_asked = seen.owner_asked + 1; return desktop.owns == true end,
		after = function(seconds, fn) seen.timer = { seconds = seconds, fn = fn } end,
	}
end

--- Captures the selection once.
--- @param desktop table See daemon_of.
--- @return table seen { answers, logs, reads, primary_reads, owner_asked, cancelled, reply, timer }
local function capture(desktop)
	local seen = { answers = {}, logs = {}, reads = 0, primary_reads = 0, owner_asked = 0, cancelled = 0 }
	local adapter = fresh_adapter(seen.logs)
	adapter.init(daemon_of(desktop, seen))
	adapter.capture(function(text, too_long, source)
		seen.answers[#seen.answers + 1] = { text = text, too_long = too_long, source = source }
	end)
	return seen
end

--- Asserts the single answer of a capture.
local function assert_text(desktop, text, message)
	local seen = capture(desktop)
	helpers.assert_eq(#seen.answers, 1, message)
	helpers.assert_eq(seen.answers[1].text, text, message)
end





-- ========================================
-- ========================================
-- ======= 2/ Which text is taken =========
-- ========================================
-- ========================================

helpers.describe("the published text against the field's pieces (Linux)", function()
	--- A field with embedded objects, and PRIMARY published by another window.
	local function assert_agreement(accessible, published, expected, message)
		assert_text({ primary = published, field = { true, accessible } }, expected, message)
	end

	helpers.it("takes each piece as plain text, never as a pattern", function()
		assert_agreement("1+1 (a) " .. OBJECT, "1+1 (a) [image]", "1+1 (a) [image]", "signs of a pattern")
		assert_agreement("a.c" .. OBJECT, "abc[image]", nil, "a dot is a dot")
	end)

	helpers.it("needs every piece, one after the other", function()
		assert_agreement("Hello " .. OBJECT .. "mutated", "Hello world", nil, "a piece the published text lacks")
		assert_agreement("ab" .. OBJECT .. "cd", "abcd", "abcd", "pieces that touch")
		assert_agreement("ab" .. OBJECT .. "ab", "ab", nil, "one occurrence serves one piece")
	end)

	helpers.it("needs at least one piece of text", function()
		assert_agreement(OBJECT, "older text", nil, "a selection of one image")
		assert_agreement("a" .. OBJECT, "a[image]", "a[image]", "a piece of one letter")
	end)

	helpers.it("sees an embedded object that opens the field's text", function()
		assert_agreement(OBJECT .. "caption", "photo caption", "photo caption", "the image comes first")
	end)
end)

helpers.describe("PRIMARY when the field cannot answer (Linux)", function()
	local silent = { false, "", "selection_unavailable" }

	helpers.it("does not ask for PRIMARY where no tool reads it", function()
		local seen = capture({ no_reader = true, primary = "text", owns = true, field = silent })
		helpers.assert_eq(seen.primary_reads, 0)
		helpers.assert_eq(seen.answers, { {} })
	end)

	helpers.it("does not believe the text of a failed read", function()
		assert_text({ primary = "partial", read_failed = true, owns = true, field = silent }, nil, "a failed read")
		assert_text({ primary = "whole", owns = true, field = silent }, "whole", "a successful one")
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 3/ The wait and what is logged ========
-- ===============================================
-- ===============================================

helpers.describe("the wait for the focused field (Linux)", function()
	helpers.it("answers « nothing » when the time is up, with a read that never calls back", function()
		local seen = capture({})
		helpers.assert_eq(#seen.answers, 0)
		seen.timer.fn()
		helpers.assert_eq(seen.answers, { {} })
		helpers.assert_eq(seen.cancelled, 1)
	end)

	helpers.it("does not cancel a read the field has answered", function()
		local seen = capture({ field = { true, "text" } })
		seen.timer.fn()
		helpers.assert_eq(seen.cancelled, 0)
		helpers.assert_eq(#seen.answers, 1)
	end)

	helpers.it("ignores an answer that comes too late, without asking who owns PRIMARY", function()
		local seen = capture({ primary = "text" })
		seen.timer.fn()
		local asked = seen.owner_asked
		seen.reply(false, "", "selection_unavailable")
		helpers.assert_eq(seen.owner_asked, asked)
		helpers.assert_eq(#seen.answers, 1)
	end)
end)

helpers.describe("what a capture says in the log (Linux)", function()
	--- Asserts the single line of a capture.
	local function assert_line(seen, line)
		helpers.assert_eq(seen.logs, { { module = ADAPTER, line = "Selection for a new hotstring: " .. line .. "." } })
	end

	helpers.it("names the outcome and its cause, never the text", function()
		assert_line(capture({ field = { true, "secret words" } }), "text (read)")
		assert_line(capture({ field = { false, "", "no_selection" } }), "none (no_selection)")
		assert_line(capture({ focus = false }), "none (selection_unavailable)")
		local around = { before = "a sec", after = "ret", cut_before = false, cut_after = false }
		assert_line(capture({ field = { false, "", "no_selection" }, around = around }), "word (caret)")
		local late = capture({})
		late.timer.fn()
		assert_line(late, "none (timeout)")
	end)
end)





-- =================================
-- =================================
-- ======= 4/ The wiring ===========
-- =================================
-- =================================

helpers.describe("binding the selection owner (Linux)", function()
	helpers.it("refuses a missing function and blames the caller's line", function()
		local adapter = fresh_adapter({})
		for _, name in ipairs({ "read", "cancel", "focus_id", "blocks_text", "owns_primary", "after" }) do
			local daemon = daemon_of({}, {})
			daemon[name] = nil
			local ok, detail = pcall(function()
				adapter.init(daemon)
			end)
			helpers.assert_eq(ok, false, name)
			helpers.assert_true(detail:match("test_editor_selection%.lua:%d+: editor_selection%.init%(%): "
				.. name .. " must be a function$") ~= nil, detail)
		end
		local ok, detail = pcall(adapter.init, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "editor_selection.init(): read must be a function")
	end)

	helpers.it("wires the daemon's own owners when it starts", function()
		local seen = { reads = 0, cancelled = 0, answers = {} }
		local names = { "clipboard.adapters.clipboard", "platform.focus.x11_focus", "core.events.timer_scheduler" }
		local restore = helpers.keep_loaded(names)
		package.loaded[names[1]] = {
			has_primary_reader = function() return true end,
			read_primary = function() return true, "mine" end,
		}
		package.loaded[names[2]] = { active_window_owns_primary = function() return true end }
		package.loaded[names[3]] = { after = function(_, fn) seen.expire = fn end }
		local adapter = fresh_adapter({})
		local owners = {}
		local ok, detail = pcall(adapter.start, owners, {
			focused_text_identity = function() return "atspi:field" end,
			blocks_text = function() return false end,
		})
		restore()
		assert(ok, detail)
		-- Set after the start, as the daemon does: the owner is read at each use.
		owners.selection = {
			read = function(focus, _, _, context_chars)
				seen.reads = seen.reads + 1
				helpers.assert_eq(focus, "atspi:field")
				helpers.assert_eq(context_chars, Timings.count("hotstrings", "editor_caret_context_chars"))
			end,
			cancel = function() seen.cancelled = seen.cancelled + 1 end,
		}
		adapter.capture(function(text) seen.answers[#seen.answers + 1] = { text = text } end)
		helpers.assert_eq(seen.reads, 1)
		seen.expire()
		helpers.assert_eq(seen.cancelled, 1)
		helpers.assert_eq(seen.answers, { { text = "mine" } }, "the clipboard's text, owned by the focused window")
	end)
end)

return helpers
