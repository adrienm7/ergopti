--- tests/unit/updater/ui/changelog/test_release_list_faults.lua

--- ==============================================================================
--- MODULE: Versions Window Release List Faults
--- DESCRIPTION:
--- Unusable shared data or a bad GitHub answer ends in one translated page error
--- and one log line naming the cause; nothing is guessed or half published.
--- ==============================================================================

local helpers = require("tests.helpers")
local probe = require("tests.support.changelog_probe")
local with_probe = probe.with_probe

--- Serves `text` in place of one shared data file and counts its reads.
local function serve(env, name, text)
	local files = package.loaded["core.fs.adapters.file_system"]
	local read = files.read
	local reads = { count = 0 }
	files.read = function(path)
		if path:find(name, 1, true) then
			reads.count = reads.count + 1
			if text == false then return nil end
			if text then return text end
		end
		return read(path)
	end
	return reads
end

--- Makes the shared decoder raise on one document, as a decoder fault would.
local function raising_decoder(env, text)
	local decode = env.json.decode
	package.loaded["core.text.engine.json"].decode = function(raw)
		if raw == text then error("decoder fault") end
		return decode(raw)
	end
end

local NAMED = 'window.__changelog_gh_owner="adrienm7";window.__changelog_gh_repo="ergopti";'

