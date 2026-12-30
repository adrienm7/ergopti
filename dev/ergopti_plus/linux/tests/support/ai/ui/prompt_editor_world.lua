--- tests/support/ai/ui/prompt_editor_world.lua

--- ==============================================================================
--- MODULE: Prompt Editor World Test Fixture
--- DESCRIPTION:
--- The fake ports and private module instance shared by the outcome tests of the
--- same Linux AI UI module.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local SWAPPED = { "core.ui.ui.webview_manager", "core.i18n.engine.i18n", "core.logger.engine.shim",
	"ai.ui.prompt_editor.bridge" }

local function fake_manager(world)
	local manager = {
		show = function(name)
			world.shown[#world.shown + 1] = name
			if world.on_show then local hook = world.on_show; world.on_show = nil; hook() end
			return world.show_ok
		end,
		hide = function(name)
			world.hidden[#world.hidden + 1] = name
			if world.on_hide then local hook = world.on_hide; world.on_hide = nil; hook() end
			return world.hide_ok
		end,
		is_visible = function(name)
			world.visible_asked = name
			if world.on_visible then local hook = world.on_visible; world.on_visible = nil; hook() end
			return world.visible
		end,
		current_epoch = function(name)
			world.epoch_asked = name
			if world.on_epoch then local hook = world.on_epoch; world.on_epoch = nil; hook() end
			return world.window_epoch
		end,
		eval_js = function(name, script)
			world.evals[#world.evals + 1] = { name = name, script = script }
			if world.eval_raises then error("eval refused") end
			return world.eval_ok
		end,
		page_current = function(name, epoch)
			world.live_asked = { name, epoch }
			if world.on_live then local hook = world.on_live; world.on_live = nil; hook() end
			if world.live_raises then error("page gone") end
			return world.live
		end,
	}
	return manager
end

--- Runs a body against a private bridge instance and a recording window owner.
local function with_editor(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local world = { shown = {}, hidden = {}, evals = {}, logs = {}, notices = {}, visible = false,
		window_epoch = 40, show_ok = true, hide_ok = true, eval_ok = true, live = true }
	local manager = fake_manager(world)
	world.manager = manager
	package.loaded["core.ui.ui.webview_manager"] = manager
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "T:" .. key end }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(_, message) world.logs[#world.logs + 1] = level .. ": " .. message end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["ai.ui.prompt_editor.bridge"] = nil
	world.bridge = require("ai.ui.prompt_editor.bridge")
	world.state = { notify_error = function(key) world.notices[#world.notices + 1] = key end }
	local ok, err = xpcall(function() body(world, world.bridge) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- Sends "ready" and returns the data the page was given.
local function ready(world, context)
	local result = world.bridge.on_message({ action = "ready" }, world.state, context)
	return result, result and result.data
end

--- A save or cancel message addressed to the session whose data is given.
local function message(data, action, fields)
	local payload = { action = action, edit_id = data.edit_id, epoch = data.epoch }
	for k, v in pairs(fields or {}) do payload[k] = v end
	return payload
end

local function saving(data, fields)
	local payload = message(data, "save", { name = "Name", prompt = "Prompt", batch = false })
	for k, v in pairs(fields or {}) do payload[k] = v end
	return payload
end

--- Opens an editor collecting the candidates its save owner receives.
local function open(world, existing, opts)
	local received = {}
	local owner = { accept = true }
	local ok = world.bridge.open(existing, function(candidate)
		received[#received + 1] = candidate
		if owner.hook then owner.hook() end
		if owner.raises then error("disk full") end
		return owner.accept
	end, opts)
	return ok, received, owner
end

return {
	Json = Json,
	with_editor = with_editor,
	ready = ready,
	message = message,
	saving = saving,
	open = open,
}
