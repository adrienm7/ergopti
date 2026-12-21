--- core/fs/adapters/storage.lua

--- ==============================================================================
--- MODULE: Storage Adapter (Linux)
--- DESCRIPTION:
--- Linux implementation of the Storage port contract defined in
--- static/ergopti_plus/_shared/core/ports/Storage.spec.js. Provides a key-value
--- persistent store backed by a JSON file under XDG_CONFIG_HOME
--- (~/.config/<app folder>/storage.json) so settings survive daemon restarts
--- and reboots without depending on D-Bus or gconf.
---
--- FEATURES & RATIONALE:
--- 1. XDG-compliant path: respects XDG_CONFIG_HOME so containerised environments
---    and users with non-standard home directories work out of the box.
--- 2. Atomic write: data is written to a per-process .tmp file then renamed so a crash during
---    a write never corrupts the main store.
--- 3. Lazy load: the JSON file is read only on the first call (or after reload),
---    keeping daemon startup fast.
--- 4. Fail-safe returns: every method returns a safe default on error.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local Shell  = require("core.process.adapters.shell_runner")
local NoReplaceMove = require("core.fs.engine.no_replace_move")

-- Shared pure-Lua JSON codec (single source of truth for all Lua drivers). The
-- bespoke encoder/decoder this replaces silently flattened nested tables and
-- dropped arrays on the decode path, corrupting any non-flat stored value
local json = require("core.text.engine.json")
local JSON_METHODS = {}
for _, name in ipairs({ "decode", "decode_lossless", "encode", "quote", "is_array", "is_null",
	"decode_root_object_source", "splice_root_object_source" }) do JSON_METHODS[name] = json[name] end

--- Admits the actual canonical codec instance and its original capabilities.
--- @return boolean current
local function owned_json_live()
	if not rawequal(package.loaded["core.text.engine.json"], json) then return false end
	for name, callback in pairs(JSON_METHODS) do
		if type(callback) ~= "function" or not rawequal(json[name], callback) then return false end
	end
	return type(json.decode_root_object_source) == "function" and type(json.splice_root_object_source) == "function"
end

local _owned_writer = nil

--- Resolves publication only after Storage has completed its boot ownership.
--- Eager Writer resolution softly loads i18n, whose native owner needs Storage.
--- @return table writer
local function owned_writer()
	if _owned_writer == nil then _owned_writer = require("core.text.engine.toml_codec.writer") end
	return _owned_writer
end

local _owned_inverse = nil

--- Resolves the existing exact inverse without reintroducing the boot cycle.
--- @return table inverse
local function owned_inverse()
	if _owned_inverse == nil then _owned_inverse = require("settings.engine.migration.file_inverse") end
	return _owned_inverse
end

local LOG = "core.fs.adapters.storage"
local ENOENT, EINVAL = 2, 22 -- Native Linux errno: absence and non-regular source.


-- ========================================
-- ========================================
-- ======= 1/ Path Resolution =============
-- ========================================
-- ========================================

local function _config_dir()
	-- The default configuration folder, never the ConfigDirPath override: the
	-- override itself is stored here, so the store must not move with it. The
	-- builds before the single folder name kept it in a second folder, which
	-- settings/engine/migration/legacy_folder_migration.lua moves here once at boot.
	local ConfigPaths = require("settings.engine.paths")
	return ConfigPaths.default_config_dir() .. "/"
end

local _STORE_PATH = _config_dir() .. "storage.json"
-- Named after this process (pid and kernel start tick): a stage a killed
-- daemon left never blocks this one, and core/lifecycle/engine/stage_owner.lua reaps it at
-- start (CFD-1); a foreign file under this name still refuses the write.
local _TMP_PATH   = require("core.lifecycle.engine.stage_owner").stage_path(_STORE_PATH)
local _CORRUPT_PATH = _STORE_PATH .. ".corrupt"


-- ========================================
-- ========================================
-- ======= 2/ Internal State ==============
-- ========================================
-- ========================================

local _cache = nil   -- in-memory copy of the store; nil until first load
local _load_blocked = false
local _recovery = nil


local _owned_io_busy = false
local _ordinary_commit_busy = false
local _ordinary_debt = nil
local settle_ordinary_debt -- Public entry points must capture this local owner.
local _owned_file_debt = nil
local _owned_effect_paths = {}

--- Linux public keys are strings in its physical JSON object.
--- @param key string
--- @return boolean valid
local function owned_logical_key(key) return type(key) == "string" and key ~= "" end

-- The owned-alias gates, receipt authority and finalization shared with the
-- other Lua driver; capture, publish and restore below stay native.
local Owned = require("core.fs.engine.storage_owned")
local NativePath = require("core.fs.engine.native_path")
local TableUtil = require("core.text.engine.table_util")
local SystemCommands = require("core.process.engine.system_commands")
local _owned = Owned.new({
	name = "core.fs.adapters.storage", module = M, logical_key = owned_logical_key, logger = Logger, log = LOG,
	-- An ordinary commit in flight, or its unsettled debt, refuses owned work;
	-- a replaced JSON codec refuses every receipt.
	admit = function() return not (_ordinary_commit_busy or (_ordinary_debt and not settle_ordinary_debt())) end,
	quiet = function() return not _ordinary_commit_busy end,
	live = owned_json_live,
})
local owned_copy, owned_equal, owned_cell_equal = Owned.copy, Owned.equal, Owned.cell_equal
local _owned_gates, _owned_aliases, _owned_generations, _owned_receipts =
	_owned.gates, _owned.aliases, _owned.generations, _owned.receipts
local owned_alias_list, owned_authority, owned_updates, owned_live, owned_methods, owned_guard =
	_owned.alias_list, _owned.authority, _owned.updates, _owned.live, _owned.methods, _owned.guard
M.acquire_owned, M.release_owned = _owned.acquire, _owned.release
M.pending_owned, M.forget_owned = _owned.pending, _owned.forget


-- ========================================
-- ========================================
-- ======= 3/ Persistence Helpers =========
-- ========================================
-- ========================================

--- Closes a file and normalises Lua's protected-call return shape.
--- @param fh file*
--- @return boolean
local function _close(fh)
	local ok, closed = pcall(fh.close, fh)
	return ok and closed == true
end

