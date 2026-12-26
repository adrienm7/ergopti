--- tests/support/metrics/ui/typing_page.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Page Desk
--- DESCRIPTION:
--- Plays the typing dashboard's page over the delivery fixture: it answers each
--- script as a ready page would, posts requests through the mailbox, and reads
--- back the publications and log lines.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_delivery = require("tests.support.typing_delivery_fixture")
local Publication = require("tests.support.metrics.ui.publication")

local M = {}

--- Records the levels the delivery fixture leaves silent.
local function record_logs(desk)
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "warn", "info", "debug" }) do
		desk[level] = {}
		logger[level] = function(_, template, ...)
			local lines = desk[level]
			lines[#lines + 1] = string.format(template, ...)
		end
	end
end

local function attach_page(desk)
	desk.answered = 0
	--- Answers pending scripts; `desk.reply(code)` may override the ready page.
	desk.answer = function()
		local count = 0
		while desk.answered < #desk.evaluations do
			desk.answered = desk.answered + 1
			local evaluation = desk.evaluations[desk.answered]
			local result = true
			if evaluation.code:sub(1, 7) == "typeof " then result = "function" end
			if desk.reply then result = desk.reply(evaluation.code, result) end
			evaluation.done(result)
			count = count + 1
		end
		return count
	end
	--- Runs the paced jobs and answers the page until both are idle.
	desk.settle = function()
		repeat desk.context.settle_jobs() until desk.answer() == 0
	end
	--- Posts one request as the page does, leaving the projection to settle.
	desk.post = function(query)
		desk.answer()
		package.loaded["hs.json"].decode = function() return query end
		desk.context.poll()
		desk.answered = #desk.evaluations
		desk.evaluations[desk.answered].done("request")
		desk.answered = #desk.evaluations
		desk.evaluations[desk.answered].done(true)
	end
end

--- The scripts holding the given text, oldest first.
function M.scripts(desk, text)
	local out = {}
	for _, evaluation in ipairs(desk.evaluations) do
		if evaluation.code:find(text, 1, true) then out[#out + 1] = evaluation.code end
	end
	return out
end

--- Every data publication, decoded.
function M.publications(desk)
	local out = {}
	for _, evaluation in ipairs(desk.evaluations) do
		local payload, metadata = Publication.decode(evaluation.code)
		if payload then out[#out + 1] = { data = payload, meta = metadata } end
	end
	return out
end

--- Runs a scenario against an open dashboard and its ready page.
--- @param scenario function Receives the desk.
function M.run(scenario)
	with_delivery(function(dashboard, context, timers, errors, successes, evaluations, filesystem)
		local desk = {
			dashboard = dashboard, context = context, timers = timers, errors = errors,
			successes = successes, evaluations = evaluations, filesystem = filesystem,
			reader = package.loaded["metrics.engine.reader.sqlite_reader"],
			log_manager = package.loaded["metrics.engine.journal.log_manager"],
			scheduler = package.loaded["core.events.timer_scheduler"],
		}
		record_logs(desk)
		attach_page(desk)
		--- Runs the bootstrap and lets the first figures reach the page.
		desk.open = function()
			desk.timers[1]()
			desk.settle()
		end
		--- Signals one ingest and lets the refresh reach the page.
		desk.ingest = function()
			helpers.assert_eq(dashboard.push_live_update(), true)
			desk.timers[#desk.timers]()
			desk.settle()
		end
		scenario(desk)
	end)
end

return M
