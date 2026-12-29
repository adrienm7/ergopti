--- tests/unit/metrics/ui/typing/test_typing_live_publications.lua

--- ==============================================================================
--- MODULE: Typing Dashboard, Figures That Keep Moving
--- DESCRIPTION:
--- While a user types, each save refreshes the open page. A page that is slow to
--- load gets the newest figures once, and a refresh that had to be given up
--- must not stop the following ones: the page would stay on old figures until
--- it is closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

--- A page whose functions exist only once `desk.ready` is true, and the delays asked to wait for it.
local function slow_page(desk)
	desk.reply = function(code, result)
		if code:sub(1, 7) == "typeof " and not desk.ready then return "undefined" end
		return result
	end
	local after, waits = desk.scheduler.after, {}
	desk.scheduler.after = function(delay, run)
		local handle, committed = after(delay, run)
		if delay >= 0.1 then waits[#waits + 1] = { delay = delay, run = desk.timers[#desk.timers] } end
		return handle, committed
	end
	return waits
end

local function live_since(desk, first)
	local out = {}
	for index, publication in ipairs(Page.publications(desk)) do
		if index > first then out[#out + 1] = publication end
	end
	return out
end

local function has(lines, text)
	for _, line in ipairs(lines) do if line:find(text, 1, true) then return true end end
	return false
end

helpers.describe("typing dashboard: a page slow to load", function()
	helpers.it("gets the newest figures, once", function()
		Page.run(function(desk)
			desk.open()
			local before = #Page.publications(desk)
			local waits = slow_page(desk)
			for chars = 1, 3 do
				desk.reader.read_manifest = function() return { ["2026-09-01"] = { Code = { chars = chars } } }, true end
				desk.ingest()
			end
			helpers.assert_eq(#waits, 1, "one wait serves the three refreshes")
			desk.ready = true
			waits[1].run()
			desk.settle()
			local sent = live_since(desk, before)
			helpers.assert_eq(#sent, 1)
			helpers.assert_eq(sent[1].data.manifest["2026-09-01"].Code.chars, 3)
			helpers.assert_eq(desk.errors, {})
		end)
	end)

	helpers.it("is asked again every 0.15 s for nine seconds, then given up until the next refresh", function()
		Page.run(function(desk)
			desk.open()
			local before = #Page.publications(desk)
			local waits = slow_page(desk)
			desk.ingest()
			local asked = 0
			while waits[asked + 1] do
				asked = asked + 1
				helpers.assert_eq(waits[asked].delay, 0.15)
				waits[asked].run()
				desk.answer()
				helpers.assert_true(asked < 80, "the waiting ends")
			end
			helpers.assert_eq(asked, 60)
			helpers.assert_true(has(desk.errors, "(live manifest; publication capability unavailable;"))
			desk.ready = true
			desk.ingest()
			helpers.assert_eq(#live_since(desk, before), 1)
		end)
	end)

	helpers.it("still gets the next refresh when macOS refused the timer of the wait", function()
		Page.run(function(desk)
			desk.open()
			local before = #Page.publications(desk)
			slow_page(desk)
			local after = desk.scheduler.after
			desk.scheduler.after = function(delay, run)
				if delay == 0.15 then return nil, false end
				return after(delay, run)
			end
			desk.ingest()
			desk.scheduler.after, desk.ready = after, true
			desk.ingest()
			helpers.assert_eq(#live_since(desk, before), 1)
		end)
	end)
end)

helpers.describe("typing dashboard: what the log says of a refresh", function()
	helpers.it("tells which saves asked for one", function()
		Page.run(function(desk)
			for _ = 1, 3 do desk.dashboard.push_live_update() end
			local asked = 0
			for _, line in ipairs(desk.debug) do
				if line == "push_live_update: scheduled full manifest refresh." then asked = asked + 1 end
			end
			helpers.assert_eq(asked, 1, "the two others joined the first")
		end)
	end)

	for _, case in ipairs({
		{ answer = true, level = "debug", line = "Typing metrics live publication applied." },
		{ answer = false, level = "debug", line = "Typing metrics stale publication discarded (live manifest)." },
		{ answer = "yes", level = "errors", line = "(live manifest; invalid publication acknowledgement;" },
	}) do
		helpers.it("tells a page that answered " .. tostring(case.answer), function()
			Page.run(function(desk)
				desk.open()
				local opened = #desk.successes
				desk.reply = function(code, result)
					if code:find("window.publishTypingMetricsData(", 1, true) == 1 then return case.answer end
					return result
				end
				desk.ingest()
				helpers.assert_true(has(desk[case.level], case.line), table.concat(desk[case.level], " | "))
				helpers.assert_eq(#desk.successes, opened, "a refresh is no milestone: it comes with every save")
			end)
		end)
	end

	helpers.it("names the wait for the page when the page fails to answer it", function()
		Page.run(function(desk)
			desk.timers[1]()
			desk.context.settle_jobs()
			for _, evaluation in ipairs({ table.unpack(desk.evaluations) }) do evaluation.done(nil, { code = 4 }) end
			helpers.assert_true(has(desk.errors, "(manifest readiness; execution;"), table.concat(desk.errors, " | "))
		end)
	end)
end)

helpers.describe("typing dashboard: complete and incomplete reads", function()
	helpers.it("says nothing of a range that was read whole", function()
		Page.run(function(desk)
			desk.post({ request_id = 1 })
			desk.settle()
			helpers.assert_eq(desk.warn, {})
			helpers.assert_true(not has(desk.info, "read complete again"), "nothing had been incomplete")
		end)
	end)

	helpers.it("warns of a range read in part", function()
		Page.run(function(desk)
			desk.reader.read_today_split = function() return {}, false end
			desk.post({ request_id = 1 })
			desk.settle()
			helpers.assert_true(has(desk.warn, "range read incomplete"), table.concat(desk.warn, " | "))
		end)
	end)
end)
