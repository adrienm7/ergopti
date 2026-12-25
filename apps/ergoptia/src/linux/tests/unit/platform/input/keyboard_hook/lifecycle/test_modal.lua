--- tests/unit/platform/input/keyboard_hook/lifecycle/test_modal.lua

--- ==============================================================================
--- MODULE: A Dialog Under A Started Capture
--- DESCRIPTION:
--- A blocking dialog gets the keyboard and the hook takes it back. These cases
--- run it on a capture that really started: what is released and in which
--- order, what is dropped, what ends the capture, and what the observer hears.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"

local function engine(w) return Session.engine(w, { [58] = 29 }) end
local function engine_in_frames(w) return Session.engine(w, { [58] = 29 }, true) end

--- Runs a dialog and records it in the trail with what the observer heard.
--- @param w table
--- @param dialog function|nil Runs inside the dialog.
--- @return table outcome { ok, result, stages, reason, ran }
local function ask(w, dialog)
	local outcome = { stages = {}, ran = false }
	local observer = function(stage, receipt)
		outcome.stages[#outcome.stages + 1] = stage .. " " .. tostring(receipt.ok)
		outcome.reason = receipt.reason
	end
	outcome.ok, outcome.result = pcall(w.hook.while_released, function()
		outcome.ran = true
		w.note("dialog")
		return dialog and dialog() or "answer"
	end, { observer = observer })
	return outcome
end





-- ==================================
-- ==================================
-- ======= 1/ The whole round =======
-- ==================================
-- ==================================

helpers.describe("keyboard hook: a dialog on a started capture", function()

	helpers.it("lets every key go, ungrabs, asks, then takes every keyboard back", function()
		for _, managed in ipairs({ false, true }) do
			Session.run({ keyboards = { LEFT, RIGHT }, managed = managed, engine = engine_in_frames }, function(w)
				w.type(LEFT, { 58, 1 })
				w.type(RIGHT, { 30, 1 })
				w.happened()
				local outcome = ask(w)
				local trail = {}
				for _, step in ipairs(w.happened()) do
					if not step:find("^xkb") and not step:find("^engine a") then trail[#trail + 1] = step end
				end
				local expected = { "engine release 1", "emit 29:0", "emit 30:0", "ungrab keyboard:" .. LEFT,
					"ungrab keyboard:" .. RIGHT, "dialog", "grab keyboard:" .. LEFT, "grab keyboard:" .. RIGHT,
					"engine release 0" }
				if managed then expected[#expected + 1] = "publish" end
				expected[#expected + 1] = "desync"
				helpers.assert_eq(trail, expected)
				helpers.assert_eq({ outcome.ok, outcome.result, outcome.stages }, { true, "answer", { "before true", "after true" } })
				helpers.assert_eq({ w.hook.isRunning(), w.lines("error") }, { true, 0 })
				helpers.assert_eq(w.check(), true, "the capture it took back is the one it owns")
			end)
		end
	end)

	helpers.it("drops what was typed into the dialog and swallows a key still down", function()
		for _, observe in ipairs({ false, true }) do
			local typed = {}
			Session.run({ observe = observe, keyboards = { LEFT, RIGHT },
				start = { onChar = function(char) typed[#typed + 1] = char end } }, function(w)
				ask(w, function()
					w.key(LEFT, 48, 1)
					w.key(LEFT, 48, 0)
					w.key(RIGHT, 30, 1)
					w.held[RIGHT] = { [30] = true }
				end)
				w.happened()
				w.type(RIGHT, { 30, 2 }, { 30, 0 }, { 46, 1 })
				helpers.assert_eq(typed, { "c" }, "only what was typed after the dialog counts")
				helpers.assert_eq(w.hook.held_forwarded_keys(), observe and {} or { 46 })
			end)
		end
	end)

	helpers.it("reads the lights again, since the dialog may have locked CapsLock", function()
		Session.run({ keyboards = { LEFT, RIGHT } }, function(w)
			ask(w, function() w.leds[LEFT] = { [1] = true } end)
			helpers.assert_eq(w.capture.caps_locked(), true)
		end)
	end)

end)

helpers.describe("keyboard hook: the answers of a dialog on a started capture", function()

	helpers.it("returns every answer, nil included, and passes a failure on", function()
		Session.run({}, function(w)
			local answers = { n = 0 }
			local function keep(...) answers = { n = select("#", ...), ... } end
			keep(w.hook.while_released(function() return nil, "second", nil end))
			helpers.assert_eq({ answers.n, answers[2] }, { 3, "second" })
			local outcome = ask(w, function() error("the dialog failed", 0) end)
			helpers.assert_eq({ outcome.ok, outcome.result, outcome.stages }, { false, "the dialog failed", { "before true", "after false" } })
			helpers.assert_eq(w.hook.isRunning(), true, "the keyboard is taken back all the same")
			local ok, failure = pcall(w.hook.while_released, function() error(nil) end)
			helpers.assert_eq({ ok, failure }, { false, nil }, "a failure without a value is still one")
		end)
	end)

	helpers.it("works without an observer and with something that is not one", function()
		Session.run({}, function(w)
			local dialog = function() return "answer" end
			helpers.assert_eq(w.hook.while_released(dialog), "answer")
			helpers.assert_eq(w.hook.while_released(dialog, "options"), "answer")
			helpers.assert_eq(w.hook.while_released(dialog, { observer = "observer" }), "answer")
			helpers.assert_eq(w.hook.isRunning(), true)
		end)
	end)

	helpers.it("gives a CapsWord lock up before the desktop gets the keyboard", function()
		Session.run({}, function(w)
			local told = 0
			w.hook.lock_caps_for_word(function() w.note("caps"); return true end, function() told = told + 1 end)
			w.happened()
			ask(w)
			local trail = w.happened()
			helpers.assert_eq({ trail[1], trail[2], trail[3], told }, { "xkb 58:1", "xkb 58:0", "caps", 1 })
			helpers.assert_eq(w.hook.caps_word_lock_held(), false)
		end)
	end)

end)





-- ====================================
-- ====================================
-- ======= 2/ Before the dialog =======
-- ====================================
-- ====================================

helpers.describe("keyboard hook: a dialog that must not open", function()

	helpers.it("does not open while a key or a grab cannot be let go", function()
		for _, case in ipairs({
			{ { engine = engine }, function(w) w.refused.emit["29:0"] = true end, "release_failed", "an engine key stays down" },
			{ { engine = engine_in_frames }, function(w) w.on.ack_retirement = function() return false end end, "release_failed",
				"the engine does not settle", true },
			{ {}, function(w) w.refused.emit["30:0"] = true end, "release_failed", "a forwarded key stays down" },
			{ {}, function(w) w.on.emit = function() w.on.emit = nil; error("controlled output failure", 0) end end, "release_failed",
				"the output raises" },
			{ {}, function(w) w.refused.ungrab["keyboard:" .. RIGHT] = true end, "ungrab_failed", "a grab stays" },
			{ {}, function(w) w.on.ungrab = function() error("controlled ungrab failure", 0) end end, "ungrab_failed", "an ungrab raises" },
		}) do
			case[1].keyboards = { LEFT, RIGHT }
			Session.run(case[1], function(w)
				w.type(LEFT, { 58, 1 }, { 30, 1 })
				case[2](w)
				local outcome = ask(w)
				helpers.assert_eq({ outcome.ran, outcome.result, outcome.stages, outcome.reason },
					{ false, nil, { "refused false" }, case[3] }, case[4])
				helpers.assert_eq(w.hook.isRunning(), case[5] == true, case[4])
				if not case[5] then
					helpers.assert_eq({ w.reader.is_open("keyboard:" .. LEFT), w.reader.is_open("keyboard:" .. RIGHT) }, { false, false }, case[4])
				end
			end)
		end
	end)

	helpers.it("does not open while a CapsWord lock cannot be given back", function()
		Session.run({}, function(w)
			local calls = 0
			w.hook.lock_caps_for_word(function() calls = calls + 1; return calls == 1 end, function() end)
			local outcome = ask(w)
			helpers.assert_eq({ outcome.ran, outcome.stages, outcome.reason }, { false, { "refused false" }, "caps_word_retirement_refused" })
			helpers.assert_eq(w.reader.is_grabbed("keyboard:" .. LEFT), true, "the keyboard was never let go")
		end)
	end)

	helpers.it("on a stopped hook, only asks the engine to settle", function()
		for _, case in ipairs({
			{ nil, true, "no engine" },
			{ engine, true, "an engine without frames" },
			{ engine_in_frames, true, "an engine that settles" },
			{ engine_in_frames, false, "an engine that does not settle", "ack_retirement" },
			{ engine_in_frames, false, "an engine that does not restart", "activate" },
		}) do
			Session.run({ engine = case[1] }, function(w)
				w.hook.stop()
				w.happened()
				if case[4] then w.on[case[4]] = function() return false end end
				local outcome = ask(w)
				helpers.assert_eq(outcome.ran, case[2], case[3])
				helpers.assert_eq(outcome.result, case[2] and "answer" or nil, case[3])
				helpers.assert_eq(outcome.stages, case[2] and {} or { "refused false" }, case[3])
				helpers.assert_eq(w.hook.isRunning(), false)
			end)
		end
	end)

end)





-- ===================================
-- ===================================
-- ======= 3/ After the dialog =======
-- ===================================
-- ===================================

helpers.describe("keyboard hook: a keyboard that cannot be taken back", function()

	helpers.it("ends the capture, keeps the answer and names the failure", function()
		for _, case in ipairs({
			{ function(w) w.refused.grab["keyboard:" .. RIGHT] = true end, "regrab_failed", "a refused grab" },
			{ function(w) w.on.grab = function() error("controlled grab failure", 0) end end, "restoration_failed", "a raising grab" },
			{ function(w) w.on.reset_state = function() return false end end, "resynchronisation_failed", "a refused layout reset" },
			{ function(w) w.revoked = true end, "resynchronisation_failed", "a kernel answer already out of date" },
			{ function(w) w.reader.close("keyboard:" .. LEFT); w.reader.open(LEFT, "keyboard:" .. LEFT) end, "original_open_replaced",
				"a device reopened by somebody else" },
		}) do
			for _, managed in ipairs({ true, false }) do
				Session.run({ keyboards = { LEFT, RIGHT }, managed = managed }, function(w)
					local outcome = ask(w, function() case[1](w) end)
					helpers.assert_eq({ outcome.ran, outcome.result, outcome.stages, outcome.reason },
						{ true, "answer", { "refused false" }, case[2] }, case[3])
					helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open("keyboard:" .. RIGHT) }, { false, false }, case[3])
				end)
			end
		end
	end)

	helpers.it("passes the dialog's own failure on before the restoration's", function()
		Session.run({}, function(w)
			local outcome = ask(w, function() w.refused.grab["keyboard:" .. LEFT] = true; error("the dialog failed", 0) end)
			helpers.assert_eq({ outcome.ok, outcome.result, outcome.reason }, { false, "the dialog failed", "regrab_failed" })
		end)
	end)

	helpers.it("ends the capture when an observer raises, and still returns the answer", function()
		for _, stage in ipairs({ "before", "after" }) do
			Session.run({}, function(w)
				local heard = {}
				local result = w.hook.while_released(function() return "answer" end, { observer = function(name)
					heard[#heard + 1] = name
					if name == stage then error("controlled observer failure", 0) end
				end })
				helpers.assert_eq(result, "answer")
				helpers.assert_eq(heard, stage == "before" and { "before", "refused" } or { "before", "after" })
				helpers.assert_eq(w.hook.isRunning(), false, stage)
			end)
		end
	end)

	helpers.it("tells the observer when the caller could not reset its text", function()
		Session.run({ managed = true }, function(w)
			w.on.desync = function() error("controlled desync failure", 0) end
			local outcome = ask(w)
			helpers.assert_eq({ outcome.stages, w.hook.isRunning() }, { { "before true", "after false" }, false })
		end)
	end)

	helpers.it("needs no text reset when nobody asked for one", function()
		Session.run({ start = { onDesync = false } }, function(w)
			helpers.assert_eq(ask(w).stages, { "before true", "after true" })
		end)
	end)

end)