--- Finds a recovery path without overwriting an older corrupt-store backup.
--- @return string|nil Unoccupied path, or nil when absence cannot be proven.
local function _next_recovery_path()
	local candidate = _CORRUPT_PATH
	local suffix = 0
	while true do
		-- Opening is not an existence probe: FIFO endpoints block and dangling
		-- links look absent. Skip known occupied special paths without following
		-- them; keep ordinary-file read refusals conservative as before.
		local path = Shell.quote(candidate)
		local query = "if test -L " .. path .. " || { test -e " .. path .. " && test ! -f " .. path
			.. "; }; then printf special; else printf ordinary; fi"
		local queried, inspected, kind = pcall(Shell.exec_checked, query)
		if not queried or inspected ~= true or (kind ~= "special" and kind ~= "ordinary") then return nil end
		if kind == "ordinary" then
			-- The candidate may change after the advisory shell inspection. Pin
			-- and classify its descriptor so a substituted FIFO cannot block.
			local ok, fh, _, errno = pcall(require("core.fs.engine.regular_file_reader").open_source, candidate)
			if not ok then return nil end
			if not fh then
				if errno == ENOENT then return candidate end
				if errno ~= EINVAL then return nil end
			elseif not _close(fh) then return nil end
		end
		suffix = suffix + 1
		candidate = _CORRUPT_PATH .. "." .. suffix
	end
end

--- Preserves malformed store bytes before a new empty store may be created.
--- @param reason string Stable recovery reason.
local function _preserve_corrupt_store(reason)
	local recovery_path = _next_recovery_path()
	local ok, renamed = false, false
	while recovery_path do
		local failure
		ok, renamed, failure = pcall(NoReplaceMove.move, _STORE_PATH, recovery_path)
		if not ok or renamed == true or failure ~= "EEXIST" then break end
		-- Inspection is advisory: another writer can claim this name before the
		-- native move. Reinspect without replacing any concurrently created inode.
		recovery_path = _next_recovery_path()
	end
	if ok and renamed == true then
		_recovery = { reason = reason, path = recovery_path, preserved = true }
		Logger.error(LOG, "Corrupt storage preserved at '%s'; starting with an empty store.", recovery_path)
		return
	end
	_recovery = { reason = reason, path = _STORE_PATH, preserved = false }
	_load_blocked = true
	Logger.error(LOG, "Corrupt storage could not be preserved; mutations are blocked.")
end

--- Loads the store from disk into _cache.
local function _load()
	local ok_open, fh, _, open_errno = pcall(require("core.fs.engine.regular_file_reader").open, _STORE_PATH)
	if not ok_open or not fh then
		_cache = {}
		if ok_open and open_errno == ENOENT then return end
		_load_blocked = true
		_recovery = { reason = "read_failed", path = _STORE_PATH, preserved = true }
		Logger.error(LOG, "Storage read could not start; original path retained and mutations blocked.")
		return
	end
	local read_ok, content = pcall(fh.read, fh, "*a")
	local close_ok = _close(fh)
	if not read_ok or type(content) ~= "string" or not close_ok then
		_cache = {}
		_load_blocked = true
		_recovery = { reason = "read_failed", path = _STORE_PATH, preserved = true }
		Logger.error(LOG, "Storage read did not commit; original file retained and mutations blocked.")
		return
	end
	local decode_ok, decoded = pcall(json.decode, content)
	-- Lua represents both JSON objects and arrays as tables. A root array is
	-- not this key-value store: the next object write would discard its entries.
	if decode_ok and type(decoded) == "table" and content:match("^%s*{") then
		_cache = decoded
		return
	end
	_cache = {}
	_preserve_corrupt_store("invalid_json")
end

--- Creates the staging inode exclusively and retains its original descriptor.
--- The native libuv descriptor gives the no-clobber boundary and the store's
--- 0600 mode on every runtime. LuaJIT without libuv forwards C11 wx to libc,
--- whose file takes the umask's mode: the shipped LuaJIT runtime published a
--- 0644 store that way (CFL-003). Stock Lua rejects that stdio mode.
--- @return file*|table|nil handle
local function _open_owned_temp()
	local ok, uv = pcall(require, "luv")
	if not ok or type(uv.fs_open) ~= "function" or type(uv.fs_write) ~= "function" or type(uv.fs_close) ~= "function" then
		if _VERSION == "Lua 5.1" then return io.open(_TMP_PATH, "wx") end
		return nil, "exclusive storage staging is unavailable"
	end
	local fd, err = uv.fs_open(_TMP_PATH, "wx", 384) -- Native 0600 permission bits.
	if not fd then return nil, err end
	return {
		write = function(_, bytes)
			local offset = 0
			while offset < #bytes do
				local written, failure = uv.fs_write(fd, bytes:sub(offset + 1), offset)
				if type(written) ~= "number" or written <= 0 or written > #bytes - offset then
					return nil, failure or "storage write did not commit"
				end
				offset = offset + written
			end
			return true
		end,
		close = function() return uv.fs_close(fd) end,
	}
end

--- Creates the native storage directory through the existing shell owner, private to
--- the user (0700): restart handoffs such as the pause marker and the relay cancel
--- marker sit beside the store and rely on no other user being able to write there.
--- A directory that already exists keeps its mode; only a created one is restricted.
--- @param directory string Captured destination's parent directory.
--- @return boolean prepared
local function prepare_config_dir(directory)
	return Shell.run(string.format(SystemCommands.path("mkdir") .. " -p -m 700 %s 2>/dev/null", Shell.quote(directory))) == true
end

--- Persists a staged cache to disk atomically.
--- @param staged table Candidate store that is not yet published in memory.
--- @param prepared table Private source payload, admission and native effect journal.
--- @return boolean
--- @return table|nil snapshot Owned representation of the persisted JSON.
local function _flush(staged, prepared)
	if type(staged) ~= "table" or type(prepared) ~= "table" or _load_blocked
		or type(prepared.payload) ~= "string" or type(prepared.admit) ~= "function" then return false end
	local payload = prepared.payload
	-- Own the same representation a subsequent process will read, rather than
	-- publishing caller tables whose later mutations bypass durable writes.
	local decode_ok, snapshot = pcall(json.decode, payload)
	if not decode_ok or type(snapshot) ~= "table" then
		Logger.error(LOG, "_flush(): store could not round-trip through JSON.")
		return false
	end
	local open_ok, fh = pcall(_open_owned_temp)
	if not open_ok or not fh then
		-- Create the directory only after a direct open proved it is needed. This
		-- keeps an already-existing directory independent of shell flavour while
		-- still requiring mkdir's exact result on a first write. The path comes
		-- from the environment and is quoted as one inert POSIX word.
		if not prepare_config_dir(_config_dir()) then
			Logger.error(LOG, "_flush(): configuration directory could not be created.")
			return false
		end
		open_ok, fh = pcall(_open_owned_temp)
	end
	if not open_ok or not fh then
		Logger.error(LOG, "_flush(): temporary file could not be opened.")
		return false
	end
	local write_ok, written = pcall(fh.write, fh, payload)
	if not write_ok or written == nil or written == false then
		_close(fh)
		pcall(os.remove, _TMP_PATH)
		Logger.error(LOG, "_flush(): temporary write did not commit.")
		return false
	end
	if not _close(fh) then
		pcall(os.remove, _TMP_PATH)
		Logger.error(LOG, "_flush(): temporary file could not be closed.")
		return false
	end
	local called, admitted = pcall(prepared.admit)
	if not called or admitted ~= true then
		pcall(os.remove, _TMP_PATH)
		return false
	end
	prepared.effect = nil -- Native rename may have a partial effect.
	local rename_ok, renamed = pcall(os.rename, _TMP_PATH, _STORE_PATH)
	if not rename_ok or renamed ~= true then
		pcall(os.remove, _TMP_PATH)
		Logger.error(LOG, "_flush(): atomic rename failed.")
		return false
	end
	prepared.effect = true
	return true, snapshot
