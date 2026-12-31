--- tests/unit/diagnostics/engine/field_run/test_field_run.lua

--- ==============================================================================
--- MODULE: Developer Field Run
--- DESCRIPTION:
--- Drives the real field run engine over in-memory files, a fake folder watcher
--- and a fake clock, against the shipped diagnostics/data/field_run.json:
--- 1. developer source mode only: without the clone root nothing starts, and
---    init.lua starts it only behind core/lifecycle/engine/dev_source.lua;
--- 2. request parsing: every step, a subset in declaration order, and the
---    refusals (unknown step, unknown key, bad deadline, oversized);
--- 3. a run writes one result per step with the declared shape, runs every
---    declared step (the maintainer's field run needs no person, the key
---    accounting included), reports a step declared for a person with its
---    reason without running it, and ends with done;
--- 4. deadlines: a step that never answers times out and its late answer is
---    dropped; past the request's deadline the remaining steps are skipped;
--- 5. the configuration guard restores and names what a step changed, and a
---    failed snapshot runs no step;
--- 6. a run cut short by a reload is closed as interrupted at the next start;
--- 7. the MLX model step puts back the active-model file its served model
---    overwrote, so config_guard has nothing to restore (field report of
---    2026-10-27 22:36, restored_MlxActiveModelPath);
--- 8. putting back config.toml under the running preferences asks for one
---    reload once the run is closed (23:55 run, restored_ConfigTomlPath).
--- ==============================================================================

-- The application folder names, from the generated app_dirs table.
local APP_FOLDER = require("core.fs._generated.app_dirs").macos.folder_name
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULES = { "core.logger.engine.logger", "diagnostics.engine.field_run.field_run", "core.lifecycle.engine.shutdown.termination_coordinator", "core.lifecycle.engine.shutdown.emergency_exit" }
local FOLDER = "/repo/build/field-run"

local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = assert(file:read("*a"))
	assert(file:close())
	return text
end

local SPEC_TEXT = read(helpers.driver_root() .. "diagnostics/data/field_run.json")

--- Loads a fresh engine with a silent logger and returns it.
local function engine()
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["diagnostics.engine.field_run.field_run"] = nil
	return require("diagnostics.engine.field_run.field_run")
end

--- A fresh validated declaration.
local function spec_of(FieldRun)
	return FieldRun.validate(Json.decode(SPEC_TEXT))
end

