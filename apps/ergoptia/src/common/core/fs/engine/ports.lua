--- common/core/fs/engine/ports.lua

--- ==============================================================================
--- MODULE: FileSystem Port Spec — Lease and Atomic Write
--- DESCRIPTION:
--- What a driver's file-system owner (core/fs/adapters/file_system.lua) must offer
--- besides the five plain operations that FileSystem.spec.js pins by arity: the
--- classified read, the publication that refuses a source that changed since it
--- was read, the optional conditional removal, the write lease and the
--- publication receipts. The configuration migration, the writers and the
--- recovery journals call these by name; a missing one used to surface as a
--- nil call deep inside a transaction.
---
--- FEATURES & RATIONALE:
--- 1. Required methods (FileSystem) and optional capabilities (ConditionalRemoval,
---    WriteLease, PublicationReceipts) are listed with the signature callers
---    rely on. `check` raises on a missing required method; `check_capabilities`
---    raises on a capability offered by halves, because a caller that finds the
---    first method assumes the second.
--- 2. The atomic write is a contract, not a mechanism: macOS publishes under
---    cooperative write locks and a receipt chain; Linux publishes through
---    toml_codec.writer inside the single-threaded daemon, so it holds no lease
---    and issues no receipt. Absence is a capability the caller branches on.
--- 3. Windows cannot load this file: {tools.codegen}/app/codegen-file-system-ports.cjs
---    projects the method names for its owner (core/fs/adapters/file_system.ahk), which
---    checks itself against them when it loads.
---
--- Pinned by file_system_ports_contract (corpus file_system/port_vectors.json)
--- and by the real owners of the three drivers.
--- ==============================================================================

local TableUtil = require("core.text.engine.table_util")

local M = {}

--- Methods every owner offers, each with the signature callers rely on.
M.CONTRACTS = {
	FileSystem = {
		-- Exact bytes, nil on any failure.
		read = "read(path) -> string|nil",
		-- Replaces the file.
		write = "write(path, content) -> boolean",
		-- Creates the file when it is missing.
		append = "append(path, content) -> boolean",
		-- Metadata only, no readable stream needed.
		exists = "exists(path) -> boolean",
		-- True when removed or already absent.
		delete = "delete(path) -> boolean",
		-- A classified source (present, absent, unreadable) the publication can
		-- later be conditioned on.
		read_with_status = "read_with_status(path, on_error) -> content|nil, status, detail",
		-- Atomic replacement, refused when the file no longer matches the
		-- classified `expected` source.
		write_if_unchanged = "write_if_unchanged(path, content, expected, on_error) -> committed, detail",
		-- The same publication with a final logical admission checked just before commit.
		write_if_unchanged_admitted = "write_if_unchanged_admitted(path, content, expected, on_error, admission) -> committed, detail",
		-- The owner's own method identities, without IO.
		configuration_ports = "configuration_ports() -> owner, reader, writer, publisher, remover, ...",
	},
}

--- Optional capabilities: an owner offers every method of one, or none.
M.CAPABILITIES = {
	ConditionalRemoval = {
		remove_if_unchanged = "remove_if_unchanged(path, expected_source, on_error, admission) -> removed, detail",
		-- The removal with a final logical admission.
		remove_if_unchanged_admitted = "remove_if_unchanged_admitted(path, expected_source, on_error, admission) -> removed, detail",
		-- Removes only the exact file it classified.
		remove_exact = "remove_exact(path) -> removed, detail",
	},
	WriteLease = {
		-- A lease on every path, or on none of them.
		acquire_write_locks = "acquire_write_locks(paths) -> group|nil, acquired|err",
		-- Returns a lease; the lock file stays.
		release_write_locks = "release_write_locks(group) -> boolean",
	},
	PublicationReceipts = {
		-- Reads an opaque receipt the owner issued.
		publication_receipt_view = "publication_receipt_view(receipt, path, expected, candidate, on_error) -> view|nil",
		-- The exact rename-inverse lineage of a publication.
		publication_receipt_chain_restore = "publication_receipt_chain_restore(previous, forward, inverse) -> receipt|nil",
	},
}

local function missing_methods(contract, owner)
	local missing = {}
	for method in pairs(contract) do
		if type(owner[method]) ~= "function" then missing[#missing + 1] = method end
	end
	table.sort(missing)
	return missing
end




-- =================================
-- =================================
-- ======= 1/ Public API ===========
-- =================================
-- =================================

--- Checks that an owner offers every required method.
--- @param port_name string "FileSystem".
--- @param owner table The driver's file-system owner.
--- @return table owner The same owner, for chaining.
function M.check(port_name, owner)
	local contract = M.CONTRACTS[port_name]
	if contract == nil then error("unknown port: " .. tostring(port_name), 2) end
	if type(owner) ~= "table" then error(port_name .. " must be a table", 2) end
	local missing = missing_methods(contract, owner)
	if #missing > 0 then error(port_name .. " lacks: " .. table.concat(missing, ", "), 2) end
	return owner
end

--- Names the optional capabilities an owner offers completely, and refuses one
--- it offers by halves.
--- @param owner table The driver's file-system owner.
--- @return string[] offered Sorted capability names.
function M.check_capabilities(owner)
	if type(owner) ~= "table" then error("FileSystem must be a table", 2) end
	local offered = {}
	for name, contract in pairs(M.CAPABILITIES) do
		local missing = missing_methods(contract, owner)
		if #missing == 0 then
			offered[name] = true
		elseif #missing < TableUtil.count(contract) then
			error(name .. " is offered by halves, it lacks: " .. table.concat(missing, ", "), 2)
		end
	end
	return TableUtil.sorted_keys(offered)
end

--- Checks an owner completely: required methods, then capabilities.
--- @param owner table The driver's file-system owner.
--- @return string[] offered The capabilities it offers.
function M.check_owner(owner)
	M.check("FileSystem", owner)
	return M.check_capabilities(owner)
end

return M
