--- tests/unit/onboarding/test_login_items_guide_polling_mutation.lua

--- ==============================================================================
--- MODULE: Login Items Approval Guide Behaviour Tests, polling
--- DESCRIPTION:
--- Drives the guide over a fake dialog owner, scheduler and remap facade and
--- compares the whole call log of every end of a guide.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.login_items_guide_mutation_fixture")

local with_guide = F.with_guide
local drain = F.drain
local tick = F.tick
local START = F.START
local started = F.started
local WARNED = F.WARNED
local NOTICE = F.NOTICE
local QUEUED = F.QUEUED

local function login_items_guide_start_cases_1()
	helpers.it("polls every second and shows the steps", function()
		with_guide(function(guide, ctx)
			helpers.assert_eq(guide.POLL_SECONDS, 1)
			helpers.assert_eq(guide.DEADLINE_SECONDS, 600)
			helpers.assert_eq(guide.is_active(), false)
			helpers.assert_eq(guide.offer(ctx.remap), true)
			helpers.assert_eq(drain(ctx), { START:format("automatic"), "show login_items" })
			helpers.assert_eq(ctx.timers[1].seconds, 1)
			helpers.assert_eq(type(ctx.spec.open_settings), "function")
			helpers.assert_eq(type(ctx.spec.on_closed), "function")
			helpers.assert_eq(guide.is_active(), true)
		end)
	end)

	helpers.it("offers once per launch but reopens on request", function()
		with_guide(function(guide, ctx)
			guide.offer(ctx.remap)
			drain(ctx)
			helpers.assert_eq(guide.offer(ctx.remap), false)
			helpers.assert_eq(drain(ctx), { "debug The Login Items steps were already offered in this launch." })
			helpers.assert_eq(guide.reopen(ctx.remap), true)
			helpers.assert_eq(drain(ctx), { "show login_items" })
			helpers.assert_eq(#ctx.timers, 1, "one guide, one poll")
		end)
	end)

	helpers.it("keeps the automatic offer when nothing could be shown", function()
		with_guide(function(guide, ctx)
			ctx.state = "ready"
			helpers.assert_eq(guide.offer(ctx.remap), false)
			helpers.assert_eq(drain(ctx),
				{ "info No Login Items steps to show (automatic): the remap guardian is 'ready'." })
			helpers.assert_eq(guide.reopen(ctx.remap), false)
			helpers.assert_eq(drain(ctx),
				{ "info No Login Items steps to show (requested): the remap guardian is 'ready'." })
			ctx.state = "requires_approval"
			helpers.assert_eq(guide.offer(ctx.remap), true)
		end)
	end)

	for _, value in ipairs({ false, 1 }) do
		helpers.it("makes no automatic offer while Tap-Holds answer " .. tostring(value), function()
			with_guide(function(guide, ctx)
				ctx.tap_holds = value
				helpers.assert_eq(guide.offer(ctx.remap), false)
				helpers.assert_eq(drain(ctx),
					{ "info No automatic Login Items steps: Tap-Holds are off, the approval banner stays." })
				ctx.tap_holds = true
				helpers.assert_eq(guide.offer(ctx.remap), true, "a later offer still counts as the first")
			end)
		end)
	end

	for label, state in pairs({
		raises = function() error("probe", 0) end,
		["answers no string"] = function() return 7 end,
	}) do
		helpers.it("reads a state that " .. label .. " as unknown", function()
			with_guide(function(guide, ctx)
				ctx.state = state
				helpers.assert_eq(guide.reopen(ctx.remap), false)
				local detail = label == "raises" and "probe" or "7"
				helpers.assert_eq(drain(ctx), {
					"warn The remap guardian state is unreadable: " .. detail .. ".",
					"info No Login Items steps to show (requested): the remap guardian is 'unknown'.",
				})
			end)
		end)
	end
end

local function login_items_guide_start_cases_2()
	for _, refusal in ipairs({ false, 1 }) do
		helpers.it("shows nothing when the poll answers " .. tostring(refusal), function()
			with_guide(function(guide, ctx)
				ctx.refuse_timer = refusal
				helpers.assert_eq(guide.reopen(ctx.remap), false)
				helpers.assert_eq(drain(ctx), { START:format("requested"),
					"error The Login Items approval poll could not start; the steps are not shown." })
				helpers.assert_eq(guide.is_active(), false)
			end)
		end)
	end

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("stops the poll when the dialog answers " .. tostring(answer), function()
			with_guide(function(guide, ctx)
				ctx.show = function() return answer end
				helpers.assert_eq(guide.offer(ctx.remap), false)
				helpers.assert_eq(drain(ctx), { START:format("automatic"), "show login_items",
					"warn The Login Items steps could not be shown; the Tap-Holds menu keeps them.", "cancel" })
				helpers.assert_eq(guide.is_active(), false)
				ctx.show = nil
				helpers.assert_eq(guide.offer(ctx.remap), true, "a failed offer is not spent")
			end)
		end)
	end

	for _, missing in ipairs({ "guardian_state", "open_login_items", "get_tap_holds_enabled" }) do
		helpers.it("refuses a facade without " .. missing, function()
			with_guide(function(guide, ctx)
				ctx.remap[missing] = nil
				for _, entry in ipairs({ "offer", "reopen" }) do
					local ok, err = pcall(function() guide[entry](ctx.remap) end)
					helpers.assert_eq(ok, false)
					helpers.assert_contains(err,
						": login_items_guide: remap must provide guardian_state, open_login_items and get_tap_holds_enabled")
					helpers.assert_contains(err, "test_login_items_guide_", "blamed on the caller")
				end
				helpers.assert_eq(ctx.log, {})
			end)
		end)
	end

	helpers.it("refuses a facade that is no table", function()
		with_guide(function(guide)
			local ok, err = pcall(guide.offer, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "login_items_guide: remap must provide")
		end)
	end)
end

local function login_items_steps_open_settings_cases()
	helpers.it("answers whether the bridge accepted the request", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			helpers.assert_eq(ctx.spec.open_settings(), true)
			ctx.accept = 1
			helpers.assert_eq(ctx.spec.open_settings(), false)
			ctx.accept = false
			helpers.assert_eq(ctx.spec.open_settings(), false)
		end)
	end)

	helpers.it("says nothing when Settings opened, else notifies", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.spec.open_settings()
			ctx.openers[1](true, "opened")
			helpers.assert_eq(drain(ctx), {})
			ctx.openers[1](false, "refused")
			helpers.assert_eq(drain(ctx), { WARNED, NOTICE })
			ctx.openers[1](1, "refused")
			helpers.assert_eq(drain(ctx), { WARNED, NOTICE })
		end)
	end)

	for _, case in ipairs({
		{ "is refused", function() return false end, "false" },
		{ "answers no boolean", function() return "later" end, "later" },
		{ "raises", function() error("no centre", 0) end, "no centre" },
	}) do
		helpers.it("logs a failure notice that " .. case[1], function()
			with_guide(function(guide, ctx)
				started(guide, ctx)
				ctx.notify = case[2]
				ctx.spec.open_settings()
				ctx.openers[1](false, "refused")
				helpers.assert_eq(drain(ctx), { WARNED, NOTICE,
					"error Login Items failure notice was not delivered: " .. case[3] .. "." })
			end)
		end)
	end
