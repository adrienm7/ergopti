--- tests/support/ai/ui/local_server_rows_world.lua

--- ==============================================================================
--- MODULE: Local Server Rows World Test Fixture
--- DESCRIPTION:
--- The fake ports and private module instance shared by the outcome tests of the
--- same Linux AI UI module.
--- ==============================================================================

local helpers = require("tests.helpers")
local Discovery = require("ai.engine.local_servers.discovery")
local SWAPPED = { "ai.engine.local_servers.local_servers", "ai.engine.api.api_remote",
	"ai.engine.settings.api_entries", "core.i18n.engine.i18n", "core.logger.engine.shim",
	"platform.focus.application_notifier", "ai.ui.menu.local_server_rows" }
local TEMPLATES = {
	["dialog.local_servers.address_prompt"] = "address of {1} at {2}",
	["dialog.local_servers.key_prompt"] = "key of {1} at {2}",
	["llm.local_servers.invalid_address"] = "bad address, example {1}{3}",
	["menu.llm.local_servers.address"] = "Address {1}",
	["menu.llm.local_servers.needs_key"] = "{1} needs key",
}

local function fake_registry(world)
	local servers = { lm = { label = "LM Studio", base_url = "http://127.0.0.1:1234/v1" },
		vl = { label = "vLLM", base_url = "http://127.0.0.1:8000/v1" } }
	local verdicts = { lm = { status = Discovery.STATUS_UP, base_url = servers.lm.base_url, models = { "m1" } } }
	world.servers = servers
	package.loaded["ai.engine.local_servers.local_servers"] = {
		order = function() return { "lm", "vl" } end,
		servers = function() return servers end,
		detected = function() return { "lm" } end,
		result = function(id) return verdicts[id] end,
		is_sweeping = function() return false end,
		is_stale = function() return world.stale end,
		is_held = function() return world.held end,
		target = function(id) return { id = id, entry_id = "entry_" .. id, base_url = "http://stored/" .. id } end,
		capture = function(id) return { id = id } end,
		is_current = function(receipt) return world.current and receipt ~= nil end,
		apply = function(receipt, fields, admit)
			if world.on_apply then world.on_apply() end
			if not admit() then return nil end
			world.applied[#world.applied + 1] = { id = receipt.id, fields = fields }
			if world.apply_refused then return nil end
			return { saved = true, entry = { id = "saved_" .. receipt.id } }
		end,
		rescan = function(admit, on_done)
			world.rescans[#world.rescans + 1] = { admit = admit, done = on_done }
			return "sweep-started"
		end,
	}
	package.loaded["ai.engine.api.api_remote"] = { normalize_base_url = function(value)
		if value:match("^https?://") then return value end
		return nil
	end }
	package.loaded["ai.engine.settings.api_entries"] = {
		capture_source = function() return world.source end,
		source_is_current = function(source) return source == world.source and world.source_current end,
		active = function() return world.active end,
	}
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return TEMPLATES[key] or key end }
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, message) world.warnings[#world.warnings + 1] = message end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["platform.focus.application_notifier"] = { send = function(message, options)
		if world.notice_raises then error("no bus") end
		world.notices[#world.notices + 1] = { message = message, options = options }
		return world.sent
	end }
	package.loaded["ai.ui.menu.local_server_rows"] = nil
	world.module = require("ai.ui.menu.local_server_rows")
end

local function wire_page(world)
	world.llm = {
		can_configure_local_servers = function() return world.scope end,
		is_enabled = function() return world.enabled end,
		get_backend = function() return "ollama" end,
		set_backend = function(backend, selection_current)
			world.backends[#world.backends + 1] = { backend, selection_current() }
			world.selection_current = selection_current
			return world.selected
		end,
	}
	world.dialogs = {
		prompt = function(title, text, initial, hidden)
			world.prompts[#world.prompts + 1] = { title = title, text = text, initial = initial, hidden = hidden }
			if world.on_prompt then world.on_prompt() end
			return world.answer
		end,
		error = function(text, label) world.errors[#world.errors + 1] = { text, label } end,
	}
	world.context = { is_paused = function() return world.paused end }
	function world.page(context)
		local rows, tools = world.module.page_rows(world.llm, world.dialogs,
			function() world.redraws = world.redraws + 1 end, context or world.context)
		local out = { rows = rows, tools = tools }
		function out.tool(id)
			for _, tool in ipairs(tools) do if tool.id == id then return tool end end
		end
		function out.action(id)
			for _, action in ipairs(rows[1].actions) do if action.id == id then return action end end
		end
		return out
	end
end

--- Builds the fake world and runs a body against a private module instance.
local function with_world(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local world = { rescans = {}, applied = {}, warnings = {}, notices = {}, prompts = {}, errors = {},
		backends = {}, redraws = 0, stale = false, paused = false, enabled = true, scope = true, held = false,
		current = true, selected = true, source_current = true, source = { "source" }, sent = true }
	fake_registry(world)
	wire_page(world)
	local ok, err = xpcall(function() body(world) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

--- Makes the entry store report the saved lm entry as active with a model.
local function activate(world, id, model)
	world.active = { id = id or "saved_lm", model = model or "m1" }
end

local function live(page) return page.tool("rescan") ~= nil end

return { with_world = with_world, activate = activate, live = live }
