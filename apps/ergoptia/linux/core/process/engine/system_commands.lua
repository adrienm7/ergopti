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
---    not group- or other-writable. A trusted folder's link may also lead into
---    a distribution program tree (/usr/lib, /usr/lib64, /usr/libexec): Ubuntu's
---    Rust coreutils link /usr/bin/mkdir to /usr/lib/cargo/bin/coreutils/mkdir.
---    There every folder from the file's own up to / must be root-owned and not
---    group- or other-writable. A link pointing anywhere else is refused.
--- 3. Looked up once: the first request for a name resolves and caches it for
---    the process, so a later PATH change cannot move it.
--- 4. Fail fast: path() logs an error and throws when a program is missing; a
---    capability probe asks has(), which logs nothing. There is no fallback to
---    a bare name.
--- 5. Explicit ownership: init() takes the file-system ports once and refuses
---    a second call; resolve() refuses to run before it.
--- 6. Inside a Flatpak sandbox (/.flatpak-info present) the runtime and the
---    application are read-only bind mounts whose owners the sandbox remaps,
---    so ownership proves nothing there. The rule then is: /app/bin, then
---    /usr/bin, a resolved file inside /app or /usr, on a mount that
---    /proc/self/mountinfo reports read-only, executable and not writable by
---    its group or others. init() logs which rule admits programs.
--- 7. A multi-call program picks its applet from the name it was started by:
---    Alpine's /bin/mktemp is a link to /bin/busybox, which started as
---    /bin/busybox runs no mktemp at all. When the resolved file's name differs
---    from the program's and the trusted folder's link points straight at it,
---    in a root-owned folder, the link is the answer. Any other renaming chain
---    (Debian's /usr/bin/awk through /etc/alternatives to mawk) keeps the
---    resolved file, which names its own program.
--- 8. A shell text kept as a constant names its programs « @{grim} »; fill()
---    answers them when the command runs, since a module that resolved them as
---    it loads would stop the daemon on a machine without that optional tool.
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

--- Distribution trees a trusted folder's link may resolve into, each folder
--- of the chain up to / then checked (Ubuntu's Rust coreutils live in
--- /usr/lib/cargo/bin/coreutils).
M.SYSTEM_PROGRAM_TREES = { "/usr/lib/", "/usr/lib64/", "/usr/libexec/" }

--- The folders searched, in order, inside a Flatpak sandbox.
M.FLATPAK_DIRS = { "/app/bin", "/usr/bin" }

--- The roots a program resolved inside a Flatpak sandbox must stay under.
M.FLATPAK_ROOTS = { "/app/", "/usr/" }

--- The file whose presence marks a Flatpak sandbox.
M.FLATPAK_INFO = "/.flatpak-info"

--- The mount table read inside a Flatpak sandbox.
M.MOUNTINFO = "/proc/self/mountinfo"

--- The rule names init() logs.
M.RULE_ROOT_OWNED, M.RULE_FLATPAK = "root-owned system folders", "Flatpak read-only mounts"

--- Never exists: the shell reports a missing program fill() names there as
--- « not found » (exit 127), and a cascade (`grim … || maim …`) goes on.
M.ABSENT_DIR = "/nonexistent"

-- Group- and other-write permission bits.
local GROUP_OTHER_WRITE = 18 -- 0o022
-- Any execute permission bit.
local ANY_EXECUTE = 73 -- 0o111

-- The ports init() received; nil until then.
local _deps = nil
-- Name → { path } or { reason }, filled once per name.
local _cache = {}
-- The rule init() chose: M.RULE_ROOT_OWNED or M.RULE_FLATPAK.
local _rule = nil
-- Mount point → read-only flag, parsed once inside a Flatpak sandbox; false when unreadable.
local _mounts = nil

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

--- Whether a resolved path lies in a distribution program tree.
--- @param real string Resolved absolute path.
--- @return boolean
local function in_program_tree(real)
	for _, tree in ipairs(M.SYSTEM_PROGRAM_TREES) do
		if real:sub(1, #tree) == tree then return true end
	end
	return false
end

--- Whether a resolved path lies in a trusted folder, the Nix store or a
--- distribution program tree.
--- @param real string Resolved absolute path.
--- @return boolean
local function trusted_location(real)
	if real:sub(1, #M.NIX_STORE) == M.NIX_STORE then return true end
	if in_program_tree(real) then return true end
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
	if _rule == M.RULE_FLATPAK then return M.FLATPAK_DIRS end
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

--- Parses the mount table once: mount point → whether it is read-only.
--- @return table|false mounts False when the table cannot be read.
local function mounts()
	if _mounts ~= nil then return _mounts end
	local text = _deps.read_file(M.MOUNTINFO)
	if type(text) ~= "string" or text == "" then
		_mounts = false
		return _mounts
	end
	local parsed = {}
	for line in text:gmatch("[^\n]+") do
		-- id parent major:minor root mount-point options ...
		local point, options = line:match("^%S+ %S+ %S+ %S+ (%S+) (%S+)")
		if point then
			local read_only = false
			for option in (options .. ","):gmatch("([^,]*),") do
				if option == "ro" then read_only = true end
			end
			-- A later line for the same point is the mount on top. A point the
			-- table escapes (a space, \040) never covers a path the safe-path
			-- check admits, so it needs no decoding.
			parsed[point] = read_only
		end
	end
	_mounts = parsed
	return _mounts
end

--- Whether the mount holding a resolved path is read-only.
--- @param real string
--- @return boolean|nil read_only Nil when the mount table cannot be read.
local function on_read_only_mount(real)
	local table_of = mounts()
	if table_of == false then return nil end
	local best, read_only = -1, false
	for point, flag in pairs(table_of) do
		local covers = point == "/" or real == point or real:sub(1, #point + 1) == point .. "/"
		if covers and #point > best then best, read_only = #point, flag end
	end
	return best >= 0 and read_only
end

--- Checks one candidate path inside a Flatpak sandbox.
--- @param candidate string dir .. "/" .. name
--- @return string|nil real Resolved path when trusted.
--- @return string|nil reason Why it was refused, when it exists.
local function check_flatpak(candidate)
	local real = _deps.realpath(candidate)
	if type(real) ~= "string" then return nil, nil end
	local inside = false
	for _, root in ipairs(M.FLATPAK_ROOTS) do
		if real:sub(1, #root) == root then inside = true end
	end
	if not inside then return nil, "resolves outside /app and /usr (" .. real .. ")" end
	if not real:match("^[%w/._+%-]+$") then return nil, "has an unsafe resolved path (" .. real .. ")" end
	local stat = _deps.stat(real)
	if type(stat) ~= "table" or stat.type ~= "file" then return nil, "is not a regular file" end
	if type(stat.mode) ~= "number" or has_bits(stat.mode, GROUP_OTHER_WRITE) then
		return nil, "is group/other-writable"
	end
	if not has_bits(stat.mode, ANY_EXECUTE) then return nil, "is not executable" end
	local read_only = on_read_only_mount(real)
	if read_only == nil then return nil, "lies on a mount the unreadable " .. M.MOUNTINFO .. " cannot vouch for" end
	if not read_only then return nil, "lies on a writable mount" end
	return real, nil
end

--- Checks one resolved program file.
--- @param real string Resolved absolute path.
--- @return boolean admitted
--- @return string|nil reason Why it was refused.
local function check_real(real)
	if not trusted_location(real) then return false, "resolves outside the trusted folders (" .. real .. ")" end
	if not real:match("^[%w/._+%-]+$") then return false, "has an unsafe resolved path (" .. real .. ")" end
	local stat = _deps.stat(real)
	if type(stat) ~= "table" or stat.type ~= "file" then return false, "is not a regular file" end
	if not root_guarded(stat) then return false, "is not root-owned or is group/other-writable" end
	if not has_bits(stat.mode, ANY_EXECUTE) then return false, "is not executable" end
	-- A program tree is deeper than one folder: any folder of the chain a user
	-- could write would let that user swap the program.
	local whole_chain = in_program_tree(real)
	local dir = NativePath.dirname(real)
	while dir ~= nil do
		local folder = dir == "" and "/" or dir
		if not root_guarded(_deps.stat(folder)) then
			return false, "lies in a folder that is not root-owned or is group/other-writable (" .. folder .. ")"
		end
		dir = whole_chain and dir ~= "" and NativePath.dirname(dir) or nil
	end
	return true, nil
end

--- Joins a link's target to the link's folder, folding "." and "..".
--- @param folder string Absolute folder of the link.
--- @param target string The link's text.
--- @return string path
local function join_link(folder, target)
	local parts = {}
	local whole = target:sub(1, 1) == "/" and target or (folder .. "/" .. target)
	for part in whole:gmatch("[^/]+") do
		if part == ".." then parts[#parts] = nil
		elseif part ~= "." then parts[#parts + 1] = part end
	end
	return "/" .. table.concat(parts, "/")
end

--- The trusted folder's own link to a multi-call program, when that is what
--- names the applet (FEATURES 7): the resolved file has another name, and the
--- link, in a root-owned folder, points straight at it.
--- @param candidate string dir .. "/" .. name
--- @param real string The admitted resolved path.
--- @return string|nil link The link to start, nil when the resolved file is the answer.
--- @return string|nil reason Why a direct link that a user could change is refused.
local function multi_call_link(candidate, real)
	if NativePath.basename(real) == NativePath.basename(candidate) then return nil, nil end
	local target = _deps.readlink(candidate)
	if type(target) ~= "string" or target == "" then return nil, nil end
	local folder = NativePath.dirname(candidate)
	if join_link(folder, target) ~= real then return nil, nil end
	if not root_guarded(_deps.stat(folder)) then
		return nil, "names its applet through a link in a folder that is not root-owned or is group/other-writable ("
			.. folder .. ")"
	end
	return candidate, nil
end

--- Checks one candidate path.
--- @param candidate string dir .. "/" .. name
--- @return string|nil path The program to start when trusted: its resolved file, or the link that names a multi-call applet.
--- @return string|nil reason Why it was refused, when it exists.
local function check(candidate)
	local real = _deps.realpath(candidate)
	if type(real) ~= "string" then return nil, nil end
	local admitted, reason = check_real(real)
	if not admitted then return nil, reason end
	local link, refusal = multi_call_link(candidate, real)
	if refusal then return nil, refusal end
	return link or real, nil
end

--- Takes the file-system ports once.
--- @param deps table { realpath(path) -> string|nil, readlink(path) -> string|nil,
---   stat(path) -> {type, uid, mode}|nil, getenv(name) -> string|nil, read_file(path) -> string|nil }
function M.init(deps)
	if _deps ~= nil then error("system_commands.init called twice", 2) end
	if type(deps) ~= "table" then error("system_commands.init: deps must be a table", 2) end
	for _, field in ipairs({ "realpath", "readlink", "stat", "getenv", "read_file" }) do
		if type(deps[field]) ~= "function" then error("system_commands.init: " .. field .. " must be a function", 2) end
	end
	_deps = deps
	local info = deps.stat(M.FLATPAK_INFO)
	_rule = (type(info) == "table" and info.type == "file") and M.RULE_FLATPAK or M.RULE_ROOT_OWNED
	Logger.info(LOG, "Programs resolve through the %s rule.", _rule)
end

--- The rule init() chose, nil before it.
--- @return string|nil
function M.rule()
	return _rule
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
			local real, reason = (_rule == M.RULE_FLATPAK and check_flatpak or check)(dir .. "/" .. name)
			if real then
				cached = { path = real }
				Logger.debug(LOG, "%s resolves to %s (%s rule).", name, real, _rule)
				break
			end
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

--- Names the programs of a constant shell text by their trusted paths. Only the
--- driver's own texts go through it, before any user value is added to them.
--- @param text string A shell text whose programs are written « @{name} ».
--- @return string command The text to run, a missing program named in ABSENT_DIR.
function M.fill(text)
	local command = text:gsub("@{([%w][%w._+%-]*)}", function(name)
		return (M.resolve(name)) or (M.ABSENT_DIR .. "/" .. name)
	end)
	if command:find("@{", 1, true) then error("system_commands.fill: malformed program marker in " .. text, 2) end
	return command
end

--- The native ports over luv, when the runtime has it.
--- @param luv table
--- @return table ports { realpath, readlink, stat }
local function luv_ports(luv)
	local fs_realpath, fs_readlink, fs_stat = luv.fs_realpath, luv.fs_readlink, luv.fs_stat
	return {
		realpath = function(path) return (fs_realpath(path)) end,
		readlink = function(path) return (fs_readlink(path)) end,
		stat = function(path)
			local stat = fs_stat(path)
			if type(stat) ~= "table" then return nil end
			return { type = stat.type, uid = stat.uid, mode = stat.mode }
		end,
	}
end

--- The native ports over LuaJIT's FFI: realpath(3), readlink(2) and statx(2), whose fixed
--- 256-byte record is independent of libc's per-architecture struct stat.
--- @param ffi table
--- @return table|nil ports { realpath, readlink, stat }
--- @return string|nil reason Why the C library cannot serve them.
local function ffi_ports(ffi)
	pcall(ffi.cdef, [[
		char *ergopti_commands_realpath(const char *path, char *resolved) __asm__("realpath");
		long ergopti_commands_readlink(const char *path, char *buffer, size_t size) __asm__("readlink");
		void ergopti_commands_free(void *pointer) __asm__("free");
		int ergopti_commands_statx(int dirfd, const char *path, int flags, unsigned int mask, void *buffer) __asm__("statx");
		struct ergopti_commands_statx {
			uint32_t mask, block_size;
			uint64_t attributes;
			uint32_t link_count, uid, gid;
			uint16_t mode;
			unsigned char remaining[226];
		};
	]])
	local supported, statx = pcall(function() return ffi.C.ergopti_commands_statx end)
	if not supported then return nil, "the C library has no statx" end
	assert(ffi.sizeof("struct ergopti_commands_statx") == 256
		and ffi.offsetof("struct ergopti_commands_statx", "uid") == 20
		and ffi.offsetof("struct ergopti_commands_statx", "mode") == 28, "unexpected statx record layout")
	local AT_FDCWD, STATX_TYPE_MODE_UID = -100, 11 -- STATX_TYPE | STATX_MODE | STATX_UID
	local S_IFREG, S_IFDIR = 32768, 16384
	return {
		realpath = function(path)
			local resolved = ffi.C.ergopti_commands_realpath(path, nil)
			if resolved == nil then return nil end
			local text = ffi.string(resolved)
			ffi.C.ergopti_commands_free(resolved)
			return text
		end,
		readlink = function(path)
			local buffer = ffi.new("char[?]", NativePath.LINUX_PATH_MAX)
			local length = tonumber(ffi.C.ergopti_commands_readlink(path, buffer, NativePath.LINUX_PATH_MAX))
			if length <= 0 or length >= NativePath.LINUX_PATH_MAX then return nil end
			return ffi.string(buffer, length)
		end,
		stat = function(path)
			local record = ffi.new("struct ergopti_commands_statx")
			if statx(AT_FDCWD, path, 0, STATX_TYPE_MODE_UID, record) ~= 0 then return nil end
			-- The kernel may answer more fields than asked, never fewer and still succeed.
			local mask = tonumber(record.mask)
			if mask % 2 ~= 1 or math.floor(mask / 2) % 2 ~= 1 or math.floor(mask / 8) % 2 ~= 1 then return nil end
			local mode = tonumber(record.mode)
			local kind = mode % 65536 - mode % 4096
			return { type = kind == S_IFREG and "file" or kind == S_IFDIR and "directory" or "other",
				uid = tonumber(record.uid), mode = mode }
		end,
	}
end

--- The production ports: luv where the runtime has it, otherwise LuaJIT's
--- FFI. luv is optional on Linux (install.sh installs it only where the
--- distribution packages it for LuaJIT), and the daemon names programs before
--- it parses --help, so a runtime without luv must still resolve them. A
--- runtime with neither stops here.
--- @return table deps
function M.production_deps()
	local ports
	local has_luv, luv = pcall(require, "luv")
	if has_luv and type(luv) == "table" then
		ports = luv_ports(luv)
	else
		local has_ffi, ffi = pcall(require, "ffi")
		if not has_ffi or ffi.os ~= "Linux" then
			error("system_commands: this runtime has neither luv nor LuaJIT's FFI to inspect programs", 2)
		end
		local reason
		ports, reason = ffi_ports(ffi)
		if ports == nil then error("system_commands: " .. reason, 2) end
	end
	return {
		realpath = ports.realpath,
		readlink = ports.readlink,
		stat = ports.stat,
		getenv = os.getenv,
		read_file = function(path)
			local file = io.open(path, "rb")
			if not file then return nil end
			local text = file:read("*a")
			file:close()
			return text
		end,
	}
end

--- Test seam: forgets the ports and the cache.
function M._reset()
	_deps, _cache, _rule, _mounts = nil, {}, nil, nil
end

return M
