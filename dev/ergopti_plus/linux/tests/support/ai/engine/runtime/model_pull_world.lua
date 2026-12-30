--- tests/support/ai/engine/runtime/model_pull_world.lua

--- ==============================================================================
--- MODULE: Ollama Model Pull World
--- DESCRIPTION:
--- Runs the pull owner over the scripted transport and progress window, each window
--- function answering through a hook, with every log line recorded.
--- ==============================================================================

local Fixture = require("tests.support.ai.engine.model_download_fixture")
local Json = require("core.text.engine.json")
local Recording = require("tests.support.ai.engine.runtime.recording_logger")
local SUBJECT = "ai.engine.local_servers.model_download"

local M = { ORIGIN = "http://127.0.0.1:11434", MIB = 1024 * 1024 }

--- Loads the module over a window whose functions a case may hook by name.
local function load(world)
	local _
	_, world.transport, world.window, world.shown = Fixture.load()
	local bridge = package.loaded["updater.ui.download_window.bridge"]
	for _, name in ipairs({ "session_id", "complete", "retire", "show", "update" }) do
		local original = bridge[name]
		bridge[name] = function(...)
			if world[name] then return world[name](original, ...) end
			return original(...)
		end
	end
	-- The module captures three window functions as it loads: load it over the hooks.
	package.loaded[SUBJECT] = nil
	return require(SUBJECT)
end

--- Gives the world the ordinary pull and its latest transport's events.
local function equip(world, Download)
	function world.start(on_done, admission, on_retired)
		return Download.start(M.ORIGIN, "qwen:2b", "Qwen 2B", on_done, admission, on_retired)
	end
	--- Streams one frame of the latest pull.
	function world.frame(value)
		local start = world.transport.starts[#world.transport.starts]
		start.on_chunk((type(value) == "string" and value or Json.encode(value)) .. "\n")
	end
	--- Ends the latest pull.
	function world.done(result) world.transport.starts[#world.transport.starts].on_done(result) end
end

--- Runs one scenario over a fresh module.
--- @param scenario function Receives (Download, world).
function M.run(scenario)
	local world = {}
	Fixture.replace("core.logger.engine.shim", Recording.attach(world))
	local ok, err = xpcall(function()
		local Download = load(world)
		equip(world, Download)
		scenario(Download, world)
	end, debug.traceback)
	Fixture.restore()
	if not ok then error(err, 0) end
end

--- The displayed text of one locale key.
function M.text(key) return require("core.i18n.engine.i18n").get(key) end

return M
