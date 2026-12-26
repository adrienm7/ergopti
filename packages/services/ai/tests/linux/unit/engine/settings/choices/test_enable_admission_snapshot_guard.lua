--- tests/unit/ai/engine/settings/choices/test_enable_admission_snapshot_guard.lua

--- ==============================================================================
--- MODULE: AI Enable Probe, A Configuration It Cannot Use
--- DESCRIPTION:
--- Nothing is probed or committed when the configuration read answers no table,
--- or when the request was canceled while it was being read.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME, HTTP = "ai.engine.settings.enable_admission", "core.network.adapters.http_client"

--- Enables once over a snapshot reader of the case; returns what happened.
local function enable(read)
	local seen = { gets = 0, commits = 0 }
	local restore = helpers.keep_loaded({ NAME, HTTP })
	local ok, err = pcall(function()
		package.loaded[NAME] = nil
		package.loaded[HTTP] = { get_owned = function() seen.gets = seen.gets + 1 end }
		local owner
		owner = require(NAME).new({
			snapshot = function() return read(owner) end,
			commit = function() seen.commits = seen.commits + 1; return true end,
			reject = function() return false end,
		})
		seen.enabled = owner.enable()
		seen.pending = owner.pending()
	end)
	restore()
	if not ok then error(err, 0) end
	return seen
end

local REFUSED = { gets = 0, commits = 0, enabled = false, pending = false }

helpers.describe("AI enable probe: an unusable configuration", function()
	helpers.it("refuses a read that answers no table", function()
		helpers.assert_eq(enable(function() return nil end), REFUSED)
	end)

	helpers.it("refuses a read during which the request was canceled", function()
		helpers.assert_eq(enable(function(owner)
			owner.cancel()
			return { backend = "api", enabled = false, paused = false, blocked = false }
		end), REFUSED)
	end)
end)
