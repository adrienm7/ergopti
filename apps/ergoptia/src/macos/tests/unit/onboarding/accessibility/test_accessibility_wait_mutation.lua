--- tests/unit/onboarding/accessibility/test_accessibility_wait_mutation.lua

--- ==============================================================================
--- MODULE: Accessibility Wait, Exact Behaviour
--- DESCRIPTION:
--- Pins the whole observable contract of the boot wait: the refusals of an
--- incomplete caller, the order of every effect, the diagnostic line each
--- degraded path leaves, and what a finished wait no longer does.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local Wait = require("tests.support.onboarding.accessibility_wait_mutation_fixture")

local TAG = "accessibility_wait"
-- The wait's log lines still spell the application's former file name.
local APP = require("core.text.engine.identifiers").app.display_name

--- Log lines with the older wording of a message read as the newer one.
local function either(lines, older, newer)
	local out = {}
	for index, line in ipairs(lines) do
		local from, to = line:find(older, 1, true)
		out[index] = from and (line:sub(1, from - 1) .. newer .. line:sub(to + 1)) or line
	end
	return out
end
local with_wait, IDENTITY, BUNDLE = Wait.with_wait, Wait.IDENTITY, Wait.BUNDLE

local WAITING = "info|" .. TAG .. "|Waiting for the Accessibility permission, for as long as the user needs…"
local RESETTING = "start|" .. TAG .. "|Resetting the Accessibility entry of " .. BUNDLE .. "…"





-- =============================
-- =============================
-- ======= 1/ Validation =======
-- =============================
-- =============================

helpers.describe("accessibility wait: refusals before any effect", function()
	--- Asserts that start refuses the options with a message blamed on its caller.
	local function refused(h, opts, message)
		local err = Log.raised(function() h.wait.start(opts) end)
		helpers.assert_contains(err, ": accessibility_wait.start: " .. message)
		helpers.assert_contains(err, "test_accessibility_wait_mutation.lua:")
		helpers.assert_eq(h.events, {})
		helpers.assert_eq(h.wait.is_waiting(), false)
	end

	helpers.it("refuses options that are no table", function()
		with_wait(function(h)
			refused(h, nil, "opts must be a table")
			refused(h, "opts", "opts must be a table")
		end)
	end)

	helpers.it("names every missing permission function", function()
		for _, name in ipairs({ "is_trusted", "request_prompt", "bundle_id", "reset_grant", "open_settings",
			"other_copies" }) do
			with_wait(function(h)
				h.permission[name] = true
				refused(h, h.opts, "permission." .. name .. " must be a function")
			end)
		end
		with_wait(function(h)
			h.opts.permission = nil
			refused(h, h.opts, "permission.is_trusted must be a function")
		end)
	end)

	helpers.it("names every missing option function", function()
		for _, name in ipairs({ "every", "cancel", "defer", "watch_reopen", "show_guide", "on_trusted" }) do
			with_wait(function(h)
				h.opts[name] = "no"
				refused(h, h.opts, name .. " must be a function")
			end)
		end
	end)

	helpers.it("requires an install identity and a complete reset memory", function()
		for _, identity in ipairs({ "", 7 }) do
			with_wait(function(h)
				h.opts.install_identity = identity
				refused(h, h.opts, "install_identity must be a non-empty string")
			end)
		end
		local noop = function() end
		for _, memory in ipairs({ "memory", { set = noop }, { get = noop } }) do
			with_wait(function(h)
				h.opts.reset_memory = memory
				refused(h, h.opts, "reset_memory must have get and set functions")
			end)
		end
		with_wait(function(h)
			h.opts.reset_memory = nil
			refused(h, h.opts, "reset_memory must have get and set functions")
		end)
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 2/ Reset, prompt and steps =======
-- ==========================================
-- ==========================================

--- The reset of a stale grant and what is remembered.
local function reset_and_memory()
helpers.it("arms a one second poll, resets, remembers, prompts, then shows the steps", function()
	with_wait(function(h)
		helpers.assert_eq(h.wait.POLL_SECONDS, 1)
		helpers.assert_eq(h.wait.start(h.opts), true)
		helpers.assert_eq(h.wait.is_waiting(), true)
		helpers.assert_eq(h.events, { "every:1", "copies", "reset:" .. BUNDLE })
		helpers.assert_eq(h.lines, { WAITING, RESETTING })
		h.clear()
		h.reset_done(true)
		helpers.assert_eq(h.events, { "remember:" .. IDENTITY, "prompt", "settings", "guide:" })
		helpers.assert_eq(h.guided_copies, {})
		helpers.assert_eq(h.lines, { "success|" .. TAG .. "|Accessibility entry of " .. BUNDLE .. " reset." })
	end)
end)

helpers.it("holds a grant seen while the copies or the reset are still pending", function()
	with_wait(function(h)
		h.hold_copies = true
		h.wait.start(h.opts)
		h.trusted = true
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), true)
		h.copies_done({})
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), true)
		h.reset_done(true)
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), false)
	end)
