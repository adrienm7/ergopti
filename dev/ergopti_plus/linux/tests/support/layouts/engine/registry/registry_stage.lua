--- tests/support/layouts/engine/registry/registry_stage.lua

--- ==============================================================================
--- MODULE: Layout Registry Stage (Linux)
--- DESCRIPTION:
--- A fresh layout registry over an in-memory machine whose every step the test
--- decides: the acquired layout, the parsed and converted keymap, each Python
--- child and each file write. The conversion itself is doubled, so a case about
--- a refusal costs no conversion; test_registry.lua runs the real one.
---
--- FEATURES & RATIONALE:
--- 1. What is replaced is what the registry only hands on: the acquisition, the
---    extension stage, the .keylayout parser and the XKB writer. The catalogue,
---    the installed record, the entries and the settings are the real ones.
--- 2. stage.trace keeps every write, deletion and child in order, so « nothing
---    was written » and « the record comes last » are one comparison.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Logged = require("tests.support.layouts.engine.logged_module")

local M = {}

M.DIR = "/cfg/layouts/"
M.RECORD = M.DIR .. "installed.json"
M.SELECTION = M.DIR .. "session_selection.txt"
M.INSTALLER = "/pkg/user_layout_installer.py"
M.PYTHON = "/data/python3"
M.OK = { exit_code = 0, stdout = '{"ok": true, "verified": true}\n', stderr = "" }

--- One catalogue entry, valid for the installed record.
--- @param id string
--- @param changes table|nil Fields replaced; false removes one.
--- @return table entry
function M.entry(id, changes)
	local entry = { id = id, name = "Layout " .. id, version = "1.2.3", sha256 = string.rep("a", 64), size = 4,
		file = id .. "/" .. id .. ".keylayout", platforms = { "macos", "linux" }, languages = { "fr", "en" },
		keycode_convention = "iso", xkb = { hint = id } }
	for key, value in pairs(changes or {}) do entry[key] = value ~= false and value or nil end
	return entry
end

--- A child result carrying an installer report.
--- @param report table
--- @param changes table|nil Other fields of the result.
--- @return table result
function M.report(report, changes)
	local result = { exit_code = 1, stdout = Json.encode(report) .. "\n", stderr = "" }
	for key, value in pairs(changes or {}) do result[key] = value end
	return result
end

--- A real module with some of its functions replaced.
local function over(name, replaced)
	return setmetatable(replaced, { __index = require(name) })
end

