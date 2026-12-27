--- tests/unit/updater/engine/test_auto_check_manual_answers.lua

--- ==============================================================================
--- MODULE: Manual Update Check Answers (macOS)
--- DESCRIPTION:
--- The check the user asked for: what it answers, records and logs for each
--- outcome of the list and the feed, and who keeps the About row.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.auto_check_world")

local with_world, wrote, texts = World.with_world, World.wrote, World.texts
local NEW = World.NEW

local DOWN = { status = 0, error = "down" }

--- A started owner with one manual request out.
local function asked(world, channel)
	world.new()
	local answers, dispatched = world.check(channel)
	return answers, dispatched
end

--- Fails the API, then the feed, of the manual check in flight.
local function fail_both(world, api, feed)
	world.requests[#world.requests].callback(api or DOWN)
	world.requests[#world.requests].callback(feed or DOWN)
end

helpers.describe("manual check: an answered list", function()
	helpers.it("asks its own transport and answers the offered release once", function()
		with_world(function(world, lines)
			local answers, dispatched = asked(world)
			helpers.assert_eq(dispatched, true)
			helpers.assert_eq(world.requests[1].transport, "manual")
			wrote(lines, "start", "Manual update check (channel dev)…")
			world.requests[1].callback(World.answer())
			world.requests[1].callback(World.answer())
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq({ answers[1].state, answers[1].latest, answers[1].current },
				{ "available", NEW, "1.0.1-dev.140" })
			helpers.assert_eq(world.owner.latest(), { tag = NEW, channel = "dev" })
			helpers.assert_eq(world.record().last_notified_tag, NEW)
			helpers.assert_eq(world.record().failures, 0)
			wrote(lines, "success", "Manual update check answered: available (channel dev, latest " .. NEW
				.. ", " .. #answers[1].others .. " other channel(s)).")
		end)
	end)

	helpers.it("clears the About row when nothing newer is left", function()
		with_world(function(world)
			asked(world)
			world.requests[1].callback(World.answer())
			local answers = world.check()
			world.requests[2].callback(World.answer({ "v1.0.1-dev.140" }))
			helpers.assert_eq(answers[1].state, "up_to_date")
			helpers.assert_nil(world.owner.latest())
		end)
	end)

	helpers.it("leaves the About row to a channel chosen meanwhile", function()
		with_world(function(world, lines)
			local answers = asked(world)
			world.channel = "main"
			world.requests[1].callback(World.answer())
			helpers.assert_eq(answers[1].state, "available")
			helpers.assert_nil(world.owner.latest())
			helpers.assert_nil(world.record().last_notified_tag)
			helpers.assert_eq(world.record().failures, 0)
			wrote(lines, "info", "The manual check of 'dev' leaves the About row to the new channel.")
		end)
	end)
end)

helpers.describe("manual check: what an answer leaves and logs", function()
	helpers.it("answers without recording when the record cannot be read", function()
		with_world(function(world)
			world.read = function() return false end
			local answers = asked(world)
			world.requests[1].callback(World.answer())
			helpers.assert_eq(answers[1].state, "available")
			helpers.assert_nil(world.record(), "an unreadable record is not overwritten")
		end)
	end)

	helpers.it("logs the releases it passed over and the one this Mac cannot run", function()
		with_world(function(world, lines)
			world.new(function(o)
				o.system_refusal = function(notes)
					if notes:find("99.0", 1, true) then return { name = "macOS", minimum = "99.0", current = "14.0" } end
				end
			end)
			world.check()
			local body = "[" .. World.entry("v1.0.1-dev.152", '"assets":[{"name":"ergopti.exe"}]') .. ","
				.. World.entry("v1.0.1-dev.151", nil, "Minimum system: macOS 99.0") .. "," .. World.entry(NEW) .. "]"
			world.requests[1].callback({ ok = true, status = 200, body = body })
			wrote(lines, "info", "Release v1.0.1-dev.151 needs macOS 99.0 and this computer has 14.0: "
				.. "it is not offered.")
			wrote(lines, "info", "Release v1.0.1-dev.152 of channel 'dev' carries no macOS archive; "
				.. "a newer release for another OS only is skipped.")
		end)
	end)

	helpers.it("logs a raising answer handler", function()
		with_world(function(world, lines)
			world.new()
			world.owner.check_now("dev", function() error("window gone", 0) end)
			world.requests[1].callback(World.answer())
			wrote(lines, "error", "The manual check's answer raised: window gone.")
		end)
	end)

	helpers.it("answers a feed's tags, which name no assets", function()
		with_world(function(world, lines)
			local answers = asked(world)
			world.requests[1].callback(DOWN)
			helpers.assert_eq(world.requests[2].transport, "manual")
			wrote(lines, "info", "Manual update check on channel 'dev': the GitHub API gave no list (down); "
				.. "reading the Atom feed.")
			world.requests[2].callback(World.feed({ NEW }))
			helpers.assert_eq({ answers[1].state, answers[1].latest }, { "available", NEW })
		end)
	end)
end)

helpers.describe("manual check: a failed answer", function()
	helpers.it("records one failure, names both causes and says when a check last succeeded", function()
		with_world(function(world, lines)
			world.values["updater.check_state"] = { seed = "s", last_success_at = World.T0 - 10, failures = 0 }
			local answers = asked(world)
			fail_both(world)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq({ answers[1].state, answers[1].channel, answers[1].current },
				{ "error", "dev", "1.0.1-dev.140" })
			helpers.assert_eq(answers[1].last_success_at, World.T0 - 10)
			helpers.assert_eq(answers[1].stale, false)
			helpers.assert_eq(world.record().failures, 1)
			local _, reason = require("updater.engine.release_sources").classify_feed(0, nil, "down")
			wrote(lines, "warn", "Manual update check failed on channel 'dev' (error): down; Atom feed: "
				.. reason .. ".")
		end)
	end)

	helpers.it("calls a week of failures stale", function()
		with_world(function(world)
			world.values["updater.check_state"] = { seed = "s", last_success_at = World.T0 - 10 * 86400 }
			local answers = asked(world)
			fail_both(world)
			helpers.assert_eq(answers[1].stale, true)
		end)
	end)

	helpers.it("answers without health when the record cannot be read", function()
		with_world(function(world)
			world.read = function() return false end
			local answers = asked(world)
			fail_both(world)
			helpers.assert_eq(answers[1].state, "error")
			helpers.assert_nil(answers[1].stale)
		end)
	end)

	helpers.it("keeps the API's rate limit when the feed fails too", function()
		with_world(function(world)
			local answers = asked(world)
			fail_both(world, { status = 429, headers = { ["x-ratelimit-remaining"] = "0" } })
			helpers.assert_eq(answers[1].reason_key, "update_check.error_rate_limited")
		end)
	end)

	helpers.it("says a proven offline Mac at info level", function()
		with_world(function(world, lines)
			world.contract = { classify = function()
				return { cause = "offline", kind = "offline", message_key = "network.failure.offline" }
			end }
			local answers = asked(world)
			fail_both(world, { status = 0, error = "down", failure_receipt = { stage = "connect" } })
			helpers.assert_eq(answers[1].state, "offline")
			helpers.assert_eq(texts(lines, "warn"), {})
			helpers.assert_true(table.concat(texts(lines, "info"), "|"):find(
				"Manual update check on channel 'dev': offline, GitHub unreachable (down; Atom feed: ", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("manual check: a request that gives no list", function()
	helpers.it("fails a malformed list without reading the feed", function()
		with_world(function(world)
			local answers = asked(world)
			world.requests[1].callback({ ok = true, status = 200, body = "[{}]" })
			helpers.assert_eq(#world.requests, 1)
			helpers.assert_eq({ answers[1].state, answers[1].reason_key }, { "error", "updater.parse_failed" })
		end)
	end)

	for label, case in pairs({
		refused = { dispatch = function() return false end, detail = "the request was refused" },
		truthy = { dispatch = function() return 1 end, detail = "the request was refused" },
		raised = { dispatch = function() error("no worker", 0) end, detail = "no worker" },
	}) do
		helpers.it("fails at once when the request is not sent (" .. label .. ")", function()
			with_world(function(world)
				world.dispatch = case.dispatch
				local answers, dispatched = asked(world)
				helpers.assert_eq(dispatched, false)
				helpers.assert_eq({ #answers, answers[1].detail }, { 1, case.detail })
			end)
		end)
	end

	helpers.it("answers once when a refused request had already answered", function()
		with_world(function(world)
			world.dispatch = function(request)
				request.callback(World.answer())
				return false
			end
			local answers, dispatched = asked(world)
			helpers.assert_eq(dispatched, true)
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].state, "available")
		end)
	end)

	for _, channel in ipairs({ "nightly", 7 }) do
		helpers.it("refuses a channel outside the registry (" .. tostring(channel) .. ")", function()
			with_world(function(world, lines)
				world.new()
				local answers, dispatched = world.check(channel)
				helpers.assert_eq(dispatched, false)
				helpers.assert_eq(#world.requests, 0)
				helpers.assert_eq({ answers[1].reason_key, answers[1].detail },
					{ "update_check.error_unexpected", "not a registry channel" })
				wrote(lines, "error", "Manual update check refused: '" .. channel .. "' is not a registry channel.")
			end)
		end)
	end
end)

helpers.describe("manual check: order and retirement", function()
	helpers.it("lets no older check replace a newer result", function()
		for _, older in ipairs({ "answer", "failure" }) do
			with_world(function(world)
				world.new()
				local first = world.check()
				local second = world.check()
				world.requests[2].callback(World.answer())
				if older == "answer" then
					world.requests[1].callback(World.answer({ "v1.0.1-dev.140" }))
				else
					world.requests[1].callback({ ok = true, status = 200, body = "[{}]" })
				end
				helpers.assert_eq(#second, 1)
				helpers.assert_eq(#first, 1, "the older window still gets its answer")
				helpers.assert_eq(world.owner.latest().tag, NEW, older)
				helpers.assert_eq(world.record().failures, 0, older)
			end)
		end
	end)

	helpers.it("answers nothing after a stop or a restart", function()
		for _, stage in ipairs({ "api", "feed" }) do
			for _, action in ipairs({ "stop", "start" }) do
				with_world(function(world)
					local answers = asked(world)
					if stage == "feed" then world.requests[1].callback(DOWN) end
					local sent = #world.requests
					world.owner[action]()
					world.requests[sent].callback(stage == "api" and DOWN or World.feed({ NEW }))
					helpers.assert_eq(#answers, 0, stage .. " " .. action)
					helpers.assert_eq(#world.requests, sent, "no feed for a retired check")
					helpers.assert_nil(world.record() and world.record().last_check_at)
				end)
			end
		end
	end)

	helpers.it("answers a check refused after its owner stopped with nothing", function()
		with_world(function(world)
			world.dispatch = function()
				world.owner.stop()
				return false
			end
			local answers, dispatched = asked(world)
			helpers.assert_eq(dispatched, false)
			helpers.assert_eq(#answers, 0)
		end)
	end)

	helpers.it("still answers after a channel change", function()
		with_world(function(world)
			local answers = asked(world)
			world.owner.on_channel_changed()
			world.requests[1].callback(World.answer())
			helpers.assert_eq(#answers, 1)
		end)
	end)
end)
