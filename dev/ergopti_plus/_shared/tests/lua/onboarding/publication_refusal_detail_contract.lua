--- _shared/tests/lua/onboarding/publication_refusal_detail_contract.lua

--- ==============================================================================
--- MODULE: Wizard Publication Refusal Detail Contract
--- DESCRIPTION:
--- Hosts log the detail of a refused wizard write. A refusal after a successful
--- read of config.toml must never carry what was read: the file holds private
--- values. Only a read that raised explains itself.
--- ==============================================================================

return function(helpers)
	local PATH = "/virtual/config.toml"

	--- Runs one write over a scripted source read.
	--- @param read function read(path, withdraw) answering as read_with_status does.
	--- @return table outcome { committed, detail }
	--- @return number writes Batch writes asked for.
	local function refused(read)
		local current, writes = true, 0
		local owner = require("onboarding.engine.publication").new({
			files = { read_with_status = function(path)
				return read(path, function() current = false end)
			end },
			current = function() return current end,
			write = function() writes = writes + 1; return true, nil, "" end,
		})
		return { owner.write(PATH, {}) }, writes
	end

	helpers.describe("wizard publication refusal detail (publication-detail-leak)", function()
		helpers.it("never answers the configuration read while its owner was withdrawn", function()
			local outcome, writes = refused(function(_, withdraw)
				withdraw()
				return 'api_key = "SECRET"', "ok"
			end)
			helpers.assert_eq(outcome, { false, "source capture refused" })
			helpers.assert_eq(writes, 0)
		end)

		helpers.it("never answers content that came with a refused status", function()
			helpers.assert_eq(refused(function() return 'api_key = "SECRET"', "error" end),
				{ false, "source capture refused" })
			helpers.assert_eq(refused(function() return 'api_key = "SECRET"', "error", "short read" end),
				{ false, "short read" })
		end)

		helpers.it("answers the error of a read that raised", function()
			helpers.assert_eq(refused(function() error("device lost", 0) end), { false, "device lost" })
		end)
	end)
end
