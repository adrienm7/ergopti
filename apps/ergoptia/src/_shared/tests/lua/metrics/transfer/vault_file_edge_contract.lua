--- _shared/tests/lua/metrics/transfer/vault_file_edge_contract.lua

--- ==============================================================================
--- MODULE: Vault File Edge Contract
--- DESCRIPTION:
--- Every line a vault file can carry wrong refuses the whole file, since
--- publishing it again would make the loss permanent; the line endings and
--- blank lines a sync tool may add do not.
--- ==============================================================================

local M = {}

local File = require("metrics.engine.privacy.vault_file")
local Codec = require("metrics.engine.privacy.vault_codec")
local Data = require("metrics.engine.privacy.vault_data")

local ID, OTHER = string.rep("0a", 8), string.rep("0b", 8)
local ENVELOPE = table.concat({ Codec.MARKER, ID, string.rep("1", 32), "AAAA", string.rep("2", 64) }, ":")
local SALT = string.rep("3", File.SALT_BYTES * 2)

local HEADER = Data.file.header
local FOLDER = "folder:" .. ID

local function recovery(iterations, salt, envelope)
	return table.concat({ "recovery", salt or SALT, tostring(iterations or 1), envelope or ENVELOPE }, ":")
end

local function parse(lines, ending)
	return File.parse(table.concat(lines, ending or "\n") .. (ending or "\n"))
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	local function malformed(label, ...)
		local file, reason = parse({ HEADER, ... })
		helpers.assert_nil(file, label)
		helpers.assert_eq(reason, "malformed", label)
	end
	local device, former = "device:" .. ID .. ":" .. ENVELOPE, "former:" .. OTHER .. ":" .. ENVELOPE

	helpers.describe("metrics.engine.privacy.vault_file: what refuses a file", function()
		helpers.it("takes one folder line naming one key", function()
			helpers.assert_eq(parse({ HEADER, FOLDER, recovery() }).folder_id, ID)
			malformed("two folders", FOLDER, FOLDER, recovery())
			malformed("not hex", "folder:" .. string.rep("z", 16), recovery())
			malformed("too short", "folder:" .. ID:sub(2), recovery())
		end)

		helpers.it("takes one whole recovery line, within the derivation bound", function()
			malformed("two recoveries", FOLDER, recovery(), recovery())
			malformed("short salt", FOLDER, recovery(1, SALT:sub(2)))
			malformed("no envelope", FOLDER, recovery(1, SALT, "junk"))
			malformed("no shape", FOLDER, "recovery:junk")
			malformed("no derivation", FOLDER, recovery(0))
			helpers.assert_true(parse({ HEADER, FOLDER, recovery(1) }) ~= nil)
			local most = Data.recovery.max_iterations
			helpers.assert_true(parse({ HEADER, FOLDER, recovery(most) }) ~= nil)
			malformed("over the bound", FOLDER, recovery(most + 1))
		end)

		helpers.it("takes each device and former key once, whole", function()
			for _, kind in ipairs({ "device", "former" }) do
				local whole = kind .. ":" .. OTHER .. ":" .. ENVELOPE
				helpers.assert_true(parse({ HEADER, FOLDER, recovery(), whole }) ~= nil, kind)
				malformed(kind .. " twice", FOLDER, recovery(), whole, whole)
				malformed(kind .. " short id", FOLDER, recovery(), kind .. ":" .. OTHER:sub(2) .. ":" .. ENVELOPE)
				malformed(kind .. " no envelope", FOLDER, recovery(), kind .. ":" .. OTHER .. ":junk")
				malformed(kind .. " no shape", FOLDER, recovery(), kind .. ":junk")
			end
		end)

		helpers.it("refuses a line of no known kind, and a text of no line at all", function()
			malformed("unknown kind", FOLDER, recovery(), "owner:me")
			malformed("no kind", FOLDER, recovery(), "just words")
			local file, reason = File.parse("\n\n")
			helpers.assert_nil(file)
			helpers.assert_eq(reason, "unknown-format")
		end)

		helpers.it("reads through the endings and blank lines a sync tool adds", function()
			local lines = { "", HEADER, "", FOLDER, recovery(), device, former }
			for _, ending in ipairs({ "\n", "\r\n" }) do
				local file = parse(lines, ending)
				helpers.assert_eq({ file.order, file.former_order }, { { ID }, { OTHER } })
			end
			helpers.assert_eq(File.parse(table.concat(lines, "\n")).former_order, { OTHER }, "no final newline")
		end)

		helpers.it("adds no former key it already holds, nor its own", function()
			local file = File.new(ID, {})
			helpers.assert_eq(File.add_former(file, ID, ENVELOPE), false)
			helpers.assert_eq(File.add_former(file, OTHER, ENVELOPE), true)
			helpers.assert_eq(File.add_former(file, OTHER, ENVELOPE), false)
			helpers.assert_eq(file.former_order, { OTHER })
		end)
	end)
end

return M