end)

helpers.it("says when the reset could not be remembered", function()
	with_wait(function(h)
		h.set_result = nil
		h.wait.start(h.opts)
		h.clear()
		h.reset_done(true)
		helpers.assert_eq(Log.level(h.lines, "error"), { "error|" .. TAG .. "|The reset of install "
			.. IDENTITY .. " could not be remembered; the next boot resets again." })
	end)
end)

helpers.it("logs a failed reset with tccutil's detail and still prompts", function()
	with_wait(function(h)
		h.wait.start(h.opts)
		h.clear()
		h.reset_done(false, "exit 1")
		helpers.assert_eq(h.lines, { "warn|" .. TAG .. "|Accessibility entry of " .. BUNDLE .. " not reset: exit 1." })
		helpers.assert_eq(h.events, { "prompt", "settings", "guide:" })
	end)
end)

helpers.it("prompts without reset when tccutil does not start, and takes a later grant", function()
	with_wait(function(h)
		h.reset_result = "started"
		h.wait.start(h.opts)
		helpers.assert_eq(h.events, { "every:1", "copies", "reset:" .. BUNDLE, "prompt", "settings", "guide:" })
		helpers.assert_eq(h.lines, { WAITING, RESETTING,
			"warn|" .. TAG .. "|tccutil could not be started; prompting without resetting " .. BUNDLE .. "." })
		h.trusted = true
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), false)
	end)
end)
end


--- The runs that leave the entry as it is.
local function entry_kept()
helpers.it("prompts without reset when the process has no bundle identifier", function()
	with_wait(function(h)
		h.no_bundle = "no bundle"
		h.wait.start(h.opts)
		helpers.assert_eq(h.events, { "every:1", "copies", "prompt", "settings", "guide:" })
		helpers.assert_eq(h.lines, { WAITING, "warn|" .. TAG .. "|Stale Accessibility grant not reset: no bundle." })
		h.trusted = true
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), false)
	end)
end)

helpers.it("keeps the entry of an install already reset", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.wait.start(h.opts)
		helpers.assert_eq(h.lines, { WAITING, "info|" .. TAG .. "|Accessibility entry already reset for install "
			.. IDENTITY .. "; keeping the user's entry." })
		helpers.assert_eq(h.events, { "every:1", "copies", "prompt", "settings", "guide:" })
		h.trusted = true
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), false, "no tccutil runs that could revoke the grant")
	end)
end)

helpers.it("names the other copies in the trail and leaves the entry", function()
	with_wait(function(h)
		h.copies = { "/A.app", "/B.app" }
		h.wait.start(h.opts)
		helpers.assert_eq(h.lines, { WAITING, "warn|" .. TAG .. "|2 other copies signed differently can hold the "
			.. "Accessibility switch: /A.app, /B.app; not resetting." })
		helpers.assert_eq(h.events, { "every:1", "copies", "prompt", "settings", "guide:/A.app,/B.app" })
		h.trusted = true
		h.tick()
		helpers.assert_eq(h.wait.is_waiting(), false, "no tccutil runs that could revoke the grant")
	end)
end)

