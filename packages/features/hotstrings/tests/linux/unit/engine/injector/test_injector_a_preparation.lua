--- tests/unit/hotstrings/engine/injector/test_injector_a_preparation.lua

--- ==============================================================================
--- MODULE: Preparation Seals Before And During Output
--- DESCRIPTION:
--- Every owner the preparation captured (channel, layout, clipboard, Broker,
--- plan) is replaced one at a time, at a boundary only the seals see. The
--- output must refuse with that owner's reason before it destroys anything.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")

local PREPARATION = "replacement preparation is no longer current"
local OUTPUT_OWNER = "replacement output owner is no longer current"
local CLIPBOARD = "clipboard preparation is no longer current"
local STAGE = "clipboard stage is no longer current"
local PLAN = "layout plan is no longer current"

--- Wraps one port function in a new identity that behaves the same.
local function replace(port, name)
	local original = port[name]
	port[name] = function(...) return original(...) end
end

--- Injects `text` over one erased character, running `change(w, injector)` after
--- the preflight and before the first key.
local function changed_after_preflight(w, injector, text, change)
	injector.set_output_observer(function() end, function() change(w, injector) end)
	return injector.inject(1, text)
end

local function refused(w, result, reason)
	helpers.assert_eq(result.ok, false)
	helpers.assert_eq(result.error, reason)
	helpers.assert_eq(w.events, {}, "the trigger is still there")
end

local CHANGES = {
	{ "the channel", PREPARATION, function(w, injector) injector._set_uinput(World.channel(w)) end },
	{ "the channel's open probe", PREPARATION, function(w) replace(w.channel, "is_open") end },
	{ "the channel's writer", PREPARATION, function(w) replace(w.channel, "emit") end },
	{ "the layout readiness", PREPARATION, function(w) replace(w.layout, "is_ready") end },
	{ "the planner", PREPARATION, function(w) replace(w.layout, "plan") end },
	{ "the plan check", PREPARATION, function(w) replace(w.layout, "plan_current") end },
	{ "the plan view", PREPARATION, function(w) replace(w.layout, "plan_view") end },
	{ "the Broker registry", PREPARATION, function(w) replace(w.brokers, "for_channel") end },
}

helpers.describe("injector: a replaced owner refuses the output", function()
	for _, case in ipairs(CHANGES) do
		helpers.it("refuses before the erase once " .. case[1] .. " changed", function()
			World.with(nil, function(w, injector)
				refused(w, changed_after_preflight(w, injector, "a", case[3]), case[2])
			end)
		end)
	end

	helpers.it("refuses an output without any channel", function()
		World.with({ bare = true }, function(w, injector)
			local result = injector.inject(1, "a")
			refused(w, result, PREPARATION)
			helpers.assert_eq(result.failed_phase, "replacement preflight")
		end)
	end)

	for _, case in ipairs({
		{ "a closed channel", function(w) w.open = false end },
		{ "a channel without an open probe", function(w) w.channel.is_open = nil end },
	}) do
		helpers.it("refuses " .. case[1], function()
			World.with(nil, function(w, injector)
				case[2](w)
				refused(w, injector.inject(1, "a"), "uinput channel is not open")
			end)
		end)
	end

	for _, case in ipairs({
		{ "has a successor", function(w) World.broker(w) end },
		{ "gave a new binding", function(w) w.binding = function() return true end end },
		{ "replaced its output probe", function(w) replace(w.broker, "output_current") end, OUTPUT_OWNER },
		{ "lost its binding", function(w) w.bound = false end, OUTPUT_OWNER },
	}) do
		helpers.it("refuses once the Broker " .. case[1], function()
			World.with(nil, function(w, injector)
				World.broker(w)
				local binding = w.binding
				w.binding = function(exact) return w.bound ~= false and binding(exact) end
				local result = changed_after_preflight(w, injector, "a", case[2])
				refused(w, result, case[3] or PREPARATION)
			end)
		end)
	end
end)

helpers.describe("injector: an owner that cannot prove itself", function()
	helpers.it("refuses a Broker that cannot prove its binding", function()
		World.with(nil, function(w, injector)
			World.broker(w)
			w.binding = nil
			refused(w, injector.inject(1, "a"), OUTPUT_OWNER)
		end)
	end)

	for _, case in ipairs({
		{ "answers no", function() return false end },
		{ "raises", function() error("epoch gone", 0) end },
	}) do
		helpers.it("refuses at preflight when the output owner " .. case[1], function()
			World.with(nil, function(w, injector)
				World.broker(w)
				w.on.output_current = case[2]
				local result = injector.inject(1, "a")
				refused(w, result, OUTPUT_OWNER)
				helpers.assert_eq(result.failed_phase, "replacement preflight")
			end)
		end)
	end

	helpers.it("retires no typed buffer when the output probe moved the channel", function()
		World.with(nil, function(w, injector)
			World.broker(w)
			local retired = false
			injector.set_output_observer(function() end, function() retired = true end)
			w.on.output_current = function() injector._set_uinput(World.channel(w)) end
			helpers.assert_eq(injector.inject(1, "a").failed_phase, "replacement preflight")
			helpers.assert_eq(retired, false)
		end)
	end)
end)

