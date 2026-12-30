--- _shared/tests/lua/core_text/toml_writer/fixture.lua

--- ==============================================================================
--- MODULE: TOML Writer Fixture
--- DESCRIPTION:
--- Builds a private shared TOML writer over doubles a test controls: an
--- in-memory disk, a recording platform adapter and a configuration journal.
---
--- FEATURES & RATIONALE:
--- 1. Two staging owners, one contract. Linux stages through its exclusive native
---    writer and macOS through stdio; the fixture builds the writer once in each
---    mode on both suites, so neither branch is only checked on its own OS.
--- 2. A virtual disk records every native step in order and injects one fault at
---    a time.
--- 3. Every global, module and native port a fixture replaces is restored, also
---    when a test fails.
--- ==============================================================================

local M = {}

local WRITER = "core.text.engine.toml_codec.writer"
local MIGRATE = "settings.engine.migration.migrate"
local NATIVE_WRITER = "core.fs.engine.regular_file_writer"
local STAGE_OWNER = "core.lifecycle.engine.stage_owner"
local MODULE_LOADER = "core.lifecycle.engine.literal_module_loader"
local FILE_SYSTEM = "core.fs.adapters.file_system"
local LOGGER = "core.logger.engine.logger"
local I18N = "core.i18n.engine.i18n"
-- Every package.loaded entry a fixture may replace while it owns the writer.
local OWNED_MODULES = { WRITER, MIGRATE, NATIVE_WRITER, STAGE_OWNER, MODULE_LOADER, FILE_SYSTEM, LOGGER, I18N }

-- Lua 5.4 moved unpack into table; LuaJIT keeps the global.
local unpack_values = table.unpack or unpack

local TARGET = "/virtual/config.toml"
local WINDOWS_CONFIG = "\\\n;\n?\n!\n-\n"
M.TARGET = TARGET





-- =========================
-- =========================
-- ======= 1/ Values =======
-- =========================
-- =========================

--- Keeps every value of a call, nils included, with their count.
local function pack(...) return { count = select("#", ...), ... } end
M.pack = pack

--- A native step or adapter method that raises one value.
function M.raiser(value) return function() error(value, 0) end end

--- A native step or adapter method answering fixed values, nils included.
function M.answer(...)
	local values = pack(...)
	return function() return unpack_values(values, 1, values.count) end
end





-- ===============================
-- ===============================
-- ======= 2/ Virtual Disk =======
-- ===============================
-- ===============================