helpers.it("says why the copies could not be listed", function()
	with_wait(function(h)
		h.hold_copies = true
		h.wait.start(h.opts)
		h.clear()
		h.copies_done(nil, "probe exit 3")
		helpers.assert_eq(h.lines, { "warn|" .. TAG .. "|Other copies of the app could not be listed "
			.. "(probe exit 3); resetting as for a lone copy.", RESETTING })
		helpers.assert_eq(h.events, { "reset:" .. BUNDLE })
	end)
	with_wait(function(h)
		h.permission.other_copies = function() return nil, "no path" end
		h.wait.start(h.opts)
		helpers.assert_eq(h.lines, { WAITING, "warn|" .. TAG .. "|Other copies of the app could not be listed "
			.. "(no path); resetting as for a lone copy.", RESETTING })
		helpers.assert_eq(h.events, { "every:1", "reset:" .. BUNDLE })
	end)
end)
end


--- A refused prompt, pane or steps window.
local function refused_steps()
helpers.it("logs a refused prompt and a refused pane, and still shows the steps", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.prompt_result = { "yes", "tcc busy" }
		h.settings_result = 1
		h.wait.start(h.opts)
		helpers.assert_eq(Log.level(h.lines, "error"), {
			"error|" .. TAG .. "|Accessibility prompt could not be requested: tcc busy.",
			"error|" .. TAG .. "|Accessibility settings pane could not be opened.",
		})
		helpers.assert_eq(h.guides, 1)
	end)
end)

helpers.it("logs steps that did not open, whether they raised or gave no closer", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.opts.show_guide = function() return nil end
		h.wait.start(h.opts)
		helpers.assert_eq(Log.level(h.lines, "error"),
			{ "error|" .. TAG .. "|The Accessibility steps did not open: nil." })
	end)
	with_wait(function(h)
		h.remembered = IDENTITY
		h.opts.show_guide = function() error("no webview") end
		h.wait.start(h.opts)
		local errors = Log.level(h.lines, "error")
		helpers.assert_eq(#errors, 1)
		helpers.assert_contains(errors[1], "The Accessibility steps did not open: ")
		helpers.assert_contains(errors[1], "no webview")
		helpers.assert_contains(errors[1], "stack traceback")
		h.clear()
		h.trusted = true
		h.tick()
		helpers.assert_eq(h.events, { "cancel:poll", "unwatch", "defer" })
	end)
end)
end


helpers.describe("accessibility wait: the order and trail of the grant", function()
	reset_and_memory()
	entry_kept()
	refused_steps()
end)





-- ======================================
-- ======================================
-- ======= 3/ Polling and the end =======
-- ======================================
-- ======================================

--- Counting, warnings and a finished wait.
local function poll_and_end()
helpers.it("counts the elapsed seconds with the caller's poll period", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.opts.poll_seconds = 5
		h.wait.start(h.opts)
		helpers.assert_eq(h.events[1], "every:5")
		h.tick()
		h.tick()
		h.trusted = true
		h.clear()
		h.tick()
		helpers.assert_eq(either(h.lines, "; resuming boot.", "."), { "success|" .. TAG .. "|Accessibility granted after 15 s." })
		helpers.assert_eq(h.events, { "cancel:poll", "unwatch", "close_guide:1", "defer" })
		h.deferred()
		helpers.assert_eq(h.events[5], "trusted")
	end)
end)

helpers.it("warns once about a failing trust query and never about a refusal", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.wait.start(h.opts)
		h.clear()
		h.tick()
		helpers.assert_eq(h.lines, {})
		h.trusted, h.trust_detail = nil, "api gone"
		h.tick()
		h.tick()
		helpers.assert_eq(h.lines,
			{ "warn|" .. TAG .. "|Accessibility state query failed while waiting: api gone." })
		helpers.assert_eq(h.wait.is_waiting(), true)
		helpers.assert_eq(h.events, {})
	end)
end)