end

--- Initialises the ordinary cache only while native recovery is permitted.
--- Cached reads stay read-only. A refused initialization leaves the cache unset,
--- so release and actual source repair can admit a later fresh ordinary read.
--- @param ordinary_init boolean|nil Private unclaimed ordinary bootstrap only.
--- @return boolean initialized
local function _ensure_loaded(ordinary_init)
	if _cache ~= nil then return true end
	if next(_owned_aliases) ~= nil or _ordinary_debt ~= nil or _owned_file_debt ~= nil
		or _owned_io_busy or (_ordinary_commit_busy and ordinary_init ~= true) then
		Logger.error(LOG, "Storage cache initialization refused while native ownership or cleanup is active.")
		return false
	end
	-- Reserve ordinary initialization through every actual read/recovery callback.
	-- An enclosing ordinary publisher keeps its own phase after this load.
	local enclosing_busy = _ordinary_commit_busy
	_ordinary_commit_busy = true
	local called, failure = pcall(_load)
	_ordinary_commit_busy = enclosing_busy
	if not called then error(failure, 0) end
	return true
end

--- Reads a pinned regular descriptor without choosing a source-kind policy.
--- @param path string
--- @return string|nil bytes
--- @return string status
local function regular_read_file(path)
	if type(path) ~= "string" or path == "" or path:find("\0", 1, true) then return nil, "error" end
	local called, handle, _, errno = pcall(require("core.fs.engine.regular_file_reader").open, path)
	if not called or not handle then return nil, called and errno == ENOENT and "absent" or "error" end
	local read, bytes = pcall(handle.read, handle, "*a")
	local closed = _close(handle)
	if read and type(bytes) == "string" and closed then return bytes, "ok" end
	return nil, "error"
end

--- Ordinary released mutations may replace a regular-file link's own inode.
--- A dangling link is not an absent source and remains refused.
--- @param path string
--- @return string|nil bytes
--- @return string status
local function released_read_file(path)
	local bytes, status = regular_read_file(path)
	if status ~= "absent" then return bytes, status end
	local queried, okay, kind = pcall(Shell.exec_checked,
		"if test -L " .. Shell.quote(path) .. "; then printf link; else printf ordinary; fi")
	return nil, queried and okay == true and kind == "ordinary" and "absent" or "error"
end

--- Reads only admitted regular native files, never recovering an invalid store.
--- Symlinks remain refused for a private cohort's source/inverse-kind contract.
--- @param path string
--- @return string|nil bytes
--- @return string status
local function owned_read_file(path)
	if type(path) ~= "string" or path == "" or path:find("\0", 1, true) then return nil, "error" end
	local queried, okay, kind = pcall(Shell.exec_checked,
		"if test -L " .. Shell.quote(path) .. "; then printf link; else printf ordinary; fi")
	if not queried or okay ~= true or kind ~= "ordinary" then return nil, "error" end
	return regular_read_file(path)
end