helpers.describe("injector: a replaced clipboard owner refuses the paste", function()
	for _, port in ipairs({ "is_available", "paste_text" }) do
		helpers.it("refuses a clipboard replacement once " .. port .. " changed", function()
			World.with(nil, function(w, injector)
				local result = changed_after_preflight(w, injector, "§", function() replace(w.clipboard, port) end)
				refused(w, result, CLIPBOARD)
			end)
		end)

		helpers.it("types on when only the unused " .. port .. " changed", function()
			World.with(nil, function(w, injector)
				local result = changed_after_preflight(w, injector, "a", function() replace(w.clipboard, port) end)
				helpers.assert_eq(result.ok, true)
			end)
		end)
	end

	for _, case in ipairs({
		{ "new_paste_stage", function(w) replace(w.clipboard, "new_paste_stage") end },
		{ "paste_keycode", function(w) replace(w.clipboard, "paste_keycode") end },
		{ "shortcut_keycode", function(w) replace(w.layout, "shortcut_keycode") end },
		{ "stage prepare", function(w) replace(w.stage, "prepare") end },
		{ "stage paste", function(w) replace(w.stage, "paste") end },
		{ "stage close", function(w) replace(w.stage, "close") end },
	}) do
		helpers.it("refuses a prepared paste once its " .. case[1] .. " changed", function()
			World.with(nil, function(w, injector)
				w.on.new_stage = function(stage) w.stage = stage end
				refused(w, changed_after_preflight(w, injector, "§", case[2]), STAGE)
			end)
		end)
	end

	helpers.it("sends no further Backspace once an owner changed mid erase", function()
		World.with(nil, function(w, injector)
			w.on["14:0"] = function() replace(w.layout, "is_ready") end
			local result = injector.inject(2, "a")
			helpers.assert_eq(result.error, PREPARATION)
			helpers.assert_eq(w.events, { "14:1", "14:0" })
		end)
	end)

	helpers.it("types no key once the admission's plan check moved the channel", function()
		World.with(nil, function(w, injector)
			local result = changed_after_preflight(w, injector, "a", function()
				w.on.plan_current = function(_, cached)
					if not cached then injector._set_uinput(World.channel(w)) end
				end
			end)
			helpers.assert_eq(result.error, PREPARATION)
			helpers.assert_eq(w.events, { "14:1", "14:0" })
		end)
	end)
end)

--- Moves the channel from inside one port, then checks what was not asked next.
local function probe(name, options)
	World.with(nil, function(w, injector)
		local function move() injector._set_uinput(World.channel(w)) end
		options.arm(w, move)
		local result = injector.inject(1, options.text or "a")
		refused(w, result, PREPARATION)
		helpers.assert_eq(w.calls[name], nil, name .. " must not follow")
		helpers.assert_true(World.logged(w, "before erasing its trigger") ~= nil)
	end)
end

helpers.describe("injector: preparation stops at the port that moved the channel", function()
	helpers.it("asks for no readiness after the open probe", function()
		probe("ready", { arm = function(w, move) w.on.open = move end })
	end)

	helpers.it("plans nothing after the readiness probe", function()
		probe("plan", { arm = function(w, move) w.on.ready = move end })
	end)

	helpers.it("looks for no clipboard after a layout found unreadable", function()
		probe("available", { arm = function(w, move)
			w.on.ready = function() move(); return false end
		end })
	end)

	helpers.it("views no plan after the planner", function()
		probe("view", { arm = function(w, move) w.on.plan = move end })
	end)

	helpers.it("blames the owner, not the plan, after the view", function()
		probe("available", { arm = function(w, move)
			w.on.view = function() move(); return false end
		end })
	end)

	helpers.it("reports the owner the clipboard probe moved", function()
		probe("new_stage", { text = "§", arm = function(w, move) w.on.available = move end })
	end)

	helpers.it("refuses a stale owner before probing its channel", function()
		World.with(nil, function(w, injector)
			local probed = 0
			w.on.open = function() probed = probed + 1 end
			w.owed = function() replace(w.layout, "is_ready") end
			refused(w, injector.inject(1, "a"), PREPARATION)
			helpers.assert_eq(probed, 0)
		end)
	end)
end)

helpers.describe("injector: a plan that cannot be prepared", function()
	helpers.it("refuses a plan the layout can no longer show", function()
		World.with(nil, function(w, injector)
			w.on.view = function() return false end
			refused(w, injector.inject(1, "a"), PLAN)
		end)
	end)

	helpers.it("refuses a text neither the keys nor a clipboard can carry", function()
		World.with(nil, function(w, injector)
			w.clipboard_available = false
			refused(w, injector.inject(1, "§"), "replacement could not be delivered")
		end)
	end)

	helpers.it("types a text without touching an unavailable clipboard", function()
		World.with(nil, function(w, injector)
			w.clipboard_available = false
			helpers.assert_eq(injector.inject(0, "a").ok, true)
		end)
	end)
end)
