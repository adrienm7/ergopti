--- _shared/tests/lua/shortcuts/sequence_session_effects_contract.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Session Effects Contract
--- DESCRIPTION:
--- What a session refuses, logs and tells its driver: the which-key timer, the
--- answers of each entry point, the release of two modifiers and what stop
--- leaves behind. macOS and Linux register it.
--- ==============================================================================

local RELEASE = "release-left_ctrl-left_shift"

--- A session over fake dependencies that records every effect, in order.
local function harness(Session, bindings, overrides)
	local h = { now = 0, timers = {}, effects = {}, shown = {}, hidden = 0, warnings = {}, debug = {} }
	local options = {
		bindings = bindings, groups = {}, leader = "alt_space", unknown = "pass", hints_on = true,
		hint_wait_ms = 400, double_window_ms = 300, step_wait_ms = 1500, modifier_tap_max_ms = 500,
	}
	for key, value in pairs(overrides or {}) do options[key] = value end
	h.options = options
	h.deps = {
		tag = "test",
		logger = {
			warn = function(_, fmt, ...) h.warnings[#h.warnings + 1] = string.format(fmt, ...) end,
			debug = function(_, fmt, ...) h.debug[#h.debug + 1] = string.format(fmt, ...) end,
		},
		now = function() return h.now end,
		schedule = function(fn, delay) h.timers[#h.timers + 1] = { at = h.now + delay, delay = delay, fn = fn } end,
		fire = function(action) h.effects[#h.effects + 1] = "fire " .. action end,
		replay = function(step) h.effects[#h.effects + 1] = "replay " .. tostring(step) end,
		hints_on = function(entries) h.shown[#h.shown + 1] = #entries end,
		hide_hints = function() h.hidden = h.hidden + 1 end,
		report_unknown = function() h.effects[#h.effects + 1] = "unknown" end,
	}
	h.session = Session.new(options, h.deps)
	--- Advances the clock, running every timer due by then, in order.
	function h.advance(to)
		h.now = to
		local index = 1
		while index <= #h.timers do
			if h.timers[index].at <= to then
				table.remove(h.timers, index).fn()
				index = 1
			else
				index = index + 1
			end
		end
	end
	return h
end

local function bind(trigger, action, extra)
	local binding = { trigger = trigger, action = action or trigger }
	for key, value in pairs(extra or {}) do binding[key] = value end
	return binding
end

--- Construction.
local function build_cases(helpers, Session)
	helpers.describe("shortcut sequence session effects: what it is built with", function()
		helpers.it("(sequence-effects) options, dependencies and a tap window are required", function()
			local good = harness(Session, {})
			local function refused(options, deps)
				local ok, message = pcall(Session.new, options, deps)
				helpers.assert_eq(ok, false)
				return message
			end
			helpers.assert_contains(refused(nil, good.deps), "sequence session: options required")
			helpers.assert_contains(refused(good.options, nil), "sequence session: dependencies required")
			for _, window in ipairs({ 0, "500" }) do
				local options = {}
				for key, value in pairs(good.options) do options[key] = value end
				options.modifier_tap_max_ms = window
				helpers.assert_contains(refused(options, good.deps),
					"sequence session: modifier_tap_max_ms must be positive")
			end
			for _, name in ipairs({ "now", "schedule", "fire", "replay", "hints_on", "hide_hints",
				"report_unknown", "logger" }) do
				local deps = {}
				for key, value in pairs(good.deps) do deps[key] = value end
				deps[name] = nil
				helpers.assert_contains(refused(good.options, deps), "sequence session: missing dependency " .. name)
			end
			harness(Session, {}, { modifier_tap_max_ms = 1 })
		end)

		helpers.it("(sequence-effects) a refused binding and a fired one are logged", function()
			local h = harness(Session, { bind("double-shift", "palette"), bind("double-shift", "other"),
				bind("seq-leader-escape", "x") })
			helpers.assert_eq(h.warnings, {
				"Shortcut sequence double-shift not bound: duplicate (double-shift).",
				"Shortcut sequence seq-leader-escape not bound: invalid.",
			})
			h.session:press("shift")
			h.session:press("shift")
			helpers.assert_eq(h.debug, { "Shortcut sequence fired: double-shift → palette." })
			helpers.assert_eq(h.effects, { "fire palette" }, "nothing is replayed")
		end)
	end)
end

--- The which-key list and the timers.
local function hint_cases(helpers, Session)
	helpers.describe("shortcut sequence session effects: the which-key list", function()
		local grouped = { bind("seq-leader-w-v", "split"), bind("seq-leader-t", "title") }

		helpers.it("(sequence-effects) the delay starts again at each step and shows the list once", function()
			local h = harness(Session, grouped)
			h.session:press("alt_space")
			h.advance(300)
			h.session:press("w")
			h.advance(699)
			helpers.assert_eq(h.shown, {})
			h.advance(700)
			helpers.assert_eq(h.shown, { 1 })
			h.advance(1200)
			helpers.assert_eq(h.shown, { 1 })
		end)

		helpers.it("(sequence-effects) a shown list follows the group without a second timer", function()
			local h = harness(Session, grouped)
			h.session:press("alt_space")
			h.advance(400)
			h.session:press("w")
			h.advance(1000)
			helpers.assert_eq(h.shown, { 2, 1 })
			h.session:press("v")
			h.session:press("alt_space")
			helpers.assert_eq(h.shown, { 2, 1 }, "the next sequence waits for the delay again")
			h.advance(1400)
			helpers.assert_eq(h.shown, { 2, 1, 2 }, "the next sequence shows its list again")
			helpers.assert_eq(h.hidden, 1)
		end)

		helpers.it("(sequence-effects) hints switched off show nothing", function()
			local h = harness(Session, grouped, { hints_on = false })
			h.session:press("alt_space")
			h.advance(1000)
			helpers.assert_eq(h.shown, {})
		end)

		helpers.it("(sequence-effects) an empty list is never shown", function()
			local h = harness(Session, { bind("seq-leader-t", "title",
				{ scope = { mode = "only", apps = { "code" } } }) })
			h.session:press("alt_space", { app = "code" })
			h.session:interrupt()
			h.advance(1000)
			helpers.assert_eq(h.shown, {})
		end)

		helpers.it("(sequence-effects) a timer fired at its deadline is armed one millisecond on", function()
			local h = harness(Session, grouped, { hints_on = false })
			h.session:press("alt_space")
			h.now = 1500
			h.session:interrupt()
			helpers.assert_eq(h.timers[#h.timers].delay, 1)
			h.session:tick()
			helpers.assert_eq(h.session.engine:waiting(), true)
		end)
	end)
end

--- The entry points.
local function input_cases(helpers, Session)
	helpers.describe("shortcut sequence session effects: the keys", function()
		helpers.it("(sequence-effects) a pending run keeps every key a candidate", function()
			local h = harness(Session, { bind("double-primary_c", "twice") })
			helpers.assert_eq(h.session:is_candidate("v"), false)
			h.session:press("primary_c")
			helpers.assert_eq(h.session:is_candidate("v"), true)
		end)

		helpers.it("(sequence-effects) a release of two modifiers ends the pending run first", function()
			local h = harness(Session, { bind("double-primary_c", "twice", { swallow = true }), bind(RELEASE, "both") })
			h.session:press("primary_c")
			h.session:physical_modifier("left_ctrl", true)
			h.session:physical_modifier("left_shift", true)
			h.session:physical_modifier("left_ctrl", false)
			h.session:physical_modifier("left_shift", false)
			helpers.assert_eq(h.effects, { "replay primary_c", "fire both" })
		end)

		helpers.it("(sequence-effects) another key's release leaves a held modifier its tap", function()
			local h = harness(Session, { bind("double-shift", "palette") }, { double_window_ms = 700 })
			local answers = {}
			for _, at in ipairs({ 0, 600 }) do
				h.now = at
				answers[#answers + 1] = h.session:modifier("shift", true)
				answers[#answers + 1] = h.session:modifier("primary", false)
				h.now = at + 500
				answers[#answers + 1] = h.session:modifier("shift", false)
			end
			helpers.assert_eq(h.effects, { "fire palette" }, "a press of exactly the lone-tap window is a tap")
			helpers.assert_eq(answers, { false, false, false, false, false, false }, "the OS already has the modifier")
		end)

		helpers.it("(sequence-effects) cancel says whether a sequence was waiting", function()
			local h = harness(Session, { bind("seq-primary_k-s", "save") })
			helpers.assert_eq(h.session:cancel(), false)
			h.session:press("primary_k")
			helpers.assert_eq(h.session:cancel(), true)
			h.session:tick()
			h.session:stop()
			helpers.assert_eq(h.session:cancel(), false)
		end)

		helpers.it("(sequence-effects) a stopped session keeps nothing and takes nothing", function()
			local h = harness(Session, { bind("seq-primary_k-s", "save") })
			h.session:press("primary_k")
			h.session:stop()
			helpers.assert_eq(h.session:is_candidate("v"), false)
			for name, call in pairs({
				press = function() h.session:press("s") end,
				interrupt = function() h.session:interrupt() end,
				["physical modifier"] = function() h.session:physical_modifier("left_ctrl", true) end,
				modifier = function() h.session:modifier("shift", true) end,
			}) do
				local ok, message = pcall(call)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(message, "sequence session: " .. name .. " after stop")
			end
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Session table The shared session module.
return function(helpers, Session)
	build_cases(helpers, Session)
	hint_cases(helpers, Session)
	input_cases(helpers, Session)
end