--- Compares exact decimal values without delegating identity to binary rounding.
--- Grammar admission stays with the existing JSON decoder; this is a receipt
--- comparison of validated numeric lexemes, not another document parser.
--- @param token string Valid JSON numeric token.
--- @return string|nil normalized
local function owned_decimal_identity(token)
	local mantissa, exponent = token:match("^([^eE]+)[eE]([+-]?%d+)$")
	mantissa, exponent = mantissa or token, exponent or "0"
	local sign = mantissa:sub(1, 1) == "-" and "-" or "+"
	if sign == "-" then mantissa = mantissa:sub(2) end
	local integer, fractional = mantissa:match("^(%d+)%.(%d+)$")
	integer, fractional = integer or mantissa, fractional or ""
	local digits = (integer .. fractional):gsub("^0+", "")
	if digits == "" then return sign .. "zero" end
	local power = tonumber(exponent)
	-- A bounded receipt cannot use a rounded exponent as its own identity.
	-- Nonzero enormous exponents cannot cancel a physically readable mantissa.
	if not power or power ~= power or math.abs(power) > 9007199254740991 then return nil end
	power = power - #fractional
	local suffix = digits:match("0+$") or ""
	if suffix ~= "" then digits, power = digits:sub(1, #digits - #suffix), power + #suffix end
	return sign .. digits .. ":" .. string.format("%.0f", power)
end

--- Checks only raw numeric receipts outside escaped JSON strings.
--- The existing decoder validates the complete object first. This bounded
--- lexical pass neither reads object members nor implements JSON grammar.
--- Unsupported precision remains untouched rather than becoming future data loss.
--- @param bytes string Valid complete JSON source.
--- @return boolean safe
local function owned_numeric_source_safe(bytes)
	local position, quoted = 1, false
	while position <= #bytes do
		local char = bytes:sub(position, position)
		if quoted then
			if char == "\\" then position = position + 2
			elseif char == '"' then quoted = false; position = position + 1
			else position = position + 1 end
		elseif char == '"' then quoted = true; position = position + 1
		elseif char == "-" or char:match("%d") then
			local start = position
			repeat position = position + 1 until position > #bytes or not bytes:sub(position, position):match("[%d.eE+-]")
			local token = bytes:sub(start, position - 1)
			local value = json.decode_lossless(token)
			if type(value) ~= "number" then return false end
			local encoded = json.encode(value)
			local original, candidate = owned_decimal_identity(token), owned_decimal_identity(encoded)
			if original == nil or original ~= candidate then return false end
			-- The published spelling must also keep its sign/precision when the
			-- next native process reads it (notably Lua5.4's integer negative zero).
			local reread = json.decode_lossless(encoded)
			if type(reread) ~= "number" or owned_decimal_identity(json.encode(reread)) ~= candidate then return false end
		else position = position + 1 end
	end
	return not quoted
end

--- Decodes one classified source without changing its admission policy.
--- @param read_file function Native source reader for this route.
--- @return table|nil source
--- @return table|nil document
local function store_source_from_reader(read_file)
	local bytes, status = read_file(_STORE_PATH)
	if not owned_json_live() then return nil end
	if status ~= "ok" and status ~= "absent" then return nil end
	local okay, document, proof = pcall(json.decode_root_object_source, status == "absent" and "{}" or bytes)
	if not okay or type(document) ~= "table" or type(proof) ~= "table" then return nil end
	return status == "absent" and { status = status } or { status = "ok", content = bytes }, document, proof
end

--- Reads the strict non-link source owned by a private cohort.
--- @return table|nil source
--- @return table|nil document
local function owned_store_source()
	return store_source_from_reader(owned_read_file)
end

--- Reads ordinary source whose regular-file link inode may be replaced.
--- @return table|nil source
--- @return table|nil document
local function released_store_source()
	return store_source_from_reader(released_read_file)
end

--- Keeps terminal native readback inside the same backing-file reentry guard.
--- @param read_source function Exact source reader captured by this route.
--- @return table|nil source
--- @return table|nil document
local function guarded_store_readback(read_source)
	if _owned_io_busy then return nil end
	_owned_io_busy = true
	local okay, source, document, proof = pcall(read_source)
	_owned_io_busy = false
	if okay then return source, document, proof end
	return nil
end

--- Keeps the private cohort's strict read policy through terminal readback.
--- @return table|nil source
--- @return table|nil document
local function owned_store_readback()
	return guarded_store_readback(owned_store_source)
end

--- Keeps ordinary link admission through refusal and post-rename readback.
--- @return table|nil source
--- @return table|nil document
local function released_store_readback()
	return guarded_store_readback(released_store_source)
end

--- Checks only cells whose original numeric values enter the owned inverse.
--- Foreign members are deleted through authentic canonical spans in a private
--- projection; their raw numeric tokens never need to survive Lua re-encoding.
--- @param keys table Captured aliases.
--- @param document table Strict actual document.
--- @param proof table Opaque canonical exact-source receipt.
--- @return boolean safe
local function owned_source_cells_safe(keys, document, proof)
	local retained, prune = {}, {}
	for _, key in ipairs(keys) do retained[key] = true end
	for key in pairs(document) do if not retained[key] then prune[key] = { present = false } end end
	local source = json.splice_root_object_source(proof, prune)
	return type(source) == "string" and owned_numeric_source_safe(source)
end

--- Projects exact document cells without aliasing the persistence snapshot.
--- @param keys table
--- @param document table
--- @return table cells
local function owned_document_cells(keys, document)
	local cells = {}
	for _, key in ipairs(keys) do
		cells[key] = { present = document[key] ~= nil, value = owned_copy(document[key]) }
	end
	return cells
end

--- Verifies owned cells and cooperating same-value generation receipts.
--- @param record table
--- @param document table
--- @return boolean current
local function owned_store_current(record, document, proof)
	if not owned_live(record) or not owned_source_cells_safe(record.keys, document, proof) then return false end
	local cells = owned_document_cells(record.keys, document)
	for _, key in ipairs(record.keys) do
		if not owned_cell_equal(cells[key], record.expected[key])
			or (_owned_generations[key] or 0) ~= record.generations[key] then return false end
	end
	return true
end

--- Serializes only an actual native publisher call, not an acquired cohort.
--- Foreign aliases remain writable between effects and during retained inverses.
--- @param callback function
--- @return boolean committed
--- @return any detail
--- @return any cleanup
local function owned_file_effect(callback, path)
	if _owned_effect_paths[path] or (path == _STORE_PATH and _owned_io_busy) then return false, "storage publication reentry" end
	_owned_effect_paths[path] = true
	if path == _STORE_PATH then _owned_io_busy = true end
	local okay, committed, detail, cleanup = pcall(callback)
	_owned_effect_paths[path] = nil
	if path == _STORE_PATH then _owned_io_busy = false end
	if not okay then return false, tostring(committed) end
	return committed == true, detail, cleanup
end

--- Uses the existing conditional publisher with nonblocking classified reads.
--- @param files table Actual native file adapter.
--- @return table adapter
local function owned_file_adapter(files)
	local publish, remove = files.write_if_unchanged, files.delete
	return { read_with_status = owned_read_file,
		write_if_unchanged = function(path, bytes, expected)
			return owned_file_effect(function() return publish(path, bytes, expected) end, path)
		end,
		delete = function(path)
			return owned_file_effect(function() return remove(path) end, path)
		end }
end

--- Publishes the same legacy cache projection a subsequent ordinary load reads.
--- @param source table
local function owned_cache_source(source)
	_cache = source.status == "absent" and {} or assert(json.decode(source.content))
end

--- Captures actual storage bytes before any legacy recovery or runtime effect.
--- @param owner table
--- @return table|nil receipt
--- @return table|nil cells Detached actual native present/value cells.
function M.capture_owned(owner)
	if _ordinary_commit_busy or (_ordinary_debt and not settle_ordinary_debt()) then return nil end
	local gate = _owned_gates[owner]
	if not rawequal(package.loaded["core.fs.adapters.storage"], M) or not gate or gate.busy or gate.debt ~= nil or _load_blocked then return nil end
	-- A JIT-retained guard closure must not keep the native owner alive after
	-- refusal or finalization. Only the receipt journal owns it after capture.
	local owner_box = { owner }
	local captured, cells = owned_guard(gate, function()
		local identity = { methods = owned_methods() }
		local source, document, proof = owned_store_source()
		if not source or not owned_live(identity) or not owned_source_cells_safe(gate.keys, document, proof) then return nil end
		local snapshot, generations = owned_document_cells(gate.keys, document), {}
		for _, key in ipairs(gate.keys) do generations[key] = _owned_generations[key] or 0 end
		gate.sequence = gate.sequence + 1
		local token = {}
		_owned_receipts[token] = { owner = owner_box[1], keys = owned_copy(gate.keys), snapshot = snapshot,
			expected = owned_copy(snapshot), generations = generations, epoch = gate.epoch,
			sequence = gate.sequence, pending = false, methods = identity.methods, original = source }
		owned_cache_source(source)
		return token, owned_copy(snapshot)
	end)
	owner_box[1] = nil
	return type(captured) == "table" and captured or nil, cells
end

--- Settles actual publication cleanup before comparing or compensating effects.
--- @param record table
--- @return boolean settled
local function owned_storage_settle(record)
	if record.backup then
		if owned_writer().retry_publication_cleanup(record.backup) ~= true then return false end

	end
	if record.forward and owned_inverse().settle_publication(record.forward) ~= true then
		_owned_file_debt = record; return false
	end
	if rawequal(_owned_file_debt, record) and (not record.inverse or (record.inverse.inverse_receipt == nil
		and record.inverse.removal_cleanup == nil)) then _owned_file_debt = nil end
	return true
end

--- Publishes an owned JSON projection through existing source-conditional I/O.
--- Foreign aliases come from the latest actual document and remain unmodified.
--- @param owner table
--- @param receipt table
--- @param updates table Alias to present/value cell.
--- @param backup_path string Unoccupied verified backup destination.
--- @param files table Classified conditional native file adapter.
--- @return boolean published
function M.publish_owned(owner, receipt, updates, backup_path, files)
	local gate, record = owned_authority(owner, receipt, true)
	if not gate then return false end
	local detached = owned_updates(owner, updates)
	if not detached or type(backup_path) ~= "string" or backup_path == "" or backup_path == _STORE_PATH
		or backup_path:find("\0", 1, true) or type(files) ~= "table"
		or type(files.write_if_unchanged) ~= "function" or type(files.delete) ~= "function" then return false end
	return owned_guard(gate, function()
		local source, document, proof = owned_store_source()
		if not source or not owned_store_current(record, document, proof) then return false end
		-- Normalize update values through the same lossless JSON identities used
		-- for the actual source, after strict validation ruled out silent losses.
		for _, cell in pairs(detached) do if cell.present then cell.value = json.decode_lossless(assert(json.encode(cell.value))) end end
		local candidate, candidate_document, candidate_proof = json.splice_root_object_source(proof, detached)
		if not candidate or not owned_source_cells_safe(record.keys, candidate_document, candidate_proof) then return false end
		if source.status == "absent" then
			-- First owned publication needs the same directory admission as an
			-- ordinary write. Serialize preparation as a same-file native effect.
			local publish, remove = files.write_if_unchanged, files.delete
			local prepared = owned_file_effect(function()
				return prepare_config_dir(NativePath.dirname(_STORE_PATH))
			end, _STORE_PATH)
			if prepared ~= true or not rawequal(files.write_if_unchanged, publish)
				or not rawequal(files.delete, remove) then return false end
			-- A native preparation callback may publish a successor or withdraw
			-- authority. Never adopt it as this already-admitted source.
			local current, current_document, current_proof = owned_store_source()
			if not current or not owned_store_current(record, current_document, current_proof)
				or current.status ~= source.status or current.content ~= source.content
				or not rawequal(files.write_if_unchanged, publish) or not rawequal(files.delete, remove) then return false end
		end
		record.used, record.files, record.updates = true, owned_file_adapter(files), detached
		record.file_owner, record.file_methods = files, { write_if_unchanged = files.write_if_unchanged, delete = files.delete }
		record.before, record.candidate = source, candidate
		local backup = assert(json.encode({ format = "ergopti-owned-storage-v1", source = source, cells = record.snapshot }))
		record.backup = { path = backup_path, content = backup }
		record.pending, gate.debt = true, record
		local backed, _, cleanup = owned_writer().publish_if_unchanged(backup_path, backup, record.files, { status = "absent" })
		record.backup.publication_cleanup = type(cleanup) == "function" and cleanup or nil
		record.backup.publication_effect = backed == true
		if not owned_storage_settle(record) then return false end
		if backed ~= true then record.pending, gate.debt = false, nil; return false end
		local backup_bytes, backup_status = owned_writer().read_classified(backup_path, record.files)
		if backup_status ~= "ok" or backup_bytes ~= backup then record.pending, gate.debt = false, nil; return false end
		local latest, latest_document, latest_proof = owned_store_source()
		if not latest or not owned_store_current(record, latest_document, latest_proof) or latest.status ~= source.status
			or latest.content ~= source.content then record.pending, gate.debt = false, nil; return false end
		-- Retain compensation authority before invoking the actual publisher: a
		-- false acknowledgement may still need native cleanup/readback resolution.
		record.forward = { path = _STORE_PATH, source = source, candidate = candidate }
		local written, _, forward_cleanup = owned_writer().publish_if_unchanged(_STORE_PATH, candidate, record.files, source)
		record.forward.publication_cleanup = type(forward_cleanup) == "function" and forward_cleanup or nil
		if record.forward.publication_cleanup then _owned_file_debt = record end
		record.forward.publication_effect = written == true
		if not owned_storage_settle(record) then return false end
		local observed, observed_document, observed_proof = owned_store_readback()
		if not observed then return false end
		if observed.status == "ok" and observed.content == candidate then
			record.effect = true
			record.expected = owned_document_cells(record.keys, candidate_document)
			owned_cache_source(observed)
		elseif observed.status == source.status and observed.content == source.content then
			record.effect = false
			record.pending, gate.debt = false, nil
			return false
		else return false end
		if written ~= true or not owned_store_current(record, observed_document, observed_proof) then return false end
		for key in pairs(detached) do
			_owned_generations[key] = (_owned_generations[key] or 0) + 1
			record.generations[key] = _owned_generations[key]
		end
		record.committed, record.pending, gate.debt = true, false, nil
		return true
	end)
end

--- Restores only owned cells through the existing exact native file inverse.
--- An untouched complete source is restored byte-for-byte, including absence;
--- when foreign aliases changed, their latest values and JSON kinds survive.
--- @param owner table
--- @param receipt table
--- @return boolean restored
function M.restore_owned(owner, receipt)
	local gate, record = owned_authority(owner, receipt, false)
	if not gate then return false end
	return owned_guard(gate, function()
		if record.restored then return true end
		if record.forward and record.effect ~= false then record.pending, gate.debt = true, record end
		if not owned_storage_settle(record) then return false end
		if not record.forward then record.restored, record.pending, gate.debt = true, false, nil; return true end
		local current, document, proof = owned_store_source()
		if not current or not owned_live(record) then return false end
		if record.effect == nil then
			if current.status == record.before.status and current.content == record.before.content then
				record.restored, record.pending, gate.debt = true, false, nil; return true
			end
			if current.status ~= "ok" or current.content ~= record.candidate then return false end
			record.expected = owned_document_cells(record.keys, document)
			record.effect = true
		end
		if record.effect == false then record.restored, record.pending, gate.debt = true, false, nil; return true end
		if record.inverse == nil then
			if not owned_store_current(record, document, proof) then return false end
			local inverse_cells = {}
			for key in pairs(record.updates) do inverse_cells[key] = record.snapshot[key] end
			local restored_source, restored_document = json.splice_root_object_source(proof, inverse_cells)
			if not restored_source then return false end
			local target
			if current.content == record.candidate then target = record.before
			elseif record.original.status == "absent" and next(restored_document) == nil then target = { status = "absent" }
			else target = { status = "ok", content = restored_source } end
			record.inverse = { path = _STORE_PATH, source = target, candidate = current.content, verify_absence = true }
		end
		record.pending, gate.debt = true, record
		if not owned_live(record) then return false end
		if not record.inverse_effect and owned_inverse().restore(record.inverse, record.files) ~= true then
			if record.inverse.inverse_receipt ~= nil or record.inverse.removal_cleanup ~= nil then _owned_file_debt = record end
			return false
		end
		record.inverse_effect = true
		if rawequal(_owned_file_debt, record) then _owned_file_debt = nil end
		local observed, observed_document = owned_store_readback()
		local target = record.inverse.source
		if not observed or not owned_live(record) or observed.status ~= target.status or observed.content ~= target.content then return false end
		for _, key in ipairs(record.keys) do
			if not owned_cell_equal(owned_document_cells(record.keys, observed_document)[key], record.snapshot[key]) then return false end
		end
		for key in pairs(record.updates) do _owned_generations[key] = (_owned_generations[key] or 0) + 1 end
		owned_cache_source(observed)
		record.restored, record.pending, gate.debt = true, false, nil
		return true
	end)
end

--- Verifies the same ordinary publisher and touched-alias ownership/generation.
--- @param record table Private pending intent.
--- @return boolean current
local function ordinary_live(record)
	if not owned_live(record) or not rawequal(package.loaded["core.fs.adapters.file_system"], record.file_owner)
		or not rawequal(package.loaded["core.text.engine.toml_codec.writer"], record.writer_owner) then return false end
	if not rawequal(record.readback, owned_store_readback) and not rawequal(record.readback, released_store_readback) then return false end
	for name, callback in pairs(record.writer_methods) do
		if not rawequal(record.writer_owner[name], callback) then return false end
	end
	for key, generation in pairs(record.generations) do
		if (_owned_generations[key] or 0) ~= generation
			or not rawequal(_owned_aliases[key], record.alias_owners[key].value) then return false end
	end
	return true
end

--- Publishes an acknowledged sample exactly once, without replaying native IO.
--- @param record table
--- @param source table Classified actual current bytes.
--- @param outcome string ack, no_effect, or superseded.
local function ordinary_retire(record, source, outcome)
	owned_cache_source(source)
	if outcome ~= "no_effect" then
		for key in pairs(record.updates) do _owned_generations[key] = (_owned_generations[key] or 0) + 1 end
	end
	record.outcome = outcome
	_ordinary_debt = nil
end

--- Settles only the retained native terminal, then classifies current source.
--- Foreign successors remain intact: a proven terminal retires the old intent
--- with false ACK, rather than republishing or automatically compensating it.
--- @param record table Exact current private ordinary intent.
--- @return boolean terminal
local function settle_ordinary_record(record)
	if not rawequal(_ordinary_debt, record) or not ordinary_live(record) then return false end
	if record.publication_cleanup ~= nil then
		local settled = record.writer_methods.retry_publication_cleanup(record)
		if settled ~= true or not ordinary_live(record) or not rawequal(_ordinary_debt, record) then return false end
	end
	local source = record.readback()
	if not source or not ordinary_live(record) or not rawequal(_ordinary_debt, record) then return false end
	if source.status == "ok" and source.content == record.candidate then
		if record.publication_effect ~= true then return false end
		ordinary_retire(record, source, "ack")
	elseif source.status == record.before.status and source.content == record.before.content then
		if record.publication_effect == true then
			ordinary_retire(record, source, "superseded")
		else ordinary_retire(record, source, "no_effect") end
	else
		-- Exact native effect/cleanup receipt is required to retire an intent
		-- whose source was externally replaced. A missing ACK cannot infer it.
		if type(record.publication_effect) ~= "boolean" then return false end
		ordinary_retire(record, source, "superseded")
	end
	return true
end

--- Attempts a pending terminal under the same actual-effect reentry fence.
--- @return boolean terminal No new publication occurs here.
settle_ordinary_debt = function()
	if _ordinary_commit_busy or _owned_io_busy or _owned_file_debt ~= nil then return false end
	if _ordinary_debt == nil then return true end
	_ordinary_commit_busy = true
	local okay, terminal = pcall(settle_ordinary_record, _ordinary_debt)
	_ordinary_commit_busy = false
	return okay and terminal == true
end

--- Compares an explicit retry with the detached originally requested cells.
--- @param record table
--- @param updates table
--- @return boolean same
local function ordinary_same_request(record, updates)
	if not ordinary_live(record) then return false end
	local source, model = json.splice_root_object_source(record.proof, updates)
	if not source then return false end
	for key, cell in pairs(record.updates) do
		local wanted = updates[key]
		if type(wanted) ~= "table" or wanted.present ~= cell.present
			or (cell.present and not owned_equal(model[key], cell.value)) then return false end
	end
	for key in pairs(updates) do if record.updates[key] == nil then return false end end
	return true
end

--- Publishes explicit foreign cells and retains every native pending terminal.
--- Held aliases remain untouched; a settled retry never repeats accepted IO.
--- @param updates table Explicit root-member cells.
--- @return boolean committed Strict ACK for this caller's explicit intent.
local function owned_foreign_commit(updates)
	if _owned_io_busy or _ordinary_commit_busy or _owned_file_debt ~= nil or _load_blocked then return false end
	if _ordinary_debt ~= nil then
		local previous = _ordinary_debt
		_ordinary_commit_busy = true
		local called, same = pcall(ordinary_same_request, previous, updates)
		local settled, terminal = pcall(settle_ordinary_record, previous)
		_ordinary_commit_busy = false
		if not settled or terminal ~= true then return false end
		if previous.outcome == "ack" then return called and same == true end
		if previous.outcome ~= "no_effect" then return false end
		-- Proven refusal before publication permits this new explicit attempt.
	end
	_ordinary_commit_busy = true
	local okay, result = pcall(function()
		local identity = { methods = owned_methods() }
		local source, _, proof = owned_store_source()
		if not source or not owned_live(identity) then return false end
		local payload, model = json.splice_root_object_source(proof, updates)
		if not payload then return false end
		local native, writer = require("core.fs.adapters.file_system"), owned_writer()
		local record = { methods = identity.methods, file_owner = native, writer_owner = writer,
			writer_methods = { publish_if_unchanged = writer.publish_if_unchanged, retry_publication_cleanup = writer.retry_publication_cleanup },
			file_methods = { write_if_unchanged = native.write_if_unchanged, delete = native.delete },
			readback = owned_store_readback, before = source, proof = proof, candidate = payload, updates = {}, generations = {}, alias_owners = {} }
		for key, cell in pairs(updates) do
			if _owned_aliases[key] ~= nil then return false end
			record.updates[key] = { present = cell.present }
			if cell.present then record.updates[key].value = owned_copy(model[key]) end
			record.generations[key] = _owned_generations[key] or 0
			record.alias_owners[key] = { value = _owned_aliases[key] }
		end
		local files = owned_file_adapter(native)
		local publish = files.write_if_unchanged
		files.write_if_unchanged = function(...)
			if not ordinary_live(record) then return false, "ordinary publication owner changed" end
			return publish(...)
		end
		if not ordinary_live(record) then return false end
		_ordinary_debt = record -- Retain authority before an actual native effect.
		local written, _, cleanup = record.writer_methods.publish_if_unchanged(_STORE_PATH, payload, files, source)
		record.publication_cleanup = type(cleanup) == "function" and cleanup or nil
		record.publication_effect = written == true and true or nil
		if not settle_ordinary_record(record) then return false end
		return record.outcome == "ack"
	end)
	_ordinary_commit_busy = false
	return okay and result == true
end


-- =========================================
--- Publishes explicit released aliases from the latest strict source spans.
--- Native temporary-inode write/close/rename and their exact receipts remain the
--- ordinary publisher. Source checks are advisory preconditions, not OS CAS.
--- @param updates table|nil Explicit root cells; nil only for clear_all.
--- @param clear_all boolean|nil Explicit whole-store deletion.
--- @return boolean committed
local function released_source_commit(updates, clear_all, expected)
	if _owned_io_busy or _ordinary_commit_busy or _owned_file_debt ~= nil or next(_owned_aliases) ~= nil then return false end
	if expected and _ordinary_debt ~= nil then return false end
	if _ordinary_debt ~= nil then
		local previous = _ordinary_debt
		_ordinary_commit_busy = true
		local retry_updates = updates or {}
		if clear_all == true and previous.clear_all == true then retry_updates = previous.updates end
		local called, same = pcall(ordinary_same_request, previous, retry_updates)
		local settled, terminal = pcall(settle_ordinary_record, previous)
		_ordinary_commit_busy = false
		if not settled or terminal ~= true then return false end
		if previous.outcome == "ack" then return called and same == true and (clear_all == true) == (previous.clear_all == true) end
		if previous.outcome ~= "no_effect" then return false end
	end
	_ordinary_commit_busy = true
	local okay, result = pcall(function()
		if _ensure_loaded(true) ~= true then return false end -- Private unclaimed bootstrap; no held debt.
		if _load_blocked then return false end
		local identity = { methods = owned_methods() }
		local source, document, proof = released_store_source()
		if not source or not owned_live(identity) then return false end
		if expected and (not owned_live(expected) or not owned_source_cells_safe({ expected.key }, document, proof)
			or not owned_cell_equal(owned_document_cells({ expected.key }, document)[expected.key], expected.cell)
			or (_owned_generations[expected.key] or 0) ~= expected.generation) then return false end
		if clear_all then
			updates = {}
			for key in pairs(document) do updates[key] = { present = false } end
		end
		local payload, model = json.splice_root_object_source(proof, updates)
		if not payload then return false end
		local native, writer = require("core.fs.adapters.file_system"), owned_writer()
		local record = { methods = identity.methods, file_owner = native, writer_owner = writer,
			writer_methods = { publish_if_unchanged = writer.publish_if_unchanged, retry_publication_cleanup = writer.retry_publication_cleanup },
			file_methods = { write_if_unchanged = native.write_if_unchanged, delete = native.delete },
			readback = released_store_readback, before = source, proof = proof, candidate = payload, updates = {}, generations = {}, alias_owners = {}, clear_all = clear_all == true }
		for key, cell in pairs(updates) do
			record.updates[key] = { present = cell.present }
			if cell.present then record.updates[key].value = owned_copy(model[key]) end
			record.generations[key], record.alias_owners[key] = _owned_generations[key] or 0, { value = _owned_aliases[key] }
		end
		if not ordinary_live(record) or next(_owned_aliases) ~= nil then return false end
		-- A deletion which is already absent retains its established no-write
		-- success, while refreshing the actual current cache and generations.
		local only_absent = true
		for key, cell in pairs(updates) do if cell.present or document[key] ~= nil then only_absent = false end end
		if only_absent then ordinary_retire(record, source, "ack"); return true end
		_ordinary_debt = record
		local function admit()
			if not ordinary_live(record) or next(_owned_aliases) ~= nil then return false end
			local current = record.readback()
			return current ~= nil and ordinary_live(record) and next(_owned_aliases) == nil
				and current.status == source.status and current.content == source.content
		end
		local prepared = { payload = payload, admit = admit, effect = false }
		local written = _flush(model, prepared)
		record.publication_effect = prepared.effect
		if not settle_ordinary_record(record) then return false end
		if record.outcome == "ack" and clear_all then
			local count = TableUtil.count(document)
			Logger.debug(LOG, "clear(): removed %d key(s).", count)
		end
		return written == true and record.outcome == "ack"
	end)
	_ordinary_commit_busy = false
	return okay and result == true
end

-- A modal edit needs a fresh physical cell and a one-shot authority to compare
-- it with the source used by the ordinary conditional publisher after the dialog.
local _string_edit_receipts = setmetatable({}, { __mode = "k" })

--- Captures a fresh setting cell for a later string replacement.
--- @param key string
--- @return any value
--- @return table|nil receipt nil if the source or value cannot be admitted.
function M.capture_string_edit(key)
	if type(key) ~= "string" or key == "" or _owned_io_busy or _ordinary_commit_busy
		or _ordinary_debt ~= nil or _owned_file_debt ~= nil or next(_owned_aliases) ~= nil
		or _load_blocked or not rawequal(package.loaded["core.fs.adapters.storage"], M) then return nil end
	local identity = { methods = owned_methods() }
	local source, document, proof = released_store_readback()
	if not source or not owned_live(identity) or not owned_source_cells_safe({ key }, document, proof) then return nil end
	-- Do not run legacy recovery after a dialog if an external writer has since
	-- produced malformed bytes: the captured source already initializes safely.
	if _cache == nil then owned_cache_source(source) end
	local cell = owned_document_cells({ key }, document)[key]
	local receipt = {}
	_string_edit_receipts[receipt] = { key = key, cell = cell, methods = identity.methods, generation = _owned_generations[key] or 0 }
	return owned_copy(cell.value), receipt
end

--- Publishes a string only while its captured cell remains admitted.
--- @param receipt table Opaque receipt from capture_string_edit.
--- @param value string
--- @return boolean committed
function M.commit_string_edit(receipt, value)
	if type(receipt) ~= "table" then return false end
	local expected = _string_edit_receipts[receipt]
	_string_edit_receipts[receipt] = nil
	if not expected or type(value) ~= "string" or not rawequal(package.loaded["core.fs.adapters.storage"], M) then return false end
	return released_source_commit({ [expected.key] = { present = true, value = value } }, false, expected)
end

-- =========================================
-- ======= 4/ Adapter Methods ==============
-- =========================================
-- =========================================

--- Stores a value under the given key in the persistent store.
--- @param key string
--- @param value any Scalar or nested table value.
--- @return boolean True on success, false on error.
function M.set(key, value)
	local alias = tostring(key)
	if _owned_aliases[alias] ~= nil or _owned_io_busy or _ordinary_commit_busy or _owned_file_debt ~= nil then return false end
	local committed
	local held = next(_owned_aliases) ~= nil
	if held then committed = owned_foreign_commit({ [alias] = value == nil and { present = false } or { present = true, value = value } })
	else committed = released_source_commit({ [alias] = value == nil and { present = false } or { present = true, value = value } }) end
	return committed == true
end

--- Stores several top-level values in one durable rename transaction.
--- @param values table Map of storage keys to values.
--- @param deletions table|nil Dense list of keys removed in the same publication.
--- @return boolean
function M.set_many(values, deletions)
	if type(values) ~= "table" or _owned_io_busy or _ordinary_commit_busy or _owned_file_debt ~= nil then return false end
	local removed = {}
	if deletions ~= nil then
		if type(deletions) ~= "table" or getmetatable(deletions) ~= nil then return false end
		if next(deletions) ~= nil then removed = owned_alias_list(deletions); if not removed then return false end end
	end
	local updates = {}
	for key, value in pairs(values) do updates[tostring(key)] = { present = true, value = value } end
	for _, key in ipairs(removed) do
		if updates[key] ~= nil then return false end
		updates[key] = { present = false }
	end
	for key in pairs(updates) do if _owned_aliases[key] ~= nil then return false end end
	local committed
	local held = next(_owned_aliases) ~= nil
	if held then committed = owned_foreign_commit(updates)
	else committed = released_source_commit(updates) end
	return committed == true
end

--- Reads the value stored under the given key.
--- @param key string
--- @param default_value any Returned when no value is stored.
--- @return any
function M.get(key, default_value)
	if _ensure_loaded() ~= true then return default_value end
	local ok, result = pcall(function()
		local value = _cache[tostring(key)]
		-- Native settings backends return values, not mutable cache ownership.
		if type(value) == "table" then return json.decode(json.encode(value)) end
		return value
	end)
	if not ok then
		Logger.error(LOG, "get(): failed to read key '%s' — %s", tostring(key), tostring(result))
		return default_value
	end
	if result == nil then return default_value end
	return result
end

--- Reads a key while distinguishing absence from an unavailable store.
function M.read_exact(key)
	local loaded, ready = pcall(_ensure_loaded)
	if not loaded or ready ~= true then return false, nil end
	local ok, value = pcall(function()
		local stored = _cache[tostring(key)]
		if type(stored) == "table" then return json.decode(json.encode(stored)) end
		return stored
	end)
	if not ok then
		Logger.error(LOG, "read_exact(): failed to read key '%s'.", tostring(key))
		return false, nil
	end
	return true, value
end

--- Deletes the entry for the given key from the persistent store.
--- @param key string
--- @return boolean True on success, including an already-absent key.
function M.delete(key)
	local storage_key = tostring(key)
	if _owned_aliases[storage_key] ~= nil or _owned_io_busy or _ordinary_commit_busy or _owned_file_debt ~= nil then return false end
	if next(_owned_aliases) ~= nil then
		local committed = owned_foreign_commit({ [storage_key] = { present = false } })
		return committed == true
	end
	return released_source_commit({ [storage_key] = { present = false } })
end

--- Reports whether a value is currently stored under the given key.
--- @param key string
--- @return boolean
function M.has(key)
	if _ensure_loaded() ~= true then return false end
	local ok, result = pcall(function()
		return _cache[tostring(key)] ~= nil
	end)
	if not ok then
		Logger.error(LOG, "has(): failed to probe key '%s' — %s", tostring(key), tostring(result))
		return false
	end
	return result == true
end

--- The file the store persists to, for the configuration backup that copies
--- it with the configuration folder (updater/engine/config_backup.lua).
--- @return string Absolute path.
function M.path()
	return _STORE_PATH
end

--- Returns all keys currently present in the persistent store.
--- @return table Array of key strings.
function M.keys()
	if _ensure_loaded() ~= true then return {} end
	local ok, result = pcall(function()
		local arr = {}
		for k in pairs(_cache) do arr[#arr + 1] = k end
		return arr
	end)
	if not ok then
		Logger.error(LOG, "keys(): failed to retrieve key list — %s", tostring(result))
		return {}
	end
	return type(result) == "table" and result or {}
end

--- Deletes every key currently present in the persistent store.
--- @return boolean True when all entries have been removed without error.
function M.clear()
	if next(_owned_aliases) ~= nil or _owned_io_busy or _ordinary_commit_busy or _owned_file_debt ~= nil then return false end
	return released_source_commit(nil, true)
end

--- Returns recovery metadata after a corrupt or incomplete store read.
--- @return table|nil { reason, path, preserved }
function M.recovery_status()
	if not _recovery then return nil end
	return {
		reason = _recovery.reason,
		path = _recovery.path,
		preserved = _recovery.preserved,
	}
end

return M
