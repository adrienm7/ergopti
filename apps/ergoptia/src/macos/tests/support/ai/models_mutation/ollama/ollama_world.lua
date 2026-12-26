--- tests/support/ai/models_mutation/ollama/ollama_world.lua

--- ==============================================================================
--- MODULE: Ollama Manager Mutation World
--- DESCRIPTION:
--- Loads the real Ollama models manager over scripted boundaries and records,
--- in order, every effect it has on them.
---
--- FEATURES & RATIONALE:
--- 1. One ordered record: a test compares the exact sequence of effects, so a
---    removed call, a swapped argument or a wrong order changes the record.
--- 2. Fresh module: each scenario loads its own manager and restores what it
---    replaced, even when an assertion raises.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Record = require("tests.support.ai.models_mutation.ollama.ollama_record")
local Services = require("tests.support.ai.models_mutation.ollama.ollama_service_doubles")
local Receipts = require("tests.support.ai.models_mutation.ollama.ollama_receipt_doubles")
local Native = require("tests.support.ai.models_mutation.ollama.ollama_native_doubles")

local render, render_all, answer = Record.render, Record.render_all, Record.answer

M.RAISE, M.NIL, M.ABSENT = Record.RAISE, Record.NIL, Record.ABSENT

local MANAGER = "ai.ui.menu.models.manager_ollama"

local MODULES = {
	"core.ui.engine.notifications",
	"core.logger.engine.logger",
	"core.i18n.engine.i18n",
	"ai.engine.ollama.binary",
	"ai.engine.ollama.server_command",
	"ai.engine.api.network_env",
	"ai.adapters.managed_ollama_pull",
	"ai.engine.api.opaque_network_admission",
	"ai.engine.ollama.endpoint",
	"core.process.adapters.shell_runner",
	"core.process.adapters.task_lifecycle",
	"core.events.timer_scheduler",
	"core.network.adapters.http_client",
	"ai.ui.menu.requirement_operation_registry",
	"ai.engine.ollama.local_model_policy",
	"ai.engine.api.thinking_families",
	"ai.engine.api.proxy_relay_receipt",
	"ai.engine.api.ollama",
	"ai.engine.ollama.install_error_messages",
	"ai.engine.bootstrap.managed_native_python",
	"ai.ui.menu.runtime_install_offer",
	"ai.ui.menu.models.mlx_repair_offer",
	"core.timing.engine.timings",
	"updater.ui.download_window",
	MANAGER,
}

--- Adds the ordered record and its comparison.
--- @param w table World.
local function add_record(w)
	--- Appends one line to the ordered record.
	function w.note(format, ...)
		w.log[#w.log + 1] = select("#", ...) > 0 and string.format(format, ...) or format
	end
	--- Compares and clears the record.
	--- @param expected table Ordered lines.
	function w.expect(expected)
		local actual = w.log
		w.log = {}
		Record.compare(actual, expected)
	end
	--- Clears the record of steps another test owns.
	function w.skip() w.log = {} end
end

--- Adds the recording of answers and callbacks.
--- @param w table World.
local function add_callbacks(w)
	--- Records the values one call returned.
	function w.returned(...) w.note("=> %s", render_all(...)) end
	--- Builds a recording callback.
	--- @param name string
	--- @param result any Its answer; RAISE throws.
	function w.callback(name, result)
		return function(...)
			w.note("%s(%s)", name, render_all(...))
			return answer(result, true, ...)
		end
	end
end

--- Adds direct downloads and the lifecycle a caller hands to them.
--- @param w table World.
local function add_downloads(w)
	--- Builds the requirement lifecycle a caller hands to one download.
	--- @param mode any Adoption answer; nil adopts.
	--- @return table lifecycle
	function w.lifecycle(mode)
		return {
			adopt = function(child, pause_join, label)
				w.note("adopt '%s'", tostring(label))
				w.children[tostring(label)] = child
				w.pauses[tostring(label)] = pause_join
				return answer(mode, true, child)
			end,
			settle = function(child)
				w.note("settle pull owner: %s", render(child == w.children["Ollama requirement pull"]))
			end,
		}
	end
	--- Starts one download of the model "tag", known to the user as "Model".
	--- @param opts table|nil Download options.
	function w.pull(opts)
		local accepted = w.manager.pull_model("Model", "tag", w.callback("success"), w.callback("cancel"), opts)
		w.returned(accepted)
		w.pull_task = w.tasks["Ollama model pull"]
	end
end

--- Adds the observation of owners, slots and guarded callbacks.
--- @param w table World.
local function add_observers(w)
	--- Records whether the module still owns a native task or a requirement.
	function w.idle() w.note("idle: %s", tostring(w.module.migration_idle())) end
	--- Records the scalar state of one owner the manager handed to the registry.
	--- @param label string Its adoption label.
	function w.state(label)
		local fields = {}
		for key, value in pairs(assert(w.children[label], label)) do
			if type(value) == "boolean" or type(value) == "number" then fields[key] = value end
		end
		w.note("state of '%s': %s", label, render(fields))
	end
	--- Records which native tasks the shared slots name.
	function w.slots() w.note("slots: %s", render(w.deps.active_tasks)) end
	--- Asserts the exact set of guarded callback labels seen so far.
	--- @param expected table Sorted labels.
	function w.expect_labels(expected)
		local seen = {}
		for label in pairs(w.labels) do seen[#seen + 1] = label end
		table.sort(seen)
		w.labels = {}
		Record.compare(seen, expected)
	end
end

--- Builds the controls a test drives.
--- @param options table World options.
--- @return table w
local function build(options)
	local w = {
		modes = options.modes or {},
		binary = options.binary or { path = "/opt/ollama", source = "native_managed" },
		log = {}, labels = {}, tasks = {}, timers = {}, probes = {}, children = {}, pauses = {},
		now = options.now or 1000,
		on_begin = options.on_begin,
	}
	add_record(w)
	add_callbacks(w)
	add_downloads(w)
	add_observers(w)
	return w
end

--- Runs one scenario against a fresh manager module and one manager.
--- @param options table|nil { modes, binary, deps, presets, now, on_begin, defer }.
--- @param callback function Receives the world; `world.manager` is the instance.
function M.run(options, callback)
	options = options or {}
	local saved_hs = _G.hs
	local outcome = table.pack(pcall(helpers.with_fresh_modules, MODULES, function()
		local w = build(options)
		_G.hs = {
			timer = { secondsSinceEpoch = function() return w.now end },
			json = { encode = function(value) return answer(w.modes.json, render(value)) end },
		}
		Services.install_services(w)
		Receipts.install_receipts(w)
		Native.install_native(w)
		Receipts.install_registry(w)
		w.deps = options.deps or {}
		w.deps.active_tasks = w.deps.active_tasks or {}
		w.module = require(MANAGER)
		--- Creates the manager; a test that scripts construction calls it itself.
		function w.create()
			w.manager = w.module.new(w.deps, options.presets or {}, nil)
			return w.manager
		end
		if options.defer ~= true then w.create(); w.skip() end
		callback(w)
	end))
	_G.hs = saved_hs
	if not outcome[1] then error(outcome[2], 0) end
end

return M
