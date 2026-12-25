--- tests/support/ai/models_mutation/mlx_hf_fixture.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Mutation Fixture
--- DESCRIPTION:
--- Loads manager_mlx_hf over recording collaborators, so each suite can assert
--- the exact calls, arguments, order and terminals of one authentication flow.
--- ==============================================================================

local helpers = require("tests.helpers")
local doubles = require("tests.support.ai.models_mutation.mlx_hf_doubles")

local M = {}

local MODULES = {
	"ai.ui.menu.models.manager_mlx_hf",
	"ai.ui.menu.models.manager_mlx_repo",
	"ai.adapters.python_interpreter",
	"platform.focus.running_application",
	"core.ui.engine.notifications",
	"core.ui.ui.builder",
	"core.i18n.engine.i18n",
	"core.fs.engine.paths",
	"core.process.adapters.task_lifecycle",
	"core.events.timer_scheduler",
	"core.logger.engine.logger",
	"core.timing.engine.timings",
}

M.LOG = "menu_llm.models.mlx_hf"
M.new_webview = doubles.new_webview





-- ==================================
-- ==================================
-- ======= 1/ State and Stubs =======
-- ==================================
-- ==================================

--- Adds the journal and its readers to a fixture.
local function add_journal(fx)
	function fx.event(...) fx.events[#fx.events + 1] = { ... } end
	function fx.of(kind)
		local out = {}
		for _, entry in ipairs(fx.events) do
			if entry[1] == kind then out[#out + 1] = entry end
		end
		return out
	end
	function fx.kinds()
		local out = {}
		for _, entry in ipairs(fx.events) do out[#out + 1] = entry[1] end
		return out
	end
	function fx.messages()
		local out = {}
		for _, entry in ipairs(fx.errors) do out[#out + 1] = entry.text end
		return out
	end
	function fx.notes()
		local out = {}
		for _, entry in ipairs(fx.of("notify")) do
			out[#out + 1] = { entry[2], entry[3], entry[4] }
		end
		return out
	end
	--- Labels of the business terminals delivered so far.
	function fx.labels()
		local out = {}
		for _, entry in ipairs(fx.of("callback")) do out[#out + 1] = entry[3] end
		return out
	end
end

local function new_state()
	local fx = {
		events = {}, errors = {}, timers = {}, tasks = {}, finishes = {}, terminals = {},
		prints = {}, file_opens = {}, settles = 0, authorized = true, authorization_reads = 0,
		clipboard = "", title_receipt = {}, deps = { active_tasks = {} }, obj = {},
		token_file = nil, python = "/resolved/python3",
	}
	add_journal(fx)
	return fx
end

local function install_services(fx)
	package.loaded["ai.adapters.python_interpreter"] = { resolve = function() return fx.python end }
	package.loaded["platform.focus.running_application"] = {
		current = function()
			fx.event("app_lookup")
			if fx.app_hook then return fx.app_hook() end
			return { activate = function(_, all) fx.event("activate", all) end }
		end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body_text, kind)
			fx.event("notify", title, body_text, kind)
			if fx.notify_hook then fx.notify_hook(title) end
			return true
		end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "t:" .. key end }
	package.loaded["core.fs.engine.paths"] = { shared = function(rel)
		if fx.shared_hook then return fx.shared_hook(rel) end
		return "/shared/" .. rel
	end }
	package.loaded["core.timing.engine.timings"] = { sec = function(category, key)
		fx.event("timing", category, key)
		return 0.125
	end }
end

--- Answers the token file from fx.token_file and records print().
local function intercept_io(fx, saved_open)
	io.open = function(path, mode)
		if not tostring(path):find("/.huggingface/token", 1, true) then
			return saved_open(path, mode)
		end
		fx.file_opens[#fx.file_opens + 1] = { path = path, mode = mode }
		if fx.token_file == nil then return nil end
		return {
			read = function(_, what)
				fx.event("token_read", what)
				return fx.token_file
			end,
			close = function() fx.event("token_close") end,
		}
	end
	_G.print = function(...) fx.prints[#fx.prints + 1] = table.concat({ ... }, "\t") end
end

local function add_actions(fx)
	function fx.on_done(result)
		fx.terminals[#fx.terminals + 1] = result
		fx.event("on_done", result)
		if fx.done_hook then fx.done_hook(result) end
	end
	function fx.prompt()
		return fx.obj.prompt_hf_login(fx.on_done, fx.provenance)
	end
	function fx.open_prompt()
		assert(fx.prompt() == true, "the prompt must be accepted")
		fx.timers[1].fire()
	end
	function fx.send(body_value) fx.bridge({ body = body_value }) end
	function fx.validate(token) fx.send({ type = "validate", token = token }) end
	function fx.pause()
		fx.authorized = false
		return fx.pause_join(fx.child)
	end
	--- Records the token handed to processing instead of running it.
	function fx.capture_token()
		local seen = {}
		fx.obj._process_hf_token = function(token, on_done, flow)
			seen[#seen + 1] = { token = token, on_done = on_done, flow = flow }
			return true
		end
		return seen
	end
end





-- ==========================
-- ==========================
-- ======= 2/ Fixture =======
-- ==========================
-- ==========================

--- Installs manager_mlx_hf onto the fixture object.
local function install_module(fx, options)
	local ctx = { obj = fx.obj, deps = fx.deps, presets = options.presets or {} }
	if options.direct ~= false then
		ctx.begin_direct_operation = function(label)
			fx.event("begin_direct", label)
			if fx.direct_hook then
				local result = table.pack(fx.direct_hook())
				if result.n > 0 then return table.unpack(result, 1, result.n) end
			end
			return doubles.direct_operation(fx)
		end
	end
	require("ai.ui.menu.models.manager_mlx_hf").install(ctx)
end

--- Runs one test body over a freshly loaded module.
--- @param options table|nil `direct = false` installs no direct-operation factory;
---   `presets` replaces the empty catalogue.
--- @param body function Receives the fixture.
function M.with(options, body)
	local saved_hs = rawget(_G, "hs")
	local saved_open, saved_print = io.open, print
	helpers.with_fresh_modules(MODULES, function()
		local fx = new_state()
		doubles.install(fx)
		install_services(fx)
		local outcome = table.pack(xpcall(function()
			_G.hs = doubles.build_hs(fx)
			fx.hs = _G.hs
			install_module(fx, options or {})
			intercept_io(fx, saved_open)
			add_actions(fx)
			body(fx)
		end, debug.traceback))
		io.open, _G.print = saved_open, saved_print
		_G.hs = saved_hs
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

--- Asserts that one logged message starts with `prefix` and holds `detail`.
--- @param list table Logged messages.
--- @param prefix string Message start.
--- @param detail string|nil Text the same message must contain.
function M.assert_logged(list, prefix, detail)
	for _, text in ipairs(list) do
		if text:find(prefix, 1, true) == 1 and text:sub(-1) == "."
			and (not detail or text:find(detail, 1, true)) then return end
	end
	error("no log starting with " .. prefix .. " in " .. helpers.inspect(list), 2)
end

return M
