--- tests/unit/metrics/ui/test_typing_dashboard_requests.lua

--- ==============================================================================
--- MODULE: Typing Dashboard Requests
--- DESCRIPTION:
--- What the dashboard answers to each request its page posts: ranges, hotstring
--- usage, export and purge, and the cache reset.
--- ==============================================================================

local helpers = require("tests.helpers")
local Page = require("tests.support.metrics.ui.typing_page")

local BIG = 2 ^ 53

helpers.describe("typing dashboard requests: a purge during a read", function()
	helpers.it("answers a usage request with a read made after the purge", function()
		Page.run(function(desk)
			local reads = 0
			desk.reader.read_hotstring_usage = function()
				reads = reads + 1
				if reads == 1 then
					require("metrics.engine.save_admission").note_purge()
					return { rows = { "deleted" } }
				end
				return { rows = {} }
			end
			desk.post({ action = "hotstring_usage", request_id = 1, start_date = "2026-01-01" })
			desk.settle()
			local answers = Page.scripts(desk, "receive_hotstring_usage")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(reads, 2)
			helpers.assert_true(answers[1]:find("deleted", 1, true) == nil, answers[1])
		end)
	end)
end)

helpers.describe("typing dashboard requests: ranges and usage", function()
	for label, request_id in pairs({ ["the first request"] = 1, ["a later request"] = 12 }) do
		helpers.it("answers " .. label .. " under its own number", function()
			Page.run(function(desk)
				desk.post({ request_id = request_id, start_date = "2026-01-01" })
				desk.settle()
				local answer = Page.scripts(desk, "window.receive_range_data(")[1]
				helpers.assert_eq(answer:match(",(%d+)%)$"), tostring(request_id))
			end)
		end)
	end

	for label, request_id in pairs({ ["no number"] = false, ["a zero"] = 0, ["a fraction"] = 1.5,
		["a negative number"] = -3 }) do
		helpers.it("answers a range request carrying " .. label .. " without a number", function()
			Page.run(function(desk)
				desk.post({ request_id = request_id or nil })
				desk.settle()
				local answer = Page.scripts(desk, "window.receive_range_data(")[1]
				helpers.assert_true(answer:sub(-2) == "})", answer)
			end)
		end)

		helpers.it("refuses a hotstring usage request carrying " .. label, function()
			Page.run(function(desk)
				desk.post({ action = "hotstring_usage", request_id = request_id or nil })
				desk.settle()
				helpers.assert_eq(#Page.scripts(desk, "receive_hotstring_usage"), 0)
				helpers.assert_eq(#desk.errors, 1)
				helpers.assert_true(desk.errors[1]:find("(hotstring usage; invalid owner;", 1, true) ~= nil,
					desk.errors[1])
			end)
		end)
	end
end)

helpers.describe("typing dashboard requests: export and purge", function()
	--- Records the maintenance the dashboard asks the single writer for.
	local function record(desk, accepted)
		local asked = {}
		desk.log_manager.request_metrics_maintenance = function(action, done)
			asked[#asked + 1] = { action = action, done = done }
			return accepted
		end
		return asked
	end

	for action, operation in pairs({ metrics_export = "export", metrics_purge = "purge" }) do
		helpers.it("asks the writer to " .. operation .. " and tells the page the outcome", function()
			Page.run(function(desk)
				local asked = record(desk, true)
				desk.post({ action = action, maintenance_id = 1 })
				helpers.assert_eq(#asked, 1)
				helpers.assert_eq(asked[1].action, operation)
				helpers.assert_eq(#Page.scripts(desk, "complete_metrics_maintenance"), 0)
				asked[1].done(true, "/out/file.csv")
				local script = Page.scripts(desk, "complete_metrics_maintenance")[1]
				helpers.assert_true(script:find('(1,true,"\\/out\\/file.csv")', 1, true) ~= nil
					or script:find('(1,true,"/out/file.csv")', 1, true) ~= nil, script)
			end)
		end)
	end

	helpers.it("makes the page drop its figures when a purge is recorded, and only then", function()
		-- After a success the page asks for it by itself; a refusal changed nothing
		for _, case in ipairs({ { false, "recorded", 1 }, { false, nil, 0 }, { true, "held", 0 }, { true, nil, 0 } }) do
			Page.run(function(desk)
				local asked = record(desk, true)
				desk.post({ action = "metrics_purge", maintenance_id = 1 })
				asked[1].done(case[1], nil, case[2])
				helpers.assert_eq(#Page.scripts(desk, "complete_metrics_maintenance"), 1)
				helpers.assert_eq(#Page.scripts(desk, "request_cache_reset"), case[3], tostring(case[2]))
			end)
		end
	end)

	helpers.it("tells the page at once when the writer refuses", function()
		Page.run(function(desk)
			record(desk, false)
			desk.post({ action = "metrics_purge", maintenance_id = BIG - 1 })
			local scripts = Page.scripts(desk, "complete_metrics_maintenance")
			helpers.assert_eq(#scripts, 1)
			helpers.assert_true(scripts[1]:find("(9007199254740991,false,null)", 1, true) ~= nil, scripts[1])
		end)
	end)

	for label, id in pairs({ ["no owner"] = false, ["a textual owner"] = "1", ["owner zero"] = 0,
		["a fractional owner"] = 2.5, ["an owner past the safe integers"] = BIG }) do
		helpers.it("ignores a maintenance request with " .. label, function()
			Page.run(function(desk)
				local asked = record(desk, true)
				desk.post({ action = "metrics_purge", maintenance_id = id or nil })
				helpers.assert_eq(#asked, 0)
				helpers.assert_eq(#Page.scripts(desk, "complete_metrics_maintenance"), 0)
				helpers.assert_true(desk.errors[1]:find("(metrics maintenance; invalid owner;", 1, true) ~= nil)
			end)
		end)
	end
end)

--- Counts snapshot unlinks while the scenario runs.
local function with_removals(during, scenario)
	Page.run(function(desk)
		local original, removals = os.remove, {}
		os.remove = function(path)
			removals[#removals + 1] = path
			if during then during(desk, #removals) end
			return true
		end
		local ok, err = xpcall(function() scenario(desk, removals) end, debug.traceback)
		os.remove = original
		if not ok then error(err, 0) end
	end)
end

local function reset(desk, id) desk.post({ action = "clear_cache", reset_id = id }) end

local function cleared(desk)
	local total = 0
	for _, line in ipairs(desk.info) do
		if line == "Caches cleared by user reset." then total = total + 1 end
	end
	return total
end

helpers.describe("typing dashboard requests: cache reset", function()
	helpers.it("answers a repeated request without deleting again, and ignores an older one", function()
		with_removals(nil, function(desk, removals)
			reset(desk, 2)
			reset(desk, 2)
			reset(desk, 1)
			helpers.assert_eq(#removals, 2)
			helpers.assert_eq(Page.scripts(desk, "complete_cache_reset"), {
				"window.complete_cache_reset(2,true);", "window.complete_cache_reset(2,true);",
			})
			helpers.assert_eq(cleared(desk), 1)
			reset(desk, 3)
			helpers.assert_eq(#removals, 4)
		end)
	end)

	for label, id in pairs({ ["no owner"] = false, ["owner zero"] = 0, ["a fractional owner"] = 1.5,
		["a textual owner"] = "4", ["an owner past the safe integers"] = BIG }) do
		helpers.it("refuses a reset with " .. label, function()
			with_removals(nil, function(desk, removals)
				reset(desk, id or nil)
				helpers.assert_eq(#removals, 0)
				helpers.assert_eq(#Page.scripts(desk, "complete_cache_reset"), 0)
				helpers.assert_true(desk.errors[1]:find("(cache reset; invalid reset owner;", 1, true) ~= nil)
			end)
		end)
	end
end)

helpers.describe("typing dashboard requests: a reset superseded or unheard", function()
	helpers.it("lets a newer reset made during the deletion alone answer the page", function()
		with_removals(function(desk, removal)
			if removal == 1 then reset(desk, 2) end
		end, function(desk)
			reset(desk, 1)
			helpers.assert_eq(Page.scripts(desk, "complete_cache_reset"), { "window.complete_cache_reset(2,true);" })
			helpers.assert_eq(cleared(desk), 1)
		end)
	end)

	for label, answer in pairs({ ["refuses the completion"] = { error = { code = 1 }, category = "execution" },
		["acknowledges nonsense"] = { result = "yes", category = "invalid acknowledgement" } }) do
		helpers.it("says so when the page " .. label, function()
			with_removals(nil, function(desk)
				reset(desk, 1)
				desk.evaluations[#desk.evaluations].done(answer.result, answer.error)
				helpers.assert_eq(#desk.errors, 1)
				helpers.assert_true(desk.errors[1]:find("(cache reset completion; " .. answer.category .. ";", 1, true)
					~= nil, desk.errors[1])
			end)
		end)
	end

	helpers.it("accepts a page saying the reset no longer applies", function()
		with_removals(nil, function(desk)
			reset(desk, 1)
			desk.evaluations[#desk.evaluations].done(false)
			helpers.assert_eq(#desk.errors, 0)
		end)
	end)
end)
