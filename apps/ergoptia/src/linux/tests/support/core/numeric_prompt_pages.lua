--- tests/support/core/numeric_prompt_pages.lua

--- ==============================================================================
--- MODULE: Numeric Prompt Page Fixture
--- DESCRIPTION:
--- A scripted page manager and request helpers for the numeric prompt's page
--- ownership tests: every native call can be answered or interrupted by a case.
--- ==============================================================================

local h = require("tests.helpers")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local M = {}

local APP = "numeric_prompt"
local CONTEXT = "llm.generation.context_length"

--- A page manager whose every call can be answered or interrupted by a case.
--- @param world table Holds epoch, live, visible and the `on` hooks.
local function manager_of(world)
	--- Runs the hook of one call, else answers the default.
	local function answer(name, default, ...)
		local hook = world.on[name]
		if hook then return hook(...) end
		return default
	end
	return {
		show = function(app)
			h.assert_eq(app, APP)
			world.shows = world.shows + 1
			world.visible = true
			return answer("show", true)
		end,
		eval_js = function(app, script)
			h.assert_eq(app, APP)
			world.scripts[#world.scripts + 1] = script
			return answer("eval", true)
		end,
		hide = function(app, epoch)
			h.assert_eq(app, APP)
			world.hides[#world.hides + 1] = epoch
			if world.on.hide then return world.on.hide() end
			world.visible = false
			return true
		end,
		is_visible = function(app)
			h.assert_eq(app, APP)
			return answer("visible", world.visible)
		end,
		current_epoch = function(app)
			h.assert_eq(app, APP)
			return answer("epoch", world.epoch)
		end,
		page_current = function(app, epoch)
			h.assert_eq(app, APP)
			h.assert_eq(epoch, world.epoch)
			return answer("page", world.live)
		end,
	}
end

--- Runs a case over a fresh manager and a recording logger.
--- @param Prompt table The module under test.
--- @param body function Receives the world.
function M.with_world(Prompt, body)
	local world = { on = {}, epoch = 5, live = true, visible = false, shows = 0, scripts = {}, hides = {},
		saved = {}, logs = {} }
	world.manager = manager_of(world)
	local held = {}
	for _, level in ipairs({ "info", "warn", "error", "debug" }) do
		held[level] = Logger[level]
		world.logs[level] = 0
		Logger[level] = function(source)
			if source ~= "bridge.numeric_prompt" then return end -- Another module's report.
			world.logs[level] = world.logs[level] + 1
			if world.on[level] then world.on[level]() end
		end
	end
	--- A request whose setter records each value.
	function world.request(fields)
		local request = { title = "Title", hint = "Hint", key = CONTEXT, value = 100,
			on_save = function(value) world.saved[#world.saved + 1] = value end }
		for key, value in pairs(fields or {}) do request[key] = value end
		return request
	end
	function world.ask(fields) return Prompt.ask(world.request(fields), world.manager) end
	--- The request of a pushed script, checking the page function it calls.
	function world.pushed(index)
		local script = world.scripts[index or #world.scripts]
		local body_of = script:match("^if%(window%.receive_prompt%) window%.receive_prompt%((.*)%)$")
		return Json.decode(assert(body_of, script))
	end
	function world.epoch_of() return world.pushed().request_epoch end
	function world.save(text, request_epoch)
		return Prompt.on_message({ action = "save", text = text, request_epoch = request_epoch or world.epoch_of() })
	end
	function world.cancel(request_epoch)
		return Prompt.on_message({ action = "cancel", request_epoch = request_epoch or world.epoch_of() })
	end
	--- The title of the request a ready page is handed.
	function world.ready_title()
		local reply = Prompt.on_message("ready")
		return reply and reply.request.title
	end
	Prompt._reset()
	local ok, failure = pcall(body, world)
	Prompt._reset()
	for level, fn in pairs(held) do Logger[level] = fn end
	if not ok then error(failure, 0) end
end

--- A `page` hook answering true for the first `count` calls, then false.
--- @param count number
--- @return function
function M.dies_after(count)
	local calls = 0
	return function()
		calls = calls + 1
		return calls <= count
	end
end

return M