--- The modules the registry only hands work to, answering from the stage.
local function doubles_of(stage)
	local Entries = require("layouts.engine.registry.entries")
	return {
		["settings.engine.paths"] = over("settings.engine.paths", { config = function(name) return "/home/cfg" .. name end }),
		["layouts.engine.composer.catalogue"] = over("layouts.engine.composer.catalogue", {
			acquire = function(settings, entry, ports, on_done)
				stage.acquired = { settings = settings, entry = entry, ports = ports, done = on_done }
				if not stage.hold_acquire then on_done(stage.acquire[1], stage.acquire[2], stage.acquire[3]) end
			end,
		}),
		["layouts.engine.composer.extension"] = over("layouts.engine.composer.extension", {
			stage = function(dir, entry, content, ports)
				stage.staged = { dir = dir, id = entry.id, content = content, ports = ports }
				return stage.extension[1], stage.extension[2]
			end,
		}),
		["layouts.engine.composer.keylayout"] = over("layouts.engine.composer.keylayout", {
			parse = function(text) stage.parsed = text; return stage.canonical[1], stage.canonical[2] end,
		}),
		["layouts.engine.composer.composer"] = over("layouts.engine.composer.composer", {
			registry_copy = function(...) stage.copy_asked = { ... }; return "copy", "copy error" end,
			read_target = function(settings, dir) stage.target_read = { settings.id, dir }; return stage.target[1], stage.target[2] end,
		}),
		["layouts.engine.registry.entries"] = over("layouts.engine.registry.entries", {
			install = function(R, ctx)
				local entries = Entries.install(R, ctx)
				stage.context = ctx
				local function scripted(run_with)
					return function(deps, run, refuse)
						if stage.operations == nil then return run_with(deps, run, refuse) end
						run(stage.operations)
						return true
					end
				end
				local composer = entries.composer_operations
				entries.composer_operations = function(deps)
					if stage.operations == nil then return composer(deps) end
					return stage.operations or nil, "no composer table"
				end
				entries.with_source, entries.with_studio = scripted(entries.with_source), scripted(entries.with_studio)
				return entries
			end,
		}),
		["layouts.engine.composer.xkb_converter"] = {
			keycodes = function(codes, convention)
				stage.keycodes_asked = { codes, convention }
				return stage.keycodes[1], stage.keycodes[2]
			end,
			convert = function(canonical, options)
				stage.converted = { canonical = canonical, options = options }
				return stage.result[1], stage.result[2]
			end,
			types_text = function(types, level5)
				if stage.types_error ~= nil then error(stage.types_error, 0) end
				return types .. "|" .. tostring(level5)
			end,
		},
		["core.process.adapters.runner"] = over("core.process.adapters.runner", {
			shutdown = function() stage.trace[#stage.trace + 1] = "stop children"; return stage.on_stop() end,
			is_settled = function() return stage.children_settled end,
		}),
		["core.network.adapters.http_client"] = over("core.network.adapters.http_client", {
			cancel = function(owner) stage.trace[#stage.trace + 1] = "cancel http " .. owner; if stage.cancel_raises then error("gone", 0) end end,
		}),
		["core.fs.adapters.file_digest"] = over("core.fs.adapters.file_digest", {
			cancel = function(owner) stage.trace[#stage.trace + 1] = "cancel digest " .. owner end,
		}),
	}
end

--- The machine's collaborators, writing each effect in the trace.
local function deps_of(stage, R)
	local function note(...) stage.trace[#stage.trace + 1] = table.concat({ ... }, " ") end
	return {
		settings = assert(R.settings()),
		bundled_index = { layouts = { M.entry("ergol"), M.entry("bepo") } }, bundled_dir = "/shipped/",
		transport = {
			get = function(_, _, _, callback) callback(404, "", nil, {}) end,
			sha256 = function(text, callback) stage.digested = text; callback(string.rep("a", 64), nil) end,
		},
		decode_json = Json.decode, encode_json = Json.encode,
		read = function(path) return stage.files[path] end,
		exists = function(path) return stage.files[path] ~= nil end,
		write = function(path, content)
			if stage.refused_write == path then return false, "ENOSPC" end
			note("write", path)
			stage.files[path] = content
			return true
		end,
		delete = function(path)
			note("delete", path)
			if stage.refused_delete == path then return false end
			stage.files[path] = nil
			return true
		end,
		ensure_dir = function() return true end,
		python = function(callback) stage.python_asked = stage.python_asked + 1; callback(stage.python[1], stage.python[2], stage.python[3]) end,
		run = function(program, args, options, callback)
			if args[1] == "-c" then
				stage.probes[#stage.probes + 1] = { program = program, args = args, options = options }
				callback(stage.probe)
				return true
			end
			note("run", args[2], args[4])
			stage.runs[#stage.runs + 1] = { program = program, args = args, options = options, answer = callback }
			if not stage.hold then callback(stage.answers[#stage.runs] or M.OK) end
			return true
		end,
		local_dir = M.DIR, config_dir = "/cfg/", converter_data = "/data", installer = M.INSTALLER,
		keycodes = "/shared/mac_keycodes.json",
		translate = function(key) return "translated " .. key end,
		session_type = function() return stage.session end,
		desktop_is = function(name) return stage.desktop == name end,
		keep_x11_layout = function(id) note("keep", id) end,
	}
end

--- A fresh registry over a machine where every step succeeds.
--- @param options table|nil { installed = { ids }, files = { path = text }, any stage answer }
--- @return table registry
--- @return table deps
--- @return table stage
function M.new(options)
	options = options or {}
	local stage = {
		trace = {}, runs = {}, probes = {}, answers = {}, python_asked = 0, session = "wayland", desktop = "gnome",
		acquire = { true, { text = "text", source = "network" } }, extension = { true },
		canonical = { { parsed = true } }, target = {}, keycodes = { { codes = true } },
		result = { { unplaced = {}, conflicts = {}, unheld_states = {}, symbols_text = "symbols", compose_text = "compose", rows = "rows" } },
		python = { true, M.PYTHON }, probe = { exit_code = 0, stdout = "", stderr = "" },
		on_stop = function() return true end, children_settled = true,
		files = { ["/shared/mac_keycodes.json"] = '{"codes": 1}', ["/data/key_sym.json"] = '{"keysyms": {"a": "a"}, "locale_extended_prefixes": ["x"]}',
			["/data/xkb_symbols.txt"] = "template", ["/data/xkb_types.txt"] = "types" },
	}
	local record = { schema_version = 1, layouts = {} }
	for _, id in ipairs(options.installed or {}) do
		record.layouts[id], stage.files[M.DIR .. id .. ".keylayout"] = M.entry(id), "text"
	end
	if options.installed then stage.files[M.RECORD] = Json.encode(record) end
	for path, text in pairs(options.files or {}) do stage.files[path] = text end
	for key, value in pairs(options) do if key ~= "files" and key ~= "installed" then stage[key] = value end end
	local R, logged = Logged.load("layouts.engine.registry.registry", doubles_of(stage))
	stage.logged = logged
	return R, deps_of(stage, R), stage
end

--- Calls an operation and keeps every answer it gives.
--- @param call function call(on_done) -> dispatched
--- @return table outcome { dispatched, answers = { { values… } } }
function M.ask(call)
	local outcome = { answers = {} }
	outcome.dispatched = call(function(...) outcome.answers[#outcome.answers + 1] = { ... } end)
	return outcome
end

--- Asserts an operation answered once, with these values, and freed its slot.
--- @param R table
--- @param deps table
--- @param outcome table M.ask's result.
--- @param expected table
--- @param message string|nil
function M.assert_answer(R, deps, outcome, expected, message)
	helpers.assert_eq(outcome.answers, { expected }, message)
	helpers.assert_nil(R.snapshot(deps).busy, tostring(message) .. ": the slot is free")
end

--- The installed ids of the record on disk, sorted.
--- @param stage table
--- @return table ids
function M.recorded(stage)
	local text = stage.files[M.RECORD]
	return text and require("core.text.engine.table_util").sorted_keys(Json.decode(text).layouts) or {}
end

return M
