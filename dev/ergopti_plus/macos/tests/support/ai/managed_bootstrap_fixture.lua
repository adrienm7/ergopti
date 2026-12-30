--- tests/support/ai/managed_bootstrap_fixture.lua

--- ==============================================================================
--- MODULE: Native Managed Bootstrap Fixture
--- DESCRIPTION:
--- Runs the bootstrap adapter over modelled native ports and the real choice
--- issuer, and hands a prepared continuation to the cases that bind it.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local HOME = "/owned/home"
local TARGET = HOME .. "/target"
local SOURCE = "/Applications/Ollama.app/Contents/Resources/ollama"
M.HOME, M.TARGET, M.SOURCE = HOME, TARGET, SOURCE

local SCOPE = { "ai.adapters.managed_ollama_bootstrap", "ai.engine.ollama.binary", "ai.adapters.python_interpreter",
	"ai.adapters.native_bootstrap_pty", "core.lifecycle.engine.core.ollama_runtime_choice" }

--- The modelled native getter and the metatable that vouches for it.
local function native_getter(world)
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
	return reader, meta
end

--- Installs the install directory, interpreter and PTY ports.
local function install_ports(world)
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
	return interpreter
end

--- Loads the adapter over the modelled interpreter and task metatable.
local function load_adapter(world, interpreter, meta)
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
	return adapter, choice
end

--- Adds the consent, preparation and task builders to the world.
local function add_builders(world, adapter, choice)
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
end

--- Runs body while HOME, the model store and the getter origin are modelled.
local function patched(world, reader, body, adapter)
	local getenv, getinfo = os.getenv, debug.getinfo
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
end

--- Runs body over modelled native ports; `world` scripts each of them.
function M.receiving(body)
	helpers.with_stub_scope(SCOPE, function()
		local world = { target = TARGET, home = HOME, current = true, calls = {}, candidates = { "/usr/bin/python3" },
			arch = "arm64", native = {} }
		local reader, meta = native_getter(world)
		local interpreter = install_ports(world)
		local adapter, choice = load_adapter(world, interpreter, meta)
		add_builders(world, adapter, choice)
		patched(world, reader, body, adapter)
	end)
end

--- Expects a preparation that returns no owner and no context.
function M.refused(owner, prepared, context)
	helpers.assert_nil(owner)
	helpers.assert_eq(prepared, false)
	helpers.assert_nil(context)
end

--- Prepares once and hands the continuation to the body.
function M.continuation(body)
	M.receiving(function(_, world)
		local _, _, context = world.prepare()
		body(context, world)
	end)
end

return M
