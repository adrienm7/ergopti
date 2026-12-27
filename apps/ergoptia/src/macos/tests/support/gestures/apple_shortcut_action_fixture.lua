--- tests/support/gestures/apple_shortcut_action_fixture.lua

--- ==============================================================================
--- MODULE: Controlled World of the Shortcut Action
--- DESCRIPTION:
--- Loads gestures/engine/apple_shortcut_action.lua over an owner whose callbacks
--- the test calls itself, a file system it can refuse or interrupt, and recorders
--- of the notices, the delivered text and the log.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

M.TAG = "gestures.apple_shortcut"
M.ID = "11111111-1111-1111-1111-111111111111"
M.PARENT = "shortcut_bindings"

local OWNED = { "gestures.engine.apple_shortcut_action", "gestures.engine.actions_aux_owner",
	"gestures.engine.user_actions", "core.fs.adapters.file_system", "shortcuts.adapters.apple_shortcuts",
	"shortcuts.adapters.apple_shortcuts_cli", "shortcuts.engine.actions.text", "core.logger.engine.logger" }

--- The file system: every created file is in world.files until it is removed.
local function file_system(world)
	local count = 0
	return {
		create_secure_temp_file = function()
			if world.on_create then world.on_create() end
			if world.create_error then return nil, world.create_error end
			count = count + 1
			world.files["/tmp/" .. count] = ""
			return "/tmp/" .. count
		end,
		write = function(path, content)
			world.writes[#world.writes + 1] = content
			world.files[path] = content
			if world.on_write then world.on_write() end
			return world.write_answer
		end,
		path_status = function(path)
			world.stats = world.stats + 1
			if world.on_stat then world.on_stat() end
			if world.attributes ~= nil then return "present", world.attributes end
			return world.path_state, { size = #(world.files[path] or "") }
		end,
		read_bounded = function(path, limit)
			world.reads[#world.reads + 1] = limit
			if world.on_read then world.on_read() end
			if world.read_error then return nil, world.read_error end
			return world.files[path], "ok"
		end,
		remove_exact = function(path)
			world.removals[#world.removals + 1] = path
			if world.on_remove then world.on_remove(path) end
			if world.keep and world.keep(path) then return world.keep(path) == "raise" and error("volume gone") or false, "busy" end
			world.files[path] = nil
			return true
		end,
		classify_no_follow = function()
			world.classifications = world.classifications + 1
			if world.classify_error then error("cannot classify") end
			return nil, world.classified or "file"
		end,
	}
end

--- Runs body over one fresh module.
--- @param body function fn(world, log), world.Action is the module.
function M.with(body)
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		local world = { files = {}, writes = {}, reads = {}, removals = {}, stats = 0, classifications = 0, write_answer = true,
			path_state = "present", notices = {}, delivered = {}, discoveries = {}, invocations = {}, created = {},
			invalidations = 0, accepts_discovery = true, accepts_invocation = true, selections = {}, outcomes = {},
			rows = { { id = M.ID, name = "Resize" } }, selection_answer = true, paused = {} }
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.fs.adapters.file_system"] = file_system(world)
		package.loaded["gestures.engine.actions_aux_owner"] = {
			register_pause_listener = function(id, listener) world.listener_id, world.pause = id, listener end,
			is_paused = function(parent) return world.paused[parent] == true end,
		}
		package.loaded["gestures.engine.user_actions"] = {
			MAX_OUTPUT_BYTES = 100,
			notify = function(...) world.notices[#world.notices + 1] = { ... } end,
			deliver_output = function(...) world.delivered[#world.delivered + 1] = { ... } end,
		}
		package.loaded["shortcuts.engine.actions.text"] = { read_copied_selection = function(parent, on_text, on_empty)
			world.selections[#world.selections + 1] = { parent = parent, on_text = on_text, on_empty = on_empty }
			return world.selection_answer
		end }
		package.loaded["shortcuts.adapters.apple_shortcuts_cli"] = {
			ports = function(current_run) world.current_run = current_run; return "command line" end,
			observed_rows = function() return world.rows end,
		}
		package.loaded["shortcuts.adapters.apple_shortcuts"] = { new = function(ports)
			world.created[#world.created + 1] = ports
			if world.owner_error then return nil, world.owner_error end
			return {
				invalidate = function() world.invalidations = world.invalidations + 1 end,
				discover = function(finish)
					world.discoveries[#world.discoveries + 1] = finish
					if world.on_discover then world.on_discover(finish) end
					return world.accepts_discovery, world.refusal
				end,
				invoke = function(key, consumer, admitted, finish)
					world.invocations[#world.invocations + 1] = { key = key, consumer = consumer, admitted = admitted, finish = finish }
					if world.on_invoke then world.on_invoke(finish) end
					return world.accepts_invocation, world.refusal
				end,
			}
		end }
		world.log = log
		world.Action = require("gestures.engine.apple_shortcut_action")

		--- Starts one binding of the first shortcut; each end is kept in world.outcomes.
		function world.start(changes, parent)
			local fields = { id = M.ID, name = "Resize", input = "none", output = "none" }
			for key, value in pairs(changes or {}) do fields[key] = value end
			return world.Action.run(fields, parent or M.PARENT, 500, function(...)
				world.outcomes[#world.outcomes + 1] = { ... }
			end)
		end

		--- Answers the latest discovery with every row of the library.
		function world.list(discovery)
			local choices = {}
			for index, row in ipairs(world.rows) do choices[index] = { key = "key " .. index, label = row.name } end
			world.discoveries[discovery or #world.discoveries]({ choices = choices })
		end

		--- Ends the latest run of the tool.
		function world.finish(success, category) world.invocations[#world.invocations].finish(success, category) end
		body(world, log)
	end)
end

return M