helpers.it("does nothing more once finished, on a late tick, reopen or menu row", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.wait.start(h.opts)
		h.trusted = true
		h.tick()
		local queries = h.queries
		h.clear()
		h.tick()
		h.reopen()
		helpers.assert_eq(h.wait.ask_again(), false)
		helpers.assert_eq(h.queries, queries)
		helpers.assert_eq(h.events, {})
		helpers.assert_eq(h.lines, {})
	end)
end)
end


--- A timer that would not cancel and a boot that was not deferred.
local function timer_and_boot()
helpers.it("warns about a timer that would not cancel", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.cancel_result = nil
		h.wait.start(h.opts)
		h.trusted = true
		h.clear()
		h.tick()
		helpers.assert_eq(Log.level(h.lines, "warn"),
			{ "warn|" .. TAG .. "|Accessibility poll timer did not settle on cancel." })
	end)
end)

helpers.it("runs the waiting work inside the callback only when it could not be deferred", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.defer_result = "later"
		h.wait.start(h.opts)
		h.trusted = true
		h.clear()
		h.tick()
		helpers.assert_eq(h.events, { "cancel:poll", "unwatch", "close_guide:1", "defer", "trusted" })
		helpers.assert_eq(either(Log.level(h.lines, "error"), "The boot continuation", "The work that waited for the grant"),
			{ "error|" .. TAG .. "|The work that waited for the grant could not be deferred; running it inside the poll callback." })
	end)
	with_wait(function(h)
		h.remembered = IDENTITY
		h.wait.start(h.opts)
		h.trusted = true
		h.clear()
		h.tick()
		helpers.assert_eq(h.events, { "cancel:poll", "unwatch", "close_guide:1", "defer" })
		helpers.assert_eq(Log.level(h.lines, "error"), {})
	end)
end)
end


--- Reopening and a refused second wait.
local function reopen_and_second_wait()
helpers.it("asks again on reopen, keeping only the latest steps to close", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.wait.start(h.opts)
		h.clear()
		h.reopen()
		helpers.assert_eq(h.lines, { "info|" .. TAG
			.. "|" .. APP .. " was opened again while waiting; asking macOS for its prompt again." })
		helpers.assert_eq(h.events, { "prompt", "settings", "guide:" })
		h.trusted = true
		h.clear()
		h.tick()
		helpers.assert_eq(h.events, { "cancel:poll", "unwatch", "close_guide:2", "defer" })
	end)
end)

helpers.it("asks macOS only, without steps, before the first prompt", function()
	with_wait(function(h)
		h.hold_copies = true
		h.wait.start(h.opts)
		h.clear()
		helpers.assert_eq(h.wait.ask_again(), true)
		helpers.assert_eq(h.events, { "prompt", "settings" })
	end)
end)

helpers.it("says that reopening cannot be watched, with the reason", function()
	with_wait(function(h)
		h.remembered = IDENTITY
		h.opts.watch_reopen = function() return nil, "no launcher" end
		h.wait.start(h.opts)
		helpers.assert_eq(Log.level(h.lines, "warn"),
			{ "warn|" .. TAG .. "|Reopening " .. APP .. " will not ask for the prompt again: no launcher." })
		h.trusted = true
		h.clear()
		h.tick()
		helpers.assert_eq(h.events, { "cancel:poll", "close_guide:1", "defer" })
	end)
end)

helpers.it("refuses a second wait and an unarmed timer with exact reasons", function()
	with_wait(function(h)
		h.opts.every = function() return "dead", 1 end
		helpers.assert_eq({ h.wait.start(h.opts) }, { false, "Accessibility poll timer did not arm" })
		helpers.assert_eq(h.wait.is_waiting(), false)
		helpers.assert_eq(h.lines, {})
		helpers.assert_eq(h.events, {})
	end)
	with_wait(function(h)
		h.wait.start(h.opts)
		h.clear()
		helpers.assert_eq({ h.wait.start(h.opts) }, { false, "an Accessibility wait is already running" })
		helpers.assert_eq(h.events, {})
	end)
end)
end


helpers.describe("accessibility wait: poll, finish and reopen", function()
	poll_and_end()
	timer_and_boot()
	reopen_and_second_wait()
end)
