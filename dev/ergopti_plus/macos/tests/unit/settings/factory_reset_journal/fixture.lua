--- tests/unit/settings/factory_reset_journal/fixture.lua

--- ==============================================================================
--- MODULE: Factory-Reset Journal Fixture
--- DESCRIPTION:
--- An in-memory inode namespace whose every call is recorded and can be made to
--- fail, raise or be raced, and the boot helpers of the journal suites.
--- ==============================================================================

local helpers = require("tests.helpers")

local TARGET = "settings.engine.factory_reset_journal"
local JOURNAL = "/cfg/config.toml.ergopti-reset-journal-v1.json"
local SOURCE = "/cfg/config.toml"
local BACKUP = SOURCE .. ".ergopti-reset-backup-100-1"
local OTHER = "/cfg/a_first.toml"
local OTHER_BACKUP = OTHER .. ".ergopti-reset-backup-100-2"

-- The inode captured when the reset was prepared, and two strangers that each
-- differ from it by one half of the identity only.
local CAPTURED = { dev = 1, ino = 11 }
local OTHER_INO = { dev = 1, ino = 12 }
local OTHER_DEV = { dev = 2, ino = 11 }

--- Copies a document, so no later mutation reaches a recorded one.
local function copy(value)
	if type(value) ~= "table" then return value end
	local result = {}
	for key, child in pairs(value) do result[key] = copy(child) end
	return result
end

--- A codec whose bytes name a stored document.
local function make_codec()
	local codec, documents = {}, {}
	function codec.encode(value)
		documents[#documents + 1] = copy(value)
		return "document " .. #documents
	end
	function codec.decode(bytes)
		local document = documents[tonumber(tostring(bytes):match("^document (%d+)$"))]
		if document == nil then return nil, "undecodable bytes" end
		return copy(document)
	end
	return codec
end

--- An inode namespace recording each call; `faults[name]` replaces one call.
local function make_files(codec)
	local files = { nodes = {}, journal = nil, log = {}, faults = {}, after = {}, resolved = {} }
	local function record(name, ...)
		files.log[#files.log + 1] = table.concat({ name, ... }, " ")
	end
	local function port(name, body)
		files[name] = function(...)
			local fault = files.faults[name]
			if fault then
				local answer = table.pack(fault(...))
				if answer.n > 0 then return table.unpack(answer, 1, answer.n) end
			end
			local result = table.pack(body(...))
			if files.after[name] then files.after[name](...) end
			return table.unpack(result, 1, result.n)
		end
	end
	port("read_with_status", function(path)
		helpers.assert_eq(path, JOURNAL)
		if files.journal == nil then return nil, "absent" end
		return files.journal, "ok"
	end)
	port("create_if_absent", function(path, content)
		helpers.assert_eq(path, JOURNAL)
		record("create")
		if files.journal ~= nil then return false, "exists" end
		files.journal = content
		return true, "created"
	end)
	port("write_if_unchanged", function(path, content, expected)
		helpers.assert_eq(path, JOURNAL)
		helpers.assert_eq(expected, { status = "ok", content = files.journal }, "a transition proves the bytes it replaces")
		record("write")
		files.journal = content
		return true
	end)
	port("classify_no_follow", function(path)
		local node = files.nodes[path]
		if node == nil then return nil, "absent" end
		if node.unreadable then return nil, "error", node.unreadable end
		return { mode = node.mode or "file", dev = node.dev, ino = node.ino }, "ok"
	end)
	port("acquire_write_locks", function(paths)
		record("lock", table.unpack(paths))
		return { name = "group", resolved_paths = files.resolved }, true
	end)
	port("release_write_locks", function(group)
		record("unlock", group.name)
		return true
	end)
	port("hard_link_create_only", function(from, to)
		record("link", from, to)
		if files.nodes[to] ~= nil then return false, "destination exists" end
		files.nodes[to] = files.nodes[from]
		return true
	end)
	port("remove_exact", function(path)
		record("remove", path)
		files.nodes[path] = nil
		return true
	end)
	function files.document() return files.journal and codec.decode(files.journal) end
	function files.store(document) files.journal = codec.encode(document) end
	return files
end

--- Runs one case with a fresh journal module, recorded log lines and ports.
local function with_journal(body)
	helpers.with_fresh_modules({ TARGET, "core.logger.engine.logger" }, function()
		local lines, logger = {}, helpers.make_logger_stub()
		for _, level in ipairs({ "error", "info" }) do
			logger[level] = function(tag, message, ...)
				lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		local Journal = require(TARGET)
		local codec = make_codec()
		local files = make_files(codec)
		local context = { Journal = Journal, codec = codec, files = files, lines = lines }
		function context.owner()
			local owner, detail = Journal.create(JOURNAL, { file_system = files, json_codec = codec })
			return assert(owner, detail)
		end
		--- Asserts the one logged line, then forgets it.
		function context.logged(...)
			helpers.assert_eq(#lines, 1, "one line per refusal: " .. table.concat(lines, " / "))
			for _, fragment in ipairs({ ... }) do helpers.assert_contains(lines[1], fragment) end
			lines[1] = nil
		end
		body(context)
	end)
end

local function entry(overrides)
	local result = { path = SOURCE, backup = BACKUP, existed = true, identity = copy(CAPTURED) }
	for key, value in pairs(overrides or {}) do result[key] = value end
	return result
end

local function without(field, overrides)
	local result = entry(overrides)
	result[field] = nil
	return result
end

local PERSISTED = { path = SOURCE, backup = BACKUP, existed = true, identity = { dev = "1", ino = "11" } }

local function document(phase, entries) return { version = 1, phase = phase, entries = entries or {} } end

--- One boot over a persisted decision and two pathname states.
local function boot(f, phase, source, backup, overrides)
	f.files.log = {}
	f.files.store(document(phase, { overrides or PERSISTED }))
	f.files.nodes = { [SOURCE] = copy(source), [BACKUP] = copy(backup) }
	local owner = f.owner()
	return owner:reconcile(), owner
end

local LOCK, UNLOCK = "lock " .. SOURCE .. " " .. BACKUP, "unlock group"
local LINK = "link " .. BACKUP .. " " .. SOURCE
local REMOVE_SOURCE, REMOVE_BACKUP = "remove " .. SOURCE, "remove " .. BACKUP

return {
	TARGET = TARGET,
	JOURNAL = JOURNAL,
	SOURCE = SOURCE,
	BACKUP = BACKUP,
	OTHER = OTHER,
	OTHER_BACKUP = OTHER_BACKUP,
	CAPTURED = CAPTURED,
	OTHER_INO = OTHER_INO,
	OTHER_DEV = OTHER_DEV,
	copy = copy,
	make_codec = make_codec,
	make_files = make_files,
	with_journal = with_journal,
	entry = entry,
	without = without,
	PERSISTED = PERSISTED,
	document = document,
	boot = boot,
	LOCK = LOCK,
	UNLOCK = UNLOCK,
	LINK = LINK,
	REMOVE_SOURCE = REMOVE_SOURCE,
	REMOVE_BACKUP = REMOVE_BACKUP,
}
