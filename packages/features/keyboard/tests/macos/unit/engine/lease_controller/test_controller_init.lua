--- tests/unit/keyboard/engine/lease_controller/test_controller_init.lua

--- ==============================================================================
--- MODULE: Lease Controller Initialization
--- DESCRIPTION:
--- What the controller answers before, during and after its initialization, and
--- which persisted token histories it refuses to trust.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.lease_controller_rig")
local A, B, C = Rig.TOKENS.A, Rig.TOKENS.B, Rig.TOKENS.C





helpers.describe("lease controller before its initialization", function()
	helpers.it("answers every public call with a refusal that names the call and its caller", function()
		Rig.run(function(rig, controller)
			for _, case in ipairs({
				{ "probe_guardian_status", "probe_guardian_status = nil uninitialized" },
				{ "register_guardian", "register_guardian = nil uninitialized" },
				{ "unregister_guardian", "unregister_guardian = false" },
				{ "token", "token = nil" },
				{ "variables", "variables = nil" },
				{ "start", "start = false" },
				{ "start_paused", "start_paused = false", "start" },
				{ "pause", "pause = false" },
				{ "resume", "resume = false" },
				{ "resume_prepared", "resume_prepared = false" },
				{ "refresh_liveness", "refresh_liveness = false" },
				{ "stop", "stop = false" },
				{ "stop_exact", "stop_exact = false" },
			}) do
				rig:call(case[1])
				rig:expect(case[1] .. " is refused before init()", {
					"error | '" .. (case[3] or case[1]) .. "' called before M.init() | caller", case[2],
				})
			end
			helpers.assert_eq(controller.is_initialized(), false)
			helpers.assert_eq(controller.guardian_registration_required(), false)
			helpers.assert_eq(table.pack(controller.guardian_registration_note()).n, 2,
				"the note and the status are both answered, as nil")
		end)
	end)

	helpers.it("shows the caller of the public function first in the refusal's traceback", function()
		Rig.run(function(rig, controller)
			local line = debug.getinfo(1, "l").currentline + 1
			controller.token()
			local first = rig.trace[1].message:match("stack traceback:%s*\\n%s*([^\\]*)")
			helpers.assert_true(first:find("test_controller_init.lua:" .. line, 1, true) ~= nil,
				"the first frame is the caller's own line, seen: " .. tostring(first))
		end)
	end)

	helpers.it("settles the settings request it cannot serve", function()
		Rig.run(function(rig)
			rig:call("open_guardian_settings", rig:client("opened"))
			rig:expect("a settings request before init() is refused through its callback", {
				"error | 'open_guardian_settings' called before",
				"lease.open_guardian_settings -> opened false uninitialized",
				"open_guardian_settings = false",
			})
		end)
	end)

	helpers.it("reports an uninitialized status, silently only when the caller expects it", function()
		Rig.run(function(rig, controller)
			rig:status()
			rig:expect("an unexpected status call is an error", {
				"error | 'status' called before",
				"status uninitialized phase=uninitialized",
			})
			local phase, snapshot = controller.status({ before_init = "uninitialized" })
			helpers.assert_eq(phase, "uninitialized")
			helpers.assert_true(helpers.deep_equal(snapshot, { phase = "uninitialized" }))
			rig:expect("an expected early status call logs nothing", {})
		end)
	end)

	helpers.it("refuses status options it does not know and blames the caller", function()
		Rig.run(function(_, controller)
			for _, options in ipairs({ "uninitialized", {}, { before_init = "idle" }, 7 }) do
				local line = debug.getinfo(1, "l").currentline + 1
				local ok, err = pcall(function() controller.status(options); return true end)
				helpers.assert_eq(ok, false)
				helpers.assert_true(err:find("test_controller_init.lua:" .. line .. ":", 1, true) ~= nil,
					"the error points at the call, seen: " .. err)
				helpers.assert_true(err:find("lease_controller.status: options", 1, true) ~= nil, err)
			end
		end)
	end)
end)