helpers.describe("changelog shared release sources", function()
	helpers.it("seeds the repository of the shared defaults and reads them once", function()
		with_probe(function(env)
			local reads = serve(env, "defaults.json", nil)
			env.ready()
			helpers.assert_true(env.seed():find(NAMED, 1, true) == 1, env.seed())
			env.list()
			env.list()
			helpers.assert_eq(reads.count, 1)
		end)
	end)

	for _, case in ipairs({
		{ text = false, reason = "shared updater defaults are unreadable" },
		{ text = "{", reason = "updater defaults are not a table" },
		{ text = "[", raises = true, reason = "shared updater defaults are not valid JSON" },
		{ text = "{}", reason = "updater defaults declare no valid github.owner/github.repo" },
	}) do
		helpers.it("shows the network error and logs: " .. case.reason, function()
			with_probe(function(env)
				serve(env, "defaults.json", case.text)
				if case.raises then raising_decoder(env, case.text) end
				env.ready()
				helpers.assert_true(env.seed():find("window.__installed_version=", 1, true) == 1,
					"no repository identity is invented: " .. env.seed())
				env.post({ action = "fetch", channel = "dev" })
				helpers.assert_eq(#env.state.urls_requested, 0)
				helpers.assert_eq(env.calls("injectError"), { '"changelog_window.error_network"' })
				env.expect("error", "Release sources unavailable: " .. case.reason .. ".")
			end)
		end)
	end
end)

helpers.describe("changelog shared channel registry", function()
	for _, case in ipairs({
		{ text = false, reason = "the shared update channel registry is unreadable" },
		{ text = "[", raises = true, reason = "the shared update channel registry is not valid JSON" },
		{ text = "{}", reason = "channel" },
	}) do
		helpers.it("opens nothing without the registry: " .. case.reason, function()
			with_probe(function(env)
				serve(env, "channels.json", case.text)
				if case.raises then raising_decoder(env, case.text) end
				helpers.assert_eq(env.changelog.open(), false)
				helpers.assert_eq(env.state.creates, 0)
				env.expect("error", "Refused to open the changelog: ")
				helpers.assert_eq(env.count("error", case.reason), 1)
				helpers.assert_true(env.count("error", "nil") == 0)
				helpers.assert_eq(env.changelog.push_subscribed_channel("dev"), false)
				env.expect("error", "Refused the subscription update: ")
				helpers.assert_eq(env.count("error", case.reason), 2)
			end)
		end)
	end

	helpers.it("reads the registry once and names each refused channel", function()
		with_probe(function(env)
			local reads = serve(env, "channels.json", nil)
			helpers.assert_eq(env.changelog.open({ channel = "beta" }), false)
			env.expect("warn", "Refused the channel to open on: 'beta' is not a registry channel.")
			env.ready()
			env.post({ action = "fetch", channel = "beta" })
			env.expect("warn", "Refused the release fetch: 'beta' is not a registry channel.")
			env.post({ action = "set_channel", channel = "beta" })
			env.expect("warn", "Refused the subscription: 'beta' is not a registry channel.")
			helpers.assert_eq(env.changelog.push_subscribed_channel("beta"), false)
			env.expect("warn", "Refused the subscription update: 'beta' is not a registry channel.")
			helpers.assert_eq(reads.count, 1)
			helpers.assert_eq(env.lines[1].tag, "changelog_window")
		end)
	end)
end)

--- Answers one fetch and returns the page errors.
local function answered(env, body, decoded)
	env.ready()
	env.post({ action = "fetch", channel = "dev" })
	if decoded ~= nil then hs.json.decode = function() return decoded end end
	env.answer(200, body)
	return env.calls("injectError")
end

local PARSE = { '"changelog_window.error_parse"' }

helpers.describe("changelog GitHub answers", function()
	for _, body in ipairs({ "[oops]", "[1,]" }) do
		helpers.it("refuses an answer that does not decode: " .. body, function()
			with_probe(function(env)
				helpers.assert_eq(answered(env, body), PARSE)
				env.expect("warn", "GitHub API JSON parse failed.")
				helpers.assert_eq(#env.calls("injectReleases"), 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a decoder answering a string", body = "[1]", decoded = "text" },
		{ name = "a list behind a form feed, which JSON does not allow", body = "\f[{}]", decoded = { {} } },
		{ name = "a non-numeric index", body = "[1]", decoded = { a = {} } },
		{ name = "an index below one", body = "[1]", decoded = { [0] = {} } },
		{ name = "a fractional index", body = "[1]", decoded = { [1.5] = {} } },
		{ name = "a gap", body = "[1]", decoded = { {}, nil, {} } },
		{ name = "a lone second entry", body = "[1]", decoded = { [2] = {} } },
		{ name = "a release that is no table", body = "[1]", decoded = { "v1" } },
	}) do
		helpers.it("publishes nothing from " .. case.name, function()
			with_probe(function(env)
				helpers.assert_eq(answered(env, case.body, case.decoded), PARSE)
				if type(case.decoded) == "string" then env.expect("warn", "GitHub API JSON parse failed.") end
				helpers.assert_eq(#env.calls("injectReleases"), 0)
			end)
		end)
	end

	helpers.it("accepts a list behind a byte-order mark and leading blanks", function()
		with_probe(function(env)
			helpers.assert_eq(answered(env, "\239\187\191 \r\n\t[{}]", { { tag_name = "v1" } }), {})
			helpers.assert_eq(env.calls("injectReleases"), { '[{"tag_name":"v1"}],"dev"' })
			env.state.javascript_callbacks[1](nil, nil)
			env.expect("done", "Injected 1 release(s) into changelog UI.")
		end)
	end)

	helpers.it("shows the parse error when the list cannot be encoded again", function()
		with_probe(function(env)
			env.ready()
			env.post({ action = "fetch", channel = "dev" })
			hs.json.encode = function() return nil end
			env.answer(200, "[{}]")
			helpers.assert_eq(env.calls("injectError"), PARSE)
			env.expect("warn", "Failed to re-encode releases as JSON.")
		end)
	end)
end)

helpers.describe("changelog feed publication", function()
	helpers.it("escapes the feed into one JavaScript string", function()
		with_probe(function(env)
			env.ready()
			env.list_feed('<feed>a"b\\c\r\nd')
			helpers.assert_eq(env.calls("injectReleasesFeed"), { '"<feed>a\\"b\\\\c\\nd","dev"' })
		end)
	end)

	helpers.it("logs a feed that names no installable tag", function()
		with_probe(function(env)
			env.ready()
			env.list_feed("<feed></feed>")
			env.expect("warn", "The release feed names no tag the updater could install: ")
			local deps, events = probe.owners()
			env.changelog._deps = deps
			helpers.assert_true(env.changelog._hand_off_to_updater(probe.TAG, "dev"))
			helpers.assert_eq(events.offered.tags, {})
		end)
	end)
end)