end

local function login_items_guide_poll_cases()
	helpers.it("closes once the guardian is ready, with the awake seconds", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			tick(ctx, 3)
			helpers.assert_eq(drain(ctx), {}, "still awaiting: the open steps are not shown twice")
			ctx.state = "ready"
			tick(ctx, 4.9)
			helpers.assert_eq(drain(ctx), {
				"success Remap guardian allowed in the background after 7 s; the Login Items steps closed.",
				"close login_items", "cancel" })
			helpers.assert_eq(guide.is_active(), false)
			tick(ctx)
			helpers.assert_eq(drain(ctx), {}, "a stale tick does nothing")
		end)
	end)

	helpers.it("keeps waiting on an unknown state", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.state = "unknown"
			tick(ctx)
			helpers.assert_eq(drain(ctx), {})
			helpers.assert_eq(guide.is_active(), true)
		end)
	end)

	helpers.it("closes on any other state and names it", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.state = "not_installed"
			tick(ctx)
			helpers.assert_eq(drain(ctx), {
				"warn The remap guardian is now 'not_installed'; the Login Items steps closed.",
				"close login_items", "cancel" })
		end)
	end)

	helpers.it("closes when Tap-Holds go off or cannot be read", function()
		for _, case in ipairs({
			{ false, "info Tap-Holds are off; the Login Items steps closed." },
			{ function() error("gone", 0) end, "warn Tap-Holds state is unreadable; the Login Items steps closed." },
		}) do
			with_guide(function(guide, ctx)
				started(guide, ctx)
				ctx.tap_holds = case[1]
				tick(ctx)
				helpers.assert_eq(drain(ctx), { case[2], "close login_items", "cancel" })
				helpers.assert_eq(guide.is_active(), false)
			end)
		end
	end)

	helpers.it("stops at the deadline and not a second before", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			tick(ctx, 599.9)
			helpers.assert_eq(drain(ctx), {})
			tick(ctx, 0.1)
			helpers.assert_eq(drain(ctx), {
				"warn Remap guardian still awaits Login Items approval after 600 s; the steps closed, the Tap-Holds menu keeps them.",
				"close login_items", "cancel" })
		end)
	end)
