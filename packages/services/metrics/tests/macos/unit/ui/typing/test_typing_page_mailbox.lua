--- tests/unit/metrics/ui/typing/test_typing_page_mailbox.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Requests Its Page Leaves
--- DESCRIPTION:
--- The page leaves each request in a mailbox that the dashboard looks into
--- several times a second. An empty box is the usual case and must cost nothing
--- and log nothing; a request nobody can read must not be acted upon, since a
--- purge travels through the same box.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- Looks into the mailbox once and has the page answer `content`.
local function look(desk, content)
	desk.context.poll()
	desk.evaluations[#desk.evaluations].done(content)
end

local function report(site, category)
	return { "Typing metrics JavaScript delivery failed (" .. site .. "; " .. category
		.. "; content withheld; repeats suppressed)." }
end

helpers.describe("typing dashboard: an empty mailbox", function()
	for label, content in pairs({ ["nothing"] = { nil }, ["false"] = { false }, ["true"] = { true }, ["a number"] = { 12 },
		["an empty text"] = { "" }, ["a written null"] = { "null" }, ["a table"] = { {} } }) do
		helpers.it("asks and logs nothing when it holds " .. label, function()
			Page.run(function(desk)
				look(desk, content[1])
				helpers.assert_eq(#desk.evaluations, 1, "only the look into the box")
				helpers.assert_eq(desk.errors, {})
			end)
		end)
	end
end)

helpers.describe("typing dashboard: a request that is not acted upon", function()
	--- Posts a purge whose taking the page answers with `applied`.
	local function purge_taken_with(desk, applied)
		local asked = 0
		desk.log_manager.request_metrics_maintenance = function()
			asked = asked + 1
			return true
		end
		package.loaded["hs.json"].decode = function() return { action = "metrics_purge", maintenance_id = 1 } end
		look(desk, "request")
		desk.evaluations[#desk.evaluations].done(applied)
		return asked
	end

	helpers.it("because the page replaced it before it was taken", function()
		Page.run(function(desk)
			helpers.assert_eq(purge_taken_with(desk, false), 0)
			helpers.assert_eq(desk.errors, {}, "the newer request is taken at the next look")
		end)
	end)

	helpers.it("because nobody knows whether it was taken", function()
		Page.run(function(desk)
			helpers.assert_eq(purge_taken_with(desk, nil), 0)
			helpers.assert_eq(desk.errors, report("request reset", "invalid acknowledgement"))
		end)
	end)

	for label, decode in pairs({
		["it is no JSON"] = function() error("invalid JSON") end,
		["it holds nothing"] = function() return nil end,
	}) do
		helpers.it("because " .. label, function()
			Page.run(function(desk)
				package.loaded["hs.json"].decode = decode
				look(desk, "request")
				desk.evaluations[#desk.evaluations].done(true)
				local sent = #desk.evaluations
				desk.settle()
				helpers.assert_eq(#desk.evaluations, sent)
				helpers.assert_eq(desk.errors, {})
			end)
		end)
	end

	helpers.it("because the page failed, which the log names", function()
		Page.run(function(desk)
			desk.context.poll()
			desk.evaluations[1].done(nil, { code = 4 })
			helpers.assert_eq(desk.errors, report("request poll", "execution"))
		end)
	end)
end)

helpers.describe("typing dashboard: a mailbox watch that is still held", function()
	helpers.it("is the reason given for a refused opening", function()
		Page.run(function(desk)
			local cancel, watch = desk.scheduler.cancel, desk.dashboard._timer
			desk.scheduler.cancel = function(handle) return handle ~= watch and cancel(handle) end
			helpers.assert_eq(desk.dashboard.close(), false)
			helpers.assert_eq(desk.dashboard.show(), false)
			helpers.assert_contains(desk.errors[#desk.errors],
				"dashboard startup failed: prior poller cleanup remains pending.")
		end)
	end)
end)

helpers.describe("typing dashboard: a mailbox macOS cannot have watched", function()
	for label, case in pairs({
		["is not running"] = { every = function() return { timer = {} }, false end, said = "unavailable: table" },
		["was never given"] = { every = function() return nil, true end, said = "unavailable: true." },
		["raises"] = { every = function() error("the run loop is gone") end, said = "the run loop is gone" },
	}) do
		helpers.it("refuses the opening when the watch " .. label, function()
			Page.run(function(desk)
				desk.context.on_close()
				desk.scheduler.every = case.every
				helpers.assert_eq(desk.dashboard.show(), false)
				helpers.assert_nil(desk.dashboard.window())
				local said = desk.errors[#desk.errors]
				helpers.assert_contains(said, "dashboard startup failed: request poller unavailable: ")
				helpers.assert_contains(said, case.said)
			end)
		end)
	end
end)
