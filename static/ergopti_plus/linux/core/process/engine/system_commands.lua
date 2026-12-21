--- core/process/engine/system_commands.lua

--- ==============================================================================
--- MODULE: Trusted System Command Resolver (Linux)
--- DESCRIPTION:
--- Names every external program the Linux driver runs by an absolute path
--- found in root-owned system folders, never through the user's PATH
--- (decision-absolute-command-paths, Linux resolver of 2026-12-20). A user's
--- aliases, ~/.local/bin, Homebrew or a coreutils replacement named ls, rm or
--- find must never change what the daemon runs. Literal /usr/bin paths are not
--- enough here: NixOS has no /usr/bin or /bin tools, and its package wrapper
--- puts the tools of the Nix store on PATH.
---
--- FEATURES & RATIONALE:
--- 1. Trusted folders only: /usr/bin, /bin, /usr/sbin, /sbin,
---    /run/current-system/sw/bin and /run/wrappers/bin, in that order, then the
---    /nix/store folders the Nix wrapper put on PATH (the store is root-owned
---    and read-only). No other PATH entry is ever read.
--- 2. Every candidate is checked on its resolved path: a regular executable
---    file in a trusted folder or in the Nix store, owned by root and not
---    writable by its group or others, inside a folder that is root-owned and
---    not group- or other-writable. A link pointing anywhere else is refused.
--- 3. Looked up once: the first request for a name resolves and caches it for
---    the process, so a later PATH change cannot move it.
--- 4. Fail fast: path() logs an error and throws when a program is missing; a
---    capability probe asks has(), which logs nothing. There is no fallback to
---    a bare name.
--- 5. Explicit ownership: init() takes the file-system ports once and refuses
---    a second call; resolve() refuses to run before it.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")
local NativePath = require("core.fs.engine.native_path")

local LOG = "core.process.engine.system_commands"

--- Root-owned folders searched, in order, before the Nix store.
M.TRUSTED_DIRS = {
	"/usr/bin", "/bin", "/usr/sbin", "/sbin", "/run/current-system/sw/bin", "/run/wrappers/bin",
}

--- Prefix of the Nix store, whose wrapper-provided bin folders are trusted.
M.NIX_STORE = "/nix/store/"

-- Group- and other-write permission bits.
local GROUP_OTHER_WRITE = 18 -- 0o022
-- Any execute permission bit.
local ANY_EXECUTE = 73 -- 0o111

-- The ports init() received; nil until then.
local _deps = nil
-- Name → { path } or { reason }, filled once per name.
local _cache = {}

--- Whether a bit mask intersects a mode.
--- @param mode number
--- @param mask number
--- @return boolean
local function has_bits(mode, mask)
	local bit = 1
	while bit <= mask do
		if mask % (bit * 2) >= bit and mode % (bit * 2) >= bit then return true end
		bit = bit * 2
	end
	return false
end

