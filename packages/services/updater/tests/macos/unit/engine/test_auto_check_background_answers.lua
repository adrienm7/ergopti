--- tests/unit/updater/engine/test_auto_check_background_answers.lua

--- ==============================================================================
--- MODULE: Automatic Check Background Answers (macOS)
--- DESCRIPTION:
--- What one background request asks, how each kind of answer is read, recorded,
--- announced once and logged, and what the Atom feed answers for the API.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The application's file name comes from the products manifest.
local APP_NAME = require("core.text._generated.repo_paths").products["app.file_stem"]
local World = require("tests.unit.updater.engine.auto_check_world")

local with_world, wrote, texts = World.with_world, World.wrote, World.texts
local NEW = World.NEW

-- The agent still spells a former product name: only its shape is stated here.
local AGENT = "^%a+%-Updater%-macOS/1%.0$"

--- One due request over a world already patched, answered with `result`.
local function answered(world, result)
	local owner = world.due()
	world.requests[#world.requests].callback(result)
	return owner
end

helpers.describe("automatic check: the request", function()
	helpers.it("asks the list and the feed with their media types and the driver's agent", function()
		with_world(function(world)
			world.due()
			local api = world.requests[1]
			helpers.assert_eq(api.url, World.URL)
			helpers.assert_eq(api.headers.Accept, "application/vnd.github+json")
			helpers.assert_true(api.headers["User-Agent"]:match(AGENT) ~= nil, api.headers["User-Agent"])
			api.callback({ ok = false, status = 0, error = "down" })
			local feed = world.requests[2]
			helpers.assert_eq(feed.url, World.FEED_URL)
			helpers.assert_eq(feed.transport, "background")
			helpers.assert_eq(feed.headers,
				{ Accept = "application/atom+xml", ["User-Agent"] = api.headers["User-Agent"] })
		end)
	end)

	for label, dispatch in pairs({ refused = function() return false end, truthy = function() return 1 end,
		raised = function() error("no worker", 0) end }) do
		helpers.it("records a request that was not dispatched (" .. label .. ")", function()
			with_world(function(world, lines)
				world.dispatch = dispatch
				world.due()
				helpers.assert_eq(world.record().failures, 1)
				local detail = label == "raised" and "no worker" or (label == "truthy" and "1" or "false")
				wrote(lines, "error", "The update-check request was not dispatched: " .. detail .. ".")
			end)
		end)
	end

	helpers.it("does not count a refusal after the request already answered", function()
		with_world(function(world)
			world.dispatch = function(request)
				request.callback(World.answer())
				return false
			end
			world.due()
			helpers.assert_eq(world.record().failures, 0)
		end)
	end)

	helpers.it("records nothing for a request refused by a session stopped meanwhile", function()
		with_world(function(world)
			local owner
			world.dispatch = function()
				owner.stop()
				return false
			end
			owner = world.new()
			owner.start()
			world.now = world.now + world.timing.boot_check_delay_sec
			world.fire()
			helpers.assert_nil(world.record().failures)
		end)
	end)
end)

helpers.describe("automatic check: an answered list", function()
	helpers.it("records the success, announces the release once and remembers it", function()
		with_world(function(world, lines)
			local shown = 0
			local owner = world.due(function(o) o.on_checked = function() shown = shown + 1 end end)
			world.requests[1].callback(World.answer())
			helpers.assert_eq(shown, 1)
			helpers.assert_eq(owner.latest(), { tag = NEW, channel = "dev" })
			helpers.assert_eq(world.announced, { { tag = NEW, channel = "dev" } })
			helpers.assert_eq(world.record().last_notified_tag, NEW)
			helpers.assert_eq(world.record().last_success_at, world.now)
			wrote(lines, "info", "Background check recorded: success (consecutive failures: 0).")
			wrote(lines, "info", "New release available: " .. NEW .. " (channel dev).")
			helpers.assert_eq(texts(lines, "error"), {})
		end)
	end)

	helpers.it("does not announce a release it already announced", function()
		with_world(function(world, lines)
			world.values["updater.check_state"] = { seed = "s", last_notified_tag = NEW }
			local owner = answered(world, World.answer())
			helpers.assert_eq(world.announced, {})
			helpers.assert_eq(owner.latest().tag, NEW)
			wrote(lines, "info", "Background check result: " .. NEW .. " available, already notified.")
		end)
	end)

	for label, refusal in pairs({ refused = function() return false end, truthy = function() return 1 end,
		raised = function() error("center gone", 0) end }) do
		helpers.it("keeps a release it could not announce for the next check (" .. label .. ")", function()
			with_world(function(world, lines)
				world.on_available = refusal
				answered(world, World.answer())
				helpers.assert_nil(world.record().last_notified_tag)
				local detail = label == "raised" and "center gone" or (label == "truthy" and "1" or "false")
				wrote(lines, "error", "Update notification was not accepted: " .. detail .. ".")
			end)
		end)
	end

	helpers.it("logs a raising end-of-check observer and still announces", function()
		with_world(function(world, lines)
			world.due(function(o) o.on_checked = function() error("menu gone", 0) end end)
			world.requests[1].callback(World.answer())
			wrote(lines, "error", "The end of a background check could not be shown: menu gone.")
			helpers.assert_eq(#world.announced, 1)
		end)
	end)
end)

helpers.describe("automatic check: a list with nothing to announce", function()
	helpers.it("says up to date, or no release at all", function()
		with_world(function(world, lines)
			local owner = answered(world, World.answer({ "v1.0.1-dev.140" }))
			helpers.assert_nil(owner.latest())
			helpers.assert_eq(world.announced, {})
			wrote(lines, "info", "Background check result: up to date (current 1.0.1-dev.140, "
				.. "latest v1.0.1-dev.140, channel dev).")
		end)
		with_world(function(world, lines)
			local owner = answered(world, { ok = true, status = 200, body = "[]" })
			helpers.assert_nil(owner.latest())
			helpers.assert_eq(world.record().failures, 0)
			wrote(lines, "info", "Background check result: no release on channel 'dev' yet.")
		end)
	end)

	helpers.it("says which releases it passed over and which one the Mac cannot run", function()
		with_world(function(world, lines)
			local other = '"assets":[{"name":"ergopti.exe"}]'
			local body = "[" .. World.entry("v1.0.1-dev.152", other) .. ","
				.. World.entry("v1.0.1-dev.151", nil, "Minimum system: macOS 99.0") .. ","
				.. World.entry(NEW) .. "]"
			world.due(function(o)
				o.system_refusal = function(notes)
					if notes:find("99.0", 1, true) then return { name = "macOS", minimum = "99.0", current = "14.0" } end
				end
			end)
			world.requests[1].callback({ ok = true, status = 200, body = body })
			helpers.assert_eq(world.announced[1].tag, NEW)
			wrote(lines, "info", "Release v1.0.1-dev.151 needs macOS 99.0 and this computer has 14.0: "
				.. "it is not offered.")
			wrote(lines, "info", "Release v1.0.1-dev.152 of channel 'dev' carries no macOS archive; "
				.. "a newer release for another OS only is skipped.")
		end)
	end)

	helpers.it("accepts a list behind a byte order mark", function()
		with_world(function(world)
			local answer = World.answer()
			answer.body = "\239\187\191" .. answer.body
			world.due()
			world.requests[1].callback(answer)
			helpers.assert_eq(#world.requests, 1, "no feed request")
		end)
	end)

	for label, case in pairs({
		broken = { body = "[{", line = "Background check returned a malformed release list: " },
		tagless = { body = "[{}]", line = "Background check returned a release without a tag." },
		scalar = { body = "[1]", line = "Background check returned a release without a tag." },
		number_tag = { body = '[{"tag_name":7}]', line = "Background check returned a release without a tag." },
		empty_tag = { body = '[{"tag_name":""}]', line = "Background check returned a release without a tag." },
	}) do
		helpers.it("records a failure for a list it cannot read (" .. label .. ")", function()
			with_world(function(world, lines)
				answered(world, { ok = true, status = 200, body = case.body })
				helpers.assert_eq(#world.requests, 1, "a parse failure reads no feed")
				helpers.assert_eq(world.record().failures, 1)
				local warning = texts(lines, "warn")[1]
				helpers.assert_eq(warning:sub(1, #case.line), case.line)
				wrote(lines, "info", "Background check recorded: failure (consecutive failures: 1).")
			end)
		end)
	end
end)

helpers.describe("automatic check: the API gives no list", function()
	--- The "gave no list" cause the log names for one API answer.
	local function cause(result, expected)
		with_world(function(world, lines)
			answered(world, result)
			wrote(lines, "info", "Background check: the GitHub API gave no list (" .. expected
				.. "); reading the Atom feed.")
		end)
	end

	helpers.it("names the failure from the answer", function()
		cause({ ok = false, status = 0, error = "timed out" }, "timed out")
		cause({ ok = false, status = 404 }, "HTTP 404")
		cause({ ok = true, status = 200, body = "<html>" }, "HTTP 200")
		cause({ ok = false, status = "500" }, "HTTP 500")
		cause({ ok = false, status = 599 }, "HTTP 599")
		cause({ ok = false, status = 600, error = "odd" }, "odd")
		cause({ ok = false, status = 499, error = "odd" }, "odd")
		cause({ ok = false, status = 403, headers = { ["X-RateLimit-Remaining"] = "0" } },
			"HTTP 403: the GitHub API rate limit is exhausted")
	end)

	helpers.it("reuses the stored list on a 304 only when it sent a validator", function()
		with_world(function(world, lines)
			world.values["updater.release_list"] = { url = World.URL, etag = '"a"',
				body = '[{"tag_name":"' .. NEW .. '",' .. World.ASSETS .. "}]" }
			answered(world, { status = 304 })
			helpers.assert_eq(world.announced[1].tag, NEW)
			wrote(lines, "debug", "Release list unchanged (304); reusing the stored copy.")
		end)
		cause({ status = 304 }, "HTTP 304")
	end)
end)

helpers.describe("automatic check: the Atom feed", function()
	helpers.it("answers from the feed's tags", function()
		with_world(function(world)
			answered(world, { ok = false, status = 0, error = "blocked" })
			world.requests[2].callback(World.feed({ NEW }))
			helpers.assert_eq(world.announced[1].tag, NEW, "a feed names no asset: no platform filter")
			helpers.assert_eq(world.record().failures, 0)
		end)
	end)

	for label, case in pairs({
		not_atom = { answer = { status = 200, body = "<html>" }, why = "HTTP 200 without an Atom feed" },
		http = { answer = { status = 503 }, why = "HTTP 503" },
		error = { answer = { status = 0, error = "reset" }, why = "reset" },
		nothing = { answer = false, why = "the connection could not be established" },
	}) do
		helpers.it("fails with both causes when the feed gives none (" .. label .. ")", function()
			with_world(function(world, lines)
				answered(world, { ok = false, status = 0, error = "blocked" })
				local _, expected = require("updater.engine.release_sources").classify_feed(
					case.answer and case.answer.status or 0, case.answer and case.answer.body,
					case.answer and case.answer.error)
				world.requests[2].callback(case.answer or nil)
				wrote(lines, "warn", "Background check failed: blocked; Atom feed: " .. expected .. ".")
				helpers.assert_eq(world.record().failures, 1)
			end)
		end)
	end

	for label, case in pairs({
		refused = { dispatch = function() return false end, why = "the request was refused" },
		truthy = { dispatch = function() return 1 end, why = "the request was refused" },
		raised = { dispatch = function() error("no worker", 0) end, why = "no worker" },
	}) do
		helpers.it("fails when the feed request is not sent (" .. label .. ")", function()
			with_world(function(world, lines)
				world.dispatch = function(request)
					if request.url == World.FEED_URL then return case.dispatch() end
					return true
				end
				answered(world, { ok = false, status = 0, error = "blocked" })
				wrote(lines, "warn", "Background check failed: blocked; Atom feed: " .. case.why .. ".")
				helpers.assert_eq(world.record().failures, 1)
			end)
		end)
	end

	helpers.it("reads one answer of the feed", function()
		with_world(function(world)
			answered(world, { ok = false, status = 0, error = "blocked" })
			world.requests[2].callback(World.feed({ NEW }))
			world.requests[2].callback({ status = 500 })
			helpers.assert_eq(world.record().failures, 0)
		end)
	end)
end)

helpers.describe("automatic check: the cause a failed transfer proves", function()
	helpers.it("says a proven offline Mac at info level and classifies no empty receipt", function()
		local receipts = {}
		local function contract(world, report)
			world.contract = { classify = function(receipt)
				receipts[#receipts + 1] = receipt
				if not report then error("bad receipt", 0) end
				return report
			end }
		end
		local offline = { cause = "offline", kind = "offline", message_key = "network.failure.offline" }
		with_world(function(world, lines)
			contract(world, offline)
			answered(world, { status = 0, error = "down", failure_receipt = { stage = "connect" } })
			world.requests[2].callback({ status = 0, error = "down" })
			helpers.assert_eq(receipts, { { stage = "connect" } })
			local line = texts(lines, "info")
			helpers.assert_true(table.concat(line, "|"):find(
				"Background check: offline, GitHub unreachable (down; Atom feed: ", 1, true) ~= nil)
			helpers.assert_eq(texts(lines, "warn"), {})
		end)
		with_world(function(world, lines)
			contract(world, nil)
			answered(world, { status = 0, error = "down", failure_receipt = { stage = "connect" } })
			world.requests[2].callback({ status = 0, error = "down" })
			wrote(lines, "error", "The check's failure receipt could not be classified: bad receipt.")
		end)
		receipts = {}
		for _, receipt in ipairs({ {}, "receipt" }) do
			with_world(function(world)
				contract(world, offline)
				answered(world, { status = 0, error = "down", failure_receipt = receipt })
				world.requests[2].callback({ status = 0, error = "down" })
				helpers.assert_eq(receipts, {})
			end)
		end
	end)
end)

helpers.describe("automatic check: a channel that changed while a request ran", function()
	helpers.it("discards the list and the feed answer of the previous channel", function()
		for _, stage in ipairs({ "api", "feed" }) do
			with_world(function(world, lines)
				world.due()
				if stage == "feed" then world.requests[1].callback({ status = 0, error = "down" }) end
				world.channel = "main"
				world.requests[#world.requests].callback(stage == "api" and World.answer() or World.feed({ NEW }))
				wrote(lines, "info", "Discarded a completed check for the previous channel 'dev'.")
				helpers.assert_nil(world.record().last_check_at)
				helpers.assert_eq(world.announced, {})
				local sent = #world.requests
				world.fire()
				helpers.assert_eq(#world.requests, sent + 1, "the slot is free again: " .. stage)
			end)
		end
	end)

	helpers.it("discards a feed answer of a stopped or replaced session", function()
		for _, action in ipairs({ "stop", "change" }) do
			with_world(function(world)
				local owner = world.due()
				world.requests[1].callback({ status = 0, error = "down" })
				if action == "stop" then owner.stop() else owner.on_channel_changed() end
				world.requests[2].callback(World.feed({ NEW }))
				helpers.assert_nil(world.record().last_check_at, action)
			end)
		end
	end)
end)

helpers.describe("automatic check: the copy kept for a 304", function()
	local function copy_of(world, body, etag, patch)
		world.due(patch)
		world.requests[1].callback({ ok = true, status = 200, body = body, headers = { ETag = etag } })
		return world.values[world.list_key]
	end

	helpers.it("keeps only the fields the check reads and the macOS archives", function()
		with_world(function(world)
			local body = '[{"tag_name":"v1.0.1-dev.150","published_at":"2026-09-02T00:00:00Z","prerelease":true,'
				.. '"draft":false,"body":"Long notes.\\nMinimum system: macOS 12.0","author":"x",'
				.. '"assets":[{"name":"' .. APP_NAME .. '.app.zip","browser_download_url":"https://u","size":7},'
				.. '{"name":"ergopti.exe"},{"name":7},3]},'
				.. '{"tag_name":"v1.0.1-dev.149","assets":[{"name":"ergopti.exe"}]}]'
			local stored = copy_of(world, body, '"v1"')
			helpers.assert_eq(stored.url, World.URL)
			helpers.assert_eq(stored.etag, '"v1"')
			local kept = require("core.fs.adapters.json_codec").decode(stored.body)
			helpers.assert_eq(kept[1], { tag_name = "v1.0.1-dev.150", published_at = "2026-09-02T00:00:00Z",
				prerelease = true, draft = false, body = "Minimum system: macOS 12.0",
				assets = { { name = APP_NAME .. ".app.zip", browser_download_url = "https://u" } } })
			helpers.assert_nil(kept[2].assets)
		end)
	end)

	for label, case in pairs({
		no_validator = { body = '[{"tag_name":"v1.0.0"}]' },
		bad_validator = { body = '[{"tag_name":"v1.0.0"}]', etag = "v1" },
		empty_list = { body = "[]", etag = '"v1"' },
	}) do
		helpers.it("removes the stale copy (" .. label .. ")", function()
			with_world(function(world, lines)
				world.values["updater.release_list"] = { url = World.URL, etag = '"old"',
					body = '[{"tag_name":"v0.9.0"}]' }
				helpers.assert_nil(copy_of(world, case.body, case.etag))
				helpers.assert_eq(texts(lines, "error"), {})
				world.now = world.now + 86400 * 2
				world.fire()
				helpers.assert_nil(world.requests[#world.requests].headers["If-None-Match"])
			end)
		end)
	end

	helpers.it("says when the stale copy cannot be removed or the new one saved", function()
		with_world(function(world, lines)
			world.refuse_write = function(key) return key == world.list_key end
			copy_of(world, "[]", '"v1"')
			wrote(lines, "error", "The stale copy of the release list could not be removed.")
		end)
		with_world(function(world, lines)
			world.refuse_write = function(key) return key == world.list_key end
			copy_of(world, '[{"tag_name":"v1.0.0"}]', '"v1"')
			wrote(lines, "error", "The release list copy could not be saved; this session keeps it.")
			world.now = world.now + 86400 * 2
			world.fire()
			helpers.assert_eq(world.requests[2].headers["If-None-Match"], '"v1"')
		end)
	end)

	helpers.it("drops the copy it cannot encode", function()
		with_world(function(world, lines)
			local Codec = require("core.fs.adapters.json_codec")
			local encode = Codec.encode
			world.values["updater.release_list"] = { url = World.URL, etag = '"old"',
				body = '[{"tag_name":"v0.9.0"}]' }
			world.due()
			Codec.encode = function() return nil, "no encoder" end
			local ok, err = pcall(world.requests[1].callback,
				{ ok = true, status = 200, body = '[{"tag_name":"v1.0.0"}]', headers = { etag = '"v2"' } })
			Codec.encode = encode
			helpers.assert_true(ok, tostring(err))
			wrote(lines, "error", "The release list copy could not be encoded: no encoder.")
			world.now = world.now + 86400 * 2
			world.fire()
			helpers.assert_nil(world.requests[2].headers["If-None-Match"])
		end)
	end)
end)
