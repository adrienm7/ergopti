--- tests/unit/onboarding/permission_windows/test_permission_assistant_window_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Window Behaviour Tests, window
--- DESCRIPTION:
--- Drives the assistant window over a fake window factory, controller pool,
--- drag panel and flow: the strings and rows it draws, the page it renders,
--- the drag icon that follows the window, the bridge actions and the offer
--- made once per install.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_assistant_mutation_fixture")

local with_assistant = F.with_assistant
local drain = F.drain
local row = F.row
local view = F.view
local show = F.show
local drawn = F.drawn
local SWITCH = F.SWITCH
local PLUS = F.PLUS
local KEY = F.KEY
local memory = F.memory
local SLOT = F.SLOT

local function permissions_assistant_drag_icon_cases_2()
	helpers.it("waits out the backoff in silence and logs another refusal", function()
		with_assistant(function(assistant, ctx)
			show(assistant, ctx)
			drain(ctx)
			ctx.drag_result = "waiting"
			ctx.post(SLOT)
			helpers.assert_eq(drain(ctx), {})
			ctx.drag_result = "helper missing"
			ctx.timers[1].fire()
			helpers.assert_eq(drain(ctx), { "error The drag icon of accessibility could not be shown: helper missing." })
		end)
	end)

	helpers.it("stops following once the icon gave up and redraws the row", function()
		with_assistant(function(assistant, ctx)
			local window = show(assistant, ctx, { row("accessibility", "missing", { drag = true }) })
			ctx.post({ action = "ready" })
			ctx.post(SLOT)
			drain(ctx)
			ctx.gave_up, ctx.drag_result = true, "gave_up"
			ctx.timers[1].fire()
			helpers.assert_eq(drain(ctx), { "hide" })
			helpers.assert_eq(#ctx.cancelled, 1)
			local last = drawn(window.scripts[#window.scripts])
			helpers.assert_eq(last.rows[1], row("accessibility", "missing",
				{ drag = true, action = SWITCH, fallback = PLUS }))
		end)
	end)

	helpers.it("follows again after the slot came back", function()
		with_assistant(function(assistant, ctx)
			show(assistant, ctx)
			ctx.post(SLOT)
			ctx.post({ action = "slot" })
			ctx.post(SLOT)
			helpers.assert_eq(#ctx.timers, 2)
		end)
	end)

	helpers.it("warns when the icon cannot follow and tries again on the next slot", function()
		with_assistant(function(assistant, ctx)
			show(assistant, ctx)
			drain(ctx)
			ctx.refuse.every = true
			ctx.post(SLOT)
			helpers.assert_eq(drain(ctx),
				{ "warn The drag icon cannot follow the window; it stays where it was placed." })
			ctx.refuse.every = false
			ctx.post(SLOT)
			helpers.assert_eq(#ctx.timers, 2)
			helpers.assert_eq(drain(ctx), {})
		end)
	end)

	helpers.it("places nothing before the window exists, then stops the follow with it", function()
		with_assistant(function(assistant, ctx)
			ctx.build = function(window) ctx.post(SLOT); return window end
			local window = show(assistant, ctx)
			helpers.assert_eq(ctx.drags, {})
			ctx.timers[1].fire()
			helpers.assert_eq(#ctx.drags, 1)
			window.spec.on_close()
			helpers.assert_true(rawequal(ctx.cancelled[1], ctx.timers[1]))
		end)
	end)
end

local function permissions_assistant_bridge_cases_1()
	helpers.it("forwards each action of the page to the flow", function()
		with_assistant(function(assistant, ctx)
			assistant.open()
			ctx.flows[1].ports.show_window(view(), false)
			drain(ctx)
			ctx.post({ action = "ready" })
			ctx.post({ action = "slot" })
			helpers.assert_eq(drain(ctx),
				{ "info The assistant page is ready; drawing the current statuses.", "hide" })
			for _, case in ipairs({
				{ { action = "grant", id = "accessibility" }, "grant accessibility" },
				{ { action = "retry", id = "screen_recording" }, "retry screen_recording" },
				{ { action = "relaunch" }, "relaunch" },
				{ { action = "close" }, "flow close user nil" },
				{ { action = "grant", id = "camera" }, "warn The assistant ignored an unknown action: grant." },
				{ { action = "grant", id = 4 }, "warn The assistant ignored an unknown action: grant." },
				{ { action = "retry", id = "camera" }, "warn The assistant ignored an unknown action: retry." },
				{ { action = "retry" }, "warn The assistant ignored an unknown action: retry." },
				{ { action = "dance" }, "warn The assistant ignored an unknown action: dance." },
			}) do
				ctx.post(case[1])
				helpers.assert_eq(drain(ctx), { case[2] })
			end
			ctx.post("close")
			ctx.raw_post("close")
			helpers.assert_eq(drain(ctx), {})
		end)
	end)

	helpers.it("answers nothing without a window or a flow", function()
		with_assistant(function(assistant, ctx)
			local window, ports = show(assistant, ctx)
			drain(ctx)
			ctx.post({ action = "grant", id = "accessibility" })
			ctx.post({ action = "dance" })
			helpers.assert_eq(drain(ctx), {})
			ports.close_window()
			drain(ctx)
			ctx.post({ action = "ready" })
			ctx.post(SLOT)
			helpers.assert_eq(drain(ctx), {})
			helpers.assert_eq(window.scripts, {})
		end)
	end)

	helpers.it("wires the production ports", function()
		with_assistant(function(assistant, ctx)
			local ports = assistant.production_ports()
			local Timer = package.loaded["core.events.timer_scheduler"]
			for _, name in ipairs({ "applicable", "read", "request", "relaunch" }) do
				helpers.assert_true(rawequal(ports[name], ctx.probe[name]), name)
			end
			for _, name in ipairs({ "every", "after", "cancel" }) do
				helpers.assert_true(rawequal(ports[name], Timer[name]), name)
			end
			for _, name in ipairs({ "show_window", "update_window", "raise_window", "close_window" }) do
				helpers.assert_eq(type(ports[name]), "function", name)
			end
			helpers.assert_eq(ports.open_pane("driver_extension"), "opened")
			helpers.assert_eq(drain(ctx), { "pane driver_extensions" })
		end)
	end)
end

local function permissions_assistant_bridge_cases_2()
	helpers.it("keeps one flow and answers only a true opening", function()
		with_assistant(function(assistant, ctx)
			helpers.assert_eq(assistant.is_open(), false)
			assistant.close()
			helpers.assert_eq(drain(ctx), {})
			local options = { focus = "accessibility" }
			helpers.assert_eq(assistant.open(options), true)
			helpers.assert_true(rawequal(ctx.flows[1].opens[1], options))
			helpers.assert_eq(assistant.is_open(), true)
			ctx.open = function() return 1 end
			helpers.assert_eq(assistant.open(), false)
			ctx.open = function() error("flow broke", 0) end
			helpers.assert_eq(assistant.open(), false)
			local log = drain(ctx)
			helpers.assert_contains(log[1], "error The permissions assistant raised while opening: flow broke")
			helpers.assert_contains(log[1], "stack traceback")
			helpers.assert_eq(#ctx.flows, 1)
			assistant.close()
			helpers.assert_eq(drain(ctx), { "flow close caller nil" })
			helpers.assert_eq(assistant.is_open(), false)
		end)
	end)
end

local function permissions_assistant_offer_cases()
	helpers.it("opens at once for a renamed app, whatever was remembered", function()
		with_assistant(function(assistant, ctx)
			assistant.offer_once({ force = true, install_identity = "i1", memory = memory(ctx, "i1") })
			helpers.assert_eq(drain(ctx),
				{ "info The renamed app asks for its permissions again; opening the assistant.", "remember i1" })
			helpers.assert_eq(ctx.flows[1].opens, { { start = "show" } })
			helpers.assert_eq(ctx.check, nil)
		end)
	end)

	helpers.it("opens a forced offer of an unidentified install without remembering", function()
		with_assistant(function(assistant, ctx)
			assistant.offer_once({ force = true, memory = memory(ctx, nil) })
			helpers.assert_eq(#drain(ctx), 1)
			helpers.assert_eq(#ctx.flows[1].opens, 1)
		end)
	end)

	helpers.it("skips an unidentified or already offered install", function()
		with_assistant(function(assistant, ctx)
			assistant.offer_once({ memory = memory(ctx, nil) })
			helpers.assert_eq(drain(ctx), { "warn No install identity; the missing-permissions check is skipped." })
			assistant.offer_once({ memory = memory(ctx, "i1") })
			helpers.assert_eq(#drain(ctx), 1)
			assistant.offer_once({ install_identity = "i1", memory = memory(ctx, "i1") })
			helpers.assert_eq(drain(ctx), {})
			helpers.assert_eq(ctx.check, nil)
		end)
	end)

	helpers.it("opens on the first missing grant and remembers the install", function()
		with_assistant(function(assistant, ctx)
			assistant.offer_once({ install_identity = "i2", memory = memory(ctx, "i1") })
			helpers.assert_eq(type(ctx.checked_ports.read), "function")
			helpers.assert_eq(#ctx.flows, 0)
			ctx.check({})
			helpers.assert_eq(drain(ctx), { "info Every required permission is granted." })
			ctx.check({ "input_monitoring", "driver_extension" })
			helpers.assert_eq(drain(ctx), {
				"warn Missing permissions at start: input_monitoring, driver_extension; opening the assistant.",
				"remember i2" })
			helpers.assert_eq(ctx.flows[1].opens, { { focus = "input_monitoring", start = "show" } })
			ctx.check({ "accessibility" })
			helpers.assert_eq(#ctx.flows[1].opens, 1, "an open assistant keeps its focus")
		end)
	end)

	helpers.it("warns when the offer cannot be remembered", function()
		with_assistant(function(assistant, ctx)
			ctx.remembered = false
			assistant.offer_once({ force = true, install_identity = "i3", memory = memory(ctx, nil) })
			helpers.assert_eq(drain(ctx)[3], "warn The permissions offer of install i3 could not be remembered.")
		end)
	end)

	helpers.it("remembers in the driver storage by default", function()
		with_assistant(function(assistant, ctx)
			assistant.offer_once({ install_identity = "i4" })
			ctx.check({ "accessibility" })
			helpers.assert_eq(ctx.stored, { [KEY] = "i4" })
			ctx.check = nil
			assistant.offer_once({ install_identity = "i4" })
			helpers.assert_eq(ctx.check, nil)
			drain(ctx)
			ctx.refuse.set = true
			assistant.offer_once({ install_identity = "i5", force = true })
			helpers.assert_contains(table.concat(drain(ctx), "\n"), "install i5 could not be remembered.")
		end)
	end)
end

helpers.describe("permissions assistant drag icon", function()
	permissions_assistant_drag_icon_cases_2()
end)

helpers.describe("permissions assistant bridge", function()
	permissions_assistant_bridge_cases_1()
	permissions_assistant_bridge_cases_2()
end)

helpers.describe("permissions assistant offer", function()
	permissions_assistant_offer_cases()
end)
