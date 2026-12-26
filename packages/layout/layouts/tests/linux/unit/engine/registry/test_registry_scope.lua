--- tests/unit/layouts/engine/registry/test_registry_scope.lua

--- ==============================================================================
--- MODULE: Layout Registry Scoped Collaborators (Linux)
--- DESCRIPTION:
--- Each operation gets its collaborators through a fence that belongs to its
--- lifetime: until the registry stops, it passes every argument and answer on
--- unchanged; from then on it starts nothing, writes nothing and lets no late
--- answer through. Two workflows stopped halfway show why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Stage = require("tests.support.layouts.engine.registry.registry_stage")

local STOPPED = { false, "layout registry stopped" }

--- The collaborators an operation of this registry is given.
--- @param R table
--- @param deps table The machine's own.
--- @return table scoped
local function fenced(R, deps)
	local live_path, scoped = R.live_path, nil
	R.live_path = function(given) scoped = given; return nil, "" end
	R.apply_rows("ergol", {}, function() end, deps)
	R.live_path = live_path
	return assert(scoped)
end

--- A collaborator that writes down its arguments.
--- @param calls table
--- @param name string
--- @param ... any What it returns.
local function recorded(calls, name, ...)
	local first, second = ...
	return function(...) calls[#calls + 1] = { name, ... }; return first, second end
end

helpers.describe("layout registry fence: collaborators", function()
	helpers.it("passes each disk change on, until the registry stops", function()
		for _, name in ipairs({ "write", "delete", "ensure_dir" }) do
			local R, deps = Stage.new()
			local calls = {}
			deps[name] = recorded(calls, name, "answer", "detail")
			local scoped = fenced(R, deps)
			helpers.assert_eq({ scoped[name]("/a", "b") }, { "answer", "detail" }, name)
			helpers.assert_eq(calls, { { name, "/a", "b" } }, name)
			R.shutdown()
			helpers.assert_eq({ scoped[name]("/a", "b") }, STOPPED, name)
			helpers.assert_eq(#calls, 1, name .. ": nothing is touched after the stop")
		end
	end)

	helpers.it("refuses the answer of a disk change the stop happened in", function()
		for _, name in ipairs({ "write", "delete", "ensure_dir" }) do
			local R, deps = Stage.new()
			deps[name] = function() R.shutdown(); return true end
			helpers.assert_eq({ fenced(R, deps)[name]("/a") }, STOPPED, name)
		end
	end)

	helpers.it("starts a child, a request or a digest before the stop only, and drops a late answer", function()
		for name, call in pairs({
			run = function(scoped, done) return scoped.run("program", { "arg" }, { timeout_ms = 1 }, done) end,
			python = function(scoped, done) return scoped.python(done) end,
			get = function(scoped, done) return scoped.transport.get("url", { "header" }, 2, done) end,
			sha256 = function(scoped, done) return scoped.transport.sha256("text", done) end,
		}) do
			local R, deps = Stage.new()
			local calls, answers = {}, {}
			local owner = (name == "get" or name == "sha256") and deps.transport or deps
			owner[name] = recorded(calls, name, "started")
			local scoped = fenced(R, deps)
			helpers.assert_eq(call(scoped, function(...) answers[#answers + 1] = { ... }; return "taken" end), "started", name)
			local arguments = calls[1]
			local answer = table.remove(arguments)
			helpers.assert_eq(arguments, ({ run = { "run", "program", { "arg" }, { timeout_ms = 1 } }, python = { "python" },
				get = { "get", "url", { "header" }, 2 }, sha256 = { "sha256", "text" } })[name], name)
			helpers.assert_eq(answer("one", "two"), "taken", name)
			helpers.assert_eq(answers, { { "one", "two" } }, name)
			R.shutdown()
			helpers.assert_nil(answer("late"), name)
			helpers.assert_eq({ call(scoped, function() end), #calls, #answers }, { false, 1, 1 }, name)
		end
	end)

	helpers.it("leaves what it does not fence as it was given", function()
		local R, deps = Stage.new()
		for _, name in ipairs({ "write", "run", "python", "transport" }) do deps[name] = "not callable" end
		local scoped = fenced(R, deps)
		for _, name in ipairs({ "write", "run", "python", "transport" }) do helpers.assert_eq(scoped[name], "not callable", name) end
		helpers.assert_true(scoped.read == deps.read and scoped ~= deps, "a copy: the caller's table is not changed")
		R, deps = Stage.new()
		helpers.assert_true(fenced(R, deps).transport ~= deps.transport, "nor is its transport")
		deps.transport = { get = "none", sha256 = "none", other = 7 }
		helpers.assert_eq(fenced(R, deps).transport, { get = "none", sha256 = "none", other = 7 })
	end)
end)

helpers.describe("layout registry fence: workflows stopped halfway", function()
	helpers.it("deletes no more files of a layout once it stopped", function()
		local R, deps, stage = Stage.new({ installed = { "ergol" } })
		local delete, deleted = deps.delete, 0
		deps.delete = function(path) deleted = deleted + 1; R.shutdown(); return delete(path) end
		R.uninstall("ergol", function() error("a stopped registry answers nobody") end, deps)
		helpers.assert_eq(deleted, 1)
		helpers.assert_eq(Stage.recorded(stage), { "ergol" }, "the record still names the layout")
	end)

	helpers.it("does not start the installer after a stop inside the version probe", function()
		local R, deps, stage = Stage.new({ installed = { "ergol" } })
		local run = deps.run
		deps.run = function(program, args, options, callback)
			if args[1] == "-c" then R.shutdown() end
			return run(program, args, options, callback)
		end
		R.select("ergol", function() error("a stopped registry answers nobody") end, deps)
		helpers.assert_eq(#stage.runs, 0)
	end)

	helpers.it("does not write a layout whose download or digest ended after the stop", function()
		local R, deps, stage = Stage.new({ hold_acquire = true })
		R.install("ergol", function() error("a stopped registry answers nobody") end, deps)
		R.shutdown()
		stage.acquired.done(true, { text = "text", source = "network" })
		stage.acquired.done(false, "late")
		helpers.assert_eq({ stage.files[Stage.DIR .. "ergol.keylayout"], #stage.logged.error }, { nil, 0 })
	end)
end)

helpers.describe("layout registry pages: what each request runs", function()
	helpers.it("hands each page request to its own operation, once", function()
		for name, case in pairs({
			composer_open = { "open" }, composer_save = { "save", true }, composer_emulate = { "store", true }, composer_remove = { "remove" },
			source_open = { "open" }, source_save = { "save", true }, source_export = { "export", true },
			studio_list = { "list" }, studio_save = { "save", true }, studio_remove = { "remove", true }, studio_corpus = { "corpus", true },
		}) do
			local calls = {}
			local operations = setmetatable({}, { __index = function(_, asked)
				return function(...) calls[#calls + 1] = { asked, ... } end
			end })
			local R, deps = Stage.new({ operations = operations })
			local payload, function_given = { "payload" }, function() end
			local dispatched
			if case[2] then dispatched = R[name](payload, function_given, deps) else dispatched = R[name](function_given, deps) end
			helpers.assert_eq({ dispatched, #calls, calls[1][1] }, { true, 1, case[1] }, name)
			helpers.assert_true(calls[1][case[2] and 3 or 2] == function_given, name .. ": the page is answered")
			if case[2] then helpers.assert_true(calls[1][2] == payload, name) end
		end
	end)

	helpers.it("tells the composer which layout is active, and where things are kept", function()
		local R, deps, stage = Stage.new({ installed = { "ergol" } })
		local composer = stage.context.composer()
		helpers.assert_eq({ composer.shortcuts, composer.active_id() }, { "single", "" })
		R.select("ergol", function() end, deps)
		helpers.assert_eq(composer.active_id(), "ergol")
		helpers.assert_eq({ stage.context.config_dir(), stage.context.copies_dir(deps) }, { "/home/cfg/", Stage.DIR })
	end)

	helpers.it("says so when the composer's own settings are unusable", function()
		local R, deps, stage = Stage.new({ operations = false })
		local outcome = Stage.ask(function(done) return R.composer_remove(done, deps) end)
		helpers.assert_eq({ outcome.dispatched, outcome.answers }, { false, { { false, "write_failed", "no composer table" } } })
		helpers.assert_eq(#stage.logged.error, 1)
		helpers.assert_contains(stage.logged.error[1], "no composer table")
	end)

	helpers.it("reads the layout stored for the emulation from the configuration folder", function()
		local R, deps, stage = Stage.new()
		helpers.assert_eq({ R.composer_copy(deps) }, { "copy", "copy error" })
		helpers.assert_eq({ stage.copy_asked[1].id, stage.copy_asked[2] }, { "composed", "/cfg/" })
		helpers.assert_true(stage.copy_asked[3].read == deps.read)
		helpers.assert_eq(stage.copy_asked[4]("a = 1"), { a = 1 }, "the stored table is TOML")
		deps.config_dir = nil
		R.composer_copy(deps)
		helpers.assert_eq(stage.copy_asked[2], "/home/cfg/")
	end)
end)
