--- tests/unit/diagnostics/engine/test_native_bootstrap_proof.lua

--- The bootstrap admits one exact owner to a native proof: a foreign or partial
--- admission, a silent probe or a stuck timer must end in an incomplete receipt.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local SourceFile = require("tests.support.source_file")

local NONCE = "0123456789abcdef0123456789abcdef"
local KEY = "__ergopti_native_bootstrap"
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/hammerspoon/hs_native_bootstrap.lua")
local IDENTITY = { processID = 7001, executablePath = "/private/Hammerspoon",
	bundleID = "org.hammerspoon.Hammerspoon", version = "1.1.1" }

--- Stands in for the feature probe the bootstrap loads from its own file.
local PROBE = [[
local script = _G.__ergopti_test_probe
local M = {}
function M.run(...) return script.run(...) end
function M.cleanup(...) return script.cleanup(...) end
return M
]]

local function write(path, content)
	local file = assert(io.open(path, "wb"))
	assert(file:write(content))
	assert(file:close())
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	file:close()
	return Json.decode(SourceFile.read(path))
end

local function timer_double(state, delay, callback)
	local timer = { delay = delay, fire = callback, stops = 0, started = 0 }
	function timer:start()
		self.started = self.started + 1
		if state.start_refused then return nil end
		return self
	end
	function timer:stop()
		self.stops = self.stops + 1
		local answer = state.stop_answers[self.delay]
		if answer == "error" then error("independent stop exception") end
		if answer == "nil" then return nil end
		if answer == false then return false end
		return self
	end
	state.timers[#state.timers + 1] = timer
	return timer
end

local function native(state)
	return {
		processInfo = IDENTITY,
		json = { decode = Json.decode, encode = Json.encode },
		fs = { attributes = function(path)
			local file = io.open(path, "rb")
			if not file then return nil end
			file:close()
			return {}
		end },
		timer = {
			doAfter = function(delay, callback) return timer_double(state, delay, callback) end,
			new = function(delay, callback) return timer_double(state, delay, callback) end,
		},
	}
end

local function context_value(paths, overrides)
	local value = {
		schema_version = 1, contract = "hs.startup.native-feature", feature = "karabiner_config",
		nonce = NONCE, admission_timeout = 10, feature_timeout = 30,
		executable = IDENTITY.executablePath, bundle_id = IDENTITY.bundleID, version = IDENTITY.version,
		destination = "/private/destination", module_roots = {}, paths = paths, probe_source = paths.probe,
	}
	for key, item in pairs(overrides or {}) do value[key] = item end
	return value
end

local function scope(options, callback)
	local base = os.tmpname()
	local paths = { context = base .. ".context", ready = base .. ".ready", admit = base .. ".admit",
		settled = base .. ".settled", feature = base .. ".feature", probe = base .. ".probe" }
	local previous_hs, previous_path = rawget(_G, "hs"), package.path
	local state = { timers = {}, stop_answers = {}, runs = {}, cleanups = {}, paths = paths }
	for key, value in pairs(options.native or {}) do state[key] = value end
	_G.hs, _G[KEY] = native(state), nil
	_G.__ergopti_test_probe = {
		run = function(...)
			state.runs[#state.runs + 1] = { ... }
			if state.run_feature then return state.run_feature(state) end
			return NONCE
		end,
		cleanup = function(nonce)
			state.cleanups[#state.cleanups + 1] = nonce
			if state.cleanup_answer then return state.cleanup_answer() end
			return nonce
		end,
	}
	write(paths.probe, PROBE)
	write(paths.context, assert(Json.encode(context_value(paths, options.context))))
	local ok, failure = xpcall(function()
		callback(assert(loadfile(FIXTURE))(), state, paths)
	end, debug.traceback)
	_G.hs, _G[KEY], _G.__ergopti_test_probe, package.path = previous_hs, nil, nil, previous_path
	for _, path in pairs(paths) do os.remove(path); os.remove(path .. ".pending") end
	os.remove(base)
	assert(ok, failure)
end

local function admission(state, changes)
	local value = read(state.paths.ready)
	value.phase = "admit"
	for key, item in pairs(changes or {}) do
		if item == "absent" then value[key] = nil else value[key] = item end
	end
	write(state.paths.admit, assert(Json.encode(value)))
end

--- The poll timer is the second one the bootstrap creates.
local function poll(state) state.timers[2].fire() end

local function settled(state)
	return read(state.paths.settled)
end

local function failed_with(state, fragment)
	local receipt = settled(state)
	helpers.assert_eq(receipt.complete, false)
	helpers.assert_true(receipt.errors[1]:find(fragment, 1, true) ~= nil, receipt.errors[1])
	return receipt
end

helpers.describe("native bootstrap admission", function()
	helpers.it("publishes its exact identity and waits for admission", function()
		scope({}, function(bootstrap, state, paths)
			helpers.assert_eq(bootstrap.run(paths.context), NONCE)
			helpers.assert_eq(read(paths.ready), {
				schema_version = 1, contract = "hs.startup.native-feature", nonce = NONCE,
				pid = 7001, executable = IDENTITY.executablePath, bundle_id = IDENTITY.bundleID,
				version = IDENTITY.version, phase = "ready",
			})
			helpers.assert_eq({ state.timers[1].delay, state.timers[2].delay, state.timers[2].started }, { 10, 0.05, 1 })
			helpers.assert_eq(SourceFile.read(paths.ready):sub(-1), "\n")
			helpers.assert_eq(io.open(paths.ready .. ".pending"), nil)
			poll(state)
			helpers.assert_eq(#state.runs, 0)
			helpers.assert_eq(settled(state), nil)
		end)
	end)

	helpers.it("refuses a context that is not its own contract", function()
		for _, broken in ipairs({
			{ schema_version = 2 }, { contract = "other" }, { feature = "other" }, { nonce = 5 },
			{ nonce = "short" }, { admission_timeout = 11 }, { feature_timeout = "30" },
			{ feature_timeout = 0 }, { feature_timeout = 1.5 }, { executable = "/other" },
			{ bundle_id = "other" }, { version = "9" },
		}) do
			scope({ context = broken }, function(bootstrap, state, paths)
				helpers.assert_eq(pcall(bootstrap.run, paths.context), false)
				helpers.assert_eq(read(paths.ready), nil)
				helpers.assert_eq(#state.timers, 0)
				helpers.assert_eq(_G[KEY], nil)
			end)
		end
	end)

	helpers.it("accepts the script-scope feature and a one-second budget", function()
		scope({ context = { feature = "script_scope", feature_timeout = 1 } }, function(bootstrap, state, paths)
			helpers.assert_eq(bootstrap.run(paths.context), NONCE)
			admission(state)
			poll(state)
			helpers.assert_eq(state.runs, { { paths.feature, "/private/destination", NONCE } })
			helpers.assert_eq(state.timers[3].delay, 1)
		end)
	end)

	helpers.it("names the identity field that differs", function()
		scope({ context = { bundle_id = "other" } }, function(bootstrap, _, paths)
			local ok, detail = pcall(bootstrap.run, paths.context)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("startup identity differs: bundle_id", 1, true) ~= nil)
		end)
	end)

	helpers.it("publishes each receipt whole and leaves no file open", function()
		scope({}, function(bootstrap, _, paths)
			local open, rename, live, moves = io.open, os.rename, 0, {}
			io.open = function(path, mode)
				local file, detail = open(path, mode)
				if not file then return nil, detail end
				live = live + 1
				return { read = function(_, ...) return file:read(...) end,
					write = function(_, ...) return file:write(...) end,
					close = function() live = live - 1; return file:close() end }
			end
			os.rename = function(from, to)
				moves[#moves + 1] = { from = from, to = to, present = open(to, "rb") ~= nil }
				return rename(from, to)
			end
			local ok, failure = pcall(bootstrap.run, paths.context)
			io.open, os.rename = open, rename
			assert(ok, failure)
			helpers.assert_eq(moves, { { from = paths.ready .. ".pending", to = paths.ready, present = false } })
			-- The native attributes probe of this double opens and closes its own handle.
			helpers.assert_eq(live, 0)
		end)
	end)
end)

helpers.describe("native bootstrap admission refusals", function()
	helpers.it("refuses a second owner and an unstartable poll timer", function()
		scope({}, function(bootstrap, state, paths)
			bootstrap.run(paths.context)
			local ok, detail = pcall(bootstrap.run, paths.context)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("already owns admission", 1, true) ~= nil)
			helpers.assert_eq(#state.timers, 2)
		end)
		scope({ native = { start_refused = true } }, function(bootstrap, _, paths)
			local ok, detail = pcall(bootstrap.run, paths.context)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("admission timer did not start", 1, true) ~= nil)
			helpers.assert_eq(read(paths.ready), nil)
		end)
	end)

	helpers.it("refuses every admission that differs from its identity", function()
		for _, case in ipairs({
			{ { pid = 7002 }, "foreign native startup owner attempted admission: pid" },
			{ { pid = "7001" }, "foreign native startup owner attempted admission: pid" },
			{ { nonce = "absent" }, "foreign native startup owner attempted admission: nonce" },
			{ { phase = "ready" }, "unknown fields" },
			{ { extra = true }, "unknown fields" },
		}) do
			scope({}, function(bootstrap, state, paths)
				bootstrap.run(paths.context)
				admission(state, case[1])
				poll(state)
				failed_with(state, case[2])
				helpers.assert_eq(#state.runs, 0)
			end)
		end
	end)

	helpers.it("settles incomplete when nobody admits it", function()
		scope({}, function(bootstrap, state, paths)
			bootstrap.run(paths.context)
			state.timers[1].fire()
			local receipt = failed_with(state, "admission timed out")
			helpers.assert_eq(receipt.cleanup_acknowledged, false)
			helpers.assert_eq(receipt.phase, "settled")
			helpers.assert_true(_G[KEY] ~= nil, "A failed admission keeps its owner")
			helpers.assert_eq({ state.timers[1].stops, state.timers[2].stops }, { 1, 1 })
			state.timers[1].fire()
			helpers.assert_eq(#settled(state).errors, 1)
		end)
	end)
end)

local function admitted(options, callback)
	scope(options, function(bootstrap, state, paths)
		bootstrap.run(paths.context)
		admission(state)
		poll(state)
		callback(state, paths)
	end)
end

helpers.describe("native bootstrap feature run", function()
	helpers.it("runs the probe once with its destination and settles on the feature receipt", function()
		admitted({}, function(state, paths)
			helpers.assert_eq(state.runs, { { paths.feature, "/private/destination", NONCE } })
			helpers.assert_eq(state.timers[3].delay, 30)
			helpers.assert_eq(state.timers[1].stops, 1)
			helpers.assert_eq(settled(state), nil)
			poll(state)
			helpers.assert_eq(settled(state), nil)
			write(paths.feature, "{}")
			poll(state)
			local receipt = settled(state)
			helpers.assert_eq(receipt.complete, true)
			helpers.assert_eq(receipt.cleanup_acknowledged, true)
			helpers.assert_eq(receipt.errors, {})
			helpers.assert_eq(receipt.pid, 7001)
			helpers.assert_eq(#state.runs, 1)
			helpers.assert_eq(#state.cleanups, 0)
			-- The watchdog is retired on admission and again with the other timers.
			helpers.assert_eq({ state.timers[1].stops, state.timers[2].stops, state.timers[3].stops }, { 2, 1, 1 })
			helpers.assert_eq(_G[KEY], nil)
		end)
	end)

	helpers.it("settles at once when the probe already wrote its receipt", function()
		admitted({ native = { run_feature = function(state)
			write(state.paths.feature, "{}")
			return NONCE
		end } }, function(state)
			helpers.assert_eq(settled(state).complete, true)
		end)
	end)

	helpers.it("gives the delayed-timer probe no destination and cleans it up", function()
		admitted({ context = { feature = "delayed_timer" } }, function(state, paths)
			helpers.assert_eq(state.runs, { { paths.feature, NONCE } })
			write(paths.feature, "{}")
			poll(state)
			helpers.assert_eq(state.cleanups, { NONCE })
			helpers.assert_eq(settled(state).complete, true)
		end)
	end)

	helpers.it("searches the packaged module roots in their declared order", function()
		admitted({ context = { module_roots = { "/private/first", "/private/second" } } }, function()
			helpers.assert_true(package.path:find(
				"/private/first/?.lua;/private/first/?/init.lua;/private/second/?.lua;", 1, true) == 1, package.path)
		end)
	end)

	helpers.it("refuses a probe that does not acknowledge the nonce, or raises", function()
		admitted({ native = { run_feature = function() return "other" end } }, function(state)
			failed_with(state, "did not acknowledge its nonce")
		end)
		admitted({ native = { run_feature = function() error("independent probe exception") end } }, function(state)
			failed_with(state, "independent probe exception")
		end)
	end)

	helpers.it("refuses a feature that never reports", function()
		admitted({}, function(state)
			state.timers[3].fire()
			failed_with(state, "feature receipt timed out")
		end)
	end)
end)

helpers.describe("native bootstrap feature cleanup", function()
	helpers.it("is incomplete when the original timer cleanup is refused", function()
		for _, answer in ipairs({ function() return "other" end, function() error("independent cleanup exception") end }) do
			admitted({ context = { feature = "delayed_timer" }, native = { cleanup_answer = answer } },
				function(state, paths)
					write(paths.feature, "{}")
					poll(state)
					local receipt = failed_with(state, "Original timer cleanup refused")
					helpers.assert_eq(receipt.cleanup_acknowledged, false)
					helpers.assert_true(_G[KEY] ~= nil, "An unacknowledged owner must keep admission")
				end)
		end
	end)

	helpers.it("is incomplete when a bootstrap timer refuses to stop", function()
		for _, answer in ipairs({ false, "nil", "error" }) do
			admitted({}, function(state, paths)
				state.stop_answers[0.05] = answer
				write(paths.feature, "{}")
				poll(state)
				local receipt = failed_with(state, "Bootstrap timer stop refused")
				helpers.assert_eq(receipt.cleanup_acknowledged, false)
				helpers.assert_true(_G[KEY] ~= nil)
			end)
		end
	end)

	helpers.it("refuses an admission watchdog that cannot be retired", function()
		admitted({ native = { stop_answers = { [10] = false } } }, function(state)
			failed_with(state, "Admission watchdog retirement refused")
			helpers.assert_eq(#state.runs, 0)
		end)
	end)

	helpers.it("never overwrites an existing settled receipt", function()
		admitted({}, function(state, paths)
			write(paths.settled, "{\"foreign\":true}")
			write(paths.feature, "{}")
			poll(state)
			helpers.assert_eq(SourceFile.read(paths.settled), "{\"foreign\":true}")
			local reasons = table.concat(_G[KEY].errors, "\n")
			helpers.assert_true(reasons:find("bootstrap receipt already exists", 1, true) ~= nil, reasons)
		end)
	end)
end)