--- In-memory world: files, a manual clock and timers, a fake folder watcher.
--- @param runners table|nil step id → fn(step, finish, world); default: pass.
local function world(runners)
	local state = { files = {}, dirs = {}, now = 0, timers = {}, calls = {}, ring = {}, restored = nil, mark = 0,
		reloads = {} }
	state.ports = {
		read_declaration = function() return SPEC_TEXT end,
		read = function(path)
			if state.files[path] == nil then return nil, "absent" end
			return state.files[path], "ok"
		end,
		write = function(path, text) state.files[path] = text; return true end,
		remove = function(path) state.files[path] = nil; return true end,
		exists = function(path) return state.files[path] ~= nil or state.dirs[path] == true end,
		make_dir = function(path) state.dirs[path] = true; return true end,
		watch = function(path, callback)
			state.watched, state.deliver = path, callback
			local handle = {}
			function handle:start() state.watching = true; return self end
			function handle:stop() state.watching = false; return self end
			return handle
		end,
		after = function(seconds, fn)
			local handle = { at = state.now + seconds * 1000, fn = fn }
			state.timers[#state.timers + 1] = handle
			return handle, true
		end,
		cancel = function(handle) handle.cancelled = true; return true end,
		now_ms = function() return state.now end,
		progress_mark = function() return state.mark end,
		iso_now = function() return "2026-10-27T10:00:00Z" end,
		-- A copy, as the logger's snapshot is
		log_ring = function() return { table.unpack(state.ring) } end,
		config_snapshot = function()
			if state.snapshot_error then error("unreadable") end
			return { tag = "snapshot" }
		end,
		config_restore = function(snapshot)
			state.restored = snapshot
			return state.restore_outcome or { restored = {}, failed = {} }
		end,
		reload_driver = function(reason)
			state.reloads[#state.reloads + 1] = { reason = reason,
				done = state.files[FOLDER .. "/results/" .. tostring(state.request_id) .. "/done.json"] ~= nil }
			return state.reload_accepted ~= false
		end,
		run_step = function(step, finish)
			state.calls[#state.calls + 1] = step.id
			local runner = runners and runners[step.id]
			if runner then return runner(step, finish, state) end
			state.ring[#state.ring + 1] = "line of " .. step.id
			finish("pass", { "ok" }, { step = step.id })
		end,
	}
	--- Runs every due timer, advancing the clock by `ms` at most.
	function state.advance(ms)
		local limit = state.now + (ms or 0)
		while true do
			local due, index = nil, nil
			for i, handle in ipairs(state.timers) do
				if not handle.cancelled and handle.at <= limit and (due == nil or handle.at < due.at) then
					due, index = handle, i
				end
			end
			if not due then break end
			table.remove(state.timers, index)
			state.now = math.max(state.now, due.at)
			due.fn()
		end
		state.now = math.max(state.now, limit)
	end
	--- Writes a request and rings the watcher.
	function state.request(document)
		local text = type(document) == "string" and document or Json.encode(document)
		state.files[FOLDER .. "/request.json"] = text
		state.deliver({ FOLDER .. "/request.json" })
	end
	function state.json(path)
		local text = state.files[path]
		return text and Json.decode(text) or nil
	end
	return state
end

--- Starts a session over a world.
--- The shipped declaration with every step enabled, for tests of the whole run's mechanics.
local function enabled_spec_of(FieldRun)
	local declaration = Json.decode(SPEC_TEXT)
	for _, step in ipairs(declaration.steps) do step.disabled = nil end
	return FieldRun.validate(declaration)
end

local function started(FieldRun, state)
	local session = FieldRun.new({ spec = spec_of(FieldRun), folder = FOLDER, pid = 4242, ports = state.ports })
	session:start()
	return session
end

local function result_path(id, index, step)
	return string.format("%s/results/%s/%02d_%s.json", FOLDER, id, index, step)
end

--- Starts the real terminal owner and holds its native fence callback.
--- @param kind string The terminal transition that owns the pending fence.
--- @return table coordinator
--- @return function refuse_fence Settles that exact native boundary as refused.
local function pending_coordinator(kind)
	local coordinator = require("core.lifecycle.engine.shutdown.termination_coordinator")
	local fence
	local function forbidden() error("no post-fence capability may run before the held fence") end
	-- A reload must arm its deadline at acceptance; the held handle never fires
	-- here, and the pre-fence refusal must retire it.
	local deadline = { stopped = false }
	function deadline:stop() self.stopped = true; return self end
	local function schedule()
		helpers.assert_true(kind == "reload", "only a reload arms a deadline")
		return deadline
	end
	helpers.assert_true(coordinator.init({
		request_lease = function(_, callback) fence = callback; return true end,
		drain_input = forbidden,
		teardown = forbidden,
		begin_drain = forbidden,
		finalize_teardown = forbidden,
		reload = forbidden,
		exit = forbidden,
		fatal_exit = forbidden,
		mark_reload = forbidden,
		clear_reload = forbidden,
		schedule = schedule,
		fatal_exit_code = 70,
		user_exit_deadline_seconds = 12,
		reload_deadline_seconds = 12,
	}))
	local requested = kind == "reload" and coordinator.request_reload("field-admission-reload")
		or kind == "exit" and coordinator.request_exit("field-admission-exit")
	helpers.assert_true(requested == true, "the actual coordinator owns the terminal request")
	helpers.assert_true(type(fence) == "function")
	helpers.assert_true(coordinator.terminal_in_progress(), "admission runs while the real fence is pending")
	return coordinator, function()
		fence(false, "controlled pre-fence refusal")
		helpers.assert_true(deadline.stopped, "the refused reload retires its own deadline")
	end
end

helpers.describe("field run: terminal admission", function()
	for _, kind in ipairs({ "reload", "exit" }) do
		helpers.it("refuses a request while the real " .. kind .. " fence owns the runtime (field-terminal-admission)", function()
			helpers.with_stub_scope(MODULES, function()
				local FieldRun = engine()
				local state = world()
				local session = started(FieldRun, state)
				local snapshots = 0
				state.ports.config_snapshot = function() snapshots = snapshots + 1; return { tag = "snapshot" } end
				pending_coordinator(kind)
				state.request({ schema = 1, request_id = "terminal_" .. kind, steps = Json.array({ "field_lease" }) })
				state.advance(0)
				local refused = state.json(FOLDER .. "/refused.json")
				helpers.assert_not_nil(refused, "the collector receives a refusal, never an accepted doomed run")
				helpers.assert_eq(refused.request_id, "terminal_" .. kind)
				helpers.assert_eq(refused.reason, "busy")
				helpers.assert_nil(state.files[FOLDER .. "/request.json"], "the consumed request has an explicit refusal receipt")
				helpers.assert_nil(state.files[FOLDER .. "/running.json"])
				helpers.assert_nil(state.files[FOLDER .. "/results/terminal_" .. kind .. "/accepted.json"])
				helpers.assert_not_nil(state.files[FOLDER .. "/ready.json"], "a reversible fence keeps field readiness live")
				helpers.assert_eq(state.watching, true)
				helpers.assert_nil(session.run)
				helpers.assert_nil(state.dirs[FOLDER .. "/results/terminal_" .. kind], "no result directory is allocated")
				helpers.assert_eq(snapshots, 0)
				helpers.assert_eq(#state.calls, 0)
			end)
		end)
	end

	helpers.it("admits a fresh request after a real pre-fence refusal restores the runtime (field-terminal-admission)", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			started(FieldRun, state)
			local coordinator, refuse_fence = pending_coordinator("reload")
			state.request({ schema = 1, request_id = "before_rollback", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			helpers.assert_not_nil(state.json(FOLDER .. "/refused.json"))
			helpers.assert_eq(#state.calls, 0)
			refuse_fence()
			helpers.assert_eq(coordinator.terminal_in_progress(), false)
			helpers.assert_not_nil(state.files[FOLDER .. "/ready.json"], "an aborted fence must not orphan the collector")
			helpers.assert_eq(state.watching, true)
			-- The actual collector clears the prior refusal before a fresh request.
			state.ports.remove(FOLDER .. "/refused.json")
			state.request({ schema = 1, request_id = "after_rollback", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			helpers.assert_eq(#state.calls, 1)
			helpers.assert_eq(state.calls[1], "field_lease")
			helpers.assert_eq(state.json(FOLDER .. "/results/after_rollback/accepted.json").request_id, "after_rollback")
			helpers.assert_not_nil(state.json(FOLDER .. "/results/after_rollback/done.json"))
		end)
	end)
end)

helpers.describe("field run: developer source mode only", function()
	helpers.it("refuses to start without the clone root and touches nothing", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local touched = false
			local ports = setmetatable({}, { __index = function() touched = true end })
			helpers.assert_eq(FieldRun.start({ root = nil, pid = 1, ports = ports }), false)
			helpers.assert_eq(FieldRun.start({ root = "relative/clone", pid = 1, ports = ports }), false)
			helpers.assert_eq(touched, false, "a non-developer runtime must not reach a port")
		end)
	end)

	helpers.it("starts with a clone root and publishes its readiness", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			helpers.assert_eq(FieldRun.start({ root = "/repo", pid = 4242, ports = state.ports }), true)
			local ready = state.json(FOLDER .. "/ready.json")
			helpers.assert_eq(ready.pid, 4242)
			helpers.assert_eq(ready.driver, "macos")
			helpers.assert_eq(state.watched, FOLDER)
			helpers.assert_eq(FieldRun.stop(), true)
			helpers.assert_nil(state.files[FOLDER .. "/ready.json"], "stop withdraws the readiness file")
		end)
	end)

	helpers.it("is started by init.lua only for a developer clone or the collector's admitted clone", function()
		local source = assert(helpers.read_driver_unit('require("diagnostics.engine.field_run.field_run").start('))
		-- The installed signed app takes the clone only from ERGOPTI_FIELD_RUN_ROOT, which its launcher admits.
		local root = source:find('local field_run_root = require("core.lifecycle.engine.dev_source").is_active() and '
			.. 'require("core.lifecycle.engine.dev_source").root()\n\tor os.getenv(require("core.text._generated.identifiers").field_report.environment)', 1, true)
		helpers.assert_not_nil(root, "the root must come from developer source mode or the collector's variable only")
		local gate = source:find('if type(field_run_root) == "string" and field_run_root ~= "" then', 1, true)
		local start = source:find('require("diagnostics.engine.field_run.field_run").start(', 1, true)
		helpers.assert_not_nil(gate, "init.lua must gate the field run on an admitted clone")
		helpers.assert_not_nil(start, "init.lua must start the field run")
		helpers.assert_true(gate < start, "the gate must come before the start")
		local between = source:sub(gate, start)
		helpers.assert_nil(between:find("\nend", 1, true), "the start must sit inside the gate")
		helpers.assert_not_nil(source:find('package.loaded["diagnostics.engine.field_run.field_run"]', 1, true),
			"the local teardown must stop the field run")
	end)
end)

helpers.describe("field run: declaration and requests", function()
	helpers.it("declares a step for every Debug field check", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local spec = spec_of(FieldRun)
			local declared = {}
			for _, step in ipairs(spec.steps) do
				if step.kind == "field_check" then declared[step.check] = true end
			end
			local Checks = require("diagnostics.engine.field_check.checks")
			for check in pairs(Checks.checks) do
				local substitute = Checks.FIELD_RUN_SUBSTITUTES[check]
				helpers.assert_true(declared[check] or (substitute and declared[substitute]),
					"no field run step runs the check " .. check)
				if substitute then
					helpers.assert_nil(declared[check], check .. " waits for a person; the field run runs " .. substitute)
				end
			end
		end)
	end)

	helpers.it("admits every step, or a subset in declaration order", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local spec = spec_of(FieldRun)
			local all = FieldRun.parse_request(spec, '{"schema":1,"request_id":"r1","steps":["all"]}')
			helpers.assert_eq(#all.steps, #spec.steps)
			helpers.assert_eq(all.deadline_seconds, spec.deadline_seconds.default)
			local some = FieldRun.parse_request(spec,
				'{"schema":1,"request_id":"r2","steps":["mlx_model","field_lease"],"deadline_seconds":120}')
			helpers.assert_eq(#some.steps, 2)
			helpers.assert_eq(some.steps[1].id, "field_lease")
			helpers.assert_eq(some.steps[2].id, "mlx_model")
			helpers.assert_eq(some.deadline_seconds, 120)
		end)
	end)

	helpers.it("refuses an unknown step, key, schema or deadline", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local spec = spec_of(FieldRun)
			local function refusal(text)
				local request, reason, echoed = FieldRun.parse_request(spec, text)
				helpers.assert_nil(request)
				return reason, echoed
			end
			local reason, echoed = refusal('{"schema":1,"request_id":"r3","steps":["field_lease","format_disk"]}')
			helpers.assert_eq(reason, "unknown_step")
			helpers.assert_eq(echoed, "r3")
			helpers.assert_eq(refusal('{"schema":1,"request_id":"r4","steps":["all"],"run":"x"}'), "malformed")
			helpers.assert_eq(refusal('{"schema":2,"request_id":"r5","steps":["all"]}'), "malformed")
			helpers.assert_eq(refusal('{"schema":1,"request_id":"bad id","steps":["all"]}'), "malformed")
			helpers.assert_eq(refusal('{"schema":1,"request_id":"r6","steps":[]}'), "malformed")
			helpers.assert_eq(refusal('{"schema":1,"request_id":"r7","steps":["field_lease","field_lease"]}'),
				"malformed")
			helpers.assert_eq(refusal('{"schema":1,"request_id":"r8","steps":["all"],"deadline_seconds":5}'),
				"bad_deadline")
			helpers.assert_eq(refusal('{"schema":1,"request_id":"r9","steps":["all"],"deadline_seconds":99999}'),
				"bad_deadline")
			helpers.assert_eq(refusal("not json"), "malformed")
			helpers.assert_eq(refusal(string.rep(" ", spec.max_request_bytes + 1)), "malformed")
		end)
	end)

	helpers.it("bounds the request id by the length the declaration names", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local function request(id) return '{"schema":1,"request_id":"' .. id .. '","steps":["all"]}' end
			local spec = spec_of(FieldRun)
			helpers.assert_true(FieldRun.parse_request(spec, request(string.rep("a", 64))) ~= nil)
			helpers.assert_eq(select(2, FieldRun.parse_request(spec, request(string.rep("a", 65)))), "malformed")
			local narrow = Json.decode(SPEC_TEXT)
			narrow.request_id_pattern = "^[A-Za-z0-9_-]{1,8}$"
			narrow = FieldRun.validate(narrow)
			helpers.assert_true(FieldRun.parse_request(narrow, request("abcdefgh")) ~= nil)
			helpers.assert_eq(select(2, FieldRun.parse_request(narrow, request("abcdefghi"))), "malformed")
			local other = Json.decode(SPEC_TEXT)
			other.request_id_pattern = "^[a-z]{1,64}$"
			helpers.assert_true(not pcall(FieldRun.validate, other))
		end)
	end)

	-- The collector leaves these steps out on the ad hoc developer app, where
	-- the owned runtime refuses to install; only true marks them.
	helpers.it("admits a signed_app mark only as true", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local spec = spec_of(FieldRun)
			helpers.assert_eq(spec.step_by_id.field_owned_install.signed_app, true)
			helpers.assert_nil(spec.step_by_id.field_lease.signed_app)
			local marked = Json.decode(SPEC_TEXT)
			marked.steps[1].signed_app = "yes"
			helpers.assert_true(not pcall(FieldRun.validate, marked))
		end)
	end)

	helpers.it("writes the refusal of an unknown step and runs nothing", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r10", steps = Json.array({ "rm_rf" }) })
			state.advance(0)
			local refused = state.json(FOLDER .. "/refused.json")
			helpers.assert_eq(refused.reason, "unknown_step")
			helpers.assert_eq(refused.request_id, "r10")
			helpers.assert_eq(#state.calls, 0)
			helpers.assert_nil(state.files[FOLDER .. "/request.json"], "a request is consumed")
		end)
	end)
end)

helpers.describe("field run: a disabled step", function()
	-- The reload that lost the app (2026-10-30 21:06, both 2026-10-31 runs) was
	-- the owned Ollama daemon refusing the teardown; the shipped step runs again.
	helpers.it("ships driver_reload enabled (reload-teardown-failed)", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local spec = FieldRun.validate(Json.decode(SPEC_TEXT))
			helpers.assert_true(spec.step_by_id.driver_reload ~= nil)
			helpers.assert_nil(spec.step_by_id.driver_reload.disabled)
		end)
	end)

	-- Field report 2026-11-05: the lease check ran before the owned runtime
	-- was installed and reloaded, and judged a runtime nobody had admitted yet.
	helpers.it("ships the lease check after the owned install's reload (field-lease-after-install)", function()
		helpers.with_stub_scope(MODULES, function()
			local spec = Json.decode(SPEC_TEXT)
			local index = {}
			for position, step in ipairs(spec.steps) do index[step.id] = position end
			helpers.assert_true(index.field_lease ~= nil and index.owned_install_reload ~= nil)
			helpers.assert_true(index.field_lease > index.owned_install_reload,
				"the lease must judge the runtime the reload admitted")
		end)
	end)

	helpers.it("skips a disabled step by name and never asks for a reload", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			local declaration = Json.decode(SPEC_TEXT)
			for _, step in ipairs(declaration.steps) do
				if step.id == "driver_reload" then step.disabled = "reload_lost_the_app" end
			end
			local spec = FieldRun.validate(declaration)
			helpers.assert_eq(spec.step_by_id.driver_reload.disabled, "reload_lost_the_app")
			local session = FieldRun.new({ spec = spec, folder = FOLDER, pid = 4242, ports = state.ports })
			session:start()
			state.request({ schema = 1, request_id = "r39", steps = Json.array({ "driver_reload" }) })
			state.advance(0)
			local result = state.json(result_path("r39", 1, "driver_reload"))
			helpers.assert_eq(result.verdict, "skip")
			helpers.assert_eq(result.codes[1], "reload_lost_the_app")
			helpers.assert_nil(state.files[FOLDER .. "/resume.json"], "no reload was prepared")
		end)
	end)
end)

helpers.describe("field run: the timed reload", function()
	--- Declares a two-step run: one check, then the reload, then a check.
	local function reload_spec(FieldRun)
		local declaration = Json.decode(SPEC_TEXT)
		local check, reload, last
		for _, step in ipairs(declaration.steps) do
			if step.kind == "reload" then reload = step end
			if step.id == "field_lease" then check = step end
			if step.id == "field_network" then last = step end
		end
		-- The mechanism stays proven while the shipped step is disabled.
		reload.disabled = nil
		declaration.steps = { check, reload, last }
		declaration.deadline_seconds.default = 600
		return FieldRun.validate(declaration), reload
	end

	helpers.it("resumes at the next step with the reload's duration and a fresh snapshot", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			local spec, reload = reload_spec(FieldRun)
			local first = FieldRun.new({ spec = spec, folder = FOLDER, pid = 4242, ports = state.ports })
			first:start()
			state.request({ schema = 1, request_id = "r40", steps = Json.array({ "all" }) })
			state.advance(0)
			helpers.assert_eq(table.concat(state.calls, ","), "field_lease", "nothing runs past the reload")
			helpers.assert_eq(state.restored.tag, "snapshot", "the configuration is put back before the reload")
			local resume = state.json(FOLDER .. "/resume.json")
			helpers.assert_eq(resume.request_id, "r40")
			helpers.assert_eq(resume.index, 2)
			first:stop({ kind = "reload", reason = FieldRun.TIMED_RELOAD_REASON })
			helpers.assert_nil(state.files[FOLDER .. "/results/r40/done.json"])
			state.now = state.now + 3500
			state.restored = nil
			FieldRun.new({ spec = spec, folder = FOLDER, pid = 4343, ports = state.ports }):start()
			helpers.assert_nil(state.files[FOLDER .. "/resume.json"], "the resume file is consumed once")
			state.advance(0)
			local result = state.json(result_path("r40", 2, reload.id))
			helpers.assert_eq(result.verdict, "pass")
			helpers.assert_eq(result.elapsed_ms, 3500)
			helpers.assert_eq(result.report.reload_ms, 3500)
			helpers.assert_eq(table.concat(state.calls, ","), "field_lease,field_network")
			local done = state.json(FOLDER .. "/results/r40/done.json")
			helpers.assert_eq(done.interrupted, false)
			helpers.assert_eq(table.concat(done.order, ","), "field_lease," .. reload.id .. ",field_network,config_guard")
			helpers.assert_eq(state.restored.tag, "snapshot", "the guard compares against the fresh snapshot")
		end)
	end)

	helpers.it("fails a refused reload and one that never tears the state down, and runs on", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			local spec, reload = reload_spec(FieldRun)
			state.reload_accepted = false
			FieldRun.new({ spec = spec, folder = FOLDER, pid = 4242, ports = state.ports }):start()
			state.request({ schema = 1, request_id = "r41", steps = Json.array({ "all" }) })
			state.advance(0)
			helpers.assert_eq(state.json(result_path("r41", 2, reload.id)).codes[1], "reload_refused")
			helpers.assert_nil(state.files[FOLDER .. "/resume.json"])
			helpers.assert_not_nil(state.json(FOLDER .. "/results/r41/done.json"))
			state.reload_accepted = true
			state.request({ schema = 1, request_id = "r42", steps = Json.array({ "all" }) })
			state.advance(reload.deadline_seconds * 1000)
			local result = state.json(result_path("r42", 2, reload.id))
			helpers.assert_eq(result.verdict, "timeout")
			helpers.assert_eq(result.codes[1], "reload_not_started")
			helpers.assert_nil(state.files[FOLDER .. "/resume.json"])
			helpers.assert_not_nil(state.json(FOLDER .. "/results/r42/done.json"))
		end)
	end)

	helpers.it("closes the run as interrupted when the resume file is unusable", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			local spec = reload_spec(FieldRun)
			state.files[FOLDER .. "/running.json"] = Json.encode({ schema = 1, request_id = "r43" })
			state.files[FOLDER .. "/resume.json"] = Json.encode({ schema = 1, request_id = "other", index = 2,
				steps = Json.array({}) })
			FieldRun.new({ spec = spec, folder = FOLDER, pid = 4242, ports = state.ports }):start()
			state.advance(0)
			helpers.assert_eq(state.json(FOLDER .. "/results/r43/done.json").interrupted, true)
			helpers.assert_nil(state.files[FOLDER .. "/resume.json"])
			helpers.assert_eq(#state.calls, 0)
		end)
	end)
end)

