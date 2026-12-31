--- layouts/ui/ergotype.lua

--- ==============================================================================
--- BRIDGE HANDLER: Typing Trainer
--- DESCRIPTION:
--- Implements the host side of common/ui/ergotype/page.js on Linux.
--- Bridge name: "ergotype_bridge". The page asks for the layout in use and for
--- the built-in corpora, which it reads through the same layout registry
--- operations as the Studio window (studio_corpus runs a corpus's
--- generated tables in the page, studio_corpus_text downloads a text once into
--- the cache folder).
---
--- FEATURES & RATIONALE:
--- 1. Page ownership: every message carries the native page epoch, and every
---    answer of a registry operation is dropped once that exact page is gone, so
---    a closed or reopened window never receives a stale corpus.
--- 2. studio_corpus and studio_corpus_text go through the shared Studio rules
---    (common/layouts/engine/manager_bridge.lua handle_studio and
---    handle_corpus_text), so both windows check the request number and answer
---    in one shape.
--- 3. Any other action is refused with a log line: the page has no other
---    capability.
--- ==============================================================================

local Json          = require("core.text.engine.json")
local Logger        = require("core.logger.engine.shim")
local ManagerBridge = require("layouts.engine.manager_bridge")

local LOG = "bridge.ergotype"

-- The page's directory under common/ui, which is its app name.
local APP_NAME = require("core.ui._generated.window_titles").APP.ERGOTYPE

local M = { bridge_name = APP_NAME .. "_bridge" }




-- ==================================
-- ==================================
-- ======= 1/ Dependencies ==========
-- ==================================
-- ==================================

--- A dependency injected by tests, or the production module.
--- @param state table
--- @param field string
--- @param module_name string
--- @return table The module.
local function dependency(state, field, module_name)
	if type(state[field]) == "table" then return state[field] end
	return require(module_name)
end

--- The shared rules' log port, on this bridge's tag.
--- @param level string A logger level.
--- @param message string
local function log(level, message, ...)
	Logger[level](LOG, message, ...)
end




-- ==================================
-- ==================================
-- ======= 2/ Page answers ==========
-- ==================================
-- ==================================

--- The ports of one exact native page: its liveness and its push.
--- @param manager table The webview manager.
--- @param epoch number The page's native epoch.
--- @return table ports { current, push, run_script }
local function page_ports(manager, epoch)
	local ports = {}
	function ports.current()
		local called, current = pcall(manager.page_current, APP_NAME, epoch)
		return called and current == true
	end
	function ports.run_script(text)
		if not ports.current() then return false end
		local ran, accepted = pcall(manager.eval_js, APP_NAME, text)
		return ran and accepted == true
	end
	function ports.push(function_name, payload)
		if not ports.current() then return false end
		local ok, encoded = pcall(Json.encode, payload)
		if not ok or type(encoded) ~= "string" then
			Logger.error(LOG, "The typing trainer %s payload could not be encoded.", function_name)
			return false
		end
		return ports.run_script("if(window." .. function_name .. ") window." .. function_name .. "(" .. encoded .. ")")
	end
	return ports
end

--- The layout the emulation uses, or "" when none is emulated.
--- @param state table
--- @return string id
local function emulated_layout(state)
	local status = dependency(state, "layout_emulation", "layouts.engine.registry.emulation").status()
	return type(status) == "table" and status.active == true and type(status.id) == "string" and status.id or ""
end

--- Answers studio_corpus through the shared Studio rule.
--- @param state table
--- @param ports table page_ports()
--- @param payload table { request, id }
--- @return boolean handled
local function handle_corpus(state, ports, payload)
	local registry = dependency(state, "layout_registry", "layouts.engine.registry.registry")
	if type(registry.studio_corpus) ~= "function" then
		error("the layout registry exposes no studio_corpus operation", 0)
	end
	return ManagerBridge.handle_studio({
		registry = {
			studio_corpus = function(corpus, done)
				return registry.studio_corpus(corpus, function(...)
					if ports.current() then return done(...) end
				end)
			end,
		},
		push = ports.push,
		run_script = ports.run_script,
		log = log,
	}, "studio_corpus", payload)
end

--- Answers studio_corpus_text through the shared rule, which pushes the
--- downloaded text base64 encoded.
--- @param state table
--- @param ports table page_ports()
--- @param payload table { request, path, sha256, bytes }
--- @return boolean handled
local function handle_corpus_text(state, ports, payload)
	local registry = dependency(state, "layout_registry", "layouts.engine.registry.registry")
	if type(registry.studio_corpus_text) ~= "function" then
		error("the layout registry exposes no studio_corpus_text operation", 0)
	end
	return ManagerBridge.handle_corpus_text({
		read_corpus_text = function(text, done)
			return registry.studio_corpus_text(text, function(...)
				if ports.current() then return done(...) end
			end)
		end,
		push = ports.push,
		log = log,
	}, payload)
end




-- ==================================
-- ==================================
-- ======= 3/ Messages ==============
-- ==================================
-- ==================================

--- Handles an incoming message of the page.
--- @param payload any 'ready', or an action table from host_bridge.js.
--- @param state table|nil Daemon state and optional test-injected authorities.
--- @param context table|nil { app_name, epoch } from the webview manager.
--- @return table|nil { handled }; page data is pushed through eval_js.
function M.on_message(payload, state, context)
	state = type(state) == "table" and state or {}
	local epoch = type(context) == "table" and context.epoch or nil
	if type(epoch) ~= "number" or context.app_name ~= APP_NAME then
		Logger.warn(LOG, "Refused a typing trainer message without its native page.")
		return nil
	end
	local manager = dependency(state, "webview_manager", "core.ui.ui.webview_manager")
	local ports = page_ports(manager, epoch)
	if not ports.current() then return nil end
	if payload == "ready" then
		return { handled = ports.push("initData", { layout = emulated_layout(state), corpus_text = true }) }
	end
	local action = type(payload) == "table" and payload.action or nil
	if action == "studio_corpus" then return { handled = handle_corpus(state, ports, payload) } end
	if action == "studio_corpus_text" then return { handled = handle_corpus_text(state, ports, payload) } end
	Logger.warn(LOG, "Refused the unknown typing trainer action %s.", tostring(action or payload))
	return { handled = false }
end

--- Opens the typing trainer window, or brings the open one to the front.
--- @param manager table The webview manager.
--- @return boolean shown
function M.open(manager)
	if type(manager) ~= "table" or type(manager.show) ~= "function" then
		Logger.error(LOG, "No webview manager — the typing trainer window cannot open.")
		return false
	end
	return manager.show(APP_NAME) ~= false
end

M.APP_NAME = APP_NAME

return M