end

local function login_items_steps_behind_the_accessibility_ones_cases()
	helpers.it("waits, logs once and shows them when those close", function()
		with_guide(function(guide, ctx)
			ctx.accessibility = true
			helpers.assert_eq(guide.offer(ctx.remap), true)
			helpers.assert_eq(drain(ctx), { START:format("automatic"), QUEUED })
			tick(ctx)
			helpers.assert_eq(drain(ctx), {})
			helpers.assert_eq(guide.reopen(ctx.remap), true)
			helpers.assert_eq(drain(ctx), {})
			ctx.accessibility = false
			ctx.state = "unknown"
			tick(ctx)
			helpers.assert_eq(drain(ctx), {}, "an unknown state shows nothing new")
			ctx.state = "requires_approval"
			tick(ctx)
			helpers.assert_eq(drain(ctx), { "show login_items" })
			tick(ctx)
			helpers.assert_eq(drain(ctx), {})
			ctx.accessibility = true
			helpers.assert_eq(guide.reopen(ctx.remap), true)
			helpers.assert_eq(drain(ctx), { QUEUED }, "queued again after the steps were shown")
		end)
	end)

	helpers.it("waits behind the single-copy Accessibility steps too", function()
		with_guide(function(guide, ctx)
			ctx.accessibility = "accessibility"
			helpers.assert_eq(guide.offer(ctx.remap), true)
			helpers.assert_eq(drain(ctx), { START:format("automatic"), QUEUED })
			ctx.accessibility = false
			tick(ctx)
			helpers.assert_eq(drain(ctx), { "show login_items" })
		end)
	end)

	helpers.it("gives up when the queued steps cannot be shown", function()
		with_guide(function(guide, ctx)
			ctx.accessibility = true
			guide.reopen(ctx.remap)
			drain(ctx)
			ctx.accessibility = false
			ctx.show = function() return false end
			tick(ctx)
			helpers.assert_eq(drain(ctx), { "show login_items",
				"warn The Login Items steps could not be shown; the Tap-Holds menu keeps them.", "cancel" })
			helpers.assert_eq(guide.is_active(), false)
		end)
	end)
end

