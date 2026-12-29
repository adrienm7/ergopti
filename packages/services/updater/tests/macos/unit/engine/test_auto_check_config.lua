--- tests/unit/updater/engine/test_auto_check_config.lua

--- ==============================================================================
--- MODULE: Automatic Check Contracts (macOS)
--- DESCRIPTION:
--- The automatic check reads its cadence, list and feed addresses from the
--- shared updater defaults and its failure causes from the managed-network
--- policy. Neither has a fallback: each missing or invalid declaration stops
--- with the sentence that names it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local DEFAULTS = "updater/data/defaults.json"
local POLICY = "core/network/data/managed_network.json"

--- Reads one real shared file.
local function shared_text(rel)
	local handle = assert(io.open(helpers.shared(rel), "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Runs a case against a fresh module whose shared files are replaced.
--- @param files table suffix -> content, or false for an unreadable file.
--- @param case function fn(AutoCheck, reads).
local function with_files(files, case)
	helpers.with_stub_scope({ "updater.engine", "updater.engine.auto_check", "core.fs.adapters.file_system" },
		function()
			local real = require("core.fs.adapters.file_system")
			local reads = {}
			package.loaded["core.fs.adapters.file_system"] = setmetatable({ read = function(path)
				reads[#reads + 1] = path
				for suffix, content in pairs(files) do
					if tostring(path):sub(-#suffix) == suffix then return content or nil end
				end
				return real.read(path)
			end }, { __index = real })
			case(helpers.load_with_stubs("updater.engine.auto_check"), reads)
		end)
end

--- The shared defaults with one change applied.
local function defaults(change)
	local decoded = Json.decode(shared_text(DEFAULTS))
	change(decoded)
	return Json.encode(decoded)
end

--- Asserts that a load raises exactly this sentence (a prefix when `open` is set).
local function raises(files, loader, sentence, open)
	with_files(files, function(AutoCheck)
		local ok, err = pcall(AutoCheck[loader])
		helpers.assert_eq(ok, false, sentence)
		if open then
			helpers.assert_eq(tostring(err):sub(1, #sentence), sentence)
			helpers.assert_true(#tostring(err) > #sentence, "the decoder's reason follows")
		else
			helpers.assert_eq(err, sentence)
		end
	end)
end

helpers.describe("automatic check: the shared updater defaults", function()
	helpers.it("expands the repository into the list and feed addresses", function()
		local text = defaults(function(d)
			d.update_check.releases_url = "https://api/{owner}/{repo}/a/{owner}"
			d.release_sources.atom_feed_url = "https://feed/{owner}/{repo}/{repo}"
			d.release_sources.source_timeout_sec = 0.5
		end)
		with_files({ [DEFAULTS] = text }, function(AutoCheck)
			local config = AutoCheck.load_config()
			local real = Json.decode(text)
			helpers.assert_eq(config.releases_url, "https://api/adrienm7/ergopti/a/adrienm7")
			helpers.assert_eq(config.feed_url, "https://feed/adrienm7/ergopti/ergopti")
			helpers.assert_eq(config.timeout_sec, 0.5)
			helpers.assert_eq(config.state_key, real.check_state.storage_key)
			helpers.assert_eq(config.list_key, real.check_state.list_storage_key)
			helpers.assert_eq(config.timing.reevaluate_sec, real.timing.reevaluate_sec)
		end)
	end)

	helpers.it("names an unreadable or malformed file", function()
		raises({ [DEFAULTS] = false }, "load_config", "the shared updater defaults are unreadable")
		raises({ [DEFAULTS] = "{" }, "load_config", "the shared updater defaults are not JSON: ", true)
		raises({ [DEFAULTS] = "7" }, "load_config", "the shared updater defaults are not JSON: nil")
		raises({ [DEFAULTS] = defaults(function(d) d.timing = nil end) }, "load_config",
			"the shared updater timing is invalid: ", true)
	end)

	local STATE = "the shared updater defaults declare no check_state.storage_key"
	local LIST = "the shared updater defaults declare no distinct check_state.list_storage_key"
	local URL = "the shared updater defaults declare no update_check.releases_url"
	local TIMEOUT = "the shared updater defaults declare no release_sources.source_timeout_sec"
	local FEED = "the shared updater defaults declare no release_sources.atom_feed_url"
	for label, case in pairs({
		no_check_state = { STATE, function(d) d.check_state = nil end },
		check_state_text = { STATE, function(d) d.check_state = "x" end },
		state_number = { STATE, function(d) d.check_state.storage_key = 7 end },
		state_empty = { STATE, function(d) d.check_state.storage_key = "" end },
		list_number = { LIST, function(d) d.check_state.list_storage_key = 7 end },
		list_empty = { LIST, function(d) d.check_state.list_storage_key = "" end },
		list_shared = { LIST, function(d) d.check_state.list_storage_key = d.check_state.storage_key end },
		no_update_check = { URL, function(d) d.update_check = nil end },
		update_check_text = { URL, function(d) d.update_check = "x" end },
		url_number = { URL, function(d) d.update_check.releases_url = 7 end },
		url_fixed = { URL, function(d) d.update_check.releases_url = "https://api/releases" end },
		no_sources = { TIMEOUT, function(d) d.release_sources = nil end },
		sources_text = { TIMEOUT, function(d) d.release_sources = "x" end },
		timeout_text = { TIMEOUT, function(d) d.release_sources.source_timeout_sec = "15" end },
		timeout_zero = { TIMEOUT, function(d) d.release_sources.source_timeout_sec = 0 end },
		timeout_negative = { TIMEOUT, function(d) d.release_sources.source_timeout_sec = -1 end },
		feed_number = { FEED, function(d) d.release_sources.atom_feed_url = 7 end },
		feed_fixed = { FEED, function(d) d.release_sources.atom_feed_url = "https://feed.atom" end },
	}) do
		helpers.it("names the missing declaration (" .. label .. ")", function()
			raises({ [DEFAULTS] = defaults(case[2]) }, "load_config", case[1])
		end)
	end

	helpers.it("accepts a one second source timeout", function()
		local text = defaults(function(d) d.release_sources.source_timeout_sec = 1 end)
		with_files({ [DEFAULTS] = text }, function(AutoCheck)
			helpers.assert_eq(AutoCheck.load_config().timeout_sec, 1)
		end)
	end)
end)

helpers.describe("automatic check: the managed-network policy", function()
	helpers.it("classifies receipts with the canonical policy", function()
		with_files({}, function(AutoCheck)
			local report = AutoCheck.failure_contract().classify(
				{ backend = "curl", stage = "connect", failure_provenance = "unknown" }, {})
			helpers.assert_eq(type(report.cause), "string")
		end)
	end)

	helpers.it("names an unreadable or malformed policy", function()
		raises({ [POLICY] = false }, "failure_contract", "the canonical managed network policy is unreadable")
		raises({ [POLICY] = "{" }, "failure_contract", "the canonical managed network policy is not JSON: ", true)
		raises({ [POLICY] = "7" }, "failure_contract", "the canonical managed network policy is not JSON: nil")
	end)
end)
