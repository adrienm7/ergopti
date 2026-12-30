--- tests/support/menu/native_trace_mut.lua

--- ==============================================================================
--- MODULE: Native Call Trace (Linux tray tests)
--- DESCRIPTION:
--- One ordered trace of everything a tray module says to the outside: native
--- calls, log lines, perf counters and dependency calls, each rendered with its
--- exact arguments, so a test states the whole conversation and any changed
--- constant, order, argument or dropped call shows up as a different line.
---
--- FEATURES & RATIONALE:
--- 1. Strings are quoted and numbers are not, so a dropped conversion shows.
--- 2. Handles are named by creation order (« menu#1 ») and kept weakly: the
---    recorder never keeps alive what the module under test released.
--- 3. An undeclared native name raises, as a missing FFI declaration would.
--- ==============================================================================

local M = {}

local LOG_LEVELS = { "debug", "trace", "done", "info", "start", "success", "warn", "error", "evidence" }




-- ==============================================
-- ==============================================
-- ======= 1/ The trace =========================
-- ==============================================
-- ==============================================

--- Renders one argument as it appears in a trace line.
--- @param value any
--- @return string
function M.render(value)
	if type(value) == "string" then return '"' .. value:gsub("\n", "\\n") .. '"' end
	if type(value) == "number" then return string.format("%g", value) end
	if type(value) == "table" and value.name then return value.name end
	if type(value) == "function" then return "<function>" end
	return tostring(value)
end

--- Renders a call's arguments, nil ones included.
--- @param ... any
--- @return string
local function render_all(...)
	local parts = {}
	for index = 1, select("#", ...) do parts[index] = M.render((select(index, ...))) end
	return table.concat(parts, ", ")
end

--- Says where two traces part, for a failure a person can read.
--- @param actual table Lines.
--- @param expected table Lines.
--- @return string « none », or the first differing line of each.
function M.difference(actual, expected)
	for index = 1, math.max(#actual, #expected) do
		if actual[index] ~= expected[index] then
			return string.format("line %d: got %s, expected %s", index, tostring(actual[index]), tostring(expected[index]))
		end
	end
	return "none"
end

--- Starts an empty trace.
--- @return table trace
function M.new()
	local trace = { lines = {}, handles = setmetatable({}, { __mode = "v" }), made = 0 }

	--- Records one line.
	--- @param line string
	function trace.say(line) trace.lines[#trace.lines + 1] = line end

	--- Records one call with its arguments.
	--- @param name string
	--- @param ... any
	function trace.call(name, ...) trace.say(name .. "(" .. render_all(...) .. ")") end

	--- Hands out the lines recorded so far and starts over.
	--- @return table lines
	function trace.take()
		local lines = trace.lines
		trace.lines = {}
		return lines
	end

	--- Creates a named native handle.
	--- @param kind string
	--- @return table handle
	function trace.handle(kind)
		trace.made = trace.made + 1
		local handle = { name = kind .. "#" .. trace.made, signals = {} }
		trace.handles[handle.name] = handle
		return handle
	end

	return trace
end




-- ==============================================
-- ==============================================
-- ======= 2/ Doubles ===========================
-- ==============================================
-- ==============================================

--- A logger writing « level [tag] message » lines into the trace.
--- @param trace table
--- @return table logger
function M.logger(trace)
	local logger = {}
	for _, level in ipairs(LOG_LEVELS) do
		logger[level] = function(tag, format, ...)
			trace.say(level .. " [" .. tag .. "] " .. string.format(format, ...))
		end
	end
	return logger
end

--- Perf counters writing into the trace; a stamp names the span it opened.
--- @param trace table
--- @return table perf
function M.perf(trace)
	return {
		count = function(name, amount) trace.call("perf.count", name, amount) end,
		clock = function() trace.call("perf.clock") return 41 end,
		span = function(name, started) trace.call("perf.span", name, started) return 1 end,
		trace = function(name) trace.call("perf.trace", name) return 42 end,
		done = function(name, started, detail) trace.call("perf.done", name, started, detail) return 1 end,
	}
end

--- The timings registry, answering only the keys a test declares.
--- @param values table « section.key » -> number
--- @return table timings
function M.timings(values)
	local function read(section, key)
		return assert(values[section .. "." .. key], "undeclared timing " .. section .. "." .. key)
	end
	return { ms = read, count = read }
end

--- A native library that records every call.
--- @param trace table
--- @param names string Space-separated functions it exports.
--- @param answers table name -> function(...) giving the call's result.
--- @return table library
function M.library(trace, names, answers)
	local library = {}
	for name in names:gmatch("%S+") do
		library[name] = function(...)
			trace.call(name, ...)
			local answer = answers[name]
			if answer then return answer(...) end
		end
	end
	return setmetatable(library, { __index = function(_, name) error("undeclared native symbol " .. tostring(name), 2) end })
end




-- ==============================================
-- ==============================================
-- ======= 3/ Scoped replacements ===============
-- ==============================================
-- ==============================================

--- Runs a body with fields of a table replaced, and puts them back on every path.
--- @param target table package.loaded, os, io or _G.
--- @param values table name -> replacement; false removes the entry.
--- @param body function
--- @return any The body's results.
function M.with(target, values, body)
	local saved = {}
	for name, value in pairs(values) do
		saved[name] = { value = rawget(target, name) }
		target[name] = value or nil
	end
	local results = { pcall(body) }
	for name, entry in pairs(saved) do target[name] = entry.value end
	if not results[1] then error(results[2], 0) end
	return (table.unpack or unpack)(results, 2, 5)
end

--- Runs a body and refuses any global it leaves: a module's state is its own.
--- @param body function
--- @return any The body's results.
function M.without_new_globals(body)
	local known = {}
	for name in pairs(_G) do known[name] = true end
	local results = { pcall(body) }
	local leaked = {}
	for name in pairs(_G) do
		if not known[name] then leaked[#leaked + 1] = tostring(name) end
	end
	for _, name in ipairs(leaked) do rawset(_G, name, nil) end
	if not results[1] then error(results[2], 0) end
	if #leaked > 0 then error("left as globals: " .. table.concat(leaked, ", "), 0) end
	return (table.unpack or unpack)(results, 2, 5)
end

--- Runs a body while one module cannot be required.
--- @param name string
--- @param body function
--- @return any The body's results.
function M.without_module(name, body)
	return M.with(package.preload, { [name] = function() error("absent module " .. name, 0) end }, function()
		return M.with(package.loaded, { [name] = false }, body)
	end)
end

--- An open file double: records what is asked of it.
--- @param trace table
--- @param content any What read() answers.
--- @return table handle
function M.file(trace, content)
	return {
		read = function(_, format) trace.call("file:read", format) return content end,
		close = function() trace.call("file:close") return true end,
	}
end

--- io.open answering from a table; other paths reach the real one.
--- @param trace table
--- @param files table path -> file double, or a string refusal.
--- @return function open
function M.opener(trace, files)
	local real = io.open
	return function(path, mode)
		local file = files[path]
		if file == nil then return real(path, mode) end
		trace.call("io.open", path, mode)
		if type(file) == "string" then return nil, file ~= "" and file or nil end
		return file
	end
end




-- ==============================================
-- ==============================================
-- ======= 4/ Real FFI declarations =============
-- ==============================================
-- ==============================================

--- Renders a C type the FFI parsed, typedefs resolved.
--- @param info function ffi.typeinfo
--- @param id integer
--- @return string
local function type_name(info, id)
	local entry = assert(info(id), "no C type " .. id)
	local bits = require("bit")
	local kind, child = bits.rshift(entry.info, 28), bits.band(entry.info, 0xffff)
	local const = bits.band(entry.info, 0x02000000) ~= 0
	if kind == 0 then
		local unsigned = bits.band(entry.info, 0x00800000) ~= 0
		return (const and "const " or "") .. (unsigned and "uint" or "int") .. entry.size * 8
	elseif kind == 1 then
		local fields, field = {}, entry.sib
		while field do
			local member = info(field)
			fields[#fields + 1] = member.name .. ":" .. type_name(info, bits.band(member.info, 0xffff)) .. "@" .. member.size
			field = member.sib
		end
		return "struct{" .. table.concat(fields, " ") .. "}"
	elseif kind == 2 then return type_name(info, child) .. "*"
	elseif kind == 4 then return const and "const void" or "void"
	elseif kind == 6 then
		local parameters, parameter = {}, entry.sib
		while parameter do
			local member = info(parameter)
			parameters[#parameters + 1] = type_name(info, bits.band(member.info, 0xffff))
			parameter = member.sib
		end
		return type_name(info, child) .. "(" .. table.concat(parameters, ", ") .. ")"
	elseif kind == 7 then return type_name(info, child)
	end
	error("unexpected C type kind " .. kind)
end

--- Declares C text with the real FFI and reads back what each new name means.
--- The FFI keeps the first declaration of a name for the whole process, so each
--- text is declared under suffixed names: what another suite declared before can
--- neither hide nor stand in for what this text says.
--- @param ffi table The real LuaJIT FFI.
--- @param text string
--- @return table declared name -> rendered type, for the names this text adds.
function M.declare(ffi, text)
	local first = 1
	while ffi.typeinfo(first) do first = first + 1 end
	-- The next type id only grows, whichever copy of this module asks.
	local suffix = "_text" .. first
	text = text:gsub("([%w_]+)%(", "%1" .. suffix .. "(")
	local types = {}
	for line in text:gmatch("typedef[^\n]*") do types[line:match("%(%*([%w_]+)%)") or line:match("([%w_]+);$")] = true end
	ffi.cdef((text:gsub("[%w_]+", function(word) return types[word] and word .. suffix or nil end)))
	local declared, id = {}, first
	local bits = require("bit")
	while ffi.typeinfo(id) do
		local entry = ffi.typeinfo(id)
		local kind = bits.rshift(entry.info, 28)
		if entry.name and (kind == 6 or kind == 7) then
			declared[(entry.name:gsub(suffix .. "$", ""))] = type_name(ffi.typeinfo, id)
		end
		id = id + 1
	end
	return declared
end

return M