local function login_items_guide_ends_cases_1()
	helpers.it("stops the poll when the user closes the steps, without closing again", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			tick(ctx, 12)
			local on_closed = ctx.spec.on_closed
			on_closed()
			helpers.assert_eq(drain(ctx), {
				"warn The Login Items steps closed after 12 s before the guardian was approved; the Tap-Holds menu keeps them.",
				"cancel" })
			helpers.assert_eq(guide.is_active(), false)
			on_closed()
			helpers.assert_eq(drain(ctx), {})
		end)
	end)

	helpers.it("counts no time before the first poll", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.spec.on_closed()
			helpers.assert_contains(drain(ctx)[1], "closed after 0 s before")
		end)
	end)

	helpers.it("only logs that Tap-Holds are off, whatever the guardian became", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.tap_holds, ctx.state = false, "ready"
			tick(ctx)
			helpers.assert_eq(drain(ctx),
				{ "info Tap-Holds are off; the Login Items steps closed.", "close login_items", "cancel" })
		end)
	end)

	helpers.it("says one reason when the guardian changes on the deadline", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.state = "not_installed"
			tick(ctx, 600)
			helpers.assert_eq(drain(ctx), {
				"warn The remap guardian is now 'not_installed'; the Login Items steps closed.",
				"close login_items", "cancel" })
		end)
	end)

	helpers.it("shows no queued steps at the deadline", function()
		with_guide(function(guide, ctx)
			ctx.accessibility = true
			guide.reopen(ctx.remap)
			drain(ctx)
			ctx.accessibility = false
			tick(ctx, 600)
			local log = drain(ctx)
			helpers.assert_eq(#log, 3)
			helpers.assert_eq({ log[2], log[3] }, { "close login_items", "cancel" })
		end)
	end)

	helpers.it("retries a refused close once at the deadline of queued steps", function()
		with_guide(function(guide, ctx)
			ctx.accessibility = true
			guide.reopen(ctx.remap)
			drain(ctx)
			ctx.accessibility, ctx.close = false, function() return false end
			tick(ctx, 600)
			helpers.assert_eq(#ctx.lines_of("close login_items"), 1)
		end)
	end)
end

local function login_items_guide_ends_cases_2()
	helpers.it("answers false to a reopening whose steps are refused", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.show = function() return false end
			helpers.assert_eq(guide.reopen(ctx.remap), false)
		end)
	end)

	helpers.it("does not close again the steps the user closed", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.cancel = false
			ctx.spec.on_closed()
			drain(ctx)
			helpers.assert_eq(guide.reopen(ctx.remap), false)
			helpers.assert_eq(drain(ctx), { "cancel" }, "only the poll is left to stop")
		end)
	end)

	helpers.it("ignores the dialog's close report while it closes the steps itself", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			ctx.close = function() ctx.spec.on_closed(); return true end
			ctx.state = "ready"
			tick(ctx)
			helpers.assert_eq(drain(ctx), {
				"success Remap guardian allowed in the background after 1 s; the Login Items steps closed.",
				"close login_items", "cancel" })
		end)
	end)

	helpers.it("does not re-enter its own end", function()
		with_guide(function(guide, ctx)
			started(guide, ctx)
			local nested
			ctx.close = function()
				if not nested then nested = true; helpers.assert_eq(guide.reopen(ctx.remap), false) end
				return true
			end
			ctx.state = "ready"
			ctx.timers[1].fire()
			drain(ctx)
			ctx.state = "requires_approval"
			helpers.assert_eq(guide.is_active(), false)
		end)
	end)
end

helpers.describe("login items guide start", function()
	login_items_guide_start_cases_1()
	login_items_guide_start_cases_2()
end)

helpers.describe("login items steps open settings", function()
	login_items_steps_open_settings_cases()
end)

helpers.describe("login items guide poll", function()
	login_items_guide_poll_cases()
end)

helpers.describe("login items steps behind the Accessibility ones", function()
	login_items_steps_behind_the_accessibility_ones_cases()
end)

helpers.describe("login items guide ends", function()
	login_items_guide_ends_cases_1()
	login_items_guide_ends_cases_2()
end)
