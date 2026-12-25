--- tests/support/ai/ui/menu/root_world.lua

--- ==============================================================================
--- MODULE: AI Menu Root World
--- DESCRIPTION:
--- Runs the real ai/ui/menu/init.lua over recording collaborators. Every
--- collaborator function is a port: it records its exact arguments, then
--- answers what the case put in `answers`. The menu renderer, its manifest, the
--- row policy, the title dot, the configuration guard, the pause owner and the
--- enable admission are the real ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Collaborators = require("tests.support.ai.ui.menu.root_collaborators")





-- ==================================
-- ==================================
-- ======= 1/ Recording Ports =======
-- ==================================
-- ==================================

--- Creates the call recorder of one world.
--- @return table recorder { trace, answers, port, calls, count, last, NIL }.
local function new_recorder()
	local recorder = { trace = {}, answers = {}, NIL = {} }

	--- Builds one recorded function.
	--- @param name string Port name, the key of its answer.
	--- @param default any Answer when the case sets none; a function is called.
	--- @return function port
	function recorder.port(name, default)
		return function(...)
			recorder.trace[#recorder.trace + 1] = { name = name, args = table.pack(...) }
			local answer = recorder.answers[name]
			if answer == nil then answer = default end
			if answer == recorder.NIL then return nil end
			if type(answer) == "function" then return answer(...) end
			return answer
		end
	end

	--- The packed arguments of every call of one port, in order.
	function recorder.calls(name)
		local found = {}
		for _, entry in ipairs(recorder.trace) do
			if entry.name == name then found[#found + 1] = entry.args end
		end
		return found
	end

	function recorder.count(name) return #recorder.calls(name) end

	--- The packed arguments of the last call of one port.
	function recorder.last(name)
		local found = recorder.calls(name)
		return assert(found[#found], name .. " was never called")
	end

	--- The order in which the named ports were called.
	--- @param names string[]
	--- @return string[]
	function recorder.order(names)
		local wanted, found = {}, {}
		for _, name in ipairs(names) do wanted[name] = true end
		for _, entry in ipairs(recorder.trace) do
			if wanted[entry.name] then found[#found + 1] = entry.name end
		end
		return found
	end

	return recorder
end





-- ===============================
-- ===============================
-- ======= 2/ World Runner =======
-- ===============================
-- ===============================

-- The renderer and the reader of the defaults each parse the whole manifest: one
-- real instance of each serves every world of a test file, for neither holds state
local shared_renderer, shared_defaults

--- Builds the real renderer once, over the echoing catalogue.
--- @return table renderer
local function renderer()
	if shared_renderer == nil then
		package.loaded["menu.engine.manifest_menu"] = nil
		package.loaded["menu.engine.renderer"] = nil
		shared_renderer = require("menu.engine.manifest_menu")
	end
	return shared_renderer
end

--- Loads the real reader of the manifest's defaults once.
--- @return table reader
local function defaults_reader()
	shared_defaults = shared_defaults or require("menu.engine.manifest_reader")
	return shared_defaults
end

--- Copies the real renderer for one world, keeping what the AI submenu hands to
--- it: the rows of a greyed submenu are dropped there, never drawn.
--- @param world table Receives hand_off = { groups, context, lists }.
--- @return table port
local function renderer_port(world)
	local port = {}
	for name, member in pairs(renderer()) do port[name] = member end
	local draw = port.build
	port.build = function(key, category, handlers, groups, context, lists)
		if key == "llm_menu" then
			world.hand_off = { category = category, groups = groups, context = context, lists = lists }
		end
		return draw(key, category, handlers, groups, context, lists)
	end
	return port
end

--- Adds the driver-facing helpers of a loaded world.
local function add_operations(world)
	--- Creates the menu; the handler is kept on the world.
	function world.create()
		world.handler = world.menu.create(world.deps)
		local scopes = world.calls("scope.new")
		if #scopes > 0 then
			-- Whether a settings scope finds every AI owner idle
			world.idle = scopes[#scopes][1].idle
			world.startup = world.last("startup.new")[1]
		end
		return world.handler
	end

	--- Builds the AI row, as one menu open does.
	function world.build()
		world.item = world.handler.build_item()
		return world.item
	end

	--- The rendered row whose title starts with the given text.
	--- @param title string
	--- @param rows table|nil Rows to search; the AI submenu when nil.
	function world.row(title, rows)
		for _, row in ipairs(rows or world.item.submenu) do
			if type(row.title) == "string" and row.title:sub(1, #title) == title then return row end
		end
		return nil
	end

	--- Clicks the AI switch of a fresh build, greyed or not.
	function world.toggle()
		world.build()
		return world.hand_off.context.commands.llm_toggle()
	end

	--- Commits a pause of the driver through the menu's registered owner.
	--- @return boolean settled What the owner answered.
	function world.pause()
		local settled = world.pause_owner.pause()
		world.paused, world.epoch = true, world.epoch + 1
		return settled
	end

	--- Commits the resume, then runs the work staged behind it.
	function world.resume()
		local staged = world.pause_owner.resume()
		world.paused = false
		if world.resume_timer then
			local run = world.resume_timer
			world.resume_timer = nil
			run()
		end
		return staged
	end

	--- The texts the menu logged at one level.
	function world.logged(level)
		local found = {}
		for _, entry in ipairs(world.log) do
			if entry.level == level and entry.source == "menu_llm" then found[#found + 1] = entry.text end
		end
		return found
	end

	--- Whether one exact line was logged at one level.
	function world.has_log(level, text)
		for _, entry in ipairs(world.log) do
			if entry.level == level and entry.source == "menu_llm" and entry.text == text then return true end
		end
		return false
	end

	--- Forgets the calls and the lines seen so far; the answers stay.
	function world.forget()
		for index = #world.trace, 1, -1 do world.trace[index] = nil end
		for index = #world.log, 1, -1 do world.log[index] = nil end
	end
end

--- The persisted state and the owners the driver hands to the menu.
local function install_deps(world, port, options)
	world.state = {
		llm_enabled = false, llm_backend = "ollama", llm_model = "gemma", llm_num_predictions = 3,
		llm_min_words = 2, llm_max_words = 24, llm_context_length = 4096, llm_reset_on_nav = true,
		llm_nav_modifiers = { "ctrl" }, llm_val_modifiers = { "alt" },
	}
	for key, value in pairs(options.state or {}) do
		if value == world.NIL then value = nil end
		world.state[key] = value
	end
	world.paused, world.epoch = false, 0
	world.script_control = {
		is_paused = port("control.is_paused", function() return world.paused end),
		get_pause_epoch = port("control.get_pause_epoch", function() return world.epoch end),
		register_pause_owner = port("control.register_pause_owner", function(_, owner)
			world.pause_owner = owner
			return true
		end),
	}
	world.keymap = {}
	for _, name in ipairs({ "set_llm_num_predictions", "set_llm_max_words", "set_llm_min_words", "set_llm_streaming",
		"set_llm_streaming_multi", "set_llm_display_model_name", "test_prediction" }) do
		world.keymap[name] = port("keymap." .. name, "keymap." .. name)
	end
	world.keymap.set_llm_model = port("keymap.set_llm_model", function(value) world.runtime.model = value; return true end)
	world.keymap.get_live_prompt = port("keymap.get_live_prompt", function() return world.live_prompt end)
	world.keymap.set_live_prompt = port("keymap.set_live_prompt", function(value) world.live_prompt = value; return true end)
	world.deps = {
		state = world.state, keymap = world.keymap, script_control = world.script_control,
		save_prefs = port("save_prefs", true), update_menu = port("update_menu"),
		apply_preference_scope = port("apply_preference_scope", true),
	}
end

--- Loads the real menu module over a fresh world and restores the module cache.
--- @param options table|nil {
---   state = table|nil,       -- persisted keys over the defaults (world.NIL removes one),
---   answers = table|nil,     -- port answers set before the module loads,
---   prepare = function|nil,  -- receives the world before the module loads,
---   create = false|nil,      -- false leaves the menu uncreated,
--- }
--- @param callback function Receives the world.
return function(options, callback)
	options = options or {}
	local predecessor = {}
	for name, value in pairs(package.loaded) do predecessor[name] = value end
	local previous_get = hs.http.asyncGet
	local ok, failure = xpcall(function()
		for name in pairs(package.loaded) do
			if helpers.in_module_family(name, "ai.ui.menu") or name == "menu.ui.title_status" then
				package.loaded[name] = nil
			end
		end
		local world = new_recorder()
		local port = world.port
		world.log = {}
		world.runtime = { backend = "previous-backend", model = "previous-model" }
		Collaborators.install_services(world, port)
		package.loaded["menu.engine.manifest_menu"] = renderer_port(world)
		package.loaded["menu.engine.manifest_reader"] = defaults_reader()
		helpers.provide_timings()
		Collaborators.install_owners(world, port)
		install_deps(world, port, options)
		for name, answer in pairs(options.answers or {}) do world.answers[name] = answer end
		hs.http.asyncGet = port("http.get")
		add_operations(world)
		if options.prepare then options.prepare(world) end
		world.menu = require("ai.ui.menu")
		if options.create ~= false then world.create() end
		callback(world)
	end, debug.traceback)
	hs.http.asyncGet = previous_get
	for name in pairs(package.loaded) do
		if predecessor[name] == nil then package.loaded[name] = nil end
	end
	for name, value in pairs(predecessor) do package.loaded[name] = value end
	if not ok then error(failure, 0) end
end
