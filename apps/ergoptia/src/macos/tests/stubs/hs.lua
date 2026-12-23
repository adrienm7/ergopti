--- tests/stubs/hs.lua

--- ==============================================================================
--- MODULE: Hammerspoon API Stub
--- DESCRIPTION:
--- Minimal in-memory shim of the Hammerspoon (`hs.*`) API surface used by the
--- driver source tree. Exposes only the entry points actually referenced by the
--- code under test, plus a few introspection helpers (`__reset`, `__set`) so
--- individual test files can override behavior on a case-by-case basis.
---
--- FEATURES & RATIONALE:
--- 1. Test Isolation: Each test loads a fresh copy via `helpers.load_with_stubs`,
---    so global mutations made by one test never leak into the next.
--- 2. Inspectable State: Stubs record their interactions (timers scheduled,
---    notifications sent, files written) so assertions can check side effects
---    without relying on real OS behavior.
--- 3. No Network / No Disk: All I/O paths default to in-memory implementations
---    or return safe empty values so tests cannot accidentally hit the host.
--- ==============================================================================

local M = {}
local NATIVE_OS_EXECUTE = os.execute





-- ===========================
-- ===========================
-- ======= 1/ Settings =======
-- ===========================
-- ===========================

local SETTINGS_STORE = {}

