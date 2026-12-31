--- updater/engine/config_backup.lua

--- ==============================================================================
--- MODULE: Configuration Backup (macOS)
--- DESCRIPTION:
--- Binds the shared configuration backup owner (common/updater/engine/
--- config_backup.lua, assembled by config_backup/binding.lua) to this driver: the configuration folder of
--- settings/engine/paths.lua and file ports over the FileSystem adapter's
--- classified reads, create-only writes and compare-and-publish. The Versions
--- window backs the configuration up through it before installing a release,
--- and restores a backup through it.
---
--- FEATURES & RATIONALE:
--- 1. One rule set: the extensions, the excluded folders and the names come
---    from the config_backup block of common/updater/data/defaults.json.
--- 2. A link to a folder is neither followed nor copied (it could loop); a link
---    to a file is copied through its target.
--- 3. The remote API entries are configuration Windows backs up (its
---    api_entries.json sits in the configuration folder) and Linux too (its
---    api_keys.json), but this driver keeps them in hs.settings: they are backed
---    up as api_entries.json through a native port and written back on restore.
---    Each key is a Keychain reference there, never the key itself. The rest of
---    hs.settings is runtime state (boot and reload markers, ports, lease tokens,
---    the WPM pill's position) or a mirror config.toml restores (the LLM
---    generation values menu_state resyncs), so it is not copied.
--- ==============================================================================

local M = {}

local Logger      = require("core.logger.engine.logger")
local Paths       = require("core.fs.engine.paths")
local ConfigPaths = require("settings.engine.paths")
local FsDir       = require("core.fs.engine.dir")
local FileSystem  = require("core.fs.adapters.file_system")
local JsonCodec   = require("core.fs.adapters.json_codec")
local Binding     = require("updater.engine.config_backup.binding")
local Storage     = require("core.fs.adapters.storage")
local Json        = require("core.text.engine.json")

local LOG = "updater.engine.config_backup.core"

-- Test seam: replaces the owner options' ports (io, clock, roots).
M._overrides = nil





-- ==============================
-- ==============================
-- ======= 1/ File Ports ========
-- ==============================
-- ==============================

--- Classifies one folder entry.
--- @param path string
--- @return string|nil kind "file", "dir" or "other"; nil when the link target is unknowable
--- @return string|nil error Why the link target cannot be classified
local function classify(path)
	local status, attributes = FileSystem.path_status(path)
	if status == "absent" then return "other" end
	if status ~= "present" or type(attributes) ~= "table" or type(attributes.mode) ~= "string" then
		return nil, "cannot classify " .. path
	end
	if attributes.mode == "directory" then return "dir" end
	if attributes.mode == "file" then return "file" end
	if attributes.mode == "link" then
		-- A link to a folder could lead back up the tree: it is reported, never walked.
		-- Only a regular file is read: opening a FIFO, a socket or a device node can
		-- block forever, so those targets are "other". A dangling link holds no
		-- configuration and is "other" too, so it never fails the snapshot; a denied
		-- or looping target may hide configuration, so it refuses the listing.
		local target_status, target = FileSystem.followed_mode(path)
		if target_status == "present" then return target == "file" and "file" or "other" end
		if target_status == "absent" then return "other" end
		return nil, string.format("cannot classify %s: %s", path, tostring(target or target_status))
	end
	return "other"
end

