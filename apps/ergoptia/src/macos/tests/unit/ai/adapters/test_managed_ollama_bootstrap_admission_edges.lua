--- tests/unit/ai/adapters/test_managed_ollama_bootstrap_admission_edges.lua

--- ==============================================================================
--- MODULE: Native Managed Bootstrap Admission Edges
--- DESCRIPTION:
--- Pins the accepted timeout boundaries, the native getter discovery, the
--- candidate list, the drift checks between native steps and the continuation's
--- exact task, metatable and readback refusals, over the real choice issuer.
--- ==============================================================================

local helpers = require("tests.helpers")

local HOME = "/owned/home"
local TARGET = HOME .. "/target"
local SOURCE = "/Applications/Ollama.app/Contents/Resources/ollama"

local SCOPE = { "ai.adapters.managed_ollama_bootstrap", "ai.engine.ollama.binary", "ai.adapters.python_interpreter",
	"ai.adapters.native_bootstrap_pty", "core.lifecycle.engine.core.ollama_runtime_choice" }

--- Runs body over modelled native ports; `world` scripts each of them.
local function receiving(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { target = TARGET, home = HOME, current = true, calls = {}, candidates = { "/usr/bin/python3" },
			arch = "arm64", native = {} }
		local getenv, getinfo = os.getenv, debug.getinfo
		local function reader(task)
			local stored = world.native[task]
			if stored == nil then error("unknown modelled task") end
			if world.native_read then return world.native_read(task, stored) end
			local copy = {}
			for key, value in pairs(stored.env) do copy[key] = value end
			return copy
		end
		local meta = { environment = reader }
		meta.__index = meta
		world.meta, world.reader = meta, reader
		package.loaded["ai.engine.ollama.binary"] = { native_managed_install_dir = function() return world.target end }
		local interpreter = {
			native_arch = function() return world.arch end,
			native_candidates = function()
				if world.on_candidates then world.on_candidates() end
				return world.candidates
			end,
		}
		package.loaded["ai.adapters.native_bootstrap_pty"] = { prepare = function(script, environment, budget)
			world.calls[#world.calls + 1] = { script = script, environment = environment, budget = budget }
			if world.on_prepare then world.on_prepare() end
			return "owner", true
		end }
		package.loaded["core.lifecycle.engine.core.ollama_runtime_choice"] = nil
		package.loaded["ai.adapters.managed_ollama_bootstrap"] = nil
		-- load_with_stubs installs its own interpreter, so the adapter is required again over this one.
		helpers.load_with_stubs("ai.adapters.managed_ollama_bootstrap")
		package.loaded["ai.adapters.python_interpreter"] = interpreter
		package.loaded["ai.adapters.managed_ollama_bootstrap"] = nil
		local adapter = require("ai.adapters.managed_ollama_bootstrap")
		hs.task = world.library == nil and hs.task or world.library
		hs.getObjectMetatable = function() return meta end
		local choice = require("core.lifecycle.engine.core.ollama_runtime_choice")
		function world.decision()
			local decision = choice.new_migration(SOURCE, "app", TARGET, world.models, function()
				if world.on_current then world.on_current() end
				return world.current
			end)
			helpers.assert_true(choice.choose(decision, "install_native"))
			return decision
		end
		function world.prepare(timeout, target, models)
			return adapter.prepare(world.decision(), SOURCE, "app", target or TARGET, models, timeout or 1000)
		end
		function world.task(environment)
			local stored = { env = environment or { HOME = HOME } }
			local task = {}
			function task:environment()
				if world.task_read then return world.task_read(stored) end
				local copy = {}
				for key, value in pairs(stored.env) do copy[key] = value end
				return copy
			end
			function task:setEnvironment(values)
				stored.env = {}
				for key, value in pairs(values) do stored.env[key] = value end
				return self
			end
			world.native[task] = stored
			return task, stored
		end
		local ok, err = xpcall(function()
			os.getenv = function(name)
				if name == "HOME" then return world.home end
				if name == "OLLAMA_MODELS" then return world.models end
				return getenv(name)
			end
			debug.getinfo = function(subject, options)
				if rawequal(subject, reader) then return world.proof or { what = "C" } end
				if type(subject) == "number" then subject = subject + 1 end
				local observed = getinfo(subject, options)
				return observed
			end
			body(adapter, world)
		end, debug.traceback)
		os.getenv, debug.getinfo = getenv, getinfo
		assert(ok, err)
	end)
end

local function refused(owner, prepared, context)
	helpers.assert_nil(owner)
	helpers.assert_eq(prepared, false)
	helpers.assert_nil(context)
end

helpers.describe("native bootstrap preparation edges", function()
	helpers.it("admits the one millisecond and the Int32 maximum budgets", function()
		for _, timeout in ipairs({ 1, 2147483647 }) do
			receiving(function(_, world)
				helpers.assert_eq(select(2, world.prepare(timeout)), true)
				helpers.assert_eq(world.calls[1].budget, timeout)
			end)
		end
	end)

	helpers.it("names the fixed installer under the driver and joins every candidate", function()
		receiving(function(_, world)
			world.arch = "x86_64"
			world.candidates = { "/a/python3", "/b/python3" }
			local owner = world.prepare()
			helpers.assert_eq(owner, "owner")
			local call = world.calls[1]
			local driver = call.environment[1][2]
			helpers.assert_eq(call.script, driver .. "/ai/engine/ensure-ollama-native-deps.sh")
			helpers.assert_eq(call.environment, { { "PROJECT_ROOT", driver }, { "ERGOPTI_NATIVE_ARCH", "x86_64" },
				{ "ERGOPTI_NATIVE_PYTHONS", "/a/python3:/b/python3" } })
		end)
	end)

	helpers.it("refuses a candidate list that is not made of clean absolute paths", function()
		for _, candidates in ipairs({ false, { "relative" }, { "/a", "/b\nc" }, { "/a", 5 }, { "/a\127" } }) do
			receiving(function(_, world)
				world.candidates = candidates or "text"
				refused(world.prepare())
				helpers.assert_eq(#world.calls, 0)
			end)
		end
	end)

	helpers.it("refuses a model store that differs from the inherited one", function()
		receiving(function(_, world)
			refused(world.prepare(nil, nil, "/other/models"))
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("refuses a missing native task getter", function()
		local cases = {
			function() hs.task = nil end,
			function() hs.getObjectMetatable = nil end,
			function() hs.getObjectMetatable = function() return "x" end end,
			function() hs.getObjectMetatable = function() return {} end end,
			function() hs.getObjectMetatable = function() error("refused") end end,
			function(w) w.proof = { what = "Lua" } end,
			function() hs.getObjectMetatable = function() return { environment = "x" } end end,
		}
		for index, arrange in ipairs(cases) do
			receiving(function(_, world)
				arrange(world)
				local owner, prepared = world.prepare()
				helpers.assert_nil(owner, "case " .. index)
				helpers.assert_eq(prepared, false)
				helpers.assert_eq(#world.calls, 0)
			end)
		end
	end)

	helpers.it("refuses a directory or HOME that moves while candidates are listed", function()
		for _, field in ipairs({ "target", "home" }) do
			receiving(function(_, world)
				world.on_candidates = function() world[field] = "/moved" end
				refused(world.prepare())
				helpers.assert_eq(#world.calls, 0)
			end)
		end
	end)

	helpers.it("refuses drift raised by the consent callback", function()
		for _, field in ipairs({ "target", "home", "models" }) do
			receiving(function(_, world)
				local arm = false
				world.on_candidates = function() arm = true end
				world.on_current = function() if arm then world[field] = "/moved" end end
				refused(world.prepare())
				helpers.assert_eq(#world.calls, 0)
			end)
		end
	end)
end)

helpers.describe("native bootstrap continuation edges", function()
	--- Prepares once and hands the continuation to the body.
	local function continuation(body)
		receiving(function(_, world)
			local _, _, context = world.prepare()
			body(context, world)
		end)
	end

	helpers.it("refuses a nil task and spoils the context", function()
		continuation(function(context)
			helpers.assert_eq(context.bind_environment(nil), false)
			helpers.assert_eq(context.is_current(), false)
		end)
	end)

	helpers.it("binds the exact environment and then stays current", function()
		continuation(function(context, world)
			local task, stored = world.task({ HOME = "/x", KEEP = "k" })
			helpers.assert_eq(context.bind_environment(task), true)
			helpers.assert_eq(stored.env, { HOME = HOME, KEEP = "k" })
			helpers.assert_eq(context.is_current(), true)
			helpers.assert_eq(context.is_current(), true)
		end)
	end)

	helpers.it("refuses when the native getter cannot vouch for the task", function()
		for _, answer in ipairs({ function() return "x" end, function() return setmetatable({}, {}) end,
			function() error("refused") end }) do
			continuation(function(context, world)
				world.native_read = answer
				local task, stored = world.task({ HOME = "/x" })
				helpers.assert_eq(context.bind_environment(task), false)
				helpers.assert_eq(stored.env, { HOME = "/x" }, "nothing is written")
			end)
		end
	end)

	helpers.it("refuses a task whose getters are unusable or inherit a foreign shape", function()
		local cases = {
			function(task) task.environment = "x" end,
			function(task) task.setEnvironment = "x" end,
			function(_, world) world.task_read = function() return setmetatable({ HOME = "/x" }, {}) end end,
			function(_, world) world.task_read = function() return "x" end end,
			function(_, world) world.task_read = function() return { HOME = 5 } end end,
		}
		for index, arrange in ipairs(cases) do
			continuation(function(context, world)
				local task, stored = world.task({ HOME = "/x" })
				arrange(task, world)
				helpers.assert_eq(context.bind_environment(task), false, "case " .. index)
				helpers.assert_eq(stored.env, { HOME = "/x" })
			end)
		end
	end)

	helpers.it("refuses a readback that differs after the write", function()
		local function after_write(answer)
			continuation(function(context, world)
				local reads = 0
				local task = world.task({ HOME = "/x" })
				world.task_read = function(stored)
					reads = reads + 1
					if reads == 1 then return { HOME = "/x" } end
					return answer(stored)
				end
				helpers.assert_eq(context.bind_environment(task), false)
				helpers.assert_eq(context.is_current(), false)
			end)
		end
		after_write(function() return "x" end)
		after_write(function() return setmetatable({ HOME = HOME }, {}) end)
		after_write(function() return { HOME = "/x" } end)
		continuation(function(context, world)
			local reads = 0
			local task = world.task({ HOME = "/x" })
			world.native_read = function(_, stored)
				reads = reads + 1
				if reads == 2 then return { HOME = "/x" } end
				return stored.env
			end
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(reads, 2)
		end)
		continuation(function(context, world)
			local reads = 0
			local task = world.task({ HOME = "/x" })
			world.native_read = function(_, stored)
				reads = reads + 1
				if reads == 2 then return setmetatable({ HOME = HOME }, {}) end
				return stored.env
			end
			helpers.assert_eq(context.bind_environment(task), false)
		end)
	end)

	helpers.it("refuses a replaced native getter or index on the metatable", function()
		for _, field in ipairs({ "environment", "__index" }) do
			continuation(function(context, world)
				local task = world.task({ HOME = "/x" })
				helpers.assert_eq(context.bind_environment(task), true)
				rawset(world.meta, field, {})
				helpers.assert_eq(context.is_current(), false)
			end)
		end
	end)

	helpers.it("refuses a moved install directory after binding", function()
		continuation(function(context, world)
			local task = world.task({ HOME = "/x" })
			helpers.assert_eq(context.bind_environment(task), true)
			world.target = "/moved"
			helpers.assert_eq(context.is_current(), false)
			world.target = TARGET
			helpers.assert_eq(context.is_current(), false, "a refusal is final")
		end)
	end)
end)

helpers.describe("native bootstrap refusal ordering", function()
	helpers.it("asks for no candidate on a foreign model store and keeps the choice on drift", function()
		receiving(function(_, world)
			local listed = 0
			world.on_candidates = function() listed = listed + 1 end
			refused(world.prepare(nil, nil, "/other/models"))
			refused(world.prepare(nil, "/foreign/target"))
			helpers.assert_eq(listed, 0)
		end)
		for _, field in ipairs({ "target", "home" }) do
			receiving(function(adapter, world)
				local previous = world[field]
				world.on_candidates = function() world[field] = "/moved" end
				local decision = world.decision()
				refused(adapter.prepare(decision, SOURCE, "app", TARGET, nil, 1000))
				world[field], world.on_candidates = previous, nil
				helpers.assert_eq(select(2, adapter.prepare(decision, SOURCE, "app", TARGET, nil, 1000)), true, field)
			end)
		end
	end)

	helpers.it("prepares nothing when consent is withdrawn right after consumption", function()
		receiving(function(adapter, world)
			local decision = world.decision()
			local asked = 0
			world.on_current = function()
				asked = asked + 1
				if asked > 1 then world.current = false end
			end
			refused(adapter.prepare(decision, SOURCE, "app", TARGET, nil, 1000))
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	--- Prepares once and hands the continuation to the body.
	local function continuation(body)
		receiving(function(_, world)
			local _, _, context = world.prepare()
			body(context, world)
		end)
	end

	helpers.it("poisons the context on reentry from the task getter", function()
		for _, bound in ipairs({ false, true }) do
			continuation(function(context, world)
				local task = world.task({ HOME = "/x" })
				if bound then helpers.assert_true(context.bind_environment(task)) end
				local nested, entered = nil, false
				world.task_read = function(stored)
					if not entered then entered = true; nested = context.is_current() end
					local copy = {}
					for key, value in pairs(stored.env) do copy[key] = value end
					return copy
				end
				local outer
				if bound then outer = context.is_current() else outer = context.bind_environment(task) end
				helpers.assert_eq(nested, false, "the reentrant call is refused")
				helpers.assert_eq(outer, false, "and so is the interrupted one")
			end)
		end
	end)

	helpers.it("binds only the first task", function()
		continuation(function(context, world)
			local first = world.task({ HOME = "/x" })
			local second, stored = world.task({ HOME = "/x" })
			helpers.assert_true(context.bind_environment(first))
			helpers.assert_eq(context.bind_environment(second), false)
			helpers.assert_eq(stored.env, { HOME = "/x" })
		end)
	end)

	helpers.it("refuses a bound task whose readback turns foreign", function()
		for _, answer in ipairs({
			function() return { HOME = "/x" } end,
			function() return setmetatable({ HOME = HOME }, {}) end,
			function(world) world.current = false; return { HOME = HOME } end,
		}) do
			continuation(function(context, world)
				local task = world.task({ HOME = "/x" })
				helpers.assert_true(context.bind_environment(task))
				world.task_read = function() return answer(world) end
				helpers.assert_eq(context.is_current(), false)
			end)
		end
	end)

	helpers.it("writes nothing once the setter is replaced during the read", function()
		continuation(function(context, world)
			local task, stored = world.task({ HOME = "/x" })
			world.task_read = function()
				task.setEnvironment = function() end
				return { HOME = "/x" }
			end
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(stored.env, { HOME = "/x" })
		end)
	end)

	helpers.it("calls no task getter once consent is withdrawn while resolving its methods", function()
		continuation(function(context, world)
			local task = world.task({ HOME = "/x" })
			local reads = 0
			local setter = task.setEnvironment
			task.setEnvironment = nil
			world.task_read = function() reads = reads + 1; return { HOME = "/x" } end
			setmetatable(task, { __index = function(_, name)
				if name == "setEnvironment" then world.current = false; return setter end
			end })
			helpers.assert_eq(context.bind_environment(task), false)
			helpers.assert_eq(reads, 0)
		end)
	end)

	helpers.it("refuses a bind whose readbacks are interrupted", function()
		local function readback(on_second)
			continuation(function(context, world)
				local task = world.task({ HOME = "/x" })
				local reads = 0
				world.task_read = function(stored)
					reads = reads + 1
					if reads == 2 then on_second(world) end
					local copy = {}
					for key, value in pairs(stored.env) do copy[key] = value end
					return copy
				end
				helpers.assert_eq(context.bind_environment(task), false)
			end)
		end
		readback(function(world) world.current = false end)
		for _, change in ipairs({ function(world) world.home = "/moved" end,
			function(world) rawset(world.meta, "environment", function() end) end }) do
			continuation(function(context, world)
				local task = world.task({ HOME = "/x" })
				local reads = 0
				world.native_read = function(_, stored)
					reads = reads + 1
					local copy = {}
					for key, value in pairs(stored.env) do copy[key] = value end
					if reads == 2 then change(world) end
					return copy
				end
				helpers.assert_eq(context.bind_environment(task), false)
				helpers.assert_eq(reads, 2)
			end)
		end
	end)
end)

return true