--- Whether a resolved path lies in a trusted folder or in the Nix store.
--- @param real string Resolved absolute path.
--- @return boolean
local function trusted_location(real)
	if real:sub(1, #M.NIX_STORE) == M.NIX_STORE then return true end
	local dir = NativePath.dirname(real)
	for _, trusted in ipairs(M.TRUSTED_DIRS) do
		if dir == trusted then return true end
	end
	-- /run/wrappers/bin points into its own root-owned wrappers folder.
	return dir ~= nil and dir:match("^/run/wrappers/wrappers%.[%w]+$") ~= nil
end

--- Whether a stat result is root-owned and not writable by group or others.
--- @param stat table|nil
--- @return boolean
local function root_guarded(stat)
	return type(stat) == "table" and stat.uid == 0 and type(stat.mode) == "number"
		and not has_bits(stat.mode, GROUP_OTHER_WRITE)
end

--- The folders to search: the trusted ones, then the Nix store entries of PATH.
--- @return table dirs
local function search_dirs()
	local dirs = {}
	for _, dir in ipairs(M.TRUSTED_DIRS) do dirs[#dirs + 1] = dir end
	local path = _deps.getenv("PATH")
	if type(path) == "string" then
		for entry in (path .. ":"):gmatch("(.-):") do
			if entry:sub(1, #M.NIX_STORE) == M.NIX_STORE and entry:match("^/nix/store/[^/]+/s?bin$") then
				dirs[#dirs + 1] = entry
			end
		end
	end
	return dirs
end

--- Checks one candidate path.
--- @param candidate string dir .. "/" .. name
--- @return string|nil real Resolved path when trusted.
--- @return string|nil reason Why it was refused, when it exists.
local function check(candidate)
	local real = _deps.realpath(candidate)
	if type(real) ~= "string" then return nil, nil end
	if not trusted_location(real) then return nil, "resolves outside the trusted folders (" .. real .. ")" end
	if not real:match("^[%w/._+%-]+$") then return nil, "has an unsafe resolved path (" .. real .. ")" end
	local stat = _deps.stat(real)
	if type(stat) ~= "table" or stat.type ~= "file" then return nil, "is not a regular file" end
	if not root_guarded(stat) then return nil, "is not root-owned or is group/other-writable" end
	if not has_bits(stat.mode, ANY_EXECUTE) then return nil, "is not executable" end
	if not root_guarded(_deps.stat(NativePath.dirname(real))) then
		return nil, "lies in a folder that is not root-owned or is group/other-writable"
	end
	return real, nil
end

--- Takes the file-system ports once.
--- @param deps table { realpath(path) -> string|nil, stat(path) -> {type, uid, mode}|nil, getenv(name) -> string|nil }
function M.init(deps)
	if _deps ~= nil then error("system_commands.init called twice", 2) end
	if type(deps) ~= "table" then error("system_commands.init: deps must be a table", 2) end
	for _, field in ipairs({ "realpath", "stat", "getenv" }) do
		if type(deps[field]) ~= "function" then error("system_commands.init: " .. field .. " must be a function", 2) end
	end
	_deps = deps
end

--- Resolves a program name once; later calls answer from the cache.
--- @param name string Program name, such as "xdotool".
--- @return string|nil path Absolute resolved path.
--- @return string|nil reason Why no trusted copy exists.
function M.resolve(name)
	if _deps == nil then error("system_commands.resolve called before init()", 2) end
	if type(name) ~= "string" or not name:match("^[%w][%w._+%-]*$") then
		error("system_commands.resolve: invalid program name " .. tostring(name), 2)
	end
	local cached = _cache[name]
	if cached == nil then
		local refusals = {}
		for _, dir in ipairs(search_dirs()) do
			local real, reason = check(dir .. "/" .. name)
			if real then cached = { path = real }; break end
			if reason then refusals[#refusals + 1] = dir .. "/" .. name .. " " .. reason end
		end
		if cached == nil then
			cached = { reason = #refusals > 0 and table.concat(refusals, "; ")
				or "not found in the trusted system folders" }
		end
		_cache[name] = cached
	end
	return cached.path, cached.reason
end

--- Whether a trusted copy of a program exists: a capability probe, silent.
--- @param name string
--- @return boolean
function M.has(name)
	return (M.resolve(name)) ~= nil
end

--- The absolute path of a program, or a logged error that stops the caller.
--- @param name string
--- @return string path
function M.path(name)
	local path, reason = M.resolve(name)
	if path == nil then
		Logger.error(LOG, "The program '%s' has no trusted copy: %s.", name, tostring(reason))
		error("system_commands: no trusted " .. name .. ": " .. tostring(reason), 2)
	end
	return path
end

--- The production ports, over libuv.
--- @return table deps
function M.production_deps()
	local luv = require("luv")
	return {
		realpath = function(path) return (luv.fs_realpath(path)) end,
		stat = function(path)
			local stat = luv.fs_stat(path)
			if type(stat) ~= "table" then return nil end
			return { type = stat.type, uid = stat.uid, mode = stat.mode }
		end,
		getenv = os.getenv,
	}
end

--- Test seam: forgets the ports and the cache.
function M._reset()
	_deps, _cache = nil, {}
end

return M