helpers.describe("field run: a run", function()
	helpers.it("reports a step declared for a person with its reason and does not run it", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			local declaration = Json.decode(SPEC_TEXT)
			declaration.steps[1].person = "needs_typing"
			declaration.steps[1].reason = "synthetic_input_unsafe"
			local spec = FieldRun.validate(declaration)
			FieldRun.new({ spec = spec, folder = FOLDER, pid = 4242, ports = state.ports }):start()
			state.request({ schema = 1, request_id = "r10", steps = Json.array({ spec.steps[1].id }) })
			state.advance(0)
			local result = state.json(result_path("r10", 1, spec.steps[1].id))
			helpers.assert_eq(result.verdict, "needs_typing")
			helpers.assert_eq(result.codes[1], "synthetic_input_unsafe")
			helpers.assert_eq(#state.calls, 0, "a step that needs a person must not run")
		end)
	end)

	helpers.it("writes one result per step, the guard and done", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			-- A disabled shipped step is a skip, proven apart; the whole run keeps the reload
			local spec = enabled_spec_of(FieldRun)
			local session = FieldRun.new({ spec = spec, folder = FOLDER, pid = 4242, ports = state.ports })
			session:start()
			state.request({ schema = 1, request_id = "r11", steps = Json.array({ "all" }) })
			-- The guided steps wait for a gesture no one makes here: the clock runs past each bound
			local settle_ms = 0
			for _, step in ipairs(spec.steps) do
				if step.kind == "guided" then settle_ms = settle_ms + step.deadline_seconds * 1000 end
			end
			-- Second by second, so the clock stops at the reload a step asks for
			local function advance_to_reload(count)
				local limit = state.now + settle_ms
				repeat state.advance(1000) until #state.reloads >= count or state.now >= limit
			end
			advance_to_reload(1)
			-- Each timed reload: this state is torn down, the reloaded one carries on
			local reload_steps = 0
			for _, step in ipairs(spec.steps) do if step.kind == "reload" then reload_steps = reload_steps + 1 end end
			helpers.assert_true(reload_steps >= 1, "the shipped run keeps its reloads")
			for reload = 1, reload_steps do
				helpers.assert_eq(#state.reloads, reload, "each reload step asks for one reload")
				helpers.assert_eq(state.reloads[reload].reason, FieldRun.TIMED_RELOAD_REASON)
				helpers.assert_nil(state.files[FOLDER .. "/results/r11/done.json"], "a suspended run writes no done")
				session:stop({ kind = "reload", reason = FieldRun.TIMED_RELOAD_REASON })
				helpers.assert_not_nil(state.files[FOLDER .. "/running.json"], "the running marker survives the reload")
				state.now = state.now + 4200
				session = FieldRun.new({ spec = enabled_spec_of(FieldRun), folder = FOLDER, pid = 4343 + reload,
					ports = state.ports })
				session:start()
				advance_to_reload(reload + 1)
			end
			for index, step in ipairs(spec.steps) do
				local result = state.json(result_path("r11", index, step.id))
				helpers.assert_not_nil(result, "no result for " .. step.id)
				helpers.assert_eq(result.schema, 1)
				helpers.assert_eq(result.request_id, "r11")
				helpers.assert_eq(result.step, step.id)
				helpers.assert_eq(result.index, index)
				helpers.assert_type(result.codes, "table")
				helpers.assert_type(result.elapsed_ms, "number")
				helpers.assert_type(result.started_at, "string")
				helpers.assert_type(result.log_window.lines, "table")
				helpers.assert_true(spec.verdict_set[result.verdict], "undeclared verdict " .. tostring(result.verdict))
			end
			-- Found by its id: the field run's own probes are declared before it
			local typing_index
			for index, step in ipairs(spec.steps) do
				if step.id == "key_accounting" then typing_index = index end
			end
			local typing = state.json(result_path("r11", typing_index, "key_accounting"))
			helpers.assert_eq(typing.verdict, "pass", "the key accounting runs without a person")
			local ran = {}
			for _, id in ipairs(state.calls) do ran[id] = true end
			for _, step in ipairs(spec.steps) do
				helpers.assert_nil(step.person, step.id .. " waits for a person: the field run must be automatic")
				if step.kind == "guided" then
					-- No gesture and no answer here: recorded as waiting for the person, never a pass
					local index
					for position, item in ipairs(spec.steps) do if item == step then index = position end end
					local guided = state.json(result_path("r11", index, step.id))
					helpers.assert_eq(guided.verdict, "needs_person", step.id)
					local bound_code = "^[a-z_]+_" .. step.gesture_seconds .. "s$"
					helpers.assert_true(tostring(guided.codes[1]):match(bound_code) ~= nil, step.id)
					-- An observed step reads its check for the baseline; an attested one only on an answer
					if step.mode == "observe" then
						helpers.assert_true(ran[step.id], step.id .. " never read its check")
					end
				elseif step.kind ~= "reload" then
					helpers.assert_true(ran[step.id], step.id .. " did not run")
				end
			end
			local lease_index
			for index, step in ipairs(spec.steps) do
				if step.id == "field_lease" then lease_index = index end
			end
			local lease = state.json(result_path("r11", lease_index, "field_lease"))
			helpers.assert_eq(lease.verdict, "pass")
			helpers.assert_eq(lease.log_window.lines[1], "line of field_lease")
			helpers.assert_eq(lease.report.step, "field_lease")
			local guard = state.json(result_path("r11", #spec.steps + 1, "config_guard"))
			helpers.assert_eq(guard.verdict, "pass")
			helpers.assert_eq(state.restored.tag, "snapshot", "the guard compares against the run's snapshot")
			local done = state.json(FOLDER .. "/results/r11/done.json")
			helpers.assert_eq(done.interrupted, false)
			helpers.assert_eq(done.verdicts.key_accounting, "pass")
			helpers.assert_eq(#done.order, #spec.steps + 1)
			helpers.assert_nil(state.files[FOLDER .. "/running.json"], "done clears the running marker")
			helpers.assert_not_nil(state.json(FOLDER .. "/results/r11/accepted.json"))
		end)
	end)

	helpers.it("runs work a step queued for after the run only once done is written", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local session
			local seen = {}
			local state = world({
				field_owned_pause = function(_, finish, current)
					helpers.assert_true(session:after_run(function()
						seen[#seen + 1] = current.files[FOLDER .. "/results/r21/done.json"] ~= nil
					end))
					finish("pass", { "ok" }, {})
				end,
			})
			session = started(FieldRun, state)
			helpers.assert_eq(session:after_run(function() end), false, "no run, nothing to queue")
			state.request({ schema = 1, request_id = "r21", steps = Json.array({ "field_owned_pause" }) })
			state.advance(0)
			helpers.assert_eq(seen, { true }, "the queued work runs once, after the done marker")
		end)
	end)

	helpers.it("refuses a second request while a run is pending, and a repeated id", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local hold
			local state = world({ field_lease = function(_, finish) hold = finish end })
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r12", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			state.request({ schema = 1, request_id = "r13", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			helpers.assert_eq(state.json(FOLDER .. "/refused.json").reason, "busy")
			hold("pass", {})
			state.advance(0)
			state.request({ schema = 1, request_id = "r12", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			helpers.assert_eq(state.json(FOLDER .. "/refused.json").reason, "duplicate_request")
		end)
	end)

	helpers.it("times a silent step out at its deadline and drops its late answer", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local late
			local state = world({ field_network = function(_, finish) late = finish end })
			local spec = spec_of(FieldRun)
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r14", steps = Json.array({ "field_network", "diagnostics" }) })
			state.advance(0)
			helpers.assert_nil(state.files[FOLDER .. "/results/r14/done.json"], "the step is still pending")
			state.advance(spec.step_by_id.field_network.deadline_seconds * 1000)
			local timed = state.json(result_path("r14", 1, "field_network"))
			helpers.assert_eq(timed.verdict, "timeout")
			helpers.assert_eq(timed.codes[1], "deadline_" .. spec.step_by_id.field_network.deadline_seconds .. "s")
			-- The timeout does not stop the runner, so its own answer arrives later
			-- (field run 2026-10-27 16:53:45: the Ollama pull failed on a digest
			-- mismatch a minute after the timeout). That answer is expected and is
			-- the only record of what happened: INFO with its verdict, not a warning.
			local logger = package.loaded["core.logger.engine.logger"]
			local warnings, infos = {}, {}
			logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
			logger.info = function(_, fmt, ...) infos[#infos + 1] = string.format(fmt, ...) end
			late("fail", { "digest_mismatch" })
			state.advance(0)
			helpers.assert_eq(state.json(result_path("r14", 1, "field_network")).verdict, "timeout",
				"a late answer must not overwrite the timeout")
			helpers.assert_eq(state.json(FOLDER .. "/results/r14/done.json").verdicts.diagnostics, "pass")
			helpers.assert_eq(#warnings, 0, "an answer after a timeout is expected (field-run-late-answer)")
			local logged = false
			for _, line in ipairs(infos) do
				if line:find("'field_network' answered fail (digest_mismatch) after its timeout", 1, true) then
					logged = true
				end
			end
			helpers.assert_true(logged, "the late verdict and codes must reach the log")
		end)
	end)

	helpers.it("warns when a runner answers a step it already settled (field-run-double-answer)", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local warnings = {}
			package.loaded["core.logger.engine.logger"].warn = function(_, fmt, ...)
				warnings[#warnings + 1] = string.format(fmt, ...)
			end
			local state = world({ field_network = function(_, finish)
				finish("pass", {})
				finish("fail", { "second" })
			end })
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r14b", steps = Json.array({ "field_network" }) })
			state.advance(0)
			helpers.assert_eq(state.json(result_path("r14b", 1, "field_network")).verdict, "pass")
			helpers.assert_eq(#warnings, 1, "a runner that answers twice is a defect")
			helpers.assert_true(warnings[1]:find("answered twice; second answer fail (second)", 1, true) ~= nil,
				"the warning must carry the dropped answer: " .. tostring(warnings[1]))
		end)
	end)

	helpers.it("keeps a progressing download alive past its deadline", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local finish_pull
			local state = world({ ollama_model = function(_, finish) finish_pull = finish end })
			local spec = spec_of(FieldRun)
			local step = spec.step_by_id.ollama_model
			helpers.assert_true(step.progress_max_seconds > step.deadline_seconds,
				"the model download must be progress-aware")
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r30", steps = Json.array({ "ollama_model" }) })
			state.advance(0)
			-- The 16:47 field run: granite4:350m-h finished after 240 s of steady bytes
			for _ = 1, 3 do
				state.advance(step.deadline_seconds * 500)
				state.mark = state.mark + 1
				state.advance(step.deadline_seconds * 500)
			end
			helpers.assert_nil(state.files[result_path("r30", 1, "ollama_model")],
				"a download that keeps moving must not time out")
			finish_pull("pass", { "pulled" })
			state.advance(0)
			helpers.assert_eq(state.json(result_path("r30", 1, "ollama_model")).verdict, "pass")
		end)
	end)

	helpers.it("times a stalled download out after one silent window, and a moving one only at the request's spare time", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world({ ollama_model = function() end, mlx_model = function() end })
			local spec = spec_of(FieldRun)
			local step = spec.step_by_id.ollama_model
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r31", steps = Json.array({ "ollama_model" }) })
			state.advance(0)
			state.mark = state.mark + 1
			state.advance(step.deadline_seconds * 1000)
			helpers.assert_nil(state.files[result_path("r31", 1, "ollama_model")], "progress grants a window")
			state.advance(step.deadline_seconds * 1000)
			local stalled = state.json(result_path("r31", 1, "ollama_model"))
			helpers.assert_eq(stalled.verdict, "timeout")
			helpers.assert_eq(stalled.codes[1], "stalled_" .. step.deadline_seconds .. "s")

			-- Still moving at its bound, a download goes on into the request time no
			-- later step needs (the 19:17 Mac run cut the MLX model at 90 %).
			local bound = spec.step_by_id.mlx_model
			local request_seconds = bound.progress_max_seconds + 600
			local function moving_until_settled(id, steps)
				state.request({ schema = 1, request_id = id, steps = Json.array(steps),
					deadline_seconds = request_seconds })
				state.advance(0)
				local waited = 0
				while state.files[result_path(id, 1, "mlx_model")] == nil and waited <= request_seconds do
					state.mark = state.mark + 1
					state.advance(10000)
					waited = waited + 10
				end
				return state.json(result_path(id, 1, "mlx_model")), waited
			end
			local alone, waited_alone = moving_until_settled("r32", { "mlx_model" })
			helpers.assert_eq(alone.codes[1], "bound_" .. request_seconds .. "s")
			helpers.assert_eq(waited_alone, request_seconds, "a moving download may use the whole request")
		end)
	end)

	helpers.it("keeps the later steps' budget when a moving download runs past its bound", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world({ ollama_model = function() end, mlx_model = function() end })
			local spec = spec_of(FieldRun)
			local bound = spec.step_by_id.ollama_model
			local reserve = spec.step_by_id.mlx_model.progress_max_seconds
			local request_seconds = bound.progress_max_seconds + reserve + 600
			started(FieldRun, state)
			-- Steps run in declaration order: the Ollama download comes before the MLX one.
			state.request({ schema = 1, request_id = "r33", steps = Json.array({ "ollama_model", "mlx_model" }),
				deadline_seconds = request_seconds })
			state.advance(0)
			local waited = 0
			while state.files[result_path("r33", 1, "ollama_model")] == nil and waited <= request_seconds do
				state.mark = state.mark + 1
				state.advance(10000)
				waited = waited + 10
			end
			local expected = request_seconds - reserve
			helpers.assert_eq(state.json(result_path("r33", 1, "ollama_model")).codes[1], "bound_" .. expected .. "s")
			helpers.assert_eq(waited, expected, "the later steps keep their own budget")
		end)
	end)

	helpers.it("declares a default request deadline that covers every step at its bound", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local spec = spec_of(FieldRun)
			local total = 0
			for _, step in ipairs(spec.steps) do total = total + FieldRun.step_bound_seconds(step) end
			helpers.assert_true(spec.deadline_seconds.default >= total)
			local short = Json.decode(SPEC_TEXT)
			short.deadline_seconds.default = total - 1
			local ok, err = pcall(FieldRun.validate, short)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("sum of the step bounds", 1, true) ~= nil, tostring(err))
		end)
	end)

	helpers.it("skips the steps left past the request's own deadline", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world({ field_lease = function(_, finish, world_state)
				world_state.now = world_state.now + 61000
				finish("pass", {})
			end })
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r15", steps = Json.array({ "field_lease", "field_network" }),
				deadline_seconds = 60 })
			state.advance(0)
			-- The runner moved the clock: the next step's turn is due only now
			state.advance(0)
			local skipped = state.json(result_path("r15", 2, "field_network"))
			helpers.assert_eq(skipped.verdict, "skip")
			helpers.assert_eq(skipped.codes[1], "global_deadline")
			helpers.assert_eq(#state.calls, 1, "a step past the deadline must not run")
		end)
	end)

	helpers.it("records a raising runner as failed and keeps going", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world({ field_lease = function() error("boom") end })
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r16", steps = Json.array({ "field_lease", "field_network" }) })
			state.advance(0)
			local failed = state.json(result_path("r16", 1, "field_lease"))
			helpers.assert_eq(failed.verdict, "fail")
			helpers.assert_eq(failed.codes[1], "raised")
			helpers.assert_eq(state.json(result_path("r16", 2, "field_network")).verdict, "pass")
		end)
	end)

	helpers.it("keeps a code inside the evidence grammar", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world({ field_lease = function(_, finish) finish("fail", { "/Users/jane/secret" }) end })
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r17", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			helpers.assert_eq(state.json(result_path("r17", 1, "field_lease")).codes[1], "redacted")
		end)
	end)
