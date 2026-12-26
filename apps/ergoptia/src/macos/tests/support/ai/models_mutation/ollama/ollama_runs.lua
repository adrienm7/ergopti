--- tests/support/ai/models_mutation/ollama/ollama_runs.lua

--- ==============================================================================
--- MODULE: Ollama Manager Mutation Runs
--- DESCRIPTION:
--- Brings one Ollama models manager to the point a test studies: a cache read, a
--- readiness probe, a model list, a running or a failed download.
---
--- FEATURES & RATIONALE:
--- 1. Cleared record: each run hands over the world once its own steps are
---    recorded and dropped, so a test compares only what it caused.
--- ==============================================================================

local M = {}

local World = require("tests.support.ai.models_mutation.ollama.ollama_world")

local HEALTHY = '{"version":"1"}'
local LIST = "Ollama model requirement check"
local OWNER = "Ollama requirement pull"

-- The registry name of "gemma" differs from its display name.
local PRESETS = {
	{},
	{ families = {
		{},
		{ models = {
			{ name = "gemma" },
			{ name = "gemma", urls = {} },
			{ name = "gemma", urls = { ollama = "https://ollama.com/library/gemma4:e2b" } },
			{ name = "gemma", urls = { ollama = "https://ollama.com/library/other" } },
			{ name = "hosted", urls = { ollama = "http://ollama.com/user/hosted:1" } },
			{ name = "plain", urls = { ollama = "plain:2" } },
			{ name = "same", urls = { ollama = "https://ollama.com/library/same" } },
		} },
	} },
}

--- Runs one deletion up to its healthy readiness probe.
--- @param modes table|nil Boundary answers.
--- @param callback function Receives the world with the record cleared.
--- @param prepare function|nil Changes the world before the deletion.
function M.deleting(modes, callback, prepare)
	World.run({ modes = modes }, function(w)
		w.deps.update_menu = w.callback("update_menu")
		if prepare then prepare(w) end
		w.manager.delete_model("a:1", w.callback("on_done"))
		w.skip()
		w.returned(w.probe.done(0, '{"version":"1"}'))
		callback(w)
	end)
end

--- Runs a scenario whose AI is already on when the manager is created.
--- @param modes table|nil Boundary answers.
--- @param callback function Receives the world before the manager exists.
function M.ai_on(modes, callback)
	World.run({ modes = modes, deps = { state = { llm_enabled = true } }, defer = true }, callback)
end

--- Runs a scenario with a script control that owns pauses.
--- @param options table { modes, control, enabled }.
--- @param callback function
function M.controlled(options, callback)
	local control = {
		is_paused = function() return false end,
		is_pause_transition_pending = function() return false end,
	}
	World.run({
		modes = options.modes, defer = true,
		deps = { state = { llm_enabled = options.enabled ~= false }, script_control = control },
	}, function(w)
		control.register_pause_owner = function(name, owner)
			w.note("register pause owner '%s'", tostring(name))
			w.pause_owner = owner
			return true
		end
		for key, value in pairs(options.control or {}) do
			control[key] = value ~= World.ABSENT and value or nil
		end
		w.control = control
		callback(w)
	end)
end

--- Runs a scenario whose AI is switched on after construction, so the first
--- cache read starts the refresh itself.
--- @param options table|nil World options.
--- @param callback function
function M.enabled_later(options, callback)
	options = options or {}
	options.deps = { state = { llm_enabled = false } }
	World.run(options, function(w)
		w.deps.state.llm_enabled = true
		callback(w)
	end)
end

--- Starts one requirement check named after its caller.
--- @param w table World.
--- @param name string
--- @param opts table|nil Check options.
function M.check(w, name, opts)
	opts = opts or {}
	opts.requirement_owner = w.manager.create_requirement_owner(name)
	w.returned(w.manager.check_requirements("a:1", w.callback(name .. ".success"), w.callback(name .. ".cancel"), opts))
	return opts.requirement_owner
end

--- Runs a scenario up to the first probe of one check.
--- @param modes table|nil Boundary answers.
--- @param callback function
--- @param opts table|nil Check options.
function M.probed(modes, callback, opts)
	World.run({ modes = modes }, function(w)
		w.owner = M.check(w, "first", opts)
		w.skip()
		callback(w)
	end)
end

--- Runs a scenario up to a published daemon whose first retry is due.
--- @param modes table|nil Boundary answers.
--- @param callback function
--- @param opts table|nil Check options.
function M.retrying(modes, callback, opts)
	M.probed(modes, function(w)
		w.probe.done(7, "")
		w.skip()
		w.daemon_result = w.daemon.on_settled(true)
		callback(w)
	end, opts)
end

--- Runs a scenario up to the armed retry timer of one check.
--- @param modes table|nil Boundary answers.
--- @param callback function
--- @param opts table|nil Check options.
function M.timed(modes, callback, opts)
	M.probed(modes, function(w)
		w.probe.done(7, "")
		w.daemon.on_settled(true)
		callback(w)
	end, opts)
end

