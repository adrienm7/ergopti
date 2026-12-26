--- tests/support/platform/input_devices_fixture.lua

--- ==============================================================================
--- MODULE: Input Device Ports
--- DESCRIPTION:
--- What the input device tests put around a module: a foreign function interface
--- that answers as LuaJIT's does (an undeclared symbol and an unknown library
--- raise, a buffer has a capacity), a file the kernel would serve, modules
--- replaced for one body, and a recorder of the levels written to the log.
--- ==============================================================================

local M = {}

local LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error" }

--- Runs a body with some modules replaced, then puts the loader back.
--- @param modules table Module name to its double, or to false when it is absent.
--- @param body function
--- @return any ... What the body returned.
function M.with_modules(modules, body)
	local loaded, preload = {}, {}
	for name, double in pairs(modules) do
		loaded[name], preload[name] = package.loaded[name] or false, package.preload[name] or false
		package.loaded[name] = double or nil
		if double == false then package.preload[name] = function() error("module '" .. name .. "' not found", 0) end end
	end
	local results = { pcall(body) }
	for name in pairs(modules) do
		package.loaded[name], package.preload[name] = loaded[name] or nil, preload[name] or nil
	end
	if not results[1] then error(results[2], 0) end
	return unpack(results, 2)
end

--- Runs a body with one path served from memory.
--- @param path string
--- @param content string|nil What it holds; nil when it cannot be opened.
--- @param body function
--- @return table served { opened, closed }: how often the path was.
function M.with_file(path, content, body)
	local open, served = io.open, { opened = 0, closed = 0 }
	io.open = function(asked, mode, ...)
		if asked ~= path then return open(asked, mode, ...) end
		if not (mode or "r"):match("^r") then return nil, path .. ": Invalid argument", 22 end
		served.opened = served.opened + 1
		if content == nil then return nil, path .. ": No such file or directory", 2 end
		local file, handle = assert(io.tmpfile()), {}
		file:write(content)
		file:seek("set")
		function handle:read(...) return file:read(...) end
		function handle:close()
			served.closed = served.closed + 1
			return file:close()
		end
		return handle
	end
	local ok, failure = pcall(body)
	io.open = open
	if not ok then error(failure, 0) end
	return served
end

--- Records what a body writes to the log, in order.
--- @param body function
--- @return table lines { level, text } of each.
function M.log_lines(body)
	local Logger = require("core.logger.engine.shim")
	local lines, saved = {}, {}
	for _, level in ipairs(LEVELS) do
		saved[level] = Logger[level]
		Logger[level] = function(tag, message, ...)
			assert(type(tag) == "string" and tag ~= "", "a log line names the module that writes it")
			lines[#lines + 1] = { level = level, text = string.format(message, ...) }
		end
	end
	local ok, failure = pcall(body)
	for level, write in pairs(saved) do Logger[level] = write end
	if not ok then error(failure, 0) end
	return lines
end

--- A library whose symbols must be declared before they are read.
local function declared_only(ffi, library)
	return setmetatable({}, { __index = function(_, symbol)
		if not ffi.declared:find(symbol .. "(", 1, true) then
			error("missing declaration for symbol '" .. symbol .. "'", 0)
		end
		return library[symbol]
	end })
end

--- A foreign function interface.
--- @param options table { refusals = { [n] = message of the nth cdef },
---   redefined = whether a refused declaration is already known,
---   libraries = { soname = symbols }, sizeof = function(name) }
--- @return table ffi with `declared`, `cdefs`, `loads` and `measures` recorded.
function M.ffi(options)
	local ffi = { declared = "", cdefs = 0, loads = {}, measures = 0 }
	function ffi.cdef(text)
		ffi.cdefs = ffi.cdefs + 1
		local refusal = (options.refusals or {})[ffi.cdefs]
		if not refusal or options.redefined then ffi.declared = ffi.declared .. text end
		if refusal then error(refusal, 0) end
	end
	function ffi.load(name)
		ffi.loads[#ffi.loads + 1] = name
		local library = (options.libraries or {})[name]
		if not library then error(name .. ": cannot open shared object file", 0) end
		return declared_only(ffi, library)
	end
	function ffi.new(kind)
		return { capacity = assert(tonumber(kind:match("^char%[(%d+)%]$")), "a character buffer"), bytes = "" }
	end
	function ffi.string(buffer, length) return buffer.bytes:sub(1, length) end
	function ffi.sizeof(name)
		ffi.measures = ffi.measures + 1
		if not ffi.declared:find(name, 1, true) then error("undeclared or implicit tag '" .. name .. "'", 0) end
		return options.sizeof(name)
	end
	return ffi
end

return M