end)

helpers.describe("field run: configuration guard", function()
	helpers.it("fails the guard and names what it restored", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			state.restore_outcome = { restored = { "ConfigTomlPath" }, failed = { "setting_llm_backend" } }
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r18", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			local guard = state.json(result_path("r18", 2, "config_guard"))
			helpers.assert_eq(guard.verdict, "fail")
			helpers.assert_eq(guard.codes[1], "restored_ConfigTomlPath")
			helpers.assert_eq(guard.codes[2], "restore_failed_setting_llm_backend")
		end)
	end)

	helpers.it("reloads once the run is closed when it put back a file the live preferences read", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			-- A preferences save during the 23:55 run rewrote config.toml; putting the
			-- bytes back left the running state on the changed values.
			state.restore_outcome = { restored = { "ConfigTomlPath" }, failed = {}, reload = true }
			state.request_id = "r40"
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r40", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			local guard = state.json(result_path("r40", 2, "config_guard"))
			helpers.assert_eq(guard.verdict, "fail")
			helpers.assert_eq(table.concat(guard.codes, ","), "restored_ConfigTomlPath,reload_requested")
			helpers.assert_eq(#state.reloads, 1, "one reload")
			helpers.assert_eq(state.reloads[1].reason, FieldRun.RESTORE_RELOAD_REASON)
			helpers.assert_true(state.reloads[1].done, "the done marker is written before the reload")
		end)
	end)

	helpers.it("does not reload when nothing the live preferences read was put back", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			state.restore_outcome = { restored = { "TapHoldConfigPath" }, failed = {}, reload = false }
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r41", steps = Json.array({ "field_lease" }) })
			state.advance(0)
			helpers.assert_eq(#state.reloads, 0)
			helpers.assert_eq(table.concat(state.json(result_path("r41", 2, "config_guard")).codes, ","),
				"restored_TapHoldConfigPath")
		end)
	end)

	helpers.it("runs no step when the configuration cannot be snapshot", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			state.snapshot_error = true
			started(FieldRun, state)
			state.request({ schema = 1, request_id = "r19", steps = Json.array({ "field_lease", "mlx_model" }) })
			state.advance(0)
			helpers.assert_eq(#state.calls, 0)
			helpers.assert_eq(state.json(result_path("r19", 1, "field_lease")).codes[1], "config_unprotected")
			helpers.assert_eq(state.json(result_path("r19", 3, "config_guard")).codes[1], "snapshot_failed")
			helpers.assert_not_nil(state.json(FOLDER .. "/results/r19/done.json"))
		end)
	end)