--- Runs one check up to its answered readiness probe.
--- @param options table { modes, model, opts, prepare }.
--- @param callback function Receives the world with the record cleared.
function M.answered(options, callback)
	World.run({ modes = options.modes, presets = PRESETS }, function(w)
		if options.prepare then options.prepare(w) end
		w.returned(w.manager.check_requirements(options.model or "gemma",
			w.callback("success", options.success), w.callback("cancel", options.cancel), options.opts))
		w.skip()
		w.returned(w.probe.done(0, HEALTHY))
		callback(w)
	end)
end

--- Runs one check up to the end of its model list.
--- @param options table As with_ready, plus `list` and `code`.
--- @param callback function Receives the world with the record cleared.
function M.listed(options, callback)
	M.answered(options, function(w)
		w.skip()
		w.returned(w.tasks[LIST].done(options.code or 0, options.list or "NAME\ngemma4:e2b x\n"))
		callback(w)
	end)
end

--- Runs a scenario over one Ollama binary.
--- @param binary table
--- @param modes table|nil Boundary answers.
--- @param callback function
function M.over_binary(binary, modes, callback)
	World.run({ binary = binary, modes = modes }, callback)
end

--- Runs a scenario over one running download of a user's own Ollama.
--- @param options table { modes, opts, prepare }.
--- @param callback function Receives the world with the record cleared.
function M.downloading(options, callback)
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" }, modes = options.modes }, function(w)
		if options.prepare then options.prepare(w) end
		w.pull(options.opts)
		w.skip()
		callback(w)
	end)
end

--- Ends one download and records its whole outcome.
--- @param options table As with_running, plus { code, stdout, stderr, before,
---   window_open }: window_open keeps the window out of the comparison, since no
---   test should require a finished download to leave its window running.
--- @param expected table Ordered lines.
function M.finished(options, expected)
	M.downloading(options, function(w)
		if options.before then
			options.before(w)
			w.skip()
		end
		w.returned(w.pull_task.done(options.code or 1, options.stdout, options.stderr))
		w.slots()
		w.idle()
		if options.window_open then
			for index = #w.log, 1, -1 do
				if w.log[index]:find("window.complete(", 1, true) == 1 then table.remove(w.log, index) end
			end
		end
		w.expect(expected)
	end)
end

--- Runs a scenario over one running download of a user's own Ollama.
--- @param modes table|nil Boundary answers.
--- @param callback function Receives the world with the record cleared.
--- @param opts table|nil Download options.
function M.showing(modes, callback, opts)
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" }, modes = modes }, function(w)
		w.deps.mark_download_aborted = function() end
		w.deps.clear_download_abort = function() end
		w.pull(opts)
		w.skip()
		callback(w)
	end)
end

--- Records the window updates of the given chunks.
--- @param chunks table Ordered { stdout, stderr } pairs.
--- @param expected table Ordered lines.
function M.shown(chunks, expected)
	M.showing(nil, function(w)
		for _, chunk in ipairs(chunks) do w.pull_task.chunk(nil, chunk[1], chunk[2]) end
		local updates = {}
		for _, line in ipairs(w.log) do
			if line:find("window.update(", 1, true) == 1 then updates[#updates + 1] = line end
		end
		w.log = updates
		w.expect(expected)
	end)
end

--- Runs a scenario over one failed download whose window still offers a retry.
--- @param options table|nil { modes, opts, adoption, keep_running }.
--- @param callback function Receives the world with the record cleared.
function M.failed(options, callback)
	options = options or {}
	World.run({ binary = { path = "/opt/ollama", source = "homebrew" }, modes = options.modes }, function(w)
		local opts = options.opts or {}
		opts._requirement_lifecycle = w.lifecycle()
		w.pull(opts)
		w.owner = w.children[OWNER]
		w.pause = w.pauses[OWNER]
		w.retry = w.window.options.on_retry
		if not options.keep_running then w.pull_task.done(1, "", "") end
		w.skip()
		callback(w)
	end)
end

--- Records the scalar state of the first download's owner.
--- @param w table World.
function M.first_state(w)
	w.children["first download"] = w.owner
	w.state("first download")
end

--- Runs a scenario over a managed download that ended while its daemon
--- operation was still pending; `world.clean` asks for its cleanup.
--- @param modes table|nil Boundary answers of the cleanup.
--- @param callback function Receives the world with the record cleared.
--- @param code number|boolean|nil Its end; the pending code when nil, false while it runs.
function M.pending(modes, callback, code)
	World.run({ modes = {} }, function(w)
		w.pull({ _requirement_lifecycle = w.lifecycle() })
		if code ~= false then
			w.modes["receipt.retire"] = false
			w.pull_task.done(code or 78, "", "")
			w.modes["receipt.retire"] = nil
		end
		for key, value in pairs(modes or {}) do w.modes[key] = value end
		function w.clean() return w.manager.cleanup_pending_pull(w.pull_task) end
		w.skip()
		callback(w)
	end)
end

--- Builds a freshness predicate that turns false after a number of answers.
--- @return table fresh `left` answers remain; nil means always current.
function M.freshness()
	local fresh = {}
	function fresh.is_current()
		if fresh.left == nil then return true end
		fresh.left = fresh.left - 1
		return fresh.left >= 0
	end
	return fresh
end

return M
