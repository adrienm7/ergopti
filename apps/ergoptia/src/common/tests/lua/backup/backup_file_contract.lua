--- common/tests/lua/backup/backup_file_contract.lua

--- ==============================================================================
--- MODULE: Backup File Contract
--- DESCRIPTION:
--- The header of a backup file on both Lua drivers: what is written reads back, every
--- other header has its reason, and a password counts its characters, not its bytes.
--- ==============================================================================

local M = {}

--- Registers the contract.
--- @param helpers table The driver's test helpers.
--- @param vectors table The decoded backup_vectors.json.
function M.register(helpers, vectors)
	local File = require("settings.engine.backup.backup_file")
	helpers.describe("the backup file's header", function()
		helpers.it("(backup-header) refuses every other header", function()
			for _, case in ipairs(vectors.refused) do
				local parts, reason = File.parse_header(case.head)
				helpers.assert_nil(parts, case.name)
				helpers.assert_eq(reason, case.reason, case.name)
			end
		end)

		helpers.it("(backup-header) reads back what it wrote", function()
			local password = { salt = "0011223344556677", iterations = 4, envelope = "a:b" }
			local vault = { envelope = "c", text = "ergopti-vault-v1\nfolder:x\nrecovery:y\n" }
			for _, parts in ipairs({ { password = password, note = "n" }, { vault = vault, note = "n" },
				{ password = password, vault = vault, note = "n" } }) do
				local text = File.build_header(parts)
				local back = assert(File.parse_header(text .. "Salted__payload\n\n"))
				helpers.assert_eq(back.size, #text)
				back.size = nil
				helpers.assert_eq(back, parts)
			end
			helpers.assert_eq(pcall(File.build_header, { note = "n" }), false, "a file nobody could open")
		end)

		helpers.it("(backup-header) counts the characters of a password", function()
			for password, enough in pairs({ ["12345678"] = true, ["1234567"] = false, ["été été"] = false,
				["étéétéét"] = true, ["😀😀😀😀"] = false, [""] = false }) do
				helpers.assert_eq(File.is_long_enough(password), enough, password)
			end
		end)
	end)
end

return M
