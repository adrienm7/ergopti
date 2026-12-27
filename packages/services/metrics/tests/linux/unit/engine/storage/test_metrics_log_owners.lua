--- tests/unit/metrics/engine/storage/test_metrics_log_owners.lua

--- ==============================================================================
--- MODULE: Which Module A Refusal Is Logged Under
--- DESCRIPTION:
--- The log is what a user sends when statistics stay empty. A refused probe or
--- an unsaved read must name the module that refused it, or it cannot be found.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local Logger = require("core.logger.engine.shim")

--- The tags of the errors logged while a body runs.
local function error_tags(body)
	local tags, saved = {}, Logger.error
	Logger.error = function(tag) tags[#tags + 1] = tag end
	local ok, reason = pcall(body)
	Logger.error = saved
	assert(ok, reason)
	return table.concat(tags, ",")
end

helpers.describe("The owner of a logged refusal", function()
	it("names the connectivity sampler for a probe that cannot start", function()
		local Network = helpers.fresh_module("metrics.engine.system.network_metrics")
		helpers.assert_eq(error_tags(function()
			local sampler = Network.new({
				record = function() end, now_ms = function() return 0 end,
				lookup = function() error("no resolver") end, vpn = function() return "down" end,
			})
			sampler.tick()
		end), "metrics.engine.system.network_metrics")
	end)

	it("names the Studio snapshot for a read it cannot stage", function()
		local Snapshot = helpers.fresh_module("metrics.engine.studio_snapshot")
		helpers.assert_eq(error_tags(function()
			helpers.assert_eq(Snapshot.write("/proc/no-such-folder/read.json", "words"), false)
		end), "keystats.studio_snapshot")
	end)
end)