end)

helpers.describe("field run: interrupted run and stale request", function()
	helpers.it("closes a run a reload cut short and drops a stale request", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			state.files[FOLDER .. "/running.json"] = '{"schema":1,"request_id":"r20"}'
			state.files[FOLDER .. "/request.json"] = '{"schema":1,"request_id":"r21","steps":["all"]}'
			started(FieldRun, state)
			local done = state.json(FOLDER .. "/results/r20/done.json")
			helpers.assert_eq(done.interrupted, true)
			helpers.assert_nil(state.files[FOLDER .. "/running.json"])
			helpers.assert_nil(state.files[FOLDER .. "/request.json"])
			state.advance(0)
			helpers.assert_eq(#state.calls, 0, "a stale request must not run")
		end)
	end)
end)

helpers.describe("field run: a reload during a run", function()
	helpers.it("holds reloads while it runs and closes a run teardown cuts short with its cause", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world({ ollama_model = function() end })
			local ports = state.ports
			local ok = FieldRun.start({ root = "/repo", pid = 4242, ports = ports })
			helpers.assert_eq(ok, true)
			helpers.assert_eq(FieldRun.holds_reload(), false, "no run, no hold")
			state.request({ schema = 1, request_id = "r40", steps = Json.array({ "field_lease", "ollama_model" }) })
			state.advance(0)
			helpers.assert_eq(FieldRun.holds_reload(), true, "a running field run holds the auto reloads")
			helpers.assert_eq(FieldRun.stop({ kind = "reload", reason = "watcher" }), true)
			local done = state.json(FOLDER .. "/results/r40/done.json")
			helpers.assert_eq(done.interrupted, true)
			helpers.assert_eq(done.cause.kind, "reload")
			helpers.assert_eq(done.cause.reason, "watcher")
			helpers.assert_eq(done.cause.step, "ollama_model")
			helpers.assert_eq(done.verdicts.field_lease, "pass", "the steps already run are kept")
			helpers.assert_nil(state.files[FOLDER .. "/running.json"])
			helpers.assert_eq(FieldRun.holds_reload(), false)
			FieldRun._reset()
		end)
	end)
