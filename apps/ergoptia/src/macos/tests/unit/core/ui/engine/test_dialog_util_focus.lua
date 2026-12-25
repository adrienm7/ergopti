--- tests/unit/core/ui/engine/test_dialog_util_focus.lua

--- ==============================================================================
--- MODULE: Focus, Alert Shape and Symbol Prompt of Dialog Util
--- DESCRIPTION:
--- Return and Escape reach a modal only when the app is in front, so every
--- wrapper focuses first, and a focus failure never hides the dialog. The
--- non-blocking alert adds a delayed raise whose timer must be released exactly
--- once, and retried when the release is refused. Each step is asserted as the
--- ordered list of native calls.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("tests.support.core.ui.window_ports")
local Json = require("core.text.engine.json")

local OWNERS = { "hs", "tests.stubs.hs", "core.ui.engine.dialog_util", "core.ui.adapters.modal_javascript",
	"core.logger.engine.logger", "core.events.timer_scheduler", "core.process.adapters.shell_runner",
	"platform.focus.running_application", "core.timing.engine.timings" }
local THIS_FILE = "test_dialog_util_focus.lua"
local RAISED = { "focus true", "activate true", "focus true", "activate true" }





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- Loads the real module over recorded native ports.
--- @param ports table { focus?, app?, javascript?, after?, cancel?, bundle?, alert?, spawn? }
--- @param callback function Receives the module and the record.
local function with_dialog(ports, callback)
	return helpers.with_stub_scope(OWNERS, function()
		local record, event = Ports.start_record({ timers = {}, cancels = {} })
		package.loaded["platform.focus.running_application"] = { current = ports.app or function()
			return { activate = function(_, all) event("activate " .. tostring(all)); return true end }
		end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(executable, arguments)
			event("spawn " .. executable .. " " .. table.concat(arguments, "|"))
			if ports.spawn == false then return nil end
			return { start = function() event("start") end }
		end }
		package.loaded["core.events.timer_scheduler"] = {
			after = ports.after or function(seconds, work)
				local handle = { seconds = seconds, work = work, timer = {} }
				record.timers[#record.timers + 1] = handle
				return handle, true
			end,
			cancel = function(handle)
				record.cancels[#record.cancels + 1] = handle
				if ports.cancel then return ports.cancel(handle, record) end
				return true
			end,
		}
		record.module = helpers.load_with_stubs("core.ui.engine.dialog_util", {
			processInfo = { bundlePath = ports.bundle ~= false and "/Fixture/Host.app" or nil },
			focus = function(all)
				event("focus " .. tostring(all))
				if ports.focus then return ports.focus() end
			end,
			osascript = { javascript = ports.javascript },
			dialog = {
				alert = function(...)
					record.alert = table.pack(...)
					event("alert")
					if ports.alert then return ports.alert(...) end
				end,
				blockAlert = function(...) event("block"); record.asked = table.pack(...); return "Yes", "second" end,
				textPrompt = function(...) event("prompt"); record.asked = table.pack(...); return "OK", "typed" end,
			},
		})
		return callback(record.module, record)
	end)
end

--- The bare message of a call that must raise at this file's own line.
local function refusal(call) return Ports.refusal(THIS_FILE, call) end

local levels = Ports.levels

local function followed_by(events, ...)
	local all = { table.unpack(events) }
	for _, name in ipairs({ ... }) do all[#all + 1] = name end
	return all
end





-- ===================================
-- ===================================
-- ======= 2/ Blocking Dialogs =======
-- ===================================
-- ===================================

helpers.describe("dialog_util blocking dialogs", function()
	helpers.it("focuses twice, then passes every argument and result through", function()
		with_dialog({}, function(Dialog, record)
			helpers.assert_eq({ Dialog.block_alert("a", nil, "c") }, { "Yes", "second" })
			helpers.assert_eq({ record.asked.n, record.asked[1], record.asked[3] }, { 3, "a", "c" })
			helpers.assert_eq(record.events, followed_by(RAISED, "block"))
			record.events = {}
			helpers.assert_eq({ Dialog.text_prompt("q", "d") }, { "OK", "typed" })
			helpers.assert_eq(record.asked, { n = 2, "q", "d" })
			helpers.assert_eq(record.events, followed_by(RAISED, "prompt"))
			helpers.assert_eq(#record.timers, 0, "a modal parks the run loop, so no raise is delayed")
			helpers.assert_eq(record.logs, {})
		end)
	end)

	helpers.it("opens the dialog although every focus attempt fails", function()
		with_dialog({ focus = function() error("focus refused", 0) end,
			app = function() error("no application", 0) end }, function(Dialog, record)
			helpers.assert_eq((Dialog.block_alert("a")), "Yes")
			helpers.assert_eq(record.events, { "focus true", "focus true", "block" })
			helpers.assert_eq(record.logs, {
				{ "debug", "dialog_util", "hs.focus raised before dialog: focus refused." },
				{ "debug", "dialog_util", "hs.focus raised before dialog: focus refused." },
			})
		end)
	end)

	helpers.it("still activates the app when only hs.focus fails", function()
		with_dialog({ focus = function() error("focus refused", 0) end }, function(Dialog, record)
			Dialog.text_prompt("a")
			helpers.assert_eq(record.events, followed_by(RAISED, "prompt"))
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ The Delayed Raise =======
-- ====================================
-- ====================================

local function nothing() end

helpers.describe("dialog_util.alert delayed raise", function()
	helpers.it("arms one raise a tenth of a second later and opens the app without blocking", function()
		with_dialog({ alert = function() return "one", nil, "three" end }, function(Dialog, record)
			local returned = table.pack(Dialog.alert(10, 20, nothing, "Question", nil, "Yes"))
			helpers.assert_eq({ returned.n, returned[1], returned[3] }, { 3, "one", "three" })
			helpers.assert_eq({ record.alert.n, record.alert[1], record.alert[2], record.alert[4], record.alert[5],
				record.alert[6] }, { 6, 10, 20, "Question", nil, "Yes" })
			helpers.assert_eq(record.events, followed_by(RAISED, "alert"))
			helpers.assert_eq(#record.timers, 1)
			helpers.assert_eq(record.timers[1].seconds, 0.1)
			record.timers[1].work()
			record.timers[1].work()
			helpers.assert_eq(record.events, followed_by(RAISED, "alert",
				"spawn /usr/bin/open /Fixture/Host.app", "start"), "a second delivery does nothing")
			helpers.assert_eq(#record.cancels, 1, "the fired timer is released")
			helpers.assert_eq(record.logs, {})
		end)
	end)

	helpers.it("forgets a fired timer that already let go of its native timer", function()
		with_dialog({}, function(Dialog, record)
			Dialog.alert(1, 2, nothing, "Question")
			record.timers[1].timer = nil
			record.timers[1].work()
			helpers.assert_eq(#record.cancels, 0, "nothing native is left to stop")
			Dialog.block_alert("next")
			helpers.assert_eq(#record.cancels, 0, "and the next dialog has nothing to retry")
		end)
	end)

	helpers.it("tolerates a refused spawn", function()
		with_dialog({ spawn = false }, function(Dialog, record)
			Dialog.alert(1, 2, nothing, "Question")
			record.timers[1].work()
			helpers.assert_eq(record.events[#record.events], "spawn /usr/bin/open /Fixture/Host.app")
		end)
	end)

	helpers.it("releases the raise once, before the caller's callback, and passes its answer both ways", function()
		with_dialog({}, function(Dialog, record)
			local heard, cancelled = nil, nil
			Dialog.alert(1, 2, function(...)
				heard, cancelled = table.pack(...), #record.cancels
				return "kept", 2
			end, "Question")
			helpers.assert_eq({ record.alert[3]("Yes", nil, 3) }, { "kept", 2 })
			helpers.assert_eq({ heard.n, heard[1], heard[3] }, { 3, "Yes", 3 })
			helpers.assert_eq(cancelled, 1)
			record.alert[3]("Yes")
			helpers.assert_eq(#record.cancels, 1, "a second answer has no timer left")
			record.timers[1].work()
			helpers.assert_eq(record.events, followed_by(RAISED, "alert"), "no raise after the answer")
		end)
	end)

	helpers.it("releases the raise and rethrows when the native alert cannot open", function()
		with_dialog({ alert = function() error("native refusal", 0) end }, function(Dialog, record)
			local ok, err = pcall(Dialog.alert, 1, 2, nothing, "Question")
			helpers.assert_eq({ ok, err }, { false, "native refusal" }, "the native error is unchanged")
			helpers.assert_eq(record.cancels, { record.timers[1] })
		end)
	end)
end)

helpers.describe("dialog_util.alert raise that cannot be armed", function()
	helpers.it("opens without a raise when the app's own path is unknown", function()
		with_dialog({ bundle = false }, function(Dialog, record)
			Dialog.alert(1, 2, nothing, "Question")
			helpers.assert_eq(#record.timers, 0)
			helpers.assert_eq(#record.cancels, 0)
			helpers.assert_eq(record.events, followed_by(RAISED, "alert"))
			helpers.assert_eq(record.logs, { { "error", "dialog_util",
				"Deferred dialog-focus timer could not be committed: nil." } })
			record.alert[3]("Yes")
			helpers.assert_eq(#record.cancels, 0)
		end)
	end)

	helpers.it("rolls back a timer the scheduler did not commit, and hands the alert none", function()
		local handle = { timer = {} }
		for _, committed in ipairs({ false, "yes" }) do
			with_dialog({ after = function() return handle, committed end }, function(Dialog, record)
				Dialog.alert(1, 2, nothing, "Question")
				helpers.assert_eq(#record.cancels, 1)
				helpers.assert_true(rawequal(record.cancels[1], handle))
				helpers.assert_eq(levels(record), { "error" })
				record.alert[3]("Yes")
				helpers.assert_eq(#record.cancels, 1, "the alert owns no timer to release again")
			end)
		end
	end)

	helpers.it("cancels nothing when the scheduler raises or answers no handle", function()
		for _, after in ipairs({ function() error("no timer", 0) end, function() return "handle", true end }) do
			with_dialog({ after = after }, function(Dialog, record)
				Dialog.alert(1, 2, nothing, "Question")
				helpers.assert_eq(record.events, followed_by(RAISED, "alert"))
				helpers.assert_eq(#record.cancels, 0)
				helpers.assert_eq(levels(record), { "error" })
			end)
		end
	end)
end)

helpers.describe("dialog_util.alert raise whose release is refused", function()
	helpers.it("retries a refused release at the next dialog, and only that one", function()
		for _, refuse in ipairs({ function() return false end, function() return 1 end,
			function() error("stop refused", 0) end }) do
			local settle = false
			with_dialog({ cancel = function() if settle then return true end; return refuse() end }, function(Dialog, record)
				Dialog.alert(1, 2, nothing, "First")
				record.alert[3]("Yes")
				helpers.assert_eq(levels(record), { "error" })
				Dialog.alert(1, 2, nothing, "Second")
				helpers.assert_eq(#record.cancels, 2, "the refused release is tried again")
				settle = true
				Dialog.block_alert("third")
				Dialog.block_alert("fourth")
				helpers.assert_eq(#record.cancels, 3, "once released it is forgotten")
				for _, handle in ipairs(record.cancels) do
					helpers.assert_true(rawequal(handle, record.timers[1]), "the second alert's live raise is kept")
				end
				record.timers[2].work()
				helpers.assert_eq(record.events[#record.events], "start", "and still fires")
			end)
		end
	end)

	helpers.it("ignores a raise delivered while its release is in progress", function()
		with_dialog({ cancel = function(handle) handle.work(); return true end }, function(Dialog, record)
			Dialog.alert(1, 2, nothing, "Question")
			record.alert[3]("Yes")
			helpers.assert_eq(record.events, followed_by(RAISED, "alert"))
			helpers.assert_eq(#record.cancels, 1)
		end)
	end)

	helpers.it("keeps the debt of a refused release that a nested dialog settled", function()
		-- The nested dialog's retry succeeds while the outer release then reports a
		-- refusal: the last answer rules, so the next dialog tries once more.
		local depth = 0
		with_dialog({ cancel = function(_, record)
			depth = depth + 1
			if depth > 1 then return true end
			record.module.block_alert("nested")
			return false
		end }, function(Dialog, record)
			Dialog.alert(1, 2, nothing, "Question")
			record.alert[3]("Yes")
			helpers.assert_eq(#record.cancels, 2)
			Dialog.block_alert("next")
			helpers.assert_eq(#record.cancels, 3)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Alert's Shape =======
-- ================================
-- ================================

helpers.describe("dialog_util.alert argument shape", function()
	local SHAPE = "dialog_util.alert(x, y, callback, message, ...) called with (%s, %s, %s, %s)"
	local REFUSED = {
		{ table.pack("1", 2, nothing, "m"), SHAPE:format("string", "number", "function", "string") },
		{ table.pack(1, "2", nothing, "m"), SHAPE:format("number", "string", "function", "string") },
		{ table.pack(1, 2, "f", "m"), SHAPE:format("number", "number", "string", "string") },
		{ table.pack(1, 2, nothing, 4), SHAPE:format("number", "number", "function", "number") },
		{ table.pack(1, 2, nothing, "m", "i", "a", "b", "s", "x"), "dialog_util.alert takes at most 8 arguments, got 9" },
		{ table.pack(1, 2, nothing, "m", 5), "dialog_util.alert argument 5 must be a string or nil, got number" },
		{ table.pack(1, 2, nothing, "m", nil, "a", "b", false),
			"dialog_util.alert argument 8 must be a string or nil, got boolean" },
	}
	helpers.it("names what is wrong at the caller, before any focus", function()
		with_dialog({}, function(Dialog, record)
			for index, case in ipairs(REFUSED) do
				helpers.assert_eq(refusal(function()
					local shown = Dialog.alert(table.unpack(case[1], 1, case[1].n))
					return shown
				end), case[2], "case " .. index)
			end
			helpers.assert_eq(record.events, {})
		end)
	end)

	helpers.it("accepts all eight arguments", function()
		with_dialog({}, function(Dialog, record)
			Dialog.alert(1, 2, nothing, "m", "i", "a", "b", "warning")
			helpers.assert_eq({ record.alert.n, record.alert[8] }, { 8, "warning" })
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 5/ Symbol Prompt =======
-- ================================
-- ================================

helpers.describe("dialog_util.symbol_prompt", function()
	local function ask(Dialog)
		local button, text = Dialog.symbol_prompt("Symbol", 'One "x"', true, "Fine", "Stop")
		return button, text
	end

	helpers.it("focuses, then runs one script that ends by asking with the caller's options", function()
		local script
		with_dialog({ javascript = function(source) script = source; return true, '{"button":"ok","value":"€"}' end },
			function(Dialog, record)
				helpers.assert_eq({ ask(Dialog) }, { "Fine", "€" })
				helpers.assert_eq(record.events, RAISED)
				local program, call = script:match("^(.*)\nergoptiSymbolPrompt%((.*)%);\n$")
				helpers.assert_eq(program, Dialog.SYMBOL_PROMPT_JS, "the program comes unchanged before its call")
				helpers.assert_eq(program:match("^[^\n]+"), "ObjC.import('Cocoa');", "Cocoa is loaded first")
				helpers.assert_eq(Json.decode(call), { title = Ports.BRAND .. "Symbol", message = 'One "x"', ok = "Fine",
					cancel = "Stop", allowEmpty = true,
					ranges = require("keyboard.engine.wrap_symbol_input").CLUSTER_EXTENDERS })
			end)
	end)

	helpers.it("accepts an empty answer only for an explicit true", function()
		with_dialog({}, function(Dialog)
			for _, case in ipairs({ { true, true }, { false, false }, { "yes", false } }) do
				local call = Dialog.symbol_prompt_script("t", "m", case[1], "o", "c"):match("\nergoptiSymbolPrompt%((.*)%);\n$")
				helpers.assert_eq(Json.decode(call).allowEmpty, case[2])
			end
		end)
	end)

	helpers.it("raises before running anything when its options cannot be encoded", function()
		with_dialog({ javascript = function() error("no script must run", 0) end }, function(Dialog)
			local Codec = require("core.fs.adapters.json_codec")
			local encode = Codec.encode
			Codec.encode = function() return nil, "not encodable" end
			local ok, err = pcall(Dialog.symbol_prompt, "t", "m", true, "o", "c")
			Codec.encode = encode
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(err):gsub("^.-:%d+: ", ""), "the symbol prompt options must encode")
		end)
	end)

	helpers.it("reads any other button as a cancel, without its text", function()
		with_dialog({ javascript = function() return true, '{"button":"cancel","value":"x"}' end }, function(Dialog)
			helpers.assert_eq({ ask(Dialog) }, { "Stop", "" })
		end)
	end)

	helpers.it("raises at the caller for a failure and for an answer it cannot read", function()
		local prefix = "dialog_util.symbol_prompt: the native symbol prompt "
		local cases = {
			{ false, '{"button":"ok","value":"x"}', prefix .. "failed" },
			{ true, nil, prefix .. "failed" },
			{ true, "{", prefix .. "answered no JSON object" },
			{ true, "5", prefix .. "answered no JSON object" },
			{ true, '{"button":"ok","value":5}', prefix .. "answered OK without text" },
		}
		for index, case in ipairs(cases) do
			with_dialog({ javascript = function() return case[1], case[2] end }, function(Dialog)
				helpers.assert_eq(refusal(function()
					local button = Dialog.symbol_prompt("Symbol", "One", true, "Fine", "Stop")
					return button
				end), case[3], "case " .. index)
			end)
		end
	end)
end)

return true
