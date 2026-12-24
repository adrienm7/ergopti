--- _shared/tests/lua/core_text/toml_writer_publication_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Publication Contract
--- DESCRIPTION:
--- What a caller of the shared TOML writer observes when it publishes, reads or
--- removes a file: the bytes left on disk, the stage that must not stay behind,
--- the calls a platform adapter receives and the exact refusal.
---
--- FEATURES & RATIONALE:
--- 1. Two staging owners, one contract. Linux stages through its exclusive native
---    writer and macOS through stdio; the fixture builds the writer once in each
---    mode on both suites, so neither branch is only checked on its own OS.
--- 2. A virtual disk records every native step in order and injects one fault at
---    a time. Real files cover the lane's own staging owner.
--- 3. The fixture is exported (M.with_writer, M.virtual_disk): the documents and
---    refusals contracts of the same writer use it too.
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





-- ==========================
-- ==========================
-- ======= 1/ Fixture =======
-- ==========================
-- ==========================

--- An in-memory disk behind the writer's native ports.
--- @param files table Path to bytes.
--- @param mode string "native" or "stdio" staging.
--- @return table disk files, trace, faults, stage
function M.virtual_disk(files, mode)
	local disk = { files = files, trace = {}, faults = {}, mode = mode }
	disk.stage = TARGET .. (mode == "native" and ".staged" or ".tmp")
	local function note(text) disk.trace[#disk.trace + 1] = text end
	-- A fault replaces one native step. A list gives one fault per call, false
	-- standing for the real step.
	local function step(name, real)
		local fault = disk.faults[name]
		if type(fault) == "table" then fault = table.remove(fault, 1) end
		return (fault or real)()
	end

	function disk.read_open(path)
		return step("source_open", function()
			local bytes = disk.files[path]
			if bytes == nil then return nil, path .. ": No such file or directory", 2 end
			return {
				read = function(_, format)
					return step("source_read", function()
						if format ~= "*a" then return nil, "partial read" end
						return bytes
					end)
				end,
				close = function()
					note("read " .. path)
					return step("source_close", function() return true end)
				end,
			}
		end)
	end
	local function stage_open(path, open_mode)
		note("open " .. path .. " " .. tostring(open_mode))
		return step("open", function()
			local stream = {}
			function stream.write(_, bytes)
				note("write")
				return step("write", function() disk.files[path] = bytes; return stream end)
			end
			function stream.close()
				note("close")
				return step("close", function() return true end)
			end
			if mode ~= "native" then return stream end
			local function discard()
				note("discard " .. path)
				disk.files[path] = nil
				return true
			end
			local function image(expected)
				note("image")
				return step("image", function() return disk.files[path] == expected end)
			end
			return stream, nil, nil, discard, image
		end)
	end
	disk.native_writer = { open = stage_open }
	function disk.io_open(path, open_mode)
		return stage_open(path, open_mode)
	end
	function disk.rename(from, to)
		note("rename " .. from .. " " .. to)
		return step("rename", function()
			disk.files[to], disk.files[from] = disk.files[from], nil
			return true
		end)
	end
	function disk.remove(path)
		note("remove " .. path)
		return step("remove", function()
			if disk.files[path] == nil then return nil, path .. ": No such file or directory", 2 end
			disk.files[path] = nil
			return true
		end)
	end
	return disk
end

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

--- Builds a private writer and hands it to body, then restores every global,
--- module and native port the fixture replaced.
--- @param options table disk, mode, journal, text (i18n key to text), locale, modules.
--- @param body function Receives the writer and its environment.
function M.with_writer(options, body)
	-- Load the genuine family first, so nothing keeps a fixture's double.
	require(WRITER)
	require("hotstrings.engine.catalogue.personal_model")
	require("core.text.engine.toml_codec.record_list")
	require("core.text.engine.toml_codec.leaf_rows")
	local SourceOpen = require("core.text.engine.toml_codec.source_open")
	local genuine_migrate = require(MIGRATE)
	local saved, saved_preload = {}, {}
	for _, name in ipairs(OWNED_MODULES) do
		saved[name], saved_preload[name] = package.loaded[name], package.preload[name]
	end
	local natives = { open = io.open, rename = os.rename, remove = os.remove, time = os.time,
		source = SourceOpen.open, config = package.config }
	local env = { logs = {}, clock = 1000, genuine_migrate = genuine_migrate }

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

	local disk, mode = options.disk, options.mode or options.disk and options.disk.mode
	local called, detail = xpcall(function()
		package.loaded[LOGGER] = env.logger
		package.loaded[I18N] = {
			get = function(key)
				if options.text and options.text[key] ~= nil then return options.text[key] or nil end
				return "<" .. key .. ">"
			end,
			get_locale = function() return options.locale or "fr" end,
		}
		if options.journal then package.loaded[MIGRATE] = journal_owner(options.journal, genuine_migrate) end
		if mode then
			-- The writer asks the module path once whether its driver ships the
			-- native staging owner.
			package.loaded[MODULE_LOADER] = { searchpath = function(name)
				assert(name == NATIVE_WRITER, "only the native writer is looked up")
				return mode == "native" and "native" or nil
			end }
			package.loaded[NATIVE_WRITER] = mode == "native" and disk.native_writer or nil
			package.loaded[STAGE_OWNER] = mode == "native"
				and { stage_path = function(path) return path .. ".staged" end } or nil
		end
		for name, value in pairs(options.modules or {}) do
			package.loaded[name] = nil
			package.preload[name] = value
		end
		package.loaded[WRITER] = nil
		if options.construct then return options.construct(env) end
		local writer = require(WRITER)
		if mode then package.loaded[MODULE_LOADER] = saved[MODULE_LOADER] end
		os.time = function() return env.clock end
		if disk then
			SourceOpen.open = disk.read_open
			io.open, os.rename, os.remove = disk.io_open, disk.rename, disk.remove
			if options.windows then package.config = WINDOWS_CONFIG end
		end
		body(writer, env)
	end, debug.traceback)

	io.open, os.rename, os.remove, os.time = natives.open, natives.rename, natives.remove, natives.time
	SourceOpen.open, package.config = natives.source, natives.config
	for _, name in ipairs(OWNED_MODULES) do
		package.loaded[name], package.preload[name] = saved[name], saved_preload[name]
	end
	for name in pairs(options.modules or {}) do
		if saved_preload[name] == nil then package.preload[name] = nil end
	end
	if not called then error(detail, 0) end
end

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

local function pack(...) return { count = select("#", ...), ... } end
M.pack = pack

local function raiser(value) return function() error(value, 0) end end
M.raiser = raiser

--- A native step or adapter method answering fixed values, nils included.
local function answer(...)
	local values = pack(...)
	return function() return unpack_values(values, 1, values.count) end
end
M.answer = answer





-- ==============================
-- ==============================
-- ======= 2/ Disk Stages =======
-- ==============================
-- ==============================

local function register_real_files(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq

	--- Runs body on a real path, then removes the file and its possible stages.
	local function with_file(bytes, body)
		local path = os.tmpname()
		local has_stage_owner, StageOwner = pcall(require, STAGE_OWNER)
		local stages = { path .. ".tmp", has_stage_owner and StageOwner.stage_path(path) or nil }
		local function read(target)
			local file = io.open(target, "rb")
			if not file then return nil end
			local content = file:read("*a")
			file:close()
			return content
		end
		os.remove(path)
		if bytes then
			local file = assert(io.open(path, "wb"))
			file:write(bytes); file:close()
		end
		local called, detail = xpcall(function()
			body(path, read)
			for _, stage in ipairs(stages) do helpers.assert_nil(read(stage), "no stage stays beside the file") end
		end, debug.traceback)
		os.remove(path)
		for _, stage in ipairs(stages) do os.remove(stage) end
		if not called then error(detail, 0) end
	end

	describe("toml writer publication: real files", function()
		it("writer publication creates and replaces exactly the given bytes", function()
			M.with_writer({}, function(writer)
				with_file(nil, function(path, read)
					local first, second = "a = \"\0\r\n\195\169\"\n", "b = 2\n"
					eq(pack(writer.publish_if_unchanged(path, first, nil, { status = "absent" })), { count = 1, true },
						"an absent file is created")
					eq(read(path), first, "every byte reaches the disk")
					eq(pack(writer.publish_if_unchanged(path, second, nil, { status = "ok", content = first })),
						{ count = 1, true }, "the bytes the caller read are replaced")
					eq(read(path), second)
				end)
			end)
		end)

		it("writer publication leaves a file another writer changed", function()
			M.with_writer({}, function(writer)
				with_file("newer\n", function(path, read)
					eq({ writer.publish_if_unchanged(path, "mine\n", nil, { status = "ok", content = "older\n" }) },
						{ false, "source changed before publication: ok" })
					eq({ writer.publish_if_unchanged(path, "mine\n", nil, { status = "absent" }) },
						{ false, "source changed before publication: ok" }, "a file created since is kept")
					eq(read(path), "newer\n")
				end)
			end)
		end)

		it("writer publication removes a file only while it holds the published bytes", function()
			M.with_writer({}, function(writer)
				with_file("edited\n", function(path, read)
					eq({ writer.remove_if_unchanged(path, nil, { status = "ok", content = "published\n" }) },
						{ false, "source changed before removal: ok" })
					eq(read(path), "edited\n")
					eq(pack(writer.remove_if_unchanged(path, nil, { status = "ok", content = "edited\n" })), { count = 1, true })
					helpers.assert_nil(read(path), "the file is gone")
				end)
			end)
		end)
	end)
end

local function register_stages(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq
	local OLD = { status = "ok", content = "old" }

	--- Publishes "new" over "old" with one fault and returns what is observable.
	local function publish(mode, fault, extra)
		extra = extra or {}
		local disk = M.virtual_disk({ [TARGET] = "old" }, mode)
		for name, value in pairs(fault or {}) do disk.faults[name] = value end
		local result
		M.with_writer({ disk = disk, windows = extra.windows }, function(writer)
			result = pack(writer.publish_if_unchanged(TARGET, "new", nil, extra.expected or OLD, nil, extra.admission))
		end)
		return result, disk
	end

	describe("toml writer publication: staging", function()
		for _, mode in ipairs({ "native", "stdio" }) do
			local stage = M.virtual_disk({}, mode).stage
			local opened = "open " .. stage .. (mode == "native" and " wx" or " w")
			local dropped = (mode == "native" and "discard " or "remove ") .. stage
			local renamed = "rename " .. stage .. " " .. TARGET

			it("writer publication stages, rechecks the source, then renames (" .. mode .. ")", function()
				local result, disk = publish(mode)
				eq(result, { count = 1, true })
				eq(disk.files, { [TARGET] = "new" }, "only the published file stays")
				local expected = { opened, "write", "close", "read " .. TARGET }
				if mode == "native" then expected[#expected + 1] = "image" end
				expected[#expected + 1] = renamed
				eq(disk.trace, expected)
			end)

			it("writer publication keeps the live file on every staging fault (" .. mode .. ")", function()
				local open_only, written = { opened }, { opened, "write", "close", dropped }
				local checked = { opened, "write", "close", "read " .. TARGET, dropped }
				local before_rename = { opened, "write", "close", "read " .. TARGET }
				if mode == "native" then before_rename[#before_rename + 1] = "image" end
				local at_rename = { unpack_values(before_rename) }
				at_rename[#at_rename + 1] = renamed; at_rename[#at_rename + 1] = dropped
				local cases = {
					{ "open", answer(nil, "read-only disk", 30), "cannot open staging file: read-only disk", open_only },
					{ "open", raiser("open broke"), "cannot open staging file: open broke", open_only },
					{ "write", answer(nil, "disk full"), "write failed: disk full", written },
					{ "write", answer(false, "disk full"), "write failed: disk full", written },
					{ "write", raiser("write broke"), "write failed: write broke", written },
					{ "close", answer(nil, "flush lost"), "close failed: flush lost", written },
					{ "close", answer(false, "flush lost"), "close failed: flush lost", written },
					{ "close", raiser("close broke"), "close failed: close broke", written },
					{ "source_open", answer(nil, "No such file", 2), "source changed before publication: absent", { opened, "write", "close", dropped } },
					{ "source_read", answer("edited"), "source changed before publication: ok", checked },
					{ "source_read", answer(nil, "I/O error"), "source changed before publication: source read failed: I/O error", checked },
					{ "rename", answer(nil, "busy"), "rename failed: busy", at_rename },
					{ "rename", answer(1, "unproven"), "rename failed: unproven", at_rename },
					{ "rename", raiser("rename broke"), "rename failed: rename broke", at_rename },
					-- An unreadable source proves nothing, even to a caller whose own read failed.
					{ "source_open", answer(nil, "Permission denied", 13), "source changed before publication: source open failed: Permission denied",
						{ opened, "write", "close", dropped }, { status = "error" } },
					{ "source_open", answer(nil, "Permission denied", 13), "source changed before publication: source open failed: Permission denied",
						{ opened, "write", "close", dropped }, { status = "absent" } },
					-- A raised value is never read as the step's own answer.
					{ "rename", raiser(true), "rename failed: true", at_rename },
				}
				for index, case in ipairs(cases) do
					local label = case[1] .. " fault, case " .. index
					local result, disk = publish(mode, { [case[1]] = case[2] }, { expected = case[5] })
					eq(result, { count = 2, false, case[3] }, label)
					eq(disk.trace, case[4], label .. ": steps")
					eq(disk.files, { [TARGET] = "old" }, label .. ": the live file stays and the stage goes")
				end
			end)

			it("writer publication creates a file only while it is still absent (" .. mode .. ")", function()
				local disk = M.virtual_disk({}, mode)
				M.with_writer({ disk = disk }, function(writer)
					eq({ writer.publish_if_unchanged(TARGET, "new", nil, { status = "absent" }) }, { true })
					eq(disk.files, { [TARGET] = "new" })
				end)
				local result
				result, disk = publish(mode, nil, { expected = { status = "absent", content = "new" } })
				eq(result, { count = 2, false, "source changed before publication: ok" }, "a file created since is kept")
				eq(disk.files, { [TARGET] = "old" })
				-- An empty file and no file are different sources.
				disk = M.virtual_disk({}, mode)
				M.with_writer({ disk = disk }, function(writer)
					eq({ writer.publish_if_unchanged(TARGET, "", nil, { status = "ok", content = "" }) },
						{ false, "source changed before unchanged acknowledgement: absent" })
				end)
				eq(disk.files, {}, "a file deleted since is not reported as saved")
			end)

			it("writer publication acknowledges unchanged bytes without staging (" .. mode .. ")", function()
				local same = { status = "ok", content = "new" }
				local cases = {
					{ files = { [TARGET] = "new" }, result = { count = 1, true } },
					{ files = { [TARGET] = "other" }, result = { count = 2, false, "source changed before unchanged acknowledgement: ok" } },
					{ files = {}, result = { count = 2, false, "source changed before unchanged acknowledgement: absent" } },
					{ files = { [TARGET] = "new" }, fault = raiser("reader broke"),
						result = { count = 2, false, "source changed before unchanged acknowledgement: source open raised: reader broke" } },
					{ files = { [TARGET] = "new" }, admission = function() return false end,
						result = { count = 2, false, "publication admission refused" } },
				}
				for index, case in ipairs(cases) do
					local disk = M.virtual_disk(case.files, mode)
					disk.faults.source_open = case.fault
					M.with_writer({ disk = disk }, function(writer)
						eq(pack(writer.publish_if_unchanged(TARGET, "new", nil, same, nil, case.admission)), case.result, "case " .. index)
					end)
					for _, entry in ipairs(disk.trace) do eq(entry, "read " .. TARGET, "nothing is staged, case " .. index) end
				end
				-- An absent precondition never counts as an unchanged file.
				local disk = M.virtual_disk({}, mode)
				M.with_writer({ disk = disk }, function(writer)
					eq({ writer.publish_if_unchanged(TARGET, "new", nil, { status = "absent", content = "new" }) }, { true })
				end)
				eq(disk.files, { [TARGET] = "new" }, "the absent file is created")
			end)

			it("writer publication asks the caller's admission last and strictly (" .. mode .. ")", function()
				for index, case in ipairs({
					{ function() return true end, true },
					{ function() return false end, false },
					{ function() return 1 end, false },
					{ function() error("page closed") end, false },
				}) do
					local seen
					local disk
					local result
					local admission = function()
						seen = #disk.trace
						return case[1]()
					end
					disk = M.virtual_disk({ [TARGET] = "old" }, mode)
					M.with_writer({ disk = disk }, function(writer)
						result = pack(writer.publish_if_unchanged(TARGET, "new", nil, OLD, nil, admission))
					end)
					eq(seen, 4, "the admission runs after the final source read, case " .. index)
					if case[2] then
						eq(result, { count = 1, true }); eq(disk.files, { [TARGET] = "new" })
					else
						eq(result, { count = 2, false, "publication admission refused" }, "case " .. index)
						eq(disk.files, { [TARGET] = "old" }); eq(disk.trace[5], dropped)
						eq(#disk.trace, 5, "a refused admission reaches no later step")
					end
				end
			end)
		end

		it("writer publication never renames a stage whose image is unproven", function()
			for index, fault in ipairs({ function() return false end, function() return 1 end, raiser("image broke"), raiser(true) }) do
				local result, disk = publish("native", { image = fault })
				eq(result, { count = 2, false, "staging image verification refused" }, "case " .. index)
				eq(disk.trace[#disk.trace], "image", "a stage that may be another owner's is not removed")
				eq(disk.files, { [TARGET] = "old", [disk.stage] = "new" })
			end
		end)

		it("writer publication replaces through a backup on Windows only", function()
			local backup = TARGET .. ".bak"
			local stage = TARGET .. ".tmp"
			local prefix = { "open " .. stage .. " w", "write", "close", "read " .. TARGET, "rename " .. stage .. " " .. TARGET }
			local function busy() return nil, "exists" end
			local cases = {
				{ rename = { busy }, ok = true, files = { [TARGET] = "new" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "remove " .. backup } },
				{ rename = { raiser("exists") }, ok = true, files = { [TARGET] = "new" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "remove " .. backup } },
				{ rename = { raiser(true) }, ok = true, files = { [TARGET] = "new" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "remove " .. backup } },
				{ rename = { busy, false, raiser(true) }, err = "rename failed: true", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
				{ rename = { busy, false, function() return nil, "still held" end }, err = "rename failed: still held", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
				{ rename = { busy, false, raiser("still broken") }, err = "rename failed: still broken", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
				{ rename = { busy, false, function() return 1, "unproven" end }, err = "rename failed: unproven", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
				{ rename = { busy, function() return nil, "no backup" end }, err = "rename failed: exists", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "remove " .. stage } },
				{ rename = { busy, raiser("no backup") }, err = "rename failed: exists", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "remove " .. stage } },
				{ rename = { busy, raiser(true) }, err = "rename failed: exists", files = { [TARGET] = "old" },
					steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "remove " .. stage } },
				{ rename = {}, ok = true, files = { [TARGET] = "new" }, steps = {} },
				{ rename = { busy }, admission = function() return true end, err = "rename failed: exists",
					files = { [TARGET] = "old" }, steps = { "remove " .. stage } },
			}
			for index, case in ipairs(cases) do
				local result, disk = publish("stdio", { rename = case.rename }, { windows = true, admission = case.admission })
				eq(result, case.ok and { count = 1, true } or { count = 2, false, case.err }, "case " .. index)
				local steps = { unpack_values(prefix) }
				for _, entry in ipairs(case.steps) do steps[#steps + 1] = entry end
				eq(disk.trace, steps, "case " .. index)
				eq(disk.files, case.files, "case " .. index)
			end
		end)
	end)

	describe("toml writer publication: source reads", function()
		it("writer publication classifies every read outcome", function()
			local cases = {
				{ files = { [TARGET] = "bytes" }, result = { "bytes", "ok" } },
				{ files = { [TARGET] = "" }, result = { "", "ok" } },
				{ files = {}, result = { nil, "absent" } },
				{ fault = "source_open", with = function() return nil, "not permitted", 1 end, result = { nil, "error", "source open failed: not permitted" } },
				{ fault = "source_open", with = function() return nil, "denied", 3 end, result = { nil, "error", "source open failed: denied" } },
				{ fault = "source_open", with = raiser("open broke"), result = { nil, "error", "source open raised: open broke" } },
				{ fault = "source_read", with = function() return nil, "I/O error" end, result = { nil, "error", "source read failed: I/O error" } },
				{ fault = "source_read", with = raiser("read broke"), result = { nil, "error", "source read failed: read broke" } },
				{ fault = "source_close", with = function() return nil, "lost" end, result = { nil, "error", "source close failed: lost" } },
				{ fault = "source_close", with = function() return 1, "unproven" end, result = { nil, "error", "source close failed: unproven" } },
				{ fault = "source_close", with = raiser("close broke"), result = { nil, "error", "source close failed: close broke" } },
				{ fault = "source_close", with = raiser(true), result = { nil, "error", "source close failed: true" } },
			}
			for index, case in ipairs(cases) do
				local disk = M.virtual_disk(case.files or { [TARGET] = "bytes" }, "stdio")
				if case.fault then disk.faults[case.fault] = case.with end
				M.with_writer({ disk = disk }, function(writer)
					local content, status, detail = writer.read_classified(TARGET)
					eq({ content, status, detail }, case.result, "read case " .. index)
				end)
			end
		end)

		it("writer publication reads through the adapter that classifies", function()
			local on_error = function() end
			for index, case in ipairs({
				{ function() return "bytes", "ok", "ignored" end, { "bytes", "ok" } },
				{ function() return nil, "ok" end, { nil, "error", "classified read failed" } },
				{ function() return "bytes", "absent", "gone" end, { nil, "absent", "gone" } },
				{ function() return "bytes", "error", "locked" end, { nil, "error", "locked" } },
				{ function() return "bytes" end, { nil, "error", "classified read failed" } },
				{ raiser("adapter broke"), { nil, "error", "adapter broke" } },
			}) do
				local adapter, calls = M.recording_adapter(nil, { read_with_status = case[1] })
				M.with_writer({}, function(writer)
					local content, status, detail = writer.read_classified(TARGET, adapter, on_error)
					eq({ content, status, detail }, case[2], "adapter read case " .. index)
				end)
				eq(calls, { { name = "read_with_status", count = 2, TARGET, on_error } })
			end
			-- An adapter with no classified reader leaves the read to the shared path.
			local disk = M.virtual_disk({ [TARGET] = "native" }, "stdio")
			M.with_writer({ disk = disk }, function(writer)
				eq({ writer.read_classified(TARGET, {}) }, { "native", "ok" })
			end)
		end)
	end)
end





-- ===========================
-- ===========================
-- ======= 3/ Adapters =======
-- ===========================
-- ===========================

local function register_adapters(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq
	local function publish(adapter, expected, on_error, admission)
		local result
		M.with_writer({}, function(writer)
			result = pack(writer.publish_if_unchanged(TARGET, "new", adapter, expected, on_error, admission))
		end)
		return result
	end

	describe("toml writer publication: platform adapters", function()
		it("writer publication refuses an incomplete exact transaction", function()
			local refusal = "publish_if_unchanged needs a path, a string payload and a source precondition"
			M.with_writer({}, function(writer)
				local adapter, calls = M.recording_adapter("old", { write = true })
				local source = { status = "ok", content = "old" }
				for index, case in ipairs({ { nil, "new", source }, { "", "new", source }, { 7, "new", source },
					{ TARGET, nil, source }, { TARGET, 7, source }, { TARGET, "new", nil }, { TARGET, "new", "old" } }) do
					eq(pack(writer.publish_if_unchanged(case[1], case[2], adapter, case[3])), { count = 2, false, refusal }, "case " .. index)
				end
				eq(calls, {}, "no adapter is reached")
				eq(pack(writer.publish_if_unchanged(TARGET, "new", adapter, source, nil, true)),
					{ count = 2, false, "publication admission must be a function" })
				eq(calls, {})
			end)
		end)

		it("writer publication hands each adapter method exactly its own contract", function()
			local expected, on_error = { status = "ok", content = "old" }, function() end
			local admission = function() return true end
			for index, case in ipairs({
				{ methods = { write = true }, call = { name = "write", count = 2, TARGET, "new" } },
				{ methods = { write = true, write_if_unchanged = true },
					call = { name = "write_if_unchanged", count = 4, TARGET, "new", expected, on_error } },
				{ methods = { write = true, write_if_unchanged = true, write_if_unchanged_admitted = true }, admission = admission,
					call = { name = "write_if_unchanged_admitted", count = 5, TARGET, "new", expected, on_error, admission } },
			}) do
				local adapter, calls = M.recording_adapter("old", case.methods)
				eq(publish(adapter, expected, on_error, case.admission), { count = 1, true }, "case " .. index)
				eq(calls, { { name = "read_with_status", count = 2, TARGET, on_error }, case.call }, "case " .. index)
				if index > 1 then helpers.assert_true(rawequal(calls[2][3], expected), "the caller's own source crosses") end
			end
		end)

		it("writer publication refuses an adapter without the needed method", function()
			local expected = { status = "ok", content = "old" }
			local adapter, calls = M.recording_adapter("old", {})
			eq(publish(adapter, expected), { count = 2, false, "explicit file adapter has no compatible publication method" })
			adapter, calls = M.recording_adapter("old", { write = true, write_if_unchanged = true })
			eq(publish(adapter, expected, nil, function() return true end),
				{ count = 2, false, "explicit file adapter has no final publication admission" })
			eq(calls, {}, "an adapter that cannot ask the admission is not even read")
		end)

		it("writer publication stops when the adapter's source moved", function()
			local ok = { status = "ok", content = "old" }
			for index, case in ipairs({
				{ function() return "newer", "ok" end, ok, "source changed before publication: ok" },
				{ function() return nil, "absent" end, ok, "source changed before publication: absent" },
				{ function() return nil, "error", "locked" end, ok, "source changed before publication: locked" },
				{ function() return "old", "ok" end, { status = "absent" }, "source changed before publication: ok" },
				{ function() return nil, "error", "locked" end, { status = "error" }, "source changed before publication: locked" },
				{ function() return nil, "error", "locked" end, { status = "error", content = "old" }, "source changed before publication: locked" },
			}) do
				local adapter, calls = M.recording_adapter(nil, { read_with_status = case[1], write = true })
				eq(publish(adapter, case[2]), { count = 2, false, case[3] }, "case " .. index)
				eq(M.call_names(calls), "read_with_status")
			end
			local adapter, calls = M.recording_adapter(nil, { write = true })
			eq(publish(adapter, { status = "absent" }), { count = 1, true }, "an absent file stays creatable")
			eq(M.call_names(calls), "read_with_status write")
		end)

		it("writer publication returns the adapter's exact refusal and receipt", function()
			local expected, on_error = { status = "ok", content = "old" }, function() end
			local cleanup, opaque = function() end, { "opaque" }
			for index, case in ipairs({
				{ answer(false, "locked"), nil, { count = 2, false, "locked" } },
				{ answer(false), nil, { count = 2, false, "adapter write failed" } },
				{ answer(), nil, { count = 2, false, "adapter write failed" } },
				{ answer("yes"), nil, { count = 2, false, "yes" } },
				{ raiser("adapter broke"), nil, { count = 2, false, "adapter broke" } },
				{ raiser(true), nil, { count = 2, false, "true" } },
				{ answer(false, "locked", cleanup), nil, { count = 3, false, "locked", cleanup } },
				{ answer(false, "locked", opaque), nil, { count = 2, false, "locked" } },
				{ answer(false, "locked", opaque), on_error, { count = 3, false, "locked", opaque } },
				{ answer(true, nil, cleanup), on_error, { count = 1, true } },
				{ answer(true, nil, opaque), on_error, { count = 3, true, nil, opaque } },
				{ answer(true, nil, opaque), nil, { count = 1, true } },
			}) do
				local adapter = M.recording_adapter("old", { write_if_unchanged = case[1] })
				eq(publish(adapter, expected, case[2]), case[3], "case " .. index)
			end
		end)
	end)

	describe("toml writer publication: batches", function()
		local ROW = { section = "menu", key = "size", value = 2 }
		local BEFORE, AFTER = "[menu]\nsize = 1\n", "[menu]\nsize = 2\n"

		it("writer publication commits a batch and returns its bytes and receipts", function()
			local receipt, on_error = { "opaque" }, function() end
			local function batch(methods, reporter, admission, expected)
				local adapter, calls = M.recording_adapter(BEFORE, methods)
				local result, levels, text
				M.with_writer({}, function(writer, env)
					result = pack(writer.batch_write(TARGET, { ROW }, adapter, expected, reporter, admission))
					levels = env.take_levels(); text = env.last_text
				end)
				return result, calls, levels, text
			end
			local result, calls, levels, text = batch({ write_if_unchanged = true })
			eq(result, { count = 3, true, nil, AFTER }); eq(levels, "info")
			helpers.assert_contains(text, "1 operation"); helpers.assert_contains(text, TARGET)
			eq(M.call_names(calls), "read_with_status read_with_status write_if_unchanged")
			eq(calls[3][3], { status = "ok", content = BEFORE }, "the batch publishes over the bytes it read")

			local function committed() return true, nil, receipt end
			result, calls = batch({ write_if_unchanged = committed }, on_error)
			eq(result, { count = 5, true, nil, AFTER, receipt, AFTER })
			for _, call in ipairs(calls) do
				eq(call[call.name == "read_with_status" and 2 or 4], on_error, "the failure owner crosses every step")
			end

			local function refused() return false, "locked", receipt end
			result, _, levels, text = batch({ write_if_unchanged = refused })
			eq(result, { count = 2, false, "locked" }); eq(levels, "error")
			helpers.assert_contains(text, TARGET); helpers.assert_contains(text, "locked")
			local categories = {}
			result, _, levels = batch({ write_if_unchanged = refused }, function(category) categories[#categories + 1] = category end)
			eq(result, { count = 5, false, "locked", nil, receipt, AFTER })
			eq(categories, { "publication" }, "a private failure owner receives the category only"); eq(levels, "")

			local admission = function() return true end
			result, calls = batch({ write_if_unchanged_admitted = true }, nil, admission)
			eq(result, { count = 3, true, nil, AFTER }); eq(calls[3][5], admission)

			result, calls = batch({ write_if_unchanged = true }, nil, nil, { status = "ok", content = "older" })
			eq(result, { count = 2, false, "source changed before preparing the batch" }); eq(M.call_names(calls), "read_with_status")
			result, calls = batch({ write_if_unchanged = true }, nil, "yes")
			eq(result, { count = 2, false, "publication admission must be a function" })
			eq(calls, {}, "an invalid admission is refused before the file is read")
		end)
	end)
end





-- ==========================
-- ==========================
-- ======= 4/ Removal =======
-- ==========================
-- ==========================

local function register_removal(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq
	local SOURCE = { status = "ok", content = "old" }
	local function remove(adapter, policy, options)
		local result
		M.with_writer(options or {}, function(writer)
			result = pack(writer.remove_if_unchanged(TARGET, adapter, SOURCE, policy))
		end)
		return result
	end

	describe("toml writer publication: conditional removal", function()
		it("writer publication removal needs a path and exact bytes", function()
			local refusal = "remove_if_unchanged needs a path and the exact bytes it must still hold"
			local adapter, calls = M.recording_adapter("old", { delete = true })
			M.with_writer({}, function(writer)
				for index, case in ipairs({ { nil, SOURCE }, { "", SOURCE }, { 7, SOURCE }, { TARGET, nil }, { TARGET, "old" },
					{ TARGET, { status = "absent", content = "old" } }, { TARGET, { status = "ok" } } }) do
					eq(pack(writer.remove_if_unchanged(case[1], adapter, case[2])), { count = 2, false, refusal }, "case " .. index)
				end
			end)
			eq(calls, {})
		end)

		it("writer publication removal prefers the adapter's own transaction", function()
			local on_error = function() end
			local adapter, calls = M.recording_adapter("old", { remove_if_unchanged = true, remove_exact = true, delete = true })
			eq(remove(adapter, { on_error = on_error }), { count = 1, true })
			eq(calls, { { name = "remove_if_unchanged", count = 4, TARGET, SOURCE, on_error } })
			helpers.assert_true(not rawequal(calls[1][2], SOURCE), "a later caller edit cannot retarget the removal")
			local cleanup, retry = function() end, function() end
			local function receipt(path, status, content) return { path = path, expected = { status = status, content = content } } end
			local good = receipt(TARGET, "ok", "old")
			for index, case in ipairs({
				{ answer(false, "locked"), { count = 2, false, "locked" } },
				{ answer(false), { count = 2, false, "conditional removal refused" } },
				{ answer("yes", "unproven"), { count = 2, false, "unproven" } },
				{ raiser("remover broke"), { count = 2, false, "remover broke" } },
				{ raiser(true), { count = 2, false, "true" } },
				{ answer(true, "ignored", cleanup), { count = 1, true } },
				{ answer(false, "locked", cleanup), { count = 3, false, "locked", cleanup } },
				{ answer(false, "locked", good, retry), { count = 3, false, "locked", retry } },
				{ answer(false, "locked", good), { count = 2, false, "locked" } },
				{ answer(false, "locked", "text", retry), { count = 2, false, "locked" } },
				{ answer(false, "locked", receipt("/other", "ok", "old"), retry), { count = 2, false, "locked" } },
				{ answer(false, "locked", receipt(TARGET, "absent", "old"), retry), { count = 2, false, "locked" } },
				{ answer(false, "locked", receipt(TARGET, "ok", "new"), retry), { count = 2, false, "locked" } },
				{ answer(false, "locked", { path = TARGET }, retry), { count = 2, false, "locked" } },
			}) do
				adapter, calls = M.recording_adapter("old", { remove_if_unchanged = case[1], delete = true })
				eq(remove(adapter), case[2], "case " .. index)
				eq(M.call_names(calls), "remove_if_unchanged", "a refusal never falls back, case " .. index)
			end
		end)

		it("writer publication removal keeps the rich receipt an owner requires", function()
			local policy, receipt = { require_conditional = true }, { "rich" }
			for index, case in ipairs({
				{ answer(true, "kept", receipt), { count = 3, true, "kept", receipt } },
				{ answer(1, "unproven", receipt), { count = 3, false, "unproven", receipt } },
				{ answer(false), { count = 3, false } },
				{ raiser("remover broke"), { count = 2, false, "remover broke" } },
			}) do
				eq(remove((M.recording_adapter("old", { remove_if_unchanged = case[1] })), policy), case[2], "case " .. index)
			end
			local adapter, calls = M.recording_adapter("old", { delete = true })
			local unavailable = { count = 2, false, "conditional removal capability is unavailable" }
			eq(remove(adapter, policy), unavailable); eq(calls, {})
			local disk = M.virtual_disk({ [TARGET] = "old" }, "stdio")
			eq(remove(nil, policy, { disk = disk }), unavailable); eq(disk.files, { [TARGET] = "old" })
			eq(remove(adapter, { require_conditional = 1 }), { count = 1, true }, "only a literal request demands the transaction")
			-- Without the literal request the ordinary receipt rules apply.
			eq(remove((M.recording_adapter("old", { remove_if_unchanged = answer(true, "kept", receipt) })), {}), { count = 1, true })
		end)

		it("writer publication removal falls back to compare then remove", function()
			for index, case in ipairs({
				{ { delete = true }, { count = 1, true }, "read_with_status delete" },
				{ { delete = true, remove_exact = true }, { count = 1, true }, "read_with_status remove_exact" },
				{ {}, { count = 2, false, "explicit file adapter has no removal method" }, "read_with_status" },
				{ { delete = answer(nil, "held") }, { count = 2, false, "held" }, "read_with_status delete" },
				{ { delete = answer(false) }, { count = 2, false, "removal failed" }, "read_with_status delete" },
				{ { delete = answer("yes") }, { count = 2, false, "yes" }, "read_with_status delete" },
				{ { delete = raiser("delete broke") }, { count = 2, false, "delete broke" }, "read_with_status delete" },
				{ { delete = raiser(true) }, { count = 2, false, "true" }, "read_with_status delete" },
				{ { delete = true, read_with_status = answer("newer", "ok") }, { count = 2, false, "source changed before removal: ok" }, "read_with_status" },
				{ { delete = true, read_with_status = answer(nil, "absent") }, { count = 2, false, "source changed before removal: absent" }, "read_with_status" },
				{ { delete = true, read_with_status = answer("old", "error", "locked") }, { count = 2, false, "source changed before removal: locked" }, "read_with_status" },
			}) do
				local on_error = function() end
				local adapter, calls = M.recording_adapter("old", case[1])
				eq(remove(adapter, { on_error = on_error }), case[2], "case " .. index)
				eq(M.call_names(calls), case[3], "case " .. index)
				eq(calls[1], { name = "read_with_status", count = 2, TARGET, on_error })
				if calls[2] then eq(calls[2], { name = calls[2].name, count = 1, TARGET }) end
			end
			-- An ordinary adapter may inherit its methods.
			local inherited, seen = M.recording_adapter("old", { delete = true })
			eq(remove(setmetatable({}, { __index = inherited })), { count = 1, true })
			eq(M.call_names(seen), "read_with_status delete")
			local disk = M.virtual_disk({ [TARGET] = "old" }, "stdio")
			eq(remove(nil, nil, { disk = disk }), { count = 1, true })
			eq(disk.trace, { "read " .. TARGET, "remove " .. TARGET }); eq(disk.files, {})
		end)
	end)

	describe("toml writer publication: owed cleanup", function()
		it("writer publication cleanup settles only on a literal receipt", function()
			M.with_writer({}, function(writer)
				eq(pack(writer.retry_publication_cleanup({ publication_effect = false })), { count = 3, true, nil, false },
					"nothing owed answers the recorded effect")
				for index, case in ipairs({
					{ answer(false, "still held", true), "still held" },
					{ answer("yes", "unproven", true), "unproven" },
					{ answer(false, nil, true), "publication cleanup remains pending" },
					{ answer(true, "no effect given"), "no effect given" },
					{ answer(true, "effect not Boolean", 1), "effect not Boolean" },
					{ raiser("cleanup broke"), "cleanup broke" },
					{ raiser(true), "true" },
				}) do
					local record = { publication_cleanup = case[1], publication_effect = "earlier" }
					eq(pack(writer.retry_publication_cleanup(record)), { count = 2, false, case[2] }, "case " .. index)
					eq(record, { publication_cleanup = case[1], publication_effect = "earlier" }, "the debt is kept, case " .. index)
				end
				for _, effect in ipairs({ true, false }) do
					local record = { publication_cleanup = answer(true, "ignored", effect), publication_effect = "earlier" }
					eq(pack(writer.retry_publication_cleanup(record)), { count = 3, true, nil, effect })
					eq(record, { publication_effect = effect }, "a settled debt is forgotten")
				end
			end)
		end)
	end)
end

function M.register(helpers)
	register_real_files(helpers)
	register_stages(helpers)
	register_adapters(helpers)
	register_removal(helpers)
end

return M