--- Converts valid acyclic settings values at the native ownership boundary.
--- Hammerspoon 1.1.1's settings binding snapshots through toNSObjectAtIndex
--- on set and calls pushNSObject on every get. LuaSkin allocates a fresh
--- equality cache for each push, so equal arrays or objects alias inside a
--- read, while separate reads and the persisted snapshot stay independent.
--- Cyclic and unsupported fixture values fail loudly here: their native
--- conversion/error policy is outside this stub's supported contract.
--- @param value any Valid acyclic settings value.
--- @param native_read boolean Whether to model LuaSkin's per-read equality cache.
--- @return any graph
local function settings_value_graph(value, native_read)
	local active, copied, canonical, interned = {}, {}, {}, {}
	local function value_key(candidate)
		local kind = type(candidate)
		if kind == "table" then return canonical[candidate] end
		if kind == "number" then
			local integer = math.tointeger(candidate)
			return "n" .. (integer and tostring(integer) or string.format("%.17g", candidate))
		end
		if kind == "string" then return "s" .. string.format("%q", candidate) end
		return kind:sub(1, 1) .. tostring(candidate)
	end
	local copy
	copy = function(candidate)
		local kind = type(candidate)
		if kind ~= "table" then
			assert(kind == "nil" or kind == "string" or kind == "number" or kind == "boolean",
				"settings stub only supports ordinary acyclic settings values")
			return candidate
		end
		assert(not active[candidate], "settings stub does not model cyclic native conversions")
		if copied[candidate] then return copied[candidate] end
		active[candidate] = true
		local graph, count, maximum = {}, 0, 0
		for key, child in pairs(candidate) do
			graph[copy(key)] = copy(child)
			count = count + 1
			if type(key) == "number" and math.type(key) == "integer" and key > maximum then
				maximum = key
			end
		end
		active[candidate] = nil
		if native_read then
			local parts = {}
			if maximum == count then
				for index = 1, count do parts[index] = value_key(graph[index]) end
			else
				for key, child in pairs(graph) do
					parts[#parts + 1] = value_key(key) .. "=" .. value_key(child)
				end
				table.sort(parts)
			end
			local identity = (maximum == count and "a[" or "o{") .. table.concat(parts, ",")
				.. (maximum == count and "]" or "}")
			canonical[graph] = identity
			if interned[identity] then graph = interned[identity] else interned[identity] = graph end
		end
		copied[candidate] = graph
		return graph
	end
	return copy(value)
end

M.settings = {
	get = function(key) return settings_value_graph(SETTINGS_STORE[key], true) end,
	set = function(key, value) SETTINGS_STORE[key] = settings_value_graph(value, false) end,
	clear = function(key)
		local existed = SETTINGS_STORE[key] ~= nil
		SETTINGS_STORE[key] = nil
		return existed
	end,
	__store = SETTINGS_STORE,
}





-- ========================
-- ========================
-- ======= 2/ Timer =======
-- ========================
-- ========================

local TIMERS = {}

local function make_timer(delay, fn, recurring)
	local t = {
		delay = delay,
		fn = fn,
		running = true,
		recurring = recurring or false,
		fired = 0,
	}
	function t:stop() self.running = false ; return self end
	function t:start() self.running = true ; return self end
	function t:fire()
		if self.running and self.fn then self.fired = self.fired + 1 ; self.fn() end
		if not self.recurring then self.running = false end
	end
	table.insert(TIMERS, t)
	return t
end

M.timer = {
	doAfter = function(delay, fn) return make_timer(delay, fn, false) end,
	doEvery = function(delay, fn) return make_timer(delay, fn, true) end,
	new = function(delay, fn)
		local timer = make_timer(delay, fn, true)
		timer.running = false
		return timer
	end,
	secondsSinceEpoch = function() return os.time() end,
	-- absoluteTime returns nanoseconds since an arbitrary epoch, matching macOS semantics
	absoluteTime = function() return math.floor(os.clock() * 1e9) end,
	usleep = function(_) end,
	-- Native delayed timers retain a repeating timer whose next fire date is
	-- moved on every start. Keep the inspectable registry entry separate from
	-- the handle, whose running field must be a method rather than an arm bit.
	delayed = {
		new = function(delay, fn)
			local default_delay = delay
			local entry = make_timer(delay, fn, false)
			entry.running = false
			local handle = {}
			function handle:start(next_delay)
				entry.delay = next_delay == nil and default_delay or next_delay
				entry.running = true
				return self
			end
			function handle:stop()
				entry.running = false
				return self
			end
			function handle:nextTrigger()
				-- Hammerspoon 1.1.1 filters even armed zero-delay countdowns and
				-- overrides above the configured delay (extensions/timer/timer.lua).
				if entry.running and entry.delay > 0 and entry.delay <= default_delay then
					return entry.delay
				end
				return nil
			end
			function handle:running() return self:nextTrigger() ~= nil end
			function handle:setDelay(next_delay)
				local restart = self:running()
				default_delay = next_delay
				if restart then self:start() end
				return self
			end
			function entry:fire()
				if not self.running or not self.fn then return end
				-- CFRunLoop honors a later fire date set from a repeating timer's
				-- callback. Settle this delivery before invoking the callback so
				-- its rearm survives; ordinary doAfter keeps its own native policy.
				self.running = false
				self.fired = self.fired + 1
				self.fn()
			end
			return handle
		end,
	},
	__timers = TIMERS,
	__fire_all = function()
		for _, t in ipairs(TIMERS) do if t.running then t:fire() end end
	end,
}




-- ========================
-- ========================
-- ======= 3/ JSON ========
-- ========================
-- ========================

-- The driver only uses hs.json.decode / hs.json.encode. We provide a thin
-- pass-through that delegates to a pure-Lua JSON if available, or a minimal
-- fallback that handles the limited shapes used in tests.
local function _json_decode(s)
	if type(s) ~= "string" or s == "" then return nil end
	-- All real locale JSON files are UTF-8-with-BOM by convention. The real
	-- (native) hs.json.decode tolerates a leading BOM transparently; this
	-- hand-rolled stub parser does not skip it, so it silently returned 0 keys
	-- for every locale file (PF-3 fix). Strip it before parsing.
	s = s:gsub("^\239\187\191", "")
	-- LuaSkin converts a decoded document through one NSMutableDictionary of
	-- the objects it already pushed (Skin.m, pushNSObject:withOptions:
	-- alreadySeenObjects:), so its lookup goes by isEqual:. Every array or
	-- object equal to one met earlier in the same document therefore comes
	-- back as THAT Lua table, not a copy: CapsWord's 30 identical conditions
	-- lists were one table in the app while this stub made 30. The stub shares
	-- them the same way, so code that mutates decoded data in place fails here
	-- as it does under Hammerspoon.
	local interned = {}
	local canonical = {}
	local function value_key(value)
		local kind = type(value)
		if kind == "table" then return canonical[value] end
		if kind == "number" then
			-- NSNumber compares by value: 1 and 1.0 are equal. LuaJIT has
			-- one numeric type and already gives them the same tostring key;
			-- only Lua 5.3+ needs integer/float kind normalization.
			if type(math.type) == "function" and math.type(value) == "float" and value == math.floor(value) and math.abs(value) < 2 ^ 53 then
				value = math.tointeger(value)
			end
			return "n" .. tostring(value)
		end
		if kind == "string" then return "s" .. string.format("%q", value) end
		return kind:sub(1, 1) .. tostring(value)
	end
	local function intern(tbl, key)
		local existing = interned[key]
		if existing then return existing end
		interned[key] = tbl
		canonical[tbl] = key
		return tbl
	end
	local function intern_array(arr)
		local parts = {}
		for index = 1, #arr do parts[index] = value_key(arr[index]) end
		return intern(arr, "a[" .. table.concat(parts, ",") .. "]")
	end
	local function intern_object(obj)
		local names = {}
		for name in pairs(obj) do names[#names + 1] = name end
		table.sort(names)
		local parts = {}
		for index, name in ipairs(names) do parts[index] = value_key(name) .. "=" .. value_key(obj[name]) end
		return intern(obj, "o{" .. table.concat(parts, ",") .. "}")
	end
	-- Minimal JSON parser sufficient for fixture-based tests
	local pos = 1
	-- Runs are skipped and copied with string.find (C) rather than byte by byte:
	-- tests decode the 21 locale catalogues through this stub many times.
	local function skip_ws()
		if pos > #s then return end
		pos = s:find("%S", pos) or (#s + 1)
	end
	local parse_value
	local function parse_string()
		assert(s:sub(pos, pos) == '"') ; pos = pos + 1
		local buf = {}
		while pos <= #s do
			local stop = s:find('["\\]', pos)
			if not stop then break end
			if stop > pos then buf[#buf + 1] = s:sub(pos, stop - 1) ; pos = stop end
			local c = s:sub(pos, pos)
			if c == '"' then pos = pos + 1 ; return table.concat(buf) end
			if c == '\\' then
				local e = s:sub(pos + 1, pos + 1)
				if e == 'n' then buf[#buf + 1] = '\n'
				elseif e == 'b' then buf[#buf + 1] = '\b'
				elseif e == 'f' then buf[#buf + 1] = '\f'
				elseif e == 't' then buf[#buf + 1] = '\t'
				elseif e == 'r' then buf[#buf + 1] = '\r'
				elseif e == '"' or e == '\\' or e == '/' then buf[#buf + 1] = e
				else buf[#buf + 1] = '\\' ; buf[#buf + 1] = e end
				pos = pos + 2
			end
		end
		error("unterminated string")
	end
	local function parse_number()
		local s_pos = pos
		while pos <= #s and s:sub(pos, pos):match("[%-%d%.eE+]") do pos = pos + 1 end
		return tonumber(s:sub(s_pos, pos - 1))
	end
	local function parse_array()
		pos = pos + 1 ; skip_ws()
		local arr = {}
		if s:sub(pos, pos) == ']' then pos = pos + 1 ; return intern_array(arr) end
		while true do
			skip_ws() ; arr[#arr + 1] = parse_value() ; skip_ws()
			local c = s:sub(pos, pos)
			if c == ',' then pos = pos + 1
			elseif c == ']' then pos = pos + 1 ; return intern_array(arr)
			else error("expected , or ] at " .. pos) end
		end
	end
	local function parse_object()
		pos = pos + 1 ; skip_ws()
		local obj = {}
		if s:sub(pos, pos) == '}' then pos = pos + 1 ; return intern_object(obj) end
		while true do
			skip_ws() ; local k = parse_string() ; skip_ws()
			assert(s:sub(pos, pos) == ':') ; pos = pos + 1 ; skip_ws()
			obj[k] = parse_value() ; skip_ws()
			local c = s:sub(pos, pos)
			if c == ',' then pos = pos + 1
			elseif c == '}' then pos = pos + 1 ; return intern_object(obj)
			else error("expected , or } at " .. pos) end
		end
	end
	parse_value = function()
		skip_ws()
		local c = s:sub(pos, pos)
		if c == '"' then return parse_string() end
		if c == '{' then return parse_object() end
		if c == '[' then return parse_array() end
		if c == 't' then pos = pos + 4 ; return true end
		if c == 'f' then pos = pos + 5 ; return false end
		if c == 'n' then pos = pos + 4 ; return nil end
		return parse_number()
	end
	local ok, result = pcall(parse_value)
	if not ok then return nil end
	return result
end

local function _json_encode(v)
	local t = type(v)
	if t == "nil" then return "null" end
	if t == "boolean" then return tostring(v) end
	if t == "number" then return tostring(v) end
	if t == "string" then return '"' .. v:gsub('\\', '\\\\'):gsub('"', '\\"'):gsub('\n', '\\n') .. '"' end
	if t == "table" then
		-- Detect array vs object
		local is_array = (#v > 0)
		if is_array then
			local parts = {}
			for i = 1, #v do parts[i] = _json_encode(v[i]) end
			return "[" .. table.concat(parts, ",") .. "]"
		end
		local parts = {}
		for k, val in pairs(v) do
			parts[#parts + 1] = '"' .. tostring(k) .. '":' .. _json_encode(val)
		end
		return "{" .. table.concat(parts, ",") .. "}"
	end
	return "null"
end

M.json = {
	decode = _json_decode,
	encode = _json_encode,
}




-- ========================
-- ========================
-- ======= 4/ HTTP ========
-- ========================
-- ========================

local HTTP_RESPONSES = {}
local HTTP_CALLS = {}

M.http = {
	doAsyncRequest = function(url, method, body, headers, callback, _enable_redirect)
		table.insert(HTTP_CALLS, { url = url, body = body, headers = headers, method = method })
		local r = HTTP_RESPONSES[url] or { status = 200, body = "", headers = {} }
		if callback then callback(r.status, r.body, r.headers) end
	end,
	asyncPost = function(url, body, headers, callback)
		table.insert(HTTP_CALLS, { url = url, body = body, headers = headers, method = "POST" })
		local r = HTTP_RESPONSES[url] or { status = 200, body = "", headers = {} }
		if callback then callback(r.status, r.body, r.headers) end
	end,
	asyncGet = function(url, headers, callback)
		table.insert(HTTP_CALLS, { url = url, headers = headers, method = "GET" })
		local r = HTTP_RESPONSES[url] or { status = 200, body = "", headers = {} }
		if callback then callback(r.status, r.body, r.headers) end
	end,
	get = function(url, headers)
		table.insert(HTTP_CALLS, { url = url, headers = headers, method = "GET" })
		local r = HTTP_RESPONSES[url] or { status = 200, body = "", headers = {} }
		return r.status, r.body, r.headers
	end,
	post = function(url, body, headers)
		table.insert(HTTP_CALLS, { url = url, body = body, headers = headers, method = "POST" })
		local r = HTTP_RESPONSES[url] or { status = 200, body = "", headers = {} }
		return r.status, r.body, r.headers
	end,
	__set_response = function(url, status, body, headers)
		HTTP_RESPONSES[url] = { status = status, body = body, headers = headers or {} }
	end,
	__calls = HTTP_CALLS,
	__reset = function()
		for k in pairs(HTTP_RESPONSES) do HTTP_RESPONSES[k] = nil end
		for i = #HTTP_CALLS, 1, -1 do HTTP_CALLS[i] = nil end
	end,
}




-- ===========================
-- ===========================
-- ======= 5/ Logger =========
-- ===========================
-- ===========================

M.logger = {
	new = function(_, _) return {
		i = function() end, w = function() end, e = function() end,
		d = function() end, v = function() end, f = function() end,
		setLogLevel = function() end,
	} end,
	defaultLogLevel = "warning",
	setGlobalLogLevel = function() end,
}





--- =============================
--- =============================
--- ======= 6/ Filesystem =======
--- =============================
--- =============================

-- Per-path directory listings a test can populate: __entries["/abs/path"] = { "a.toml", "b.toml" }.
-- Empty by default so an un-populated directory simply iterates to nothing.
local FS_ENTRIES = {}

--- Builds an hs.fs.dir-faithful (iterator, dirObject) pair.
--- Real Hammerspoon's hs.fs.dir() returns TWO values — an iterator function AND
--- a directory userdata object — and the iterator REQUIRES that object as its
--- first argument (it checks the "directory" metatable and aborts with "directory
--- metatable expected, got nil" otherwise). Modelling that faithfully here is
--- what lets the suite catch the dropped-second-return-value bug: code that does
--- `local ok, it = pcall(hs.fs.dir, d); for x in it do` passes nil as state and
--- fails EXACTLY as it does against real Hammerspoon (init-fsdir-drops-state).
--- The old lenient stub (`function(_) return function() return nil end end`)
--- returned a single, stateless iterator and so masked that whole class of bug.
--- @param entries table|nil Array of entry names to yield.
--- @return function, table The iterator and its mandatory directory-object state.
local function make_fs_dir_iterator(entries)
	entries = entries or {}
	local index = 0
	local dir_object = setmetatable({}, { __name = "hs.fs.dir directory object" })
	local function iterator(state)
		if state ~= dir_object then
			error("bad argument #1 to 'for iterator' (directory metatable expected, got "
				.. (state == nil and "nil" or type(state)) .. ")", 2)
		end
		index = index + 1
		return entries[index]
	end
	return iterator, dir_object
end

-- Pure-Lua existence probe used when LuaFileSystem is unavailable (e.g. a
-- Windows dev box without lfs). Exposed as hs.fs.__probe_no_lfs so a regression
-- test can pin it directly on every OS. Two platform asymmetries meet here:
--   - POSIX opens DIRECTORIES read-only too, so io.open succeeding does not
--     mean "file". read(0) disambiguates portably: "" for a regular file,
--     nil (EISDIR) for a directory. (First CI run of this probe classified
--     every Linux directory as a file for exactly this reason.)
--   - Windows io.open fails on directories, so fall through to os.rename:
--     a no-op rename SUCCEEDS on POSIX but FAILS on Windows because the
--     target exists — accept any failure whose errno is not ENOENT (2).
--     errno is the third os.rename return and, unlike the message string, is
--     NOT localized (critical on French Windows, where os.rename(dir, dir)
--     previously left _shared/ undiscoverable).
local function probe_fs_without_lfs(path)
	local fh = io.open(path, "r")
	if fh then
		-- The Windows CRT refuses directory handles. An opened zero-byte regular
		-- file returns nil for read(0), so applying the POSIX discriminator here
		-- would misclassify every empty file (including stable fcntl sidecars).
		if package.config:sub(1, 1) == "\\" then
			fh:close()
			return { mode = "file" }
		end
		local zero, read_error = fh:read(0)
		fh:close()
		-- POSIX Lua returns nil without an error for an empty regular file, while
		-- reading a directory returns nil plus EISDIR. Keep those cases distinct.
		if zero ~= nil or read_error == nil then return { mode = "file" } end
		return { mode = "directory" }
	end
	local ok, _, code = os.rename(path, path)
	if ok or (code and code ~= 2) then return { mode = "directory" } end
	return nil
end

--- Resolves an optional LuaFileSystem method without fabricating host support.
--- @param method_name string LuaFileSystem method name.
--- @return function|nil method
--- @return string|nil error_message
local function optional_lfs_method(method_name)
	local ok_lfs, lfs = pcall(require, "lfs")
	if ok_lfs and type(lfs) == "table" and type(lfs[method_name]) == "function" then
		return lfs[method_name]
	end
	return nil, "LuaFileSystem does not expose " .. tostring(method_name)
end

local function pack_results(...)
	return { n = select("#", ...), ... }
end

--- Resolves every symlink of an existing absolute path, as realpath(3) and
--- Hammerspoon's pathToAbsolute do. The stub returned the path unchanged, so a
--- link's synthetic target named the link itself: on macOS, where /tmp and
--- /var are links, every os.tmpname() path then read as a symlink cycle and
--- the file-system adapter refused it (rename drill, macOS runner only).
--- A path with a missing component, or a host without LuaFileSystem, keeps
--- its spelling, as before.
--- @param path string Path to resolve.
--- @return string path Resolved path, or the input when it cannot be resolved.
local function resolve_existing_links(path)
	local method = optional_lfs_method("symlinkattributes")
	if not method or type(path) ~= "string" or path:sub(1, 1) ~= "/" then return path end
	local pending = {}
	for component in path:gmatch("[^/]+") do pending[#pending + 1] = component end
	local resolved, hops, index = {}, 0, 1
	while index <= #pending do
		local component = pending[index]
		index = index + 1
		if component == ".." then
			resolved[#resolved] = nil
		elseif component ~= "." then
			local candidate = "/" .. table.concat(resolved, "/") .. (#resolved > 0 and "/" or "") .. component
			local attributes = method(candidate)
			if type(attributes) ~= "table" then return path end
			if attributes.mode == "link" then
				hops = hops + 1
				local raw = method(candidate, "target")
				if hops > 40 or type(raw) ~= "string" or raw == "" then return path end
				if raw:sub(1, 1) == "/" then resolved = {} end
				local rest = {}
				for part in raw:gmatch("[^/]+") do rest[#rest + 1] = part end
				for tail = index, #pending do rest[#rest + 1] = pending[tail] end
				pending, index = rest, 1
			else
				resolved[#resolved + 1] = component
			end
		end
	end
	return "/" .. table.concat(resolved, "/")
end

--- Reads lstat-style attributes when the host test runtime supports them.
--- @param path string Filesystem path.
--- @param attribute string|nil Optional single attribute name.
--- @return table|any|nil attributes
--- @return string|nil error_message
local function fs_symlink_attributes(path, attribute)
	-- Mirror Hammerspoon's Lua wrapper, not bare lfs.symlinkattributes: the
	-- synthetic "target" attribute bypasses lstat, while a one-table lstat
	-- result gains the resolved target. Multi-result failures stay untouched.
	if attribute == "target" then return M.fs.pathToAbsolute(path) end
	local method, method_err = optional_lfs_method("symlinkattributes")
	if not method then
		-- Stock Windows Lua used by CI has no LuaFileSystem. Preserve useful
		-- regular-file/directory lstat behavior through the stub's own attribute
		-- probe; tests that need link identity inject symlinkAttributes explicitly.
		local fallback = M.fs.attributes(path)
		if type(fallback) == "table" then return fallback end
		return nil, method_err
	end
	local results = attribute ~= nil
		and pack_results(method(path, attribute))
		or pack_results(method(path))
	if results.n == 1 and type(results[1]) == "table" then
		results[1].target = M.fs.pathToAbsolute(path)
	end
	return (table.unpack or unpack)(results, 1, results.n)
end

--- Creates a hard or symbolic link when LuaFileSystem exposes the operation.
--- @param source_path string Existing source path.
--- @param destination_path string New destination path.
--- @param is_symlink boolean|nil Whether to create a symbolic link.
--- @return boolean|nil linked
--- @return string|nil error_message
local function fs_link(source_path, destination_path, is_symlink)
	if type(source_path) ~= "string" or source_path == "" then return nil, "invalid source path" end
	if type(destination_path) ~= "string" or destination_path == "" then
		return nil, "invalid destination path"
	end
	local method, method_err = optional_lfs_method("link")
	if not method then return nil, method_err end
	return method(source_path, destination_path, is_symlink == true)
end

--- Encodes bytes as shell-inert hexadecimal for the Windows test fallback.
--- @param value string Raw UTF-8 pathname.
--- @return string hexadecimal
local function hex_encode(value)
	return (value:gsub(".", function(character)
		return string.format("%02X", string.byte(character))
	end))
end

--- Removes an empty directory when LuaFileSystem exposes the operation.
--- @param path string Directory path.
--- @return boolean|nil removed
--- @return string|nil error_message
local function fs_rmdir(path)
	if type(path) ~= "string" or path == "" then return nil, "invalid path" end
	local method, method_err = optional_lfs_method("rmdir")
	if method then return method(path) end

	-- Never interpolate a caller-controlled pathname into a shell command. Lua's
	-- os.remove handles empty directories on POSIX. Stock Windows Lua does not,
	-- so pass only hexadecimal bytes to a fixed PowerShell Directory.Delete call.
	local call_ok, removed, remove_err = pcall(os.remove, path)
	if call_ok and removed == true and probe_fs_without_lfs(path) == nil then return true end
	if probe_fs_without_lfs(path) == nil then return true end
	if package.config:sub(1, 1) == "\\" then
		local path_hex = hex_encode(path)
		local script = "$h='" .. path_hex .. "';"
			.. "$b=New-Object byte[] ($h.Length/2);"
			.. "for($i=0;$i -lt $b.Length;$i++){$b[$i]=[Convert]::ToByte($h.Substring($i*2,2),16)};"
			.. "$p=[Text.Encoding]::UTF8.GetString($b);"
			.. "try{[IO.Directory]::Delete($p,$false)}catch{}"
		pcall(
			os.execute,
			'powershell.exe -NoLogo -NoProfile -NonInteractive -Command "' .. script .. '"'
		)
		if probe_fs_without_lfs(path) == nil then return true end
	end
	return nil, tostring(call_ok and remove_err or removed or method_err)
end

M.fs = {
	-- Returns (iterator, dirObject) like real Hammerspoon — see make_fs_dir_iterator.
	dir = function(path) return make_fs_dir_iterator(FS_ENTRIES[path]) end,
	-- Honest existence probe against the real filesystem: lib.paths walks the
	-- repo with hs.fs.attributes to locate _shared/, and lib.timings/TomlReader
	-- then read real repo files. A constant-nil stub only ever worked because
	-- some earlier test file had cached those modules under a real-fs override —
	-- a warm-cache accident the runner's per-file cold start deliberately ended
	attributes = function(path)
		if type(path) ~= "string" or path == "" then return nil end
		local ok_lfs, lfs = pcall(require, "lfs")
		if ok_lfs and lfs and lfs.attributes then return lfs.attributes(path) end
		return probe_fs_without_lfs(path)
	end,
	-- Test hook: the lfs-free probe above, so a regression test can assert it
	-- classifies an existing directory / file / missing path correctly on any OS.
	__probe_no_lfs = probe_fs_without_lfs,
	-- Honest, for the same reason `attributes` above is. It used to return true
	-- without creating anything, which made every directory-creation invariant
	-- untestable: production code that verifies its own mkdir with
	-- hs.fs.attributes — as ensure_dir does, deliberately, because LuaFileSystem
	-- returns nil rather than raising — saw the create "succeed" and the
	-- directory stay missing. A stub that reports success for work it did not do
	-- is the harness-stubs-the-subject false green, and the one class the
	-- detector cannot see.
	mkdir = function(path)
		if type(path) ~= "string" or path == "" then return nil, "invalid path" end
		local ok_lfs, lfs = pcall(require, "lfs")
		if ok_lfs and lfs and lfs.mkdir then return lfs.mkdir(path) end
		local is_windows = package.config:sub(1, 1) == "\\"
		local quoted = '"' .. path:gsub('"', '') .. '"'
		local cmd = is_windows
			and ('cmd /c if not exist ' .. quoted .. ' mkdir ' .. quoted .. ' 2>nul')
			or ('mkdir -p ' .. quoted .. ' 2>/dev/null')
		os.execute(cmd)
		return M.fs.attributes(path) ~= nil
	end,
	symlinkAttributes = fs_symlink_attributes,
	link = fs_link,
	-- Production delegates to non-blocking fcntl locks. The shared stub has no
	-- cross-process kernel, so the default healthy adapter contract succeeds;
	-- contention/cleanup semantics are exercised with explicit overrides.
	lock = function(_) return true end,
	unlock = function(_) return true end,
	rmdir = fs_rmdir,
	xattr = {
		list = function(_) return {} end,
		get = function(_) return nil end,
	},
	pathToAbsolute = resolve_existing_links,
	displayName = function(p) return p end,
	-- Test hook: register the names a given absolute path should list.
	__set_entries = function(path, names) FS_ENTRIES[path] = names end,
	__entries = FS_ENTRIES,
	__reset_entries = function() for k in pairs(FS_ENTRIES) do FS_ENTRIES[k] = nil end end,
}





-- ================================
-- ================================
-- ======= 6b/ SQLite3 Stub =======
-- ================================
-- ================================

-- Minimal stub for hs.sqlite3 — records open() calls; exec/prepare/close are no-ops.
-- Real DB logic is tested via integration tests with a temp SQLite file.
local SQLITE3_CALLS = {}

M.sqlite3 = {
	OK      = 0,
	ERROR   = 1,
	MISUSE  = 21,
	ROW     = 100,
	DONE    = 101,
	-- SQLite open flags, exported by Hammerspoon's lsqlite3 (SC(OPEN_*)).
	OPEN_READONLY  = 0x1,
	OPEN_READWRITE = 0x2,
	OPEN_CREATE    = 0x4,
	open = function(path)
		table.insert(SQLITE3_CALLS, { op = "open", path = path })
		-- Returns a stub db handle that succeeds on all calls
		local db = {
			exec       = function(_, _sql) return 0 end,
			prepare    = function(_, _sql)
				return {
					step        = function(_) return 101 end,  -- DONE
					bind_values = function(_, ...) return 0 end,
					finalize    = function(_) return 0 end,
					nrows       = function(_) return function() return nil end end,
				}
			end,
			-- nrows on the db handle itself: iterate over SELECT results
			nrows      = function(_, _sql) return function() return nil end end,
			close      = function(_) return 0 end,
			errmsg     = function(_) return "" end,
			last_insert_rowid = function(_) return 0 end,
		}
		return db, nil
	end,
	__calls = SQLITE3_CALLS,
}




-- ============================
-- ============================
-- ======= 7/ Eventtap ========
-- ============================
-- ============================

local KEYSTROKES = {}
-- Every eventtap built through this stub, in creation order, with the event
-- types it was asked to watch and its start/stop counts.
local TAPS = {}

M.mouse = {
	absolutePosition = function() return { x = 0, y = 0 } end,
	setAbsolutePosition = function() end,
}

M.eventtap = {
	-- The third argument is recorded so tests can assert an explicit delay was passed.
	-- Real hs.eventtap.keyStroke() defaults it to a BLOCKING 200 000 us usleep on the
	-- main run loop; dropping it here made the harness structurally unable to observe
	-- the omission (see tests/meta/runloop/test_keystroke_explicit_delay.lua).
	keyStroke = function(mods, key, delay) table.insert(KEYSTROKES, { mods = mods, key = key, delay = delay }) end,
	keyStrokes = function(s) table.insert(KEYSTROKES, { text = s }) end,
	-- Both arguments are recorded, for the same reason the keyStroke delay is:
	-- a stub that discards what it was given makes the harness structurally
	-- unable to observe a caller that gets it wrong. This one dropped the event
	-- type list, so "creates an event watcher with the correct events" could only
	-- ever be written as assert_true(true) — and it was.
	new = function(types, fn)
		local tap = { types = types, fn = fn, started = 0, stopped = 0, enabled = false }
		tap.start = function(self)
			local t = self or tap
			t.started = t.started + 1
			t.enabled = true
			return t
		end
		tap.stop  = function(self)
			local t = self or tap
			t.stopped = t.stopped + 1
			t.enabled = false
			return t
		end
		tap.isEnabled = function(self) return (self or tap).enabled end
		table.insert(TAPS, tap)
		return tap
	end,
	event = {
		-- Quartz event fields used to distinguish hardware input from events
		-- synthesized by this Hammerspoon process. Keep the values opaque: tests
		-- must address them through the same names as production code.
		properties = {
			eventSourceUnixProcessID = 1,
			eventSourceUserData      = 2,
			eventSourceStateID       = 3,
			scrollWheelEventDeltaAxis1 = 4,
			mouseEventButtonNumber = 5,
			keyboardEventAutorepeat = 6,
			keyboardEventKeyboardType = 8,
			scrollWheelEventDeltaAxis2 = 7,
			scrollWheelEventScrollPhase = 9,
			scrollWheelEventMomentumPhase = 10,
			mouseEventDeltaX = 11,
			mouseEventDeltaY = 12,
			mouseEventClickState = 13,
		},
		-- Every type the driver actually names. It used to carry five, and the
		-- gap was invisible in the worst way: keep-awake builds its watch list as
		-- a table CONSTRUCTOR whose first element is ev.scrollWheel, so a missing
		-- type left a nil at index 1 and `ipairs` over the list yielded nothing.
		-- The watcher was created watching an empty set, and no test could see it
		-- because the stub discarded the argument anyway.
		--
		-- The numbers are opaque handles here, not CGEventType values: three of
		-- them predate this list and are relied on by tests that compare against
		-- hs.eventtap.event.types themselves, so they keep the values they had.
		types = {
			keyDown = 10, keyUp = 11, flagsChanged = 12,
			leftMouseUp = 1, rightMouseUp = 2,
			leftMouseDown = 3, rightMouseDown = 4, mouseMoved = 5,
			middleMouseDown = 6, otherMouseDown = 25, otherMouseUp = 26,
			scrollWheel = 22,
			leftMouseDragged = 7, rightMouseDragged = 8, otherMouseDragged = 27,
			rotate = 18, gesture = 29, magnify = 30, swipe = 31, smartMagnify = 32,
		},
		newKeyEvent   = function(mods, key, isDown)
			local properties = {}
			local event = {
				mods = mods, key = key, isDown = isDown,
				getProperty = function(_, prop)
					if prop == M.eventtap.event.properties.eventSourceUnixProcessID then
						return M.processInfo and M.processInfo.processID or 0
					end
					return properties[prop] or 0
				end,
				setProperty = function(self, prop, value) properties[prop] = value; return self end,
				setUnicodeString = function(self, value) self.unicode = value; return self end,
				getUnicodeString = function(self) return self.unicode or "" end,
				post = function() end,
			}
			return event
		end,
		newMouseEvent = function(t, pos, mods)
			local properties = {}
			return {
				t = t, pos = pos, mods = mods,
				getProperty = function(_, prop) return properties[prop] or 0 end,
				setProperty = function(self, prop, value) properties[prop] = value; return self end,
				post = function(self) return self end,
			}
		end,
		newScrollEvent = function(offsets, mods, unit)
			local properties = {}
			return {
				t = 22, offsets = offsets, mods = mods, unit = unit,
				getProperty = function(_, prop) return properties[prop] or 0 end,
				setProperty = function(self, prop, value) properties[prop] = value; return self end,
				post = function(self) return self end,
			}
		end,
	},
	checkKeyboardModifiers = function() return {} end,
	-- Like the real call, a table of the buttons held at this instant.
	checkMouseButtons = function() return {} end,
	keyRepeatInterval = function() return 0.05 end,
	keyRepeatDelay = function() return 0.5 end,
	__keystrokes = KEYSTROKES,
	__taps = TAPS,
	__reset = function()
		for i = #KEYSTROKES, 1, -1 do KEYSTROKES[i] = nil end
		for i = #TAPS, 1, -1 do TAPS[i] = nil end
		-- Tests that overwrite hs.keycodes.map (e.g. test_keycodes.lua) would
		-- otherwise leak a stripped-down map into later tests. Rebuild the
		-- metatabled map on every __reset so each test starts from the canonical
		-- DEFAULT_KEYCODES_MAP.
		if M.keycodes and M.keycodes.__rebuild_map then
			M.keycodes.__rebuild_map()
		end
	end,
}

-- Identity of the Hammerspoon process. Quartz writes this value into
-- eventSourceUnixProcessID for hs.eventtap.keyStroke/keyStrokes echoes.
M.processInfo = { processID = 7001 }

-- Concrete map for the F-key sentinels and core nav/edit keys, mirroring the
-- macOS HID codes that the production driver compiles into Karabiner JSON.
-- Without these, modules that call Keycodes.to_name() at top-load time (e.g.
-- karabiner.generator) crash before the test body ever runs.
local DEFAULT_KEYCODES_MAP = {
	-- F-key sentinels (Karabiner inverse-resolves these via to_name)
	f13 = 105, f14 = 107, f15 = 113, f16 = 106, f17 = 64, f18 = 79, f19 = 80, f20 = 90,
	-- Core navigation / edit
	["return"] = 36, ["delete"] = 51, escape = 53, tab = 48, padenter = 76,
	left = 123, right = 124, up = 126, down = 125, space = 49,
}

M.keycodes = {}
local INPUT_SOURCE_CALLBACK = nil

--- Rebuilds the metatabled keycodes.map. Called once at module load and again
--- from __reset() so that tests which assign `hs.keycodes.map = { ... }` to
--- a stripped-down literal table cannot leak that state into later tests.
M.keycodes.__rebuild_map = function()
	-- The printable ASCII keys are raw entries, as in the real active keymap,
	-- so rawget-based layout probes see them; their values are the ones the
	-- fallback below always served. A test models a layout lacking a key by
	-- clearing that raw entry.
	local raw = {}
	for byte = 33, 126 do
		local name = string.char(byte)
		if name == name:lower() then raw[name] = tonumber(name) or 0 end
	end
	M.keycodes.map = setmetatable(raw, {
		__index = function(_, k)
			local hit = DEFAULT_KEYCODES_MAP[k]
			if hit then return hit end
			return tonumber(k) or 0
		end,
		__pairs = function(_) return pairs(DEFAULT_KEYCODES_MAP) end,
	})
end

M.keycodes.__rebuild_map()

--- Models Hammerspoon's setter-only, single-owner input-source callback.
--- @param callback function|nil Replacement callback; nil unsets the prior one.
M.keycodes.inputSourceChanged = function(callback)
	INPUT_SOURCE_CALLBACK = callback
end

--- Fires the current input-source callback for behavioral tests.
M.keycodes.__fire_input_source_changed = function()
	if INPUT_SOURCE_CALLBACK then INPUT_SOURCE_CALLBACK() end
end




-- ============================
-- ============================
-- ======= 8/ Execute =========
-- ============================
-- ============================

local EXEC_RESPONSES = {}
local EXEC_CALLS = {}

local FusedMetadataCommand = require("tests.support.fused_metadata_command")

local execute_one

M.execute = function(cmd, _withUserEnv)
	table.insert(EXEC_CALLS, cmd)
	if FusedMetadataCommand.is_fused(cmd) then return FusedMetadataCommand.run(cmd, execute_one) end
	return execute_one(cmd)
end

execute_one = function(cmd)
	for pattern, response in pairs(EXEC_RESPONSES) do
		if cmd:find(pattern, 1, true) then
			return response.output, response.success, response.exitType, response.rc
		end
	end
	-- The production atomic writer relies on cp -p to create the staging inode
	-- with the destination metadata before replacing its contents. A synthetic
	-- success here leaves the payload absent and turns the later io.open() into
	-- a fresh, umask-governed file on POSIX test hosts.
	if package.config:sub(1, 1) == "/" and cmd:find("/bin/cp -p ", 1, true) == 1 then
		local source_path = cmd:match("^/bin/cp %-p '([^']*)'")
		-- Some focused tests replace io.open and hs.fs with a memory filesystem.
		-- Probe the native namespace without consulting either of those doubles.
		local attributes = optional_lfs_method("attributes")
		local inspected, source_attributes = pcall(attributes or function() return nil end, source_path)
		local source_is_physical = inspected
			and type(source_attributes) == "table"
			and source_attributes.mode == "file"
		if source_is_physical then
			local success, exit_type, rc = NATIVE_OS_EXECUTE(cmd)
			return "", success == true, exit_type, rc
		end
	end
	return "", true, "exit", 0
end




-- ============================
-- ============================
-- ======= 9/ Misc UI =========
-- ============================
-- ============================

-- Points per character the text measure double gives: a longer text is wider,
-- as AppKit measures it, so a width-driven layout (the tray's shortcut hint
-- tab stop, the header pill) runs in the stub as on a Mac.
local STUB_POINTS_PER_CHAR = 7

M.drawing = {
	windowLevels = setmetatable({}, { __index = function() return 0 end }),
	getTextDrawingSize = function(text, _)
		local s = tostring(text)
		local chars = utf8.len(s) or #s
		return { w = chars * STUB_POINTS_PER_CHAR, h = 17 }
	end,
}

local CANVASES = {}

--- Snapshots native rect values at the constructor, setter and getter boundaries.
--- Hammerspoon 1.1.1's extensions/canvas/canvas.lua frame wrapper builds a fresh
--- NSRect table from the native topLeft/size values on every read.
--- @param frame table Valid canvas rect.
--- @return table rect Independently owned native-style rect value.
local function canvas_frame_snapshot(frame)
	return { __luaSkinType = "NSRect", x = frame.x, y = frame.y, w = frame.w, h = frame.h }
end

--- Builds a stateful canvas double that preserves the native commit surface.
--- Returning one generic function for every lookup made numeric element reads
--- such as `canvas[7]` callable instead of mutable, while `isShowing()` returned
--- the canvas table instead of a boolean. Render failures were therefore logged
--- inside the E2E harness even though the gate itself stayed green.
--- @param initial_frame table|nil Initial canvas frame.
--- @return table canvas Stateful canvas double.
local function make_canvas(initial_frame)
	local canvas = {
		_frame = canvas_frame_snapshot(initial_frame or { x = 0, y = 0, w = 0, h = 0 }),
		_showing = false,
		_deleted = false,
	}

	function canvas:level(value)
		if value == nil then return self._level end
		self._level = value
		return self
	end

	function canvas:behavior(value)
		if value == nil then return self._behavior end
		self._behavior = value
		return self
	end

	function canvas:ignoresMouseEvents(value)
		if value == nil then return self._ignores_mouse_events end
		self._ignores_mouse_events = value == true
		return self
	end

	function canvas:frame(value)
		if value == nil then return canvas_frame_snapshot(self._frame) end
		self._frame = canvas_frame_snapshot(value)
		return self
	end

	function canvas:appendElements(...)
		local args = { ... }
		if #args == 1 and type(args[1]) == "table"
				and args[1].type == nil and #args[1] > 0 then
			args = args[1]
		end
		for _, element in ipairs(args) do self[#self + 1] = element end
		return self
	end

	function canvas:replaceElements(elements)
		for index = #self, 1, -1 do self[index] = nil end
		if type(elements) == "table" then
			for _, element in ipairs(elements) do self[#self + 1] = element end
		end
		return self
	end

	function canvas:minimumTextSize(_, styled_text)
		local value = tostring(styled_text or "")
		return { w = math.max(1, #value * 7), h = 20 }
	end

	function canvas:mouseCallback(callback)
		if callback == nil then return self._mouse_callback end
		self._mouse_callback = callback
		return self
	end

	--- Mirrors hs.canvas: every tracking class starts disabled and native
	--- delivery requires an explicit opt-in (down, up, enter/exit, move).
	function canvas:canvasMouseEvents(down, up, enter_exit, move)
		if down == nil and up == nil and enter_exit == nil and move == nil then
			local flags = self._mouse_events or {}
			return flags.down == true, flags.up == true, flags.enter_exit == true, flags.move == true
		end
		self._mouse_events = {
			down = down == true, up = up == true,
			enter_exit = enter_exit == true, move = move == true,
		}
		return self
	end

	function canvas:show()
		if self._deleted then return nil end
		self._showing = true
		return self
	end

	function canvas:hide()
		self._showing = false
		return self
	end

	function canvas:isShowing() return self._showing end

	function canvas:imageFromCanvas()
		local image = { _size = { w = self._frame.w or 0, h = self._frame.h or 0 } }
		function image:size() return self._size end
		function image:setSize(value) self._size = value; return self end
		return image
	end

	function canvas:delete()
		self._showing = false
		self._deleted = true
		return nil
	end

	CANVASES[#CANVASES + 1] = canvas
	return canvas
end

M.canvas = {
	new = make_canvas,
	__instances = CANVASES,
	-- Level and behavior constants used by renderer.lua at load time; the stub
	-- must expose them as plain numbers so the canvas:level() / :behavior() calls
	-- on the mock canvas object do not crash on nil indexing.
	windowLevels    = setmetatable({}, { __index = function() return 0 end }),
	windowBehaviors = setmetatable({}, { __index = function() return 0 end }),
}

-- Screen geometry for the tooltip anchor step. Without hs.screen every render
-- path aborted at renderer.lua's `hs.screen.mainScreen():frame()` INSIDE M.render's
-- pcall, so canvas:frame()/show() were never reached and any test asserting on a
-- completed render was a false green (test_tooltip_stacked_panel could not see a
-- crash at the draw site because the render never got that far).
local STUB_SCREEN_W = 1920  -- Nominal test display width in points
local STUB_SCREEN_H = 1080  -- Nominal test display height in points

local function make_screen()
	local screen = {}
	function screen:frame()      return { x = 0, y = 0, w = STUB_SCREEN_W, h = STUB_SCREEN_H } end
	function screen:fullFrame()  return { x = 0, y = 0, w = STUB_SCREEN_W, h = STUB_SCREEN_H } end
	function screen:name()       return "StubDisplay" end
	function screen:id()         return 1 end
	-- The healthcheck collector probes currentMode(); its API contract test asserts
	-- every probed symbol exists, so the stub must carry it too.
	function screen:currentMode() return { w = STUB_SCREEN_W, h = STUB_SCREEN_H, scale = 2 } end
	return screen
end

M.screen = {
	mainScreen  = function() return make_screen() end,
	primaryScreen = function() return make_screen() end,
	allScreens  = function() return { make_screen() } end,
}

M.styledtext = { new = function(s, _) return s end }
M.console = { printStyledtext = function(_) end }
M.notify = {
	new = function(arg1, arg2)
		local opts = type(arg1) == "function" and arg2 or arg1
		-- No release(): Hammerspoon 1.1.1 notifications do not have one (issue #104).
		local notification = {
			opts = opts,
		}
		notification.send = function() return notification end
		return notification
	end,
	show = function(_) end,
}
M.dialog = {
	alert = function(_, _) return "OK" end,
	textPrompt = function() return "OK", "" end,
	chooseFromList = function() return nil end,
}

local APPLICATIONS_BY_PID = {}
local APPLICATION_QUERIES = {}
local APPLICATION_QUERY_WATCHER_COUNTS = {}
-- Real application watchers die when Lua releases the userdata. Keep only weak
-- test-hook values so the stub cannot conceal a missing production GC root
local APPLICATION_WATCHERS = setmetatable({}, { __mode = "v" })
local APPLICATION_WATCHER_COUNT = 0

M.application = {
	frontmostApplication = function() return { name = function() return "Test" end, bundleID = function() return "test.bundle" end } end,
	get = function(_) return nil end,
	launchOrFocus = function(_) end,
	open = function(_) end,
	applicationsForBundleID = function(_) return {} end,
	-- Hammerspoon returns nil when no bundle metadata can be resolved.
	infoForBundlePath = function(_) return nil end,
	applicationForPID = function(pid)
		APPLICATION_QUERIES[#APPLICATION_QUERIES + 1] = pid
		local active_watchers = 0
		for _, watcher in pairs(APPLICATION_WATCHERS) do
			if watcher.running then active_watchers = active_watchers + 1 end
		end
		APPLICATION_QUERY_WATCHER_COUNTS[#APPLICATION_QUERY_WATCHER_COUNTS + 1] = active_watchers
		return APPLICATIONS_BY_PID[pid]
	end,
	__set_for_pid = function(pid, app) APPLICATIONS_BY_PID[pid] = app end,
	__remove_for_pid = function(pid) APPLICATIONS_BY_PID[pid] = nil end,
	__queries = APPLICATION_QUERIES,
	__query_watcher_counts = APPLICATION_QUERY_WATCHER_COUNTS,
	__emit = function(app_name, event_type, app)
		for _, watcher in pairs(APPLICATION_WATCHERS) do
			if watcher.running then watcher.fn(app_name, event_type, app) end
		end
	end,
	watcher = {
		new = function(fn)
			local watcher = {
				fn = fn,
				started = 0,
				stopped = 0,
				running = false,
			}
			function watcher:start()
				self.started = self.started + 1
				self.running = true
				return self
			end
			function watcher:stop()
				self.stopped = self.stopped + 1
				self.running = false
				return self
			end
			APPLICATION_WATCHER_COUNT = APPLICATION_WATCHER_COUNT + 1
			APPLICATION_WATCHERS[APPLICATION_WATCHER_COUNT] = watcher
			return watcher
		end,
		__watchers = APPLICATION_WATCHERS,
		activated = "activated",
		deactivated = "deactivated",
		launched = "launched",
		terminated = "terminated",
	},
}

local AX_APPLICATION_ELEMENTS = {}
local AX_OBSERVERS = setmetatable({}, { __mode = "v" })
local AX_OBSERVER_COUNT = 0

local function default_ax_application_element(pid)
	local element = AX_APPLICATION_ELEMENTS[pid]
	if element then return element end
	local focused = {
		attributeValue = function(_, attribute)
			if attribute == "AXRole" then return "AXTextField" end
			if attribute == "AXSubrole" then return "AXStandardTextField" end
			return nil
		end,
	}
	element = {
		attributeValue = function(_, attribute)
			if attribute == "AXFocusedUIElement" then return focused end
			return nil
		end,
	}
	AX_APPLICATION_ELEMENTS[pid] = element
	return element
end

M.axuielement = {
	applicationElementForPID = default_ax_application_element,
	applicationElement = default_ax_application_element,
	__set_application_element_for_pid = function(pid, element)
		AX_APPLICATION_ELEMENTS[pid] = element
	end,
	observer = {
		new = function(pid)
			if type(pid) ~= "number" then error("pid must be a number", 0) end
			local watcher = {
				pid = pid,
				running = false,
				callback_fn = nil,
				registrations = {},
			}
			function watcher:callback(...)
				if select("#", ...) == 0 then return self.callback_fn end
				local fn = ...
				self.callback_fn = fn
				return self
			end
			function watcher:addWatcher(element, notification)
				self.registrations[element] = self.registrations[element] or {}
				self.registrations[element][notification] = true
				return self
			end
			function watcher:removeWatcher(element, notification)
				local notifications = self.registrations[element]
				if notifications then notifications[notification] = nil end
				return self
			end
			function watcher:watching(element)
				if element then return self.registrations[element] or {} end
				return self.registrations
			end
			function watcher:start() self.running = true; return self end
			function watcher:stop() self.running = false; return self end
			function watcher:isRunning() return self.running end
			AX_OBSERVER_COUNT = AX_OBSERVER_COUNT + 1
			AX_OBSERVERS[AX_OBSERVER_COUNT] = watcher
			return watcher
		end,
		__emit = function(pid, element, notification, details)
			for _, watcher in pairs(AX_OBSERVERS) do
				local registrations = watcher.registrations[element]
				if watcher.pid == pid and watcher.running and registrations
					and registrations[notification] and type(watcher.callback_fn) == "function"
				then
					watcher.callback_fn(watcher, element, notification, details or {})
				end
			end
		end,
		__watchers = AX_OBSERVERS,
	},
}

M.window = {
	__windows = {},
	allWindows = function()
		local result = {}
		for _, win in ipairs(M.window.__windows) do result[#result + 1] = win end
		return result
	end,
	visibleWindows = function()
		local result = {}
		for _, win in ipairs(M.window.__windows) do
			if win:isVisible() == true then result[#result + 1] = win end
		end
		return result
	end,
	focusedWindow = function() return nil end,
	frontmostWindow = function() return nil end,
	-- Like the real call (AXUIElementSetMessagingTimeout on the system-wide
	-- element): true for a positive number of seconds, recorded for assertions.
	timeout = function(seconds)
		if type(seconds) ~= "number" or seconds <= 0 then return false end
		M.window.__messaging_timeout = seconds
		return true
	end,
	filter = {
		default = {
			subscribe   = function(self, events, cb) end,
			unsubscribe = function(self, cb) end,
		},
		windowFocused      = "windowFocused",
		windowTitleChanged = "windowTitleChanged",
	},
}

M.pathwatcher = {
	new = function(_, _) return { start = function(self) return self end, stop = function() end } end,
}

-- openURL is recorded rather than dropped so a test can assert that an action
-- which is SUPPOSED to open a link actually did — the difference between a
-- working binding and a silent no-op is invisible to a stub that ignores it.
M.urlevent = {
	bind      = function() end,
	__opened  = {},
	openURL   = function(url)
		table.insert(M.urlevent.__opened, tostring(url))
	end,
	__reset   = function() M.urlevent.__opened = {} end,
}
local PASTEBOARD_DATA = {}
local PASTEBOARD_COUNTS = {}
local GENERAL_PASTEBOARD = {}
local PASTEBOARD_TEXT_UTI = "public.utf8-plain-text"

local function pasteboard_key(name)
	if name == nil then return GENERAL_PASTEBOARD end
	assert(type(name) == "string" or type(name) == "number",
		"pasteboard name must be a string or number")
	return tostring(name)
end

-- The healthy native contract stores independent UTI-to-byte maps, not Lua
-- table references. Raw strings are immutable, so one table copy suffices.
-- Explicit test overrides remain responsible for daemon/ownership refusals.
M.pasteboard = {
	allContentTypes = function(name)
		local data = PASTEBOARD_DATA[pasteboard_key(name)]
		if not data or next(data) == nil then return {} end
		local types = {}
		for uti in pairs(data) do types[#types + 1] = uti end
		return { types }
	end,
	changeCount = function(name) return PASTEBOARD_COUNTS[pasteboard_key(name)] or 0 end,
	getContents = function(name)
		local data = PASTEBOARD_DATA[pasteboard_key(name)] or {}
		local text = data[PASTEBOARD_TEXT_UTI]
		if text == nil or utf8.len(text) == nil then return nil end
		-- libpasteboard.m pushes UTF8String with lua_pushstring, stopping at NUL.
		return text:match("^[^%z]*")
	end,
	setContents = function(text, name)
		local key = pasteboard_key(name)
		PASTEBOARD_COUNTS[key] = (PASTEBOARD_COUNTS[key] or 0) + 1
		PASTEBOARD_DATA[pasteboard_key(name)] = { [PASTEBOARD_TEXT_UTI] = tostring(text) }
		return true
	end,
	readAllData = function(name)
		local snapshot = {}
		for uti, bytes in pairs(PASTEBOARD_DATA[pasteboard_key(name)] or {}) do
			snapshot[uti] = bytes
		end
		return snapshot
	end,
	writeAllData = function(...)
		local name, contents
		if select("#", ...) == 1 then
			contents = ...
		else
			name, contents = ...
		end
		local key = pasteboard_key(name)
		PASTEBOARD_COUNTS[key] = (PASTEBOARD_COUNTS[key] or 0) + 1
		local data = {}
		PASTEBOARD_DATA[key] = data
		for uti, bytes in pairs(contents) do
			assert(type(uti) == "string" and type(bytes) == "string",
				"pasteboard raw data must map UTI strings to byte strings")
			data[uti] = bytes
		end
		return true
	end,
	clearContents = function(name)
		local key = pasteboard_key(name)
		PASTEBOARD_COUNTS[key] = (PASTEBOARD_COUNTS[key] or 0) + 1
		PASTEBOARD_DATA[pasteboard_key(name)] = nil
	end,
	-- libpasteboard.m writeItemForType: a trailing boolean is `add`; with it the
	-- type joins the current item without clearContents, so the count holds.
	writeDataForUTI = function(...)
		local args = table.pack(...)
		local add = false
		if args.n >= 3 and type(args[args.n]) == "boolean" then
			add = args[args.n]
			args.n = args.n - 1
		elseif args.n >= 3 and args[args.n] == nil then
			args.n = args.n - 1
		end
		local name, uti, bytes
		if args.n == 2 then uti, bytes = args[1], args[2] else name, uti, bytes = args[1], args[2], args[3] end
		assert(type(uti) == "string" and type(bytes) == "string", "writeDataForUTI needs a UTI and its bytes")
		local key = pasteboard_key(name)
		if not add or PASTEBOARD_DATA[key] == nil then
			PASTEBOARD_COUNTS[key] = (PASTEBOARD_COUNTS[key] or 0) + 1
			PASTEBOARD_DATA[key] = {}
		end
		PASTEBOARD_DATA[key][uti] = bytes
		return true
	end,
}
M.osascript = { applescript = function(_) return false, nil, "" end }
M.spaces = {
	focusedSpace = function() return 1 end,
	gotoSpace = function(_) end,
}
M.openConsole = function() end
M.focus = function() end
-- Screen capture entry points refuse to launch without Screen Recording. The
-- default fixture is a granted runtime; permission tests override it.
M.screenRecordingState = function(_) return true end
-- A hotkey stub that returned a bare {delete = noop} could not tell a test
-- whether the binding was ever enabled, disabled, or released — every lifecycle
-- assertion against it was vacuously true. This one records what it was asked to
-- do and exposes the live set, so a leaked hotkey is visible to the suite.
M.hotkey = {
	_bound = {},
	bind = function(mods, key, pressed_fn)
		local entry = {
			mods = mods, key = key, pressed_fn = pressed_fn,
			enabled = true, deleted = false,
		}
		entry.enable = function(self)
			local target = self or entry
			target.enabled = true
			return target
		end
		entry.disable = function(self)
			local target = self or entry
			target.enabled = false
			return target
		end
		entry.delete = function(self)
			local target = self or entry
			target.deleted = true
			target.enabled = false
			for i, held in ipairs(M.hotkey._bound) do
				if held == target then table.remove(M.hotkey._bound, i); break end
			end
			return nil
		end
		table.insert(M.hotkey._bound, entry)
		return entry
	end,
}
M.menubar = { new = function()
	local menubar = {}
	function menubar:setTitle() return self end
	function menubar:setMenu() return self end
	function menubar:setTooltip() return self end
	function menubar:setIcon() return self end
	function menubar:delete() return self end
	return menubar
end }
M.image = { imageFromPath = function(_) return nil end, imageFromName = function(_) return nil end }
M.task = { new = function(_, _)
	local task
	local task_environment = {
		HOME = "/Users/tester",
		PATH = "/usr/bin:/bin",
	}
	task = {
		start = function() return task end,
		terminate = function() end,
		environment = function()
			local copy = {}
			for key, value in pairs(task_environment) do copy[key] = value end
			return copy
		end,
		setEnvironment = function(_, candidate)
			task_environment = {}
			for key, value in pairs(candidate or {}) do task_environment[key] = value end
			return task
		end,
	}
	return task
end }
-- The Dock icon the launcher keeps hidden (core/ui/adapters/dock_tile.lua).
local _dock_icon = false
M.dockicon = {
	visible = function() return _dock_icon end,
	show = function() _dock_icon = true end,
	hide = function() _dock_icon = false end,
}
local _console_on_dock_click = true
M.openConsoleOnDockClick = function(state)
	if state ~= nil then _console_on_dock_click = state end
	return _console_on_dock_click
end
-- usercontent is the JavaScript bridge every webview UI builds at module load
-- time (updater/ui/download_window, ai/ui/model_browser, …). Omitting it made those modules
-- unloadable under the harness, so their logic could only ever be source-guarded.
M.webview = {
	new = function() return {} end,
	usercontent = {
		new = function(_name)
			return {
				setCallback     = function(self) return self end,
				injectScript    = function(self) return self end,
				removeCallback  = function(self) return self end,
			}
		end,
	},
}
M.distributednotifications = { new = function() return { start = function() end, stop = function() end } end }
-- SCNetworkReachability: a target is scheduled by start() and answers through
-- its callback (target, flags); it never answers here, as before a resolution.
M.network = {
	reachability = {
		flags = {
			transientConnection = 1, reachable = 2, connectionRequired = 4, connectionOnTraffic = 8,
			interventionRequired = 16, connectionOnDemand = 32, isLocalAddress = 65536, isDirect = 131072,
		},
		forHostName = function(_)
			local target = {}
			function target:setCallback(_) return self end
			function target:start() return self end
			function target:stop() return self end
			return target
		end,
	},
}
M.alert = setmetatable({
	show = function() return "uuid" end,
	closeAll = function() end,
	closeSpecific = function() end,
}, { __call = function(_, _) end })
M.reload = function() end
M.configdir = "/tmp/test_hammerspoon"
M.shutdownCallback = nil

M.fnutils = {
	concat = function(a, b)
		local out = {}
		for _, v in ipairs(a or {}) do out[#out + 1] = v end
		for _, v in ipairs(b or {}) do out[#out + 1] = v end
		return out
	end,
	contains = function(t, v) for _, x in ipairs(t or {}) do if x == v then return true end end return false end,
	indexOf = function(t, v) for i, x in ipairs(t or {}) do if x == v then return i end end return nil end,
	copy = function(t) local c = {} for k, v in pairs(t or {}) do c[k] = v end return c end,
	map = function(t, fn) local c = {} for i, v in ipairs(t or {}) do c[i] = fn(v) end return c end,
	filter = function(t, fn) local c = {} for _, v in ipairs(t or {}) do if fn(v) then c[#c+1] = v end end return c end,
}

M.inspect = function(v) return tostring(v) end

local HOST_UUID_COUNTER = 0

M.host = {
	operatingSystemVersion = function() return { major = 14, minor = 0, patch = 0 } end,
	operatingSystemVersionString = function() return "macOS 14.0" end,
	interfaceStyle = function() return "Dark" end,
	uuid = function()
		HOST_UUID_COUNTER = HOST_UUID_COUNTER + 1
		return string.format("00000000-0000-4000-8000-%012x", HOST_UUID_COUNTER)
	end,
}




-- =====================================
-- =====================================
-- ======= 10/ Test Reset Hooks ========
-- =====================================
-- =====================================

--- Resets all in-memory stub state. Test helpers should call this before each
--- test to avoid cross-test pollution.
function M.__reset()
	M.window.__windows = {}
	HOST_UUID_COUNTER = 0
	for k in pairs(SETTINGS_STORE) do SETTINGS_STORE[k] = nil end
	for name in pairs(PASTEBOARD_DATA) do PASTEBOARD_DATA[name] = nil end
	for name in pairs(PASTEBOARD_COUNTS) do PASTEBOARD_COUNTS[name] = nil end
	for i = #TIMERS, 1, -1 do TIMERS[i] = nil end
	for i = #KEYSTROKES, 1, -1 do KEYSTROKES[i] = nil end
	for i = #EXEC_CALLS, 1, -1 do EXEC_CALLS[i] = nil end
	for k in pairs(EXEC_RESPONSES) do EXEC_RESPONSES[k] = nil end
	for pid in pairs(APPLICATIONS_BY_PID) do APPLICATIONS_BY_PID[pid] = nil end
	for i = #APPLICATION_QUERIES, 1, -1 do APPLICATION_QUERIES[i] = nil end
	for i = #APPLICATION_QUERY_WATCHER_COUNTS, 1, -1 do APPLICATION_QUERY_WATCHER_COUNTS[i] = nil end
	for id in pairs(APPLICATION_WATCHERS) do APPLICATION_WATCHERS[id] = nil end
	for pid in pairs(AX_APPLICATION_ELEMENTS) do AX_APPLICATION_ELEMENTS[pid] = nil end
	for id in pairs(AX_OBSERVERS) do AX_OBSERVERS[id] = nil end
	for i = #CANVASES, 1, -1 do CANVASES[i] = nil end
	APPLICATION_WATCHER_COUNT = 0
	AX_OBSERVER_COUNT = 0
	INPUT_SOURCE_CALLBACK = nil
	M.http.__reset()
	if M.fs and M.fs.__reset_entries then M.fs.__reset_entries() end
	-- Rebuild the canonical keycodes.map: tests like test_keycodes deliberately
	-- assign a stripped-down literal table to hs.keycodes.map, which would
	-- otherwise leak into later tests that load modules calling Keycodes.to_name
	-- at module-load time (e.g. karabiner.generator).
	if M.keycodes and M.keycodes.__rebuild_map then
		M.keycodes.__rebuild_map()
	end
end

--- Registers a canned response for a shell command pattern (substring match).
--- @param pattern string Substring matched against the command line.
--- @param output string Stdout content the call should return.
--- @param success boolean|nil Whether the simulated process exited cleanly.
function M.__set_exec(pattern, output, success)
	EXEC_RESPONSES[pattern] = { output = output, success = success ~= false, exitType = "exit", rc = 0 }
end

M.__exec_calls = EXEC_CALLS

return M