helpers.describe("lease controller initialization", function()
	helpers.it("announces its idle phase once and keeps the first controller", function()
		Rig.run(function(rig, controller)
			rig:call("init", rig:client("phase"))
			rig:status()
			rig:expect("a healthy initialization", {
				"start | Initializing Karabiner lease controller",
				"lease.phase -> phase idle nil",
				"success | Karabiner lease controller initialized",
				"init = true",
				"status idle phase=idle",
			})
			rig:call("init", rig:client("other"))
			rig:expect("a second initialization keeps the first listener", {
				"start | Initializing Karabiner lease controller",
				"warn | M.init() called more than once — keeping",
				"init = true",
			})
			helpers.assert_eq(controller.is_initialized(), true)
			helpers.assert_eq(controller.guardian_registration_required(), true)
		end)
	end)

	helpers.it("accepts a missing listener and ignores one that is not a function", function()
		for _, listener in ipairs({ false, "listener", {} }) do
			Rig.run(function(rig)
				rig:call("init", listener or nil)
				rig:call("token")
				rig:expect("no listener, no phase callback", {
					"start | Initializing Karabiner lease controller",
					"success | Karabiner lease controller initialized",
					"init = true",
					"evidence | fresh | first-generation | 0 | 1",
					"debug | A",
					"token = A",
				})
			end)
		end
	end)

	helpers.it("initializes without its native helper but reports the reason", function()
		Rig.run(function(rig)
			rig.helper_error = "helper not signed"
			rig:call("init")
			rig:expect("the helper's refusal is an error, not a failed initialization", {
				"start | Initializing Karabiner lease controller",
				"error | helper not signed",
				"success | Karabiner lease controller initialized",
				"init = true",
			})
		end)
	end)

	helpers.it("reads only a canonical guardian status from the launcher's snapshot", function()
		local getenv = os.getenv
		local names = {}
		local ok, err = pcall(function()
			for _, case in ipairs({
				{ "ready", "ready" }, { "requires_approval", "requires_approval" },
				{ "unavailable", "unavailable" }, { "opened", nil }, { "", nil }, { nil, nil },
			}) do
				os.getenv = function(name) names[name] = true; return case[1] end
				Rig.run_ready(function(_, controller)
					local _, snapshot = controller.status()
					helpers.assert_eq(snapshot.guardian_status, case[2], "exported " .. tostring(case[1]))
				end)
			end
			os.getenv = function() error("ready", 0) end
			Rig.run_ready(function(_, controller)
				local _, snapshot = controller.status()
				helpers.assert_nil(snapshot.guardian_status, "an unreadable environment is no status")
			end)
		end)
		os.getenv = getenv
		helpers.assert_true(ok, tostring(err))
		helpers.assert_true(names.ERGOPTI_REMAP_GUARDIAN_STATUS, "the launcher's own variable is read")
	end)
end)





helpers.describe("lease controller token history", function()
	helpers.it("keeps the rules inert over a history it cannot trust, and says why", function()
		for _, case in ipairs({
			{ "settings read refused", nil },
			{ "is not a table", A },
			{ "is not a dense array", { A, spent = B } },
			{ "is not a dense array", { [0] = A, B } },
			{ "is not a dense array", { A, [1.5] = B } },
			{ "an invalid token", { A, [3] = B } },
			{ "an invalid token", { "not a token" } },
			{ "an invalid token", { A, A:upper() } },
			{ "a duplicate token", { A, B, A } },
		}) do
			Rig.run(function(rig)
				rig.store[Rig.LEDGER_KEY] = case[2]
				if case[2] == nil then rig.read_answers = { false } end
				rig:call("init", rig:client("phase"))
				rig:expect("an untrusted history fails the initialization: " .. case[1], {
					"start | Initializing Karabiner lease controller", "lease.phase -> phase failed nil",
					"error | token history unavailable | " .. case[1], "init = false",
				})
				rig:call("init")
				rig:expect("a second initialization repeats the failure", {
					"start | Initializing", "warn | more than once", "init = false",
				})
				rig:call("token")
				rig:expect("no token is allocated", { "error | token history is unavailable | " .. case[1], "token = nil" })
				rig:call("variables")
				rig:expect("no variables either", { "error | token history is unavailable | " .. case[1], "variables = nil" })
				rig:call("start", rig:client("started"))
				rig:status()
				rig:expect("no start either", {
					"error | token history is unavailable | " .. case[1],
					"lease.start -> started false token-allocation-failed", "start = false",
					"status failed phase=failed",
				})
			end)
		end
	end)

	helpers.it("adds each new token after the ones already spent", function()
		Rig.run(function(rig, controller)
			rig.store[Rig.LEDGER_KEY] = { B, C }
			controller.init()
			rig:forget()
			local variables = controller.variables()
			helpers.assert_true(helpers.deep_equal(variables,
				{ token = A, mode = "ergopti_mode_" .. A, revoked = "ergopti_revoked_" .. A }))
			helpers.assert_true(helpers.deep_equal(rig.store[Rig.LEDGER_KEY], { B, C, A }))
			rig:expect("one allocation, published nowhere else", {
				"evidence | fresh | first-generation | 0 | 3",
				"debug | A",
			})
			helpers.assert_eq(controller.token(), A, "the prepared generation is kept")
			rig:expect("a second read allocates nothing", {})
		end)
	end)

	helpers.it("names the settings key the field run must not rewind", function()
		Rig.run(function(_, controller)
			helpers.assert_true(helpers.deep_equal(controller.RUNTIME_SETTING_KEYS, { "karabiner.used_tokens.v1" }))
		end)
	end)
end)