end)

helpers.describe("field run: pure helpers", function()
	helpers.it("finds the log lines written between two ring snapshots", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local lines, truncated = FieldRun.log_window({ "a", "b", "c" }, { "a", "b", "c", "d", "e" }, 10)
			helpers.assert_eq(table.concat(lines, ","), "d,e")
			helpers.assert_eq(truncated, false)
			-- The ring wrapped: the oldest lines fell out
			lines, truncated = FieldRun.log_window({ "a", "b", "c" }, { "c", "d" }, 10)
			helpers.assert_eq(table.concat(lines, ","), "d")
			helpers.assert_eq(truncated, false)
			lines, truncated = FieldRun.log_window({ "a" }, { "x", "y", "z" }, 2)
			helpers.assert_eq(table.concat(lines, ","), "y,z")
			helpers.assert_eq(truncated, true)
			lines = FieldRun.log_window({}, { "x" }, 5)
			helpers.assert_eq(table.concat(lines, ","), "x")
		end)
	end)

	helpers.it("picks the smallest pullable catalogue model per backend", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local catalogue = Json.decode(read(helpers.shared("ai/data/models.json")))
			for _, backend in ipairs({ "ollama", "mlx" }) do
				local chosen = FieldRun.smallest_model(catalogue, backend)
				helpers.assert_not_nil(chosen, "no " .. backend .. " model")
				for _, provider in ipairs(catalogue) do
					for _, family in ipairs(provider.families) do
						for _, model in ipairs(family.models) do
							local url = model.urls and model.urls[backend] or ""
							local size = model.hardware_requirements and model.hardware_requirements[backend]
								and model.hardware_requirements[backend].download_gb
							local pullable = url ~= "" and (backend ~= "ollama" or url:find("ollama.com/library/", 1, true))
							if pullable and size then
								helpers.assert_true(size >= chosen.download_gb,
									model.name .. " is smaller than the chosen " .. chosen.name)
							end
						end
					end
				end
			end
			local ollama = FieldRun.smallest_model(catalogue, "ollama")
			helpers.assert_true(ollama.runtime_name ~= ollama.name, "an Ollama pull takes the library tag")
		end)
	end)

	helpers.it("prefers an installed model over a smaller one it would have to download", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local catalogue = Json.decode(read(helpers.shared("ai/data/models.json")))
			local smallest = FieldRun.smallest_model(catalogue, "mlx")
			local installed_name = nil
			local largest = 0
			for _, provider in ipairs(catalogue) do
				for _, family in ipairs(provider.families) do
					for _, model in ipairs(family.models) do
						local size = model.hardware_requirements and model.hardware_requirements.mlx
							and model.hardware_requirements.mlx.download_gb
						if size and size > largest and model.urls and model.urls.mlx then
							largest, installed_name = size, model.name
						end
					end
				end
			end
			helpers.assert_true(installed_name ~= smallest.name, "the fixture needs a model larger than the smallest")
			local chosen = FieldRun.smallest_model(catalogue, "mlx", function(model)
				return model.name == installed_name
			end)
			helpers.assert_eq(chosen.name, installed_name, "the installed model is used, nothing is downloaded")
			local none = FieldRun.smallest_model(catalogue, "mlx", function() return false end)
			helpers.assert_eq(none.name, smallest.name, "with nothing installed the smallest is downloaded")
		end)
	end)
end)

