--- _shared/tests/lua/settings_migration/boot_run/fixture.lua

--- ==============================================================================
--- MODULE: Migration Boot Run Fixture
--- DESCRIPTION:
--- Virtual configuration files, their recording seams and the exact refusal of
--- a run, shared by the boot run contracts.
--- ==============================================================================

local Writer = require("core.text.engine.toml_codec.writer")
local F = {}

local Engine = require("settings.engine.migration.migrate")
F.STAMP = "20990101-000000"
F.START = "Checking the config schema version of '%s' (hs driver)…"
F.REFUSED = "Config migration of '%s' refused (%s): %s. The file is left untouched and this session will not write it."

F.SOURCE = "[_meta]\nschema_version = 1\n\n[a]\nold = 1\n"
F.CANDIDATE = "[_meta]\nschema_version = 2\n\n[a]\nnew = 1\n"
F.OPS = { { op = "rename", section = "a", key = "old", to_key = "new" } }

function F.registry_of(ops, versions)
	versions = versions or { current_version = 2, unstamped_version = 1 }
	local from = versions.current_version - 1
	return assert(Engine.validate_registry({ registry = versions, steps = {
		["v" .. from .. "_to_v" .. (from + 1)] = { from = from, to = from + 1, drivers = { "hs" }, reason = "Contract.", ops = ops or F.OPS } } }))
end

F.count = 0
--- A path no other case and no file uses.
function F.new_path()
	F.count = F.count + 1
	return "/virtual/run" .. F.count .. "/config.toml"
end

--- Files held in memory, their seams, and the log of every call.
function F.sandbox(path, content)
	local box = { path = path, files = { [path] = content }, calls = {}, lines = {} }
	local function note(...) box.calls[#box.calls + 1] = { ... } end
	local function read(target)
		if box.files[target] == nil then return nil, "absent" end
		return box.files[target], "ok"
	end
	box.logger = {}
	for _, level in ipairs({ "start", "success", "error" }) do
		box.logger[level] = function(module, text, ...) box.lines[#box.lines + 1] = { level, module, string.format(text, ...) } end
	end
	-- The adapter of the companion files: what the driver's own offers.
	box.adapter = {
		read_with_status = read,
		write_if_unchanged = function(target, text, expected)
			note("write", target, text, expected.status, expected.content)
			box.files[target] = text
			return true
		end,
	}
	box.options = {
		path = path, driver = "hs", registry = F.registry_of(), stamp = F.STAMP, logger = box.logger, file_adapter = box.adapter,
		read = function(target) note("read", target); return read(target) end,
		create_backup = function(target, text)
			note("backup", target, text)
			if box.files[target] ~= nil then return false, "exists" end
			box.files[target] = text
			return true
		end,
		publish = function(target, text, expected)
			note("publish", target, text, expected)
			box.files[target] = text
			return true
		end,
	}
	return box
end

--- Runs a box with some options replaced; false removes one.
function F.run(box, changes)
	for name, value in pairs(changes or {}) do box.options[name] = value end
	return Engine.run(box.options)
end

--- Asserts a refusal: its result, its log, and the session it leaves read-only.
function F.assert_refused(helpers, box, result, status, detail, extra)
	local expected = { status = status, detail = detail, read_only = true, to = 2 }
	for name, value in pairs(extra or {}) do
		if value == false then expected[name] = nil else expected[name] = value end
	end
	helpers.assert_eq(result, expected)
	helpers.assert_eq(box.lines, { { "start", "config_migrate", F.START:format(box.path) },
		{ "error", "config_migrate", F.REFUSED:format(box.path, status, detail) } })
	helpers.assert_eq(Engine.read_only_reason(box.path), detail)
	helpers.assert_eq(Writer.write_refusal(box.path), detail)
	helpers.assert_eq(Engine.read_only_status(box.path), status)
end

return F
