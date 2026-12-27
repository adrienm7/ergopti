--- tests/unit/updater/engine/check/test_manager_a_check.lua

--- ==============================================================================
--- MODULE: What One Check Keeps And Answers (Linux)
--- DESCRIPTION:
--- Which release assets are asked for, what a check leaves offered after each
--- outcome, and what it says when something it relies on fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.updater.engine.check.manager_a_fixture")
local Parser = require("updater.engine.release_parser")
local CheckResult = require("updater.engine.check_result")
local Installer = require("updater.engine.installer")

local with, release_list = Fixture.with, Fixture.release_list

--- A transport answering at once: what each fetch hands the check.
local function fetching(m, ...)
	local answers = { ... }
	m._fetch_releases = function(_, callback) callback(unpack(answers, 1, 5)); return true end
end

local function other_channel(m) return m.get_channel() == "dev" and "main" or "dev" end

local function said_any(h, level)
	for _, line in ipairs(h.lines) do
		if line:sub(1, #level + 1) == level .. " " then return true end
	end
	return false
end

helpers.describe("release assets", function()
	helpers.it("(a-asset-absent) says nothing about an asset a release does not have", function()
		local h, m = Fixture.boot()
		helpers.assert_eq(m._select_update_asset('{"tag_name":"v2.0.0","assets":[]}'), "")
		helpers.assert_eq(m._select_signature_asset('{"tag_name":"v2.0.0","assets":[]}'), "")
		helpers.assert_true(not said_any(h, "warn"))
		local url = m.releases_page_url() .. "/download/v2.0.0/bundle.sig"
		helpers.assert_eq(m._select_signature_asset('{"tag_name":"v2.0.0","assets":[{"name":"bundle.sig",'
			.. '"browser_download_url":"' .. url .. '"}]}'), url)
	end)

	helpers.it("(a-asset-unsigned) records no signature when the policy cannot name one", function()
		local _, m = Fixture.boot()
		m._resolve_installation = function() return { kind = "appimage" } end
		m._appimage_signature_gate = { signature_name = function() return nil end }
		local function asset(name)
			return string.format('{"name":"%s","browser_download_url":"%s/download/v2.0.0/%s"}', name,
				m.releases_page_url(), name)
		end
		local record = m.release_record(string.format('{"tag_name":"v2.0.0","assets":[%s,%s]}',
			asset(m.LINUX_APPIMAGE_NAME), asset(m.LINUX_APPIMAGE_CHECKSUM_NAME)))
		helpers.assert_eq(record.tag, "v2.0.0")
		helpers.assert_nil(record.signature_url)
	end)

	helpers.it("(a-asset-nothing) looks nothing up for a release that is no text", function()
		local _, m = Fixture.boot()
		local asked = 0
		m._signature_gate = { signature_name = function() asked = asked + 1 end }
		for _, body in ipairs({ "", 42 }) do helpers.assert_nil(m.release_record(body)) end
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("(a-asset-untagged) offers nothing when the selected release has no tag", function()
		local h, m = Fixture.boot()
		m._test_set_cached_release({ tag = "v1.5.0" })
		with(CheckResult, "select", function() return 1 end, function()
			helpers.assert_eq(m._process_release_response('[{"name":"untagged"}]', "main"), false)
		end)
		helpers.assert_eq({ m.get_state(), m.get_cached_release() }, { "idle" })
		helpers.assert_true(h.said("warn Could not parse tag from GitHub response."))
		helpers.assert_eq(Parser.parse_tag('{"name":"untagged"}'), "")
	end)
end)

helpers.describe("the answer of one check", function()
	helpers.it("(a-answer-quiet) logs no error for a missing or a working callback", function()
		local h, m = Fixture.boot()
		fetching(m, release_list(m, "v2.0.0"), 200)
		m.check_for_updates(nil)
		h.check()
		helpers.assert_eq(#h.answers, 1)
		helpers.assert_true(not said_any(h, "error"))
	end)

	helpers.it("(a-answer-installing) refuses a check while an update is being installed", function()
		local h, m = Fixture.boot()
		local path = os.tmpname()
		m._test_set_verified_archive(path)
		with(Installer, "install", function()
			h.check()
			return true
		end, function() m.install_update(path) end)
		os.remove(path)
		helpers.assert_eq({ h.answers[1].error, h.answers[1].result.detail, #h.requests },
			{ "updater busy", "the updater is busy (installing)", 0 })
	end)

	helpers.it("(a-answer-forgets) drops another channel's offer when the check fails", function()
		local h, m = Fixture.boot()
		m._test_set_cached_release({ tag = "v1.5.0" })
		fetching(m, nil, 500, "boom", "parse_failed")
		h.check(other_channel(m))
		helpers.assert_nil(m.get_cached_release())
		helpers.assert_true(not h.said("without a reason"))
	end)

	helpers.it("(a-answer-no-record) answers a failure when the check record cannot be read", function()
		local h, m = Fixture.boot()
		m._load_check_state = function() return nil end
		fetching(m, nil, 500, "boom", "parse_failed")
		helpers.assert_eq(h.check(), true)
		helpers.assert_eq({ #h.answers, h.answers[1].result.last_success_at }, { 1 })
	end)

	helpers.it("(a-answer-offline) logs the HTTP status of an offline failure", function()
		for status, shown in pairs({ [503] = 503, [false] = 0 }) do
			local h, m = Fixture.boot()
			m._check_evidence = function()
				return { report = { cause = "offline", message_key = "network.failure.offline", kind = "offline" } }
			end
			fetching(m, nil, status or nil, "boom", "no_connection")
			m._fetch_feed = function(callback) callback(nil, "no route") end
			h.check()
			helpers.assert_eq(h.answers[1].result.state, "offline")
			helpers.assert_true(h.said("info Check failed: offline, GitHub unreachable (HTTP " .. shown .. "): boom; Atom feed: no route."))
		end
	end)

end)

helpers.describe("the offer one check leaves", function()
	helpers.it("(a-answer-replaced) no longer offers the old release while the new list is judged", function()
		local h, m = Fixture.boot()
		m._test_set_cached_release({ tag = "v1.5.0" })
		local seen = {}
		m.system_refusal = function() seen[#seen + 1] = { m.get_cached_release() }; return nil end
		fetching(m, release_list(m, "v2.0.0"), 200)
		h.check()
		helpers.assert_eq(seen[1], {})
	end)

	helpers.it("(a-answer-source) offers a source checkout the latest release", function()
		local h, m = Fixture.boot()
		m.current_version = function() return "local" end
		fetching(m, release_list(m, "v2.0.0"), 200)
		h.check()
		local result = h.answers[1].result
		helpers.assert_eq({ result.state, result.latest, result.check_only }, { "available", "v2.0.0" })
	end)

	helpers.it("(a-answer-announced) says an AppImage without its asset is only announced", function()
		local h, m = Fixture.boot()
		m._resolve_installation = function() return { kind = "appimage" } end
		m._appimage_signature_gate = m._signature_gate
		fetching(m, release_list(m, "v2.0.0"), 200)
		h.check()
		helpers.assert_eq({ h.answers[1].result.state, h.answers[1].result.check_only }, { "available", true })
	end)

	helpers.it("(a-answer-feed-once) answers once however often the feed reader answers", function()
		local h, m = Fixture.boot()
		fetching(m, nil, 500, "boom", "no_connection")
		m._fetch_feed = function(callback)
			callback(nil, "no route")
			callback(nil, "no route")
			return true
		end
		h.check()
		helpers.assert_eq(#h.answers, 1)
	end)

	helpers.it("(a-answer-feed-late) ignores a feed answer after its reader raised", function()
		local h, m = Fixture.boot()
		fetching(m, nil, 500, "boom", "no_connection")
		local late
		m._fetch_feed = function(callback)
			late = callback
			error("broken reader", 0)
		end
		h.check()
		late(nil, "too late")
		helpers.assert_eq({ #h.answers, h.answers[1].error }, { 1, "boom; Atom feed: broken reader" })
	end)
end)

helpers.describe("the state after a check that could not be sent", function()
	helpers.it("(a-unsent) returns to what was offered before", function()
		for _, fetch in ipairs({ function() error("no transport") end, function() return false end }) do
			local h, m = Fixture.boot()
			m._fetch_releases = fetch
			h.check()
			helpers.assert_eq(m.get_state(), "idle")
			m._test_set_cached_release({ tag = "v1.5.0" })
			h.check()
			helpers.assert_eq({ m.get_state(), h.answers[2].available }, { "available", false })
		end
	end)
end)

helpers.describe("the evidence of a failed check", function()
	local Toml = require("core.text.engine.toml_codec.writer")
	local Failure = require("core.network.engine.failure")

	helpers.it("(a-evidence-policy) reads the network policy once", function()
		local _, m = Fixture.boot()
		local read, reads = Toml.read_classified, 0
		with(Toml, "read_classified", function(...) reads = reads + 1; return read(...) end, function()
			for _ = 1, 2 do m._check_evidence({ receipt = { curl_exit = 6 } }) end
		end)
		helpers.assert_eq(reads, 1)
	end)

	helpers.it("(a-evidence-refused) refuses a network policy it could not read whole", function()
		local _, m = Fixture.boot()
		with(Toml, "read_classified", function() return "{}", "refused" end, function()
			local ok, err = pcall(m._check_evidence, { receipt = { curl_exit = 6 } })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "managed network policy read or close refused")
		end)
	end)

	helpers.it("(a-evidence-unclassified) reports no cause for a receipt that cannot be classified", function()
		local h, m = Fixture.boot()
		with(Failure, "new", function()
			return { classify = function() error("unknown receipt", 0) end }
		end, function()
			local evidence = m._check_evidence({ receipt = { curl_exit = 6 } })
			helpers.assert_nil(evidence.report)
		end)
		helpers.assert_true(h.said("error The check's failure receipt could not be classified: unknown receipt."))
	end)
end)
