--- tests/unit/core/fs/test_engine_ports_boundaries.lua

--- ==============================================================================
--- MODULE: FileSystem Port Check Boundaries
--- DESCRIPTION:
--- The shared port corpus pins which owners are admitted. This pins the rest of
--- core/fs/engine/ports: each refusal text and the line it points at, the order
--- of the names it lists, the returned values and the documented signatures.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("core.fs.engine.ports")

--- An owner offering the named methods.
local function owner_of(names)
	local owner = {}
	for _, name in ipairs(names) do owner[name] = function() end end
	return owner
end

local REQUIRED = { "read", "write", "append", "exists", "delete", "read_with_status", "write_if_unchanged",
	"write_if_unchanged_admitted", "configuration_ports" }

--- A refusal carries exactly this message, reported at the caller's line.
local function refused(call, message)
	local ok, failure = pcall(call)
	helpers.assert_eq(ok, false, "expected: " .. message)
	local text = tostring(failure)
	helpers.assert_true(text:find("test_engine_ports_boundaries%.lua:%d+:") ~= nil,
		"the error must point at the caller: " .. text)
	helpers.assert_eq(text:sub(-#message - 2), ": " .. message)
end

helpers.describe("FileSystem port checks (engine-ports)", function()
	helpers.it("returns the checked owner itself", function()
		local owner = owner_of(REQUIRED)
		helpers.assert_true(rawequal(Ports.check("FileSystem", owner), owner))
	end)

	helpers.it("names an unknown port and a non-table owner", function()
		refused(function() local out = Ports.check("Clipboard", {}); return out end, "unknown port: Clipboard")
		refused(function() local out = Ports.check("FileSystem", "owner"); return out end, "FileSystem must be a table")
		refused(function() local out = Ports.check("FileSystem", nil); return out end, "FileSystem must be a table")
		refused(function() local out = Ports.check_capabilities("owner"); return out end, "FileSystem must be a table")
	end)

	helpers.it("lists every missing required method in order", function()
		refused(function() local out = Ports.check("FileSystem", {}); return out end,
			"FileSystem lacks: append, configuration_ports, delete, exists, read, read_with_status, write, "
				.. "write_if_unchanged, write_if_unchanged_admitted")
	end)

	helpers.it("offers nothing, one or every capability, sorted by name", function()
		helpers.assert_eq(Ports.check_capabilities({}), {})
		helpers.assert_eq(Ports.check_capabilities(owner_of({ "acquire_write_locks", "release_write_locks" })),
			{ "WriteLease" })
		helpers.assert_eq(Ports.check_capabilities(owner_of({ "remove_if_unchanged", "remove_if_unchanged_admitted",
			"remove_exact", "acquire_write_locks", "release_write_locks", "publication_receipt_view",
			"publication_receipt_chain_restore" })), { "ConditionalRemoval", "PublicationReceipts", "WriteLease" })
	end)

	helpers.it("refuses a capability offered by halves and names what it lacks", function()
		refused(function() local out = Ports.check_capabilities(owner_of({ "remove_exact" })); return out end,
			"ConditionalRemoval is offered by halves, it lacks: remove_if_unchanged, remove_if_unchanged_admitted")
	end)

	helpers.it("checks required methods before capabilities", function()
		local ok, failure = pcall(Ports.check_owner, owner_of({ "remove_exact" }))
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("FileSystem lacks: append", 1, true) ~= nil, tostring(failure))
		helpers.assert_eq(Ports.check_owner(owner_of(REQUIRED)), {})
	end)

	helpers.it("documents each method with the signature callers rely on", function()
		local signatures = {
			read = "read(path)", write = "write(path, content)", append = "append(path, content)",
			exists = "exists(path)", delete = "delete(path)", read_with_status = "read_with_status(path, on_error)",
			write_if_unchanged = "write_if_unchanged(path, content, expected, on_error)",
			write_if_unchanged_admitted = "write_if_unchanged_admitted(path, content, expected, on_error, admission)",
			configuration_ports = "configuration_ports()",
			remove_if_unchanged = "remove_if_unchanged(path, expected_source, on_error, admission)",
			remove_if_unchanged_admitted = "remove_if_unchanged_admitted(path, expected_source, on_error, admission)",
			remove_exact = "remove_exact(path)", acquire_write_locks = "acquire_write_locks(paths)",
			release_write_locks = "release_write_locks(group)",
			publication_receipt_view = "publication_receipt_view(receipt, path, expected, candidate, on_error)",
			publication_receipt_chain_restore = "publication_receipt_chain_restore(previous, forward, inverse)",
		}
		local seen = 0
		for _, family in ipairs({ Ports.CONTRACTS, Ports.CAPABILITIES }) do
			for _, contract in pairs(family) do
				for method, text in pairs(contract) do
					seen = seen + 1
					helpers.assert_eq(text:sub(1, #signatures[method]), signatures[method], method)
				end
			end
		end
		helpers.assert_eq(seen, 16)
	end)
end)
