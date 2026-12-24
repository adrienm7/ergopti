--- tests/unit/platform/focus/atspi/watch/test_context_worker.lua

--- ==============================================================================
--- MODULE: Context Worker File Tests
--- DESCRIPTION:
--- The one-shot child that reads a field's window context or its selected text:
--- the arguments it accepts, the one line it answers and the status it ends with
--- when it has nothing conclusive to say.
--- ==============================================================================

local helpers = require("tests.helpers")
local Entry = require("tests.support.platform.atspi_watch.entry")
local Ffi = require("tests.support.platform.atspi_watch.ffi")
local Json = require("core.text.engine.json")

local MODULE = "platform.focus.atspi_context_worker"
local FIELD = { bus = ":1.7", path = "/field/one", role = 61 }
local PARENT = 4243

--- Creates the native side of one child.
local function child()
	local state = { parent = PARENT, bound = 0, calls = {} }
	local symbols = {
		getppid = function() return state.parent end,
		prctl = function(option, signal)
			state.death = { option, signal.unsigned_long }
			return state.bound
		end,
	}
	state.modules = {
		ffi = Ffi.new(symbols, {}).api,
		["core.logger.engine.shim"] = { set_level = function(level) state.level = level end },
		["platform.focus.atspi_focus"] = {
			_get_native_selection_snapshot = function(field, span, context_chars)
				state.calls[#state.calls + 1] = { field = field, span = span, context_chars = context_chars }
				return state.selection, state.conclusive, state.reason, state.around
			end,
			_get_native_context_snapshot = function()
				if state.broken then error("injected traversal failure") end
				return state.snapshot, state.conclusive
			end,
		},
		["platform.focus.window_info"] = { _privacy_context_from_snapshot = function(field, snapshot)
			state.calls[#state.calls + 1] = { field = field, snapshot = snapshot }
			return state.context
		end },
	}
	return state
end

--- Starts the child's file with its arguments.
local function start(state, extra, options)
	options = options or {}
	local arguments = { FIELD.bus, FIELD.path, tostring(FIELD.role), options.shared or "/shared", tostring(state.parent) }
	for index = 1, 3 do arguments[5 + index] = extra and extra[index] or nil end
	return Entry.load({ module = MODULE, modules = state.modules, arguments = arguments, arg0 = options.arg0,
		environment = options.environment })
end

--- The table a prefixed answer line carries.
local function decoded(output, prefix)
	helpers.assert_eq(output:sub(1, #prefix), prefix)
	return Json.decode(output:sub(#prefix + 1))
end

--- Runs the loaded module's own function with a parent and a shared folder.
local function run(state, parent, shared, file)
	return Entry.load({ module = MODULE, file = file, modules = state.modules, use = function(worker)
		return worker.run(FIELD.bus, FIELD.path, "61", shared, parent)
	end })
end

helpers.describe("context worker: the window of a field", function()
	helpers.it("answers the context of the exact field it was given", function()
		local state = child()
		state.snapshot, state.conclusive, state.context = { app_id = "editor" }, true, { title = "Document" }
		local before = package.path
		local seen = start(state)
		helpers.assert_nil(seen.failure)
		helpers.assert_eq(decoded(seen.output, "CONTEXT:"), { field = FIELD, context = { title = "Document" } })
		helpers.assert_eq(state.calls, { { field = FIELD, snapshot = { app_id = "editor" } } })
		helpers.assert_eq(state.death, { 1, 9 }, "the kernel kills the child when the daemon dies")
		helpers.assert_eq(state.level, "error", "only errors may be logged beside the answer")
		local root = helpers.driver_root()
		helpers.assert_eq(seen.path, root .. "/?.lua;" .. root .. "/?/init.lua;/shared/?.lua;/shared/?/init.lua;" .. before)
	end)

	helpers.it("ends with status 2 and no answer when the context is not conclusive", function()
		for name, prepare in pairs({
			inconclusive = function(state) state.conclusive = false end,
			unanswered = function(state) state.conclusive = nil end,
			protected = function(state) state.context = nil end,
			broken = function(state) state.broken = true end,
		}) do
			local state = child()
			state.snapshot, state.conclusive, state.context = {}, true, { title = "Document" }
			prepare(state)
			local seen = start(state)
			helpers.assert_eq({ seen.exit_code, seen.output }, { 2, "" }, name)
		end
	end)

	helpers.it("completes when its function is called", function()
		local state = child()
		state.snapshot, state.conclusive, state.context = {}, true, {}
		helpers.assert_eq(run(state, tostring(PARENT), "/shared").worker, true)
	end)
end)

helpers.describe("context worker: the selected text of a field", function()
	helpers.it("answers a selection, with how much text to read around the caret", function()
		local state = child()
		state.selection, state.conclusive, state.reason, state.around = { text = "word" }, true, "ignored", { before = "a" }
		local seen = start(state, { "selection", "40", "50" })
		helpers.assert_nil(seen.failure)
		helpers.assert_eq(decoded(seen.output, "SELECTION:"), { field = FIELD, selection = { text = "word" }, around = { before = "a" } })
		helpers.assert_eq(state.calls, { { field = FIELD, context_chars = 40 } }, "a selection asks for no span")
	end)

	helpers.it("answers the inserted span it was given", function()
		local state = child()
		state.selection, state.conclusive = { text = "word" }, true
		start(state, { "span", "14", "20" })
		helpers.assert_eq(state.calls, { { field = FIELD, span = { first = 14, last = 20 } } }, "a span asks for no text around it")
	end)

	helpers.it("says why the field has no selection to give", function()
		local state = child()
		state.conclusive, state.reason = true, "no_selection"
		local seen = start(state, { "selection" })
		helpers.assert_eq(decoded(seen.output, "SELECTION:"), { field = FIELD, reason = "no_selection" })
		helpers.assert_nil(seen.exit_code)
	end)

	helpers.it("ends with status 2 when the field gave neither an answer nor a reason", function()
		for name, answer in pairs({ silent = { nil, true }, inconclusive = { { text = "word" }, false, "no_selection" } }) do
			local state = child()
			state.selection, state.conclusive, state.reason = answer[1], answer[2], answer[3]
			local seen = start(state, { "selection" })
			helpers.assert_eq({ seen.exit_code, seen.output }, { 2, "" }, name)
		end
	end)

	helpers.it("refuses an operation it does not know", function()
		local state = child()
		state.selection, state.conclusive = { text = "word" }, true
		local seen = start(state, { "delete" })
		helpers.assert_true(tostring(seen.failure):find("operation", 1, true) ~= nil, tostring(seen.failure))
		helpers.assert_eq(state.calls, {}, "the field is not touched")
	end)

	helpers.it("completes when its function is called", function()
		local state = child()
		state.selection, state.conclusive = { text = "word" }, true
		local seen = Entry.load({ module = MODULE, modules = state.modules, use = function(worker)
			return worker.run(FIELD.bus, FIELD.path, "61", "/shared", PARENT, "selection")
		end })
		helpers.assert_eq(seen.worker, true)
	end)
end)

helpers.describe("context worker: what it refuses to start on", function()
	local function assert_refused(seen, cause, name)
		helpers.assert_true(type(seen.failure) == "string" and seen.failure:find(cause, 1, true) ~= nil,
			name .. " must be refused as " .. cause .. ": " .. tostring(seen.failure))
		helpers.assert_eq(seen.output, "", name)
	end

	helpers.it("needs the exact living daemon as its parent", function()
		for _, parent in ipairs({ "0", "-3", "1.5", "daemon" }) do
			local state = child()
			state.parent = tonumber(parent)
			assert_refused(run(state, parent, "/shared"), "parent unavailable", "parent " .. parent)
		end
		assert_refused(run(child(), nil, "/shared"), "parent unavailable", "no parent")
		assert_refused(run(child(), tostring(PARENT + 1), "/shared"), "already exited", "another parent")
		local unbound = child()
		unbound.bound = -1
		assert_refused(run(unbound, tostring(PARENT), "/shared"), "lifetime", "an unbound child")
	end)

	helpers.it("accepts the first process of a container as its parent", function()
		local state = child()
		state.parent, state.snapshot, state.conclusive, state.context = 1, {}, true, {}
		helpers.assert_nil(run(state, "1", "/shared").failure)
	end)

	helpers.it("needs an absolute shared folder and its own place in the driver", function()
		for name, shared in pairs({ relative = "shared", empty = "", dotted = "./shared", missing = false, number = 5 }) do
			assert_refused(run(child(), tostring(PARENT), shared or nil), "shared source", name)
		end
		local uv = require("luv")
		local folder = assert(uv.fs_mkdtemp("/tmp/context-worker-XXXXXX"))
		local moved = folder .. "/worker.lua"
		assert(uv.fs_symlink(assert(uv.fs_realpath(Entry.file_of(MODULE))), moved))
		local seen = run(child(), tostring(PARENT), "/shared", moved)
		assert(uv.fs_unlink(moved))
		assert(uv.fs_rmdir(folder))
		assert_refused(seen, "source unavailable", "a file outside the driver")
	end)
end)

helpers.describe("context worker file: how it is loaded", function()
	helpers.it("runs nothing when another program loads it", function()
		for name, arg0 in pairs({ daemon = "/opt/driver/main.lua", nameless = false }) do
			local state = child()
			local seen = start(state, nil, { arg0 = arg0 })
			helpers.assert_nil(seen.failure, name)
			helpers.assert_nil(state.death, name)
			helpers.assert_eq(type(seen.worker.run), "function", name)
		end
		local seen = Entry.load({ module = MODULE, modules = child().modules })
		helpers.assert_nil(seen.failure, "a program without arguments")
	end)

	helpers.it("uses a packaged application's own module loader", function()
		local environment = { ERGOPTI_LITERAL_DRIVER_ROOT = "/app/driver", ERGOPTI_LITERAL_SHARED_ROOT = "/app/shared",
			ERGOPTI_RUNTIME_PREFIX = "/app/runtime" }
		for _, case in ipairs({ { "1", nil, "child-direct" }, { nil, "1", "daemon" }, { "0", "0", nil }, { nil, nil, nil }, { "1", "1", "child-direct" } }) do
			environment.ERGOPTI_LITERAL_DIRECT, environment.ERGOPTI_LITERAL_DAEMON = case[1], case[2]
			local state, before = child(), package.path
			state.snapshot, state.conclusive, state.context = {}, true, {}
			local seen = start(state, nil, { environment = environment, shared = "/app/shared;?" })
			helpers.assert_nil(seen.failure)
			helpers.assert_eq(seen.loaded_files, { "/app/driver/core/lifecycle/engine/literal_module_loader.lua" })
			helpers.assert_eq({ seen.installs[1][1], seen.installs[1][2], seen.installs[1][3] }, { "/app/driver", "/app/shared", "/app/runtime" })
			helpers.assert_eq(seen.installs[1][4], case[3])
			local root = helpers.driver_root()
			helpers.assert_eq(seen.prepends, { { { root, ".lua" }, { root, "/init.lua" },
				{ "/app/shared;?", ".lua" }, { "/app/shared;?", "/init.lua" } } })
			helpers.assert_eq(seen.path, before, "a literal folder never enters a search template")
		end
	end)

	helpers.it("refuses a package without its shared folder, and an empty root is no package", function()
		local seen = start(child(), nil, { arg0 = "/app/main.lua", environment = { ERGOPTI_LITERAL_DRIVER_ROOT = "/app/driver" } })
		helpers.assert_true(tostring(seen.failure):find("shared root", 1, true) ~= nil, tostring(seen.failure))
		seen = start(child(), nil, { arg0 = "/app/main.lua", environment = { ERGOPTI_LITERAL_DRIVER_ROOT = "" } })
		helpers.assert_nil(seen.failure)
		helpers.assert_eq(seen.installs, {})
	end)
end)