local function note(disk, text) disk.trace[#disk.trace + 1] = text end

--- Runs one native step, or the fault that replaces it. A list gives one fault
--- per call, false standing for the real step.
local function step(disk, name, real)
	local fault = disk.faults[name]
	if type(fault) == "table" then fault = table.remove(fault, 1) end
	return (fault or real)()
end

--- Opens a source stream the way the driver's reader answers.
local function read_open(disk, path)
	local bytes = disk.files[path]
	if bytes == nil then return nil, path .. ": No such file or directory", 2 end
	return {
		read = function(_, format)
			return step(disk, "source_read", function()
				if format ~= "*a" then return nil, "partial read" end
				return bytes
			end)
		end,
		close = function()
			note(disk, "read " .. path)
			return step(disk, "source_close", function() return true end)
		end,
	}
end

--- Opens a staging stream; the native owner adds its cleanup and image proof.
local function stage_open(disk, path)
	local stream = {}
	function stream.write(_, bytes)
		note(disk, "write")
		return step(disk, "write", function() disk.files[path] = bytes; return stream end)
	end
	function stream.close()
		note(disk, "close")
		return step(disk, "close", function() return true end)
	end
	if disk.mode ~= "native" then return stream end
	local function discard()
		note(disk, "discard " .. path)
		disk.files[path] = nil
		return true
	end
	local function image(expected)
		note(disk, "image")
		return step(disk, "image", function() return disk.files[path] == expected end)
	end
	return stream, nil, nil, discard, image
end

--- An in-memory disk behind the writer's native ports.
--- @param files table Path to bytes.
--- @param mode string "native" or "stdio" staging.
--- @return table disk files, trace, faults, stage
function M.virtual_disk(files, mode)
	local disk = { files = files, trace = {}, faults = {}, mode = mode }
	disk.stage = TARGET .. (mode == "native" and ".staged" or ".tmp")
	function disk.read_open(path)
		return step(disk, "source_open", function() return read_open(disk, path) end)
	end
	function disk.stage_open(path, open_mode)
		note(disk, "open " .. path .. " " .. tostring(open_mode))
		return step(disk, "open", function() return stage_open(disk, path) end)
	end
	function disk.rename(from, to)
		note(disk, "rename " .. from .. " " .. to)
		return step(disk, "rename", function()
			disk.files[to], disk.files[from] = disk.files[from], nil
			return true
		end)
	end
	function disk.remove(path)
		note(disk, "remove " .. path)
		return step(disk, "remove", function()
			if disk.files[path] == nil then return nil, path .. ": No such file or directory", 2 end
			disk.files[path] = nil
			return true
		end)
	end
	return disk
end





-- ==========================
-- ==========================
-- ======= 3/ Journal =======
-- ==========================
-- ==========================

--- A journal of registered configurations, issued under the migration engine's
--- own source name because the writer accepts no other origin.
local function journal_owner(journal, genuine)
	local compile = loadstring or load
	local source = debug.getinfo(genuine.writer_admission_factory, "S").source
	local issue = assert(compile("local issue = ... return function(...) return issue(...) end", source))
	local owner = {}
	owner.writer_admission_factory = issue(function(origin, ports)
		journal.origin, journal.ports, journal.owner = origin, ports, owner
		if journal.issue then return journal.issue(owner) end
		return owner, journal.capture, journal.read
	end)
	if journal.prepare_owner then journal.prepare_owner(owner) end
	return owner
end

--- A journal that admits every configuration operation until a test refuses one.
--- `refuse[operation]` refuses the capture, `closed[operation]` lets the capture
--- pass and refuses at its final check, `released[operation]` answers as for a
--- file no configuration registered.
--- @return table journal
function M.open_journal()
	local journal = { calls = {}, refuse = {}, closed = {}, released = {} }
	function journal.capture(path, source, candidate, operation, adapter)
		journal.calls[#journal.calls + 1] = { path = path, status = source.status, content = source.content,
			candidate = candidate, operation = operation, adapter = adapter }
		if journal.on_capture then journal.on_capture(operation) end
		if journal.released[operation] then return nil end
		if journal.refuse[operation] then return false end
		return function()
			local answer = journal.closed[operation]
			if answer ~= nil then return answer end
			return true
		end, { status = source.status, content = source.content }
	end
	function journal.read()
		if journal.released.read then return nil end
		if journal.refuse.read then return false end
		return function()
			if journal.closed.read ~= nil then return journal.closed.read end
			return true
		end
	end
	return journal
end

--- The three replacements after which no earlier admission may stand.
M.REPLACEMENTS = {
	writer = function() package.loaded[WRITER] = {} end,
	migration = function() package.loaded[MIGRATE] = {} end,
	factory = function(journal) journal.owner.writer_admission_factory = function() end end,
}

--- The admitted publisher of an adapter: it asks once more, just before writing.
function M.admitted_write(_, _, _, _, admission)
	return admission() == true, "admission lost"
end





-- =================================
-- =================================
-- ======= 4/ Private Writer =======
-- =================================
-- =================================

--- What a test reads beside the writer: its clock and what it logged.
local function open_environment()
	local env = { logs = {}, clock = 1000 }
	local function log(level)
		return function(scope, template, ...)
			env.logs[#env.logs + 1] = { level = level, scope = scope, text = string.format(template, ...) }
		end
	end
	env.logger = { debug = log("debug"), info = log("info"), warn = log("warn"), error = log("error") }
	--- The levels logged since the last call, in order; the writer owns one scope.
	function env.take_levels()
		local levels = {}
		for _, record in ipairs(env.logs) do
			levels[#levels + 1] = record.level .. (record.scope == "toml_writer" and "" or " outside toml_writer")
		end
		env.last_text = #env.logs > 0 and env.logs[#env.logs].text or nil
		env.logs = {}
		return table.concat(levels, " ")
	end
	return env
end

--- Interface texts by key; an unlisted key shows as "<key>", false as nothing.
local function translations(options)
	return {
		get = function(key)
			if options.text and options.text[key] ~= nil then return options.text[key] or nil end
			return "<" .. key .. ">"
		end,
		get_locale = function() return options.locale or "fr" end,
	}
end

--- Makes the next writer stage through the given owner. The writer asks the
--- module path once whether its driver ships the native one.
local function select_staging(disk)
	local native = disk.mode == "native"
	package.loaded[MODULE_LOADER] = { searchpath = function(name)
		assert(name == NATIVE_WRITER, "only the native writer is looked up")
		return native and "native" or nil
	end }
	package.loaded[NATIVE_WRITER] = native and { open = disk.stage_open } or nil
	package.loaded[STAGE_OWNER] = native and { stage_path = function(path) return path .. ".staged" end } or nil
end

--- Remembers every module and native port, and returns what puts them back.
local function remember_ports(source_open, extra_modules)
	local loaded, preload = {}, {}
	for _, name in ipairs(OWNED_MODULES) do loaded[name], preload[name] = package.loaded[name], package.preload[name] end
	local open, rename, remove, time = io.open, os.rename, os.remove, os.time
	local source, config = source_open.open, package.config
	return function()
		io.open, os.rename, os.remove, os.time = open, rename, remove, time
		source_open.open, package.config = source, config
		for _, name in ipairs(OWNED_MODULES) do package.loaded[name], package.preload[name] = loaded[name], preload[name] end
		for name in pairs(extra_modules) do
			if preload[name] == nil then package.preload[name] = nil end
		end
	end, loaded
end

--- Builds a private writer and hands it to body, then restores every global,
--- module and native port the fixture replaced.
--- @param options table disk, journal, text (i18n key to text), locale, modules,
---   windows, construct (runs in place of the writer's own loading).
--- @param body function Receives the writer and its environment.
function M.with_writer(options, body)
	-- Load the genuine family first, so nothing keeps a fixture's double.
	require(WRITER)
	require("hotstrings.engine.catalogue.personal_model")
	require("core.text.engine.toml_codec.record_list")
	require("core.text.engine.toml_codec.leaf_rows")
	local SourceOpen = require("core.text.engine.toml_codec.source_open")
	local genuine_migrate = require(MIGRATE)
	local env, disk, modules = open_environment(), options.disk, options.modules or {}
	local restore, loaded = remember_ports(SourceOpen, modules)
	local called, detail = xpcall(function()
		package.loaded[LOGGER], package.loaded[I18N] = env.logger, translations(options)
		if options.journal then package.loaded[MIGRATE] = journal_owner(options.journal, genuine_migrate) end
		if disk then select_staging(disk) end
		for name, value in pairs(modules) do package.loaded[name], package.preload[name] = nil, value end
		package.loaded[WRITER] = nil
		if options.construct then return options.construct(env) end
		local writer = require(WRITER)
		os.time = function() return env.clock end
		if disk then
			package.loaded[MODULE_LOADER] = loaded[MODULE_LOADER]
			SourceOpen.open = disk.read_open
			io.open, os.rename, os.remove = disk.stage_open, disk.rename, disk.remove
			if options.windows then package.config = WINDOWS_CONFIG end
		end
		body(writer, env)
	end, debug.traceback)
	restore()
	if not called then error(detail, 0) end
end





-- ==========================
-- ==========================
-- ======= 5/ Adapter =======
-- ==========================
-- ==========================

--- An adapter over one in-memory file which records every call it receives.
--- @param source string|nil Bytes the file holds; nil means absent.
--- @param methods table Method name to handler, or true to acknowledge.
--- @return table adapter
--- @return table calls Method, argument count and arguments of each call.
function M.recording_adapter(source, methods)
	local adapter, calls = {}, {}
	methods.read_with_status = methods.read_with_status or function()
		if source == nil then return nil, "absent" end
		return source, "ok"
	end
	for name, handler in pairs(methods) do
		adapter[name] = function(...)
			calls[#calls + 1] = { name = name, count = select("#", ...), ... }
			if handler == true then return true end
			return handler(...)
		end
	end
	return adapter, calls
end

--- The names of the calls an adapter received, in order.
function M.call_names(calls)
	local names = {}
	for _, call in ipairs(calls) do names[#names + 1] = call.name end
	return table.concat(names, " ")
end

return M
