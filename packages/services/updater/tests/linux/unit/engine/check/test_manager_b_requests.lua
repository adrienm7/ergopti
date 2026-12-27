--- tests/unit/updater/engine/check/test_manager_b_requests.lua

--- ==============================================================================
--- MODULE: Refused Download Requests (Linux)
--- DESCRIPTION:
--- A download asked for at the wrong moment or without a complete release starts
--- nothing and tells its caller why, when there is a caller to tell.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

local UNAVAILABLE = "authenticated release unavailable"

local function release(change)
	local copy = { tag = "v1.2.3", download_url = "https://release/archive", checksum_url = "https://release/checksum" }
	for key, value in pairs(change or {}) do copy[key] = value end
	return copy
end

--- Asks for a release and returns what the caller was told.
local function told(h, asked)
	local answers = {}
	local admitted = h.manager.download_release(asked, function(_, message) answers[#answers + 1] = message end)
	return admitted, answers
end

helpers.describe("download request refusals", function()
	helpers.it("(request-incomplete) says an incomplete release is unavailable", function()
		for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
			World.run({}, function(h)
				local admitted, answers = told(h, release({ [key] = "" }))
				helpers.assert_eq({ admitted, answers }, { false, { UNAVAILABLE } }, key)
				helpers.assert_true(h.said("error Refused to download a release without its canonical Linux bundle"))
			end)
		end
	end)

	helpers.it("(request-nothing) says a missing release is unavailable", function()
		World.run({}, function(h)
			local admitted, answers = told(h, nil)
			helpers.assert_eq({ admitted, answers }, { false, { UNAVAILABLE } })
		end)
	end)

	helpers.it("(request-announced) names the release it starts", function()
		World.run({}, function(h)
			helpers.assert_eq(told(h, release()), true)
			helpers.assert_true(h.said("info Downloading the chosen release v1.2.3."))
		end)
	end)

	helpers.it("(request-installing) says the updater is busy during an install", function()
		World.run({}, function(h)
			h.verify()
			h.install()
			local admitted, answers = told(h, release())
			helpers.assert_eq({ admitted, answers }, { false, { "updater is busy" } })
		end)
	end)

	helpers.it("(request-quiet) refuses a caller without a callback", function()
		World.run({}, function(h)
			helpers.assert_eq(h.manager.download_update(), false)
			helpers.assert_eq(h.manager.download_release(release({ tag = "" })), false)
		end)
		World.run({}, function(h)
			h.manager._test_set_cached_release(release())
			h.download()
			helpers.assert_eq(h.manager.download_update(), false)
		end)
	end)

	helpers.it("(request-channel-change) stays silent while the channel changes", function()
		local asked, unoffered
		World.run({ on_retire = function(h)
			local silent = 0
			unoffered = { h.manager.download_update(nil, function() silent = silent + 1 end), silent }
			h.manager._test_set_cached_release(release())
			local answers = 0
			local function answer() answers = answers + 1 end
			asked = { h.manager.download_update(nil, answer), h.manager.download_release(release(), answer), answers }
		end }, function(h)
			h.verify()
			h.closed = true
			h.manager.set_channel(h.manager.get_channel() == "dev" and "main" or "dev")
			helpers.assert_eq(asked, { false, false, 0 })
			helpers.assert_eq(unoffered, { false, 0 })
		end)
	end)
end)