--- Lists one folder.
--- @param dir string
--- @return table|nil entries
--- @return string|nil error "absent" for a folder that does not exist
local function list(dir)
	local status, detail = FileSystem.directory_status(dir)
	if status == "absent" then return nil, "absent" end
	if status ~= "present" then return nil, tostring(detail) end
	local names, listed, err = FsDir.try_entries(dir)
	if listed ~= true then return nil, tostring(err) end
	local entries = {}
	for _, name in ipairs(names) do
		if name ~= "." and name ~= ".." then
			local kind, refusal = classify((dir:gsub("/+$", "")) .. "/" .. name)
			if kind == nil then return nil, refusal end
			entries[#entries + 1] = { name = name, kind = kind }
		end
	end
	return entries
end

--- The production file ports of the owner.
--- @return table
local function file_ports()
	return {
		list = list,
		directory_status = FileSystem.directory_status,
		directory_identity = function(path)
			local attrs, status, detail = FileSystem.classify_no_follow(path)
			if status ~= "ok" or type(attrs) ~= "table" or attrs.mode ~= "directory" then
				return nil, detail or status or "not a directory"
			end
			return { dev = attrs.dev, ino = attrs.ino }
		end,
		read = function(path)
			-- The folder of the backups is only made with the first one: on a new Mac it is
			-- missing at each start, which is no error
			local content, status, detail = FileSystem.read_optional(path)
			if status == "ok" then return content end
			if status == "absent" then return nil, "absent" end
			return nil, tostring(detail or status)
		end,
		make_dir = function(path)
			if ConfigPaths.ensure_dir(path) == true then return true end
			return nil, "cannot create the folder"
		end,
		make_dir_exclusive = function(path)
			if not hs or not hs.fs or type(hs.fs.mkdir) ~= "function" then return nil, "mkdir unavailable" end
			local ok, created, err = pcall(hs.fs.mkdir, path)
			if ok and created == true then return true end
			return nil, tostring(ok and err or created)
		end,
		create = function(path, content)
			local created, status, detail = FileSystem.create_if_absent(path, content)
			if created == true then return true end
			return nil, tostring(detail or status)
		end,
		replace = function(path, content)
			local current, status, detail = FileSystem.read_with_status(path)
			if status ~= "ok" and status ~= "absent" then return nil, tostring(detail or status) end
			return FileSystem.write_if_unchanged(path, content, { status = status, content = current })
		end,
		remove = function(path) return FileSystem.remove_exact(path) end,
	}
end

--- Wall-clock time of a backup, in UTC.
--- @return table { stamp, iso }
local function clock()
	local now = os.time()
	return { stamp = os.date("!%Y%m%d-%H%M%S", now), iso = os.date("!%Y-%m-%dT%H:%M:%SZ", now) }
end





-- ==============================
-- ==============================
-- ======= 2/ The Owner =========
-- ==============================
-- ==============================

--- Reads the shared updater defaults the backup rules come from.
--- @return table|nil defaults
--- @return string|nil error
local function read_defaults()
	local path = Paths.shared("updater/data/defaults.json")
	local raw = type(path) == "string" and FileSystem.read(path) or nil
	if type(raw) ~= "string" then return nil, "the shared updater defaults are unreadable" end
	local decoded, decode_err = JsonCodec.decode(raw)
	if decoded == nil then return nil, tostring(decode_err or "the shared updater defaults are not JSON") end
	return decoded
end

-- The hs.settings key of the remote API entries (ai/engine/init.lua
-- API_STATE_KEY; test_config_backup_api_entries pins the two together).
M.API_STATE_KEY = "llm_api_state_v1"

-- The name the API entries carry in a backup, Windows' file name.
local API_ENTRIES_NAME = "api_entries.json"

--- The native port of the remote API entries: their hs.settings value as
--- canonical JSON (the shared encoder sorts keys, so a read-back compares).
--- @return table port { read, replace, remove }
function M._api_entries_port()
	local port = {}
	function port.read()
		local ok, value = Storage.read_exact(M.API_STATE_KEY)
		if ok ~= true then return nil, "the API entries could not be read from hs.settings" end
		if value == nil then return nil, "absent" end
		local encoded = Json.encode(value)
		if type(encoded) ~= "string" then return nil, "the API entries cannot be written as JSON" end
		return encoded
	end
	function port.replace(content)
		local decoded_ok, value = pcall(Json.decode, content)
		if not decoded_ok or type(value) ~= "table" then return nil, "the backed-up API entries are not JSON" end
		if Storage.set(M.API_STATE_KEY, value) ~= true then return nil, "hs.settings refused the API entries" end
		return true
	end
	function port.remove()
		if Storage.delete_exact(M.API_STATE_KEY) ~= true then return nil, M.API_STATE_KEY end
		return true
	end
	return port
end

--- The roots of this driver: the configuration folder, and the remote API
--- entries this driver keeps in hs.settings (feature 3).
--- @return table|nil roots
--- @return string|nil reason
--- @return string|nil log_text
local function default_roots()
	local config_dir = ConfigPaths.get_config_dir()
	if type(config_dir) ~= "string" or config_dir:sub(1, 1) ~= "/" then
		return nil, "configuration folder unknown",
			"Configuration backup refused: the configuration folder is unknown."
	end
	return {
		{ id = "config", dir = config_dir },
		{ id = "api_entries", name = API_ENTRIES_NAME, port = M._api_entries_port() },
		-- Their places belong to this Mac, so they are not in the configuration folder,
		-- which may be shared between computers.
		{ id = "desktop_widgets", file = require("widgets.adapters.widget_file").path() },
	}
end

local _binding = Binding.new({
	logger = Logger,
	log = LOG,
	system = "macos",
	defaults = read_defaults,
	json = { encode = JsonCodec.encode, decode = JsonCodec.decode },
	file_ports = file_ports,
	clock = clock,
	default_roots = default_roots,
	overrides = function() return M._overrides end,
})

--- Builds the owner over the current configuration folder. It is built per
--- use: the folder can move while the driver runs (the paths editor).
--- @return table|nil owner
--- @return string|nil error
function M.owner() return _binding.owner() end

--- Undoes a restore the driver did not finish, before anything reads the settings.
function M.recover()
	local config_dir = ConfigPaths.get_config_dir()
	if type(config_dir) == "string" and config_dir:sub(1, 1) == "/" then _binding.recover(config_dir) end
end

--- Tells the user once that recover() undid a cut restore.
function M.tell_undone()
	_binding.tell_undone(function(key)
		return require("core.ui.engine.notifications").notify(require("core.i18n.engine.i18n").get(key), nil, "warning")
	end)
end

M._list = list
M._default_roots = default_roots

return M
