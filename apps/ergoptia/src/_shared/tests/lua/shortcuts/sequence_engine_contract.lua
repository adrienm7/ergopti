--- _shared/tests/lua/shortcuts/sequence_engine_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Engine Contract
--- DESCRIPTION:
--- What the engine answers around the shared vectors: the settings it refuses,
--- the order of its lists, pending runs seen from another key, cancellation,
--- autorepeat and scopes. macOS and Linux register it.
--- ==============================================================================

--- An engine over the given bindings, with the usual timings.
local function new(Engine, bindings, overrides)
	local options = { bindings = bindings, double_window_ms = 300, step_wait_ms = 1500, unknown = "pass" }
	for key, value in pairs(overrides or {}) do options[key] = value end
	return Engine.new(options)
end

local function bind(trigger, action, extra)
	local binding = { trigger = trigger, action = action or trigger }
	for key, value in pairs(extra or {}) do binding[key] = value end
	return binding
end

local function only(app) return { scope = { mode = "only", apps = { app } } } end

--- The message of an Engine.new call made from this file.
local function refusal(helpers, Engine, options)
	local ok, message = pcall(function()
		local engine = Engine.new(options)
		return engine
	end)
	helpers.assert_eq(ok, false)
	return message
end

--- What the engine refuses to be built with.
local function setting_cases(helpers, Engine)
	helpers.describe("shortcut sequence engine: its settings", function()
		helpers.it("(sequence-engine) a timing that is no positive whole number is refused by name", function()
			for _, name in ipairs({ "double_window_ms", "step_wait_ms" }) do
				for _, value in ipairs({ "5", 0, 2.5 }) do
					local options = { double_window_ms = 300, step_wait_ms = 1500, unknown = "pass" }
					options[name] = value
					local message = refusal(helpers, Engine, options)
					helpers.assert_true(message:match("sequence_engine_contract%.lua:%d+: sequences: ") ~= nil, message)
					helpers.assert_contains(message, "sequences: " .. name
						.. " must be a positive whole number of milliseconds, got " .. tostring(value))
				end
			end
			helpers.assert_eq(#new(Engine, {}, { double_window_ms = 1, step_wait_ms = 1 }):problems(), 0)
		end)

		helpers.it("(sequence-engine) missing options or an unknown continuation are refused", function()
			helpers.assert_contains(refusal(helpers, Engine, nil), "sequences: options table required")
			local message = refusal(helpers, Engine, { double_window_ms = 300, step_wait_ms = 1500, unknown = "beep" })
			helpers.assert_true(message:match(
				"sequence_engine_contract%.lua:%d+: sequences: unknown continuation must be pass or report, got beep$")
				~= nil, message)
		end)
	end)
end

--- The lists a driver and the which-key window read.
local function list_cases(helpers, Engine)
	helpers.describe("shortcut sequence engine: its lists", function()
		helpers.it("(sequence-engine) first steps, hints and release pairs are sorted", function()
			local bindings = {}
			for _, key in ipairs({ "z", "m", "a", "q", "c", "x", "b" }) do
				bindings[#bindings + 1] = bind("seq-primary_" .. key .. "-s")
				bindings[#bindings + 1] = bind("seq-alt_space-" .. key)
			end
			for _, pair in ipairs({ "left_shift-right_shift", "left_ctrl-right_shift", "left_ctrl-left_shift" }) do
				bindings[#bindings + 1] = bind("release-" .. pair)
			end
			local engine = new(Engine, bindings)
			local firsts, hints = {}, {}
			for index, entry in ipairs(engine:first_steps()) do firsts[index] = entry.step end
			helpers.assert_eq(firsts, { "alt_space", "primary_a", "primary_b", "primary_c", "primary_m", "primary_q",
				"primary_x", "primary_z" })
			engine:press("alt_space", 0)
			for index, entry in ipairs(engine:hints()) do hints[index] = entry.step end
			helpers.assert_eq(hints, { "a", "b", "c", "m", "q", "x", "z" })
			helpers.assert_eq(engine:release_pairs(), { { "left_ctrl", "left_shift" },
				{ "left_ctrl", "right_shift" }, { "left_shift", "right_shift" } })
		end)

		helpers.it("(sequence-engine) the hints are those of the application, none while idle", function()
			local engine = new(Engine, {
				bind("seq-primary_k-s", "save", only("code")), bind("seq-primary_k-t", "test", only("term")),
			})
			helpers.assert_eq(engine:hints({ app = "code" }), {})
			engine:press("primary_k", 0, { app = "code" })
			helpers.assert_eq(engine:hints({ app = "code" }),
				{ { step = "s", action = "save", trigger = "seq-primary_k-s" } })
		end)

		helpers.it("(sequence-engine) the application is asked once for a press", function()
			local engine = new(Engine, {
				bind("seq-primary_k-s", "save", only("code")), bind("seq-primary_k-t", "test", only("code")),
			})
			local asked = 0
			local ctx = { app = function()
				asked = asked + 1
				return "Code"
			end }
			helpers.assert_true(engine:press("primary_k", 0, ctx).waiting)
			helpers.assert_eq(#engine:hints(ctx), 2)
			helpers.assert_eq(asked, 1)
		end)

		helpers.it("(sequence-engine) taps of another application leave the step to its sequence", function()
			local engine = new(Engine, {
				bind("double-primary_k", "twice", only("code")), bind("seq-primary_k-s", "save", only("term")),
			})
			local decision = engine:press("primary_k", 0, { app = "term" })
			helpers.assert_eq(decision, { consume = true, waiting = true })
		end)
	end)
end

--- A sequence that is longer only in another application.
local function prefix_cases(helpers, Engine)
	helpers.describe("shortcut sequence engine: a longer sequence of another application", function()
		local bindings = {
			bind("seq-primary_k-s", "save", only("code")), bind("seq-primary_k-s-t", "other", only("term")),
		}

		helpers.it("(sequence-engine) the shorter one fires where the longer one does not apply", function()
			local engine = new(Engine, bindings)
			helpers.assert_eq(#engine:problems(), 0)
			engine:press("primary_k", 0, { app = "code" })
			helpers.assert_eq(engine:hints({ app = "code" }),
				{ { step = "s", action = "save", trigger = "seq-primary_k-s" } })
			local decision = engine:press("s", 10, { app = "code" })
			helpers.assert_eq(decision.fire and decision.fire.action, "save")
			helpers.assert_eq(engine:waiting(), false)
		end)

		helpers.it("(sequence-engine) the longer one is still waited for in its own application", function()
			local engine = new(Engine, bindings)
			engine:press("primary_k", 0, { app = "term" })
			helpers.assert_eq(engine:hints({ app = "term" }), { { step = "s", prefix = "seq-primary_k-s" } })
			helpers.assert_eq(engine:press("s", 10, { app = "term" }), { consume = true, waiting = true })
			helpers.assert_eq(engine:press("t", 20, { app = "term" }).fire.action, "other")
		end)
	end)
end

--- Runs of taps still open.
local function pending_cases(helpers, Engine)
	helpers.describe("shortcut sequence engine: a run still open", function()
		local swallowed = { bind("double-primary_c", "twice", { swallow = true }) }
		local counted = { bind("double-primary_c", "twice"), bind("tap3-primary_c", "thrice") }

		helpers.it("(sequence-engine) every key reaches the engine while something is pending", function()
			local engine = new(Engine, swallowed)
			helpers.assert_eq(engine:is_hooked("x"), false)
			engine:press("primary_c", 100)
			helpers.assert_eq(engine:is_hooked("x"), true)
			helpers.assert_eq(engine:next_deadline(), 400)
			engine = new(Engine, counted)
			engine:press("primary_c", 100)
			engine:press("primary_c", 200)
			helpers.assert_eq(engine:is_hooked("x"), true)
			helpers.assert_eq(engine:next_deadline(), 500)
		end)

		helpers.it("(sequence-engine) what a run reached comes with the press that follows its window", function()
			local engine = new(Engine, swallowed)
			engine:press("primary_c", 0)
			engine:press("primary_c", 1000)
			local decision = engine:press("primary_c", 5000)
			helpers.assert_eq(decision.replay, "primary_c")
			engine = new(Engine, counted)
			engine:press("primary_c", 0)
			engine:press("primary_c", 100)
			decision = engine:press("primary_v", 1000)
			helpers.assert_eq(decision.fire.action, "twice")
		end)

		helpers.it("(sequence-engine) tapping another bound step ends the first one's run at once", function()
			local engine = new(Engine, { swallowed[1], bind("double-primary_v", "paste") })
			engine:press("primary_c", 0)
			local decision = engine:press("primary_v", 50)
			helpers.assert_eq(decision.replay, "primary_c")
		end)

		helpers.it("(sequence-engine) the longest count fires each time it is reached", function()
			local engine = new(Engine, { bind("double-shift", "twice") })
			local fired = 0
			for press = 1, 4 do
				if engine:press("shift", press * 50).fire then fired = fired + 1 end
			end
			helpers.assert_eq(fired, 2)
		end)

		helpers.it("(sequence-engine) canceling forgets the presses already made", function()
			local engine = new(Engine, swallowed)
			engine:press("primary_c", 0)
			helpers.assert_eq(engine:cancel(), { cancelled = "escape", consume = false })
			helpers.assert_nil(engine:next_deadline())
			helpers.assert_nil(engine:tick(5000))
			engine = new(Engine, { bind("double-shift", "twice") })
			engine:press("shift", 0)
			engine:cancel()
			helpers.assert_nil(engine:press("shift", 100).fire)
		end)

		helpers.it("(sequence-engine) only a repeat of the pending step ends its run", function()
			local engine = new(Engine, { swallowed[1], bind("seq-primary_k-s", "save") })
			engine:press("primary_c", 0)
			helpers.assert_eq(engine:press("primary_v", 10, { is_repeat = true }), { consume = false })
			helpers.assert_eq(engine:press("primary_c", 20, { is_repeat = true }),
				{ replay = "primary_c", consume = false })
			helpers.assert_eq(engine:press("primary_k", 30, { is_repeat = true }), { consume = true })
		end)

		helpers.it("(sequence-engine) an unknown continuation ends the wait", function()
			local engine = new(Engine, { bind("seq-primary_k-s", "save") })
			engine:press("primary_k", 0)
			engine:press("x", 10)
			helpers.assert_eq(engine:waiting(), false)
			helpers.assert_nil(engine:next_deadline())
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Engine table The shared engine.
return function(helpers, Engine)
	setting_cases(helpers, Engine)
	list_cases(helpers, Engine)
	prefix_cases(helpers, Engine)
	pending_cases(helpers, Engine)
end