helpers.describe("field run ports: configuration guard", function()
	helpers.it("puts back a changed file, removes a created one and restores a preference", function()
		local stubbed = { "core.logger.engine.logger", "diagnostics.adapters.field_run_ports", "core.fs.adapters.file_system", "core.fs.adapters.storage",
			"settings.engine.paths", "core.process.adapters.shell_runner", "core.events.timer_scheduler", "keyboard.adapters.karabiner.lease_controller" }
		helpers.with_stub_scope(stubbed, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["keyboard.adapters.karabiner.lease_controller"] = { RUNTIME_SETTING_KEYS = {} }
			local files = { ["/cfg/config.toml"] = "a = 1\n" }
			local settings = { llm_backend = "ollama", keep = true }
			package.loaded["settings.engine.paths"] = { get = function(key)
				return key == "ConfigTomlPath" and "/cfg/config.toml" or ("/cfg/" .. key)
			end }
			package.loaded["core.fs.adapters.file_system"] = {
				read_with_status = function(path)
					if files[path] == nil then return nil, "absent" end
					return files[path], "ok"
				end,
				write = function(path, text) files[path] = text; return true end,
				delete = function(path) files[path] = nil; return true end,
			}
			package.loaded["core.fs.adapters.storage"] = {
				keys = function()
					local keys = {}
					for key in pairs(settings) do keys[#keys + 1] = key end
					table.sort(keys)
					return keys
				end,
				get = function(key) return settings[key] end,
				set = function(key, value) settings[key] = value; return true end,
				delete = function(key) settings[key] = nil; return true end,
			}
			package.loaded["core.process.adapters.shell_runner"] = { exec = function() return "" end }
			package.loaded["core.events.timer_scheduler"] = { after = function() end, cancel = function() end }
			package.loaded["diagnostics.adapters.field_run_ports"] = nil
			local ports = require("diagnostics.adapters.field_run_ports").new("/repo")
			local snapshot = ports.config_snapshot()
			helpers.assert_eq(ports.config_restore(snapshot).restored[1], nil, "an untouched configuration restores nothing")
			files["/cfg/config.toml"] = "a = 2\n"
			files["/cfg/TapHoldConfigPath"] = "new"
			settings.llm_backend = "mlx"
			settings.added = 1
			local outcome = ports.config_restore(snapshot)
			helpers.assert_eq(files["/cfg/config.toml"], "a = 1\n")
			helpers.assert_nil(files["/cfg/TapHoldConfigPath"], "a file the run created is removed")
			helpers.assert_eq(settings.llm_backend, "ollama")
			helpers.assert_nil(settings.added, "a preference the run added is removed")
			helpers.assert_eq(settings.keep, true)
			helpers.assert_eq(table.concat(outcome.restored, ","),
				"ConfigTomlPath,TapHoldConfigPath,setting_added,setting_llm_backend")
			helpers.assert_eq(#outcome.failed, 0)
			helpers.assert_true(outcome.reload, "config.toml put back under the live preferences needs a reload")
			files["/cfg/TapHoldConfigPath"] = "regenerated"
			helpers.assert_eq(ports.config_restore(snapshot).reload, false,
				"a file the driver does not read back into its preferences needs none")
		end)
	end)
end)

helpers.describe("field run ports: configuration guard and runtime state", function()
	helpers.it("never rewinds the Karabiner lease's used-token ledger", function()
		local stubbed = { "core.logger.engine.logger", "diagnostics.adapters.field_run_ports", "core.fs.adapters.file_system", "core.fs.adapters.storage",
			"settings.engine.paths", "core.process.adapters.shell_runner", "core.events.timer_scheduler", "keyboard.adapters.karabiner.lease_controller" }
		helpers.with_stub_scope(stubbed, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["settings.engine.paths"] = { get = function(key) return "/cfg/" .. key end }
			package.loaded["core.fs.adapters.file_system"] = {
				read_with_status = function() return nil, "absent" end,
				write = function() return true end,
				delete = function() return true end,
			}
			local settings = { ["karabiner.used_tokens.v1"] = { "t1" }, llm_backend = "ollama" }
			package.loaded["core.fs.adapters.storage"] = {
				keys = function()
					local keys = {}
					for key in pairs(settings) do keys[#keys + 1] = key end
					table.sort(keys)
					return keys
				end,
				get = function(key) return settings[key] end,
				set = function(key, value) settings[key] = value; return true end,
				delete = function(key) settings[key] = nil; return true end,
			}
			package.loaded["keyboard.adapters.karabiner.lease_controller"] = { RUNTIME_SETTING_KEYS = { "karabiner.used_tokens.v1" } }
			package.loaded["core.process.adapters.shell_runner"] = { exec = function() return "" end }
			package.loaded["core.events.timer_scheduler"] = { after = function() end, cancel = function() end }
			package.loaded["diagnostics.adapters.field_run_ports"] = nil
			local ports = require("diagnostics.adapters.field_run_ports").new("/repo")
			local snapshot = ports.config_snapshot()
			-- The lease spends a token during the run, as the 23:42 Mac run of 2026-10-27 showed.
			settings["karabiner.used_tokens.v1"] = { "t1", "t2" }
			local outcome = ports.config_restore(snapshot)
			helpers.assert_eq(#outcome.restored, 0, "runtime state is not reported as a changed setting")
			helpers.assert_eq(#settings["karabiner.used_tokens.v1"], 2, "the spent token stays recorded")
		end)
	end)
end)

helpers.describe("field run ports: the MLX model step", function()
	--- Runs the mlx_model step over a manager whose download serves the model,
	--- whose server launcher records it in the active-model file as the real
	--- launcher does (models_manager_mlx_server.lua).
	--- @param initial string|nil The active-model file before the step.
	--- @param write_ok boolean|nil False makes putting the file back fail.
	--- @return table outcome { verdict, codes, files }
	local function run_mlx_model(initial, write_ok)
		local stubbed = { "core.logger.engine.logger", "diagnostics.adapters.field_run_ports", "core.fs.adapters.file_system", "settings.engine.paths",
			"core.process.adapters.shell_runner", "core.events.timer_scheduler", "core.fs.engine.paths", "diagnostics.engine.field_run.field_run",
			"ai.engine.api.backend_detector", "ai.engine.local_servers.mlx_deps_checker", "ai.engine", "ai.ui.menu" }
		local outcome = {}
		helpers.with_stub_scope(stubbed, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			local active = "/cfg/mlx_active_model.txt"
			local files = { [active] = initial, ["/shared/models.json"] = "{}" }
			package.loaded["settings.engine.paths"] = { get = function(key)
				assert(key == "MlxActiveModelPath", "only the active-model path is asked for")
				return active
			end }
			package.loaded["core.fs.adapters.file_system"] = {
				read = function(path) return files[path] end,
				read_with_status = function(path)
					if files[path] == nil then return nil, "absent" end
					return files[path], "ok"
				end,
				write = function(path, text)
					if write_ok == false and path == active then return false end
					files[path] = text
					return true
				end,
				delete = function(path) files[path] = nil; return true end,
			}
			package.loaded["core.process.adapters.shell_runner"] = { exec = function() return "" end }
			package.loaded["core.events.timer_scheduler"] = { after = function() end, cancel = function() end }
			package.loaded["core.fs.engine.paths"] = { shared_llm_path = function() return "/shared/models.json" end }
			package.loaded["diagnostics.engine.field_run.field_run"] = {
				smallest_model = function() return { name = "LFM2.5-350M", download_gb = 0.38 } end,
			}
			package.loaded["ai.engine.api.backend_detector"] = { mlx_support = function() return true end }
			package.loaded["ai.engine.local_servers.mlx_deps_checker"] = { runtime_installed = function() return true end }
			package.loaded["ai.engine"] = {
				get_backend = function() return "ollama" end,
				get_runtime_llm_enabled = function() return false end,
			}
			local manager = {
				mlx_model_installed = function() return false end,
				pull_mlx_model = function(_, on_success)
					files[active] = "/home/.cache/huggingface/hub/models--LiquidAI--LFM2.5-350M-MLX-8bit/snapshots/abc\n"
					on_success()
					return true
				end,
				delete_mlx_model = function() error("the step must keep the downloaded model", 0) end,
			}
			package.loaded["ai.ui.menu"] = {
				active_models_manager = function() return manager end,
				stop_mlx_server = function(callback) callback(true) end,
			}
			package.loaded["diagnostics.adapters.field_run_ports"] = nil
			local ports = require("diagnostics.adapters.field_run_ports").new("/repo")
			ports.run_step({ id = "mlx_model", kind = "ai" }, function(verdict, codes)
				outcome.verdict, outcome.codes = verdict, table.concat(codes, ",")
			end)
			outcome.active = files[active]
		end)
		return outcome
	end

	helpers.it("puts back the active-model file the served model overwrote", function()
		local outcome = run_mlx_model("/home/models/Qwen3.5-4B\n")
		helpers.assert_eq(outcome.active, "/home/models/Qwen3.5-4B\n", "the user's model stays the active one")
		helpers.assert_eq(outcome.verdict, "pass")
		helpers.assert_eq(outcome.codes,
			"model_absent,downloaded_and_served,server_stopped,model_kept,active_model_restored")
	end)

	helpers.it("removes the active-model file the step created", function()
		local outcome = run_mlx_model(nil)
		helpers.assert_nil(outcome.active, "a file that did not exist before the step is removed")
		helpers.assert_eq(outcome.verdict, "pass")
	end)

	helpers.it("fails when the active-model file cannot be put back", function()
		local outcome = run_mlx_model("/home/models/Qwen3.5-4B\n", false)
		helpers.assert_eq(outcome.verdict, "fail")
		helpers.assert_true(outcome.codes:find("active_model_restore_failed", 1, true) ~= nil,
			"the step names the file it could not put back")
	end)
end)

helpers.describe("field run ports: Ollama model step", function()
	helpers.it("waits for the runtime metadata an install just changed instead of skipping", function()
		local stubbed = { "core.logger.engine.logger", "diagnostics.adapters.field_run_ports", "core.fs.adapters.file_system", "core.process.adapters.shell_runner",
			"core.events.timer_scheduler", "core.fs.engine.paths", "diagnostics.engine.field_run.field_run", "ai.engine.ollama.binary",
			"ai.engine.api.ollama", "ai.engine.ollama.deps_checker", "ai.ui.menu" }
		helpers.with_stub_scope(stubbed, function()
			package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
			package.loaded["core.fs.adapters.file_system"] = { read = function() return "{}" end }
			package.loaded["core.process.adapters.shell_runner"] = { exec = function() return "" end }
			local timers = 0
			package.loaded["core.events.timer_scheduler"] = {
				after = function(_, callback) timers = timers + 1; callback() end,
				cancel = function() end,
			}
			package.loaded["core.fs.engine.paths"] = { shared_llm_path = function() return "/shared/models.json" end }
			package.loaded["diagnostics.engine.field_run.field_run"] = {
				smallest_model = function() return { name = "Granite", runtime_name = "granite4:350m-h", download_gb = 0.36 } end,
			}
			-- The 19:17 Mac run: the install had just rewritten the runtime files,
			-- so the hint was pending twice before it named the executable.
			local looks = 0
			package.loaded["ai.engine.ollama.binary"] = {
				native_candidate = function()
					looks = looks + 1
					if looks <= 2 then return nil, nil, "pending" end
					return "/owned/ollama", {}
				end,
				resolve = function()
					if looks <= 2 then return nil, "managed runtime metadata is pending", nil end
					return "/owned/ollama", nil, "native_managed"
				end,
			}
			-- What the step read before: the pending hint answers "absent".
			package.loaded["ai.engine.ollama.deps_checker"] = {
				runtime_available = function() return package.loaded["ai.engine.ollama.binary"].resolve() ~= nil end,
			}
			package.loaded["ai.engine.api.ollama"] = {
				forget_local_models = function() end,
				verify_local_model = function(_, callback) callback(true) end,
				ensure_running = function() end,
			}
			local pulled = false
			local manager = { pull_ollama_model = function(_, on_success) pulled = true; on_success(); return true end }
			package.loaded["ai.ui.menu"] = { active_models_manager = function() return manager end }
			package.loaded["diagnostics.adapters.field_run_ports"] = nil
			local ports = require("diagnostics.adapters.field_run_ports").new("/repo")
			local verdict, codes
			ports.run_step({ id = "ollama_model", kind = "ai" }, function(v, c) verdict, codes = v, table.concat(c, ",") end)
			helpers.assert_eq(verdict, "pass", "the step must not read a pending hint as an absent runtime")
			helpers.assert_true(pulled, "the model step ran its pull")
			helpers.assert_eq(timers, 2, "it looked again once per pending answer")
			helpers.assert_eq(codes, "model_preexisting,pulled,model_kept")
		end)
	end)
end)

helpers.describe("field run: model download bounds", function()
	helpers.it("lets a model download over a slow shared connection finish", function()
		local spec = Json.decode(SPEC_TEXT)
		local total = 0
		for _, step in ipairs(spec.steps) do
			total = total + (step.progress_max_seconds or step.deadline_seconds)
			if step.id == "ollama_model" or step.id == "mlx_model" then
				-- The Mac run of 2026-10-30 19:17 stopped the 0.38 GB MLX model at 90 %
				-- after 1 200 s while it still progressed; 40 minutes covers 0.4 GB at 0.2 MB/s.
				helpers.assert_true(step.progress_max_seconds >= 2400,
					step.id .. " stops a progressing download too early")
			end
		end
		helpers.assert_true(spec.deadline_seconds.default >= total, "the default request covers every bound")
	end)
end)

local InApp = require("diagnostics.engine.field_run.in_app")

helpers.describe("field run: in-app run (field-report-in-app)", function()
	helpers.it("runs the field check steps in-process, leaves the others out by reason and tells its observer", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world()
			local session = started(FieldRun, state)
			local events = {}
			local run = session:submit_in_app({
				step_started = function(_, step) events[#events + 1] = "start:" .. step.id end,
				step_recorded = function(_, step, result) events[#events + 1] = "record:" .. step.id .. ":" .. result.verdict end,
				finished = function(done) events[#events + 1] = "done:" .. tostring(done.interrupted) end,
			})
			helpers.assert_not_nil(run)
			helpers.assert_true(run.request_id:find("^" .. require("diagnostics.engine.field_run.in_app").PREFIX) ~= nil)
			helpers.assert_nil(state.files[FOLDER .. "/request.json"], "no request file is written")
			local spec = spec_of(FieldRun)
			local expected_run, expected_not = {}, {}
			for _, step in ipairs(spec.steps) do
				if step.kind == "field_check" and not step.signed_app then expected_run[#expected_run + 1] = step.id
				else expected_not[step.id] = InApp.NOT_RUN[step.kind] or InApp.NOT_RUN_DEFAULT end
			end
			helpers.assert_eq(#run.steps, #expected_run)
			for _, item in ipairs(run.not_run) do helpers.assert_eq(item.reason, expected_not[item.step], item.step) end
			helpers.assert_eq(#run.not_run + #run.steps, #spec.steps, "every step is run or listed back")
			for _, item in ipairs(run.not_run) do
				if item.step:find("^guided_") then helpers.assert_eq(item.reason, "needs_person") end
			end
			state.advance(10 ^ 7)
			local done = state.json(FOLDER .. "/results/" .. run.request_id .. "/done.json")
			helpers.assert_eq(done.interrupted, false)
			helpers.assert_eq(events[#events], "done:false")
			helpers.assert_eq(events[1], "start:" .. expected_run[1])
			for _, id in ipairs(state.calls) do
				helpers.assert_nil(expected_not[id], "a step left out never runs: " .. id)
			end
		end)
	end)

	helpers.it("refuses a second run, and a cancel closes the run as interrupted once", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			local state = world(setmetatable({}, { __index = function() return function() end end }))
			local session = started(FieldRun, state)
			local finished = {}
			local run = session:submit_in_app({ finished = function(done) finished[#finished + 1] = done end })
			local again, why = session:submit_in_app({})
			helpers.assert_nil(again)
			helpers.assert_eq(why, "busy")
			helpers.assert_true(session:cancel_in_app())
			helpers.assert_true(not session:cancel_in_app(), "nothing left to cancel")
			local done = state.json(FOLDER .. "/results/" .. run.request_id .. "/done.json")
			helpers.assert_eq({ done.interrupted, done.cause.kind }, { true, "cancelled" })
			helpers.assert_eq(#finished, 1)
			state.advance(10 ^ 7)
			helpers.assert_eq(#finished, 1, "a late timer changes nothing")
		end)
	end)

	helpers.it("starts a session on demand on the installed folder, and reuses a running one", function()
		helpers.with_stub_scope(MODULES, function()
			local FieldRun = engine()
			FieldRun._reset()
			local state = world()
			state.ports.installed_folder = function() return "/Users/u/Library/Application Support/" .. APP_FOLDER .. "/field-run" end
			local session = FieldRun.start_in_app({ pid = 4242, ports = state.ports })
			helpers.assert_not_nil(session)
			helpers.assert_eq(session.folder, "/Users/u/Library/Application Support/" .. APP_FOLDER .. "/field-run")
			helpers.assert_true(rawequal(FieldRun.start_in_app({ pid = 4242, ports = state.ports }), session))
			helpers.assert_true(rawequal(FieldRun.current(), session))
			FieldRun.stop()
			helpers.assert_nil(FieldRun.current())
			FieldRun._reset()
		end)
	end)
end)
