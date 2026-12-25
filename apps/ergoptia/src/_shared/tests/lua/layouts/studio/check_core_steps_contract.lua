--- _shared/tests/lua/layouts/studio/check_core_steps_contract.lua

--- ==============================================================================
--- MODULE: Composer Check Steps Contract
--- DESCRIPTION:
--- Drives _shared/layouts/engine/composer/check_core.lua with scripted ports,
--- so each decision shows in the evidence line: every way the host can answer,
--- answer twice or raise, what is removed and when, the level each finding is
--- logged at, and the shipped composition and registry reads it builds on.
--- ==============================================================================

local M = {}

local Report = require("diagnostics.engine.field_check.report")
local Check = require("layouts.engine.composer.check_core")

local FRESH_OK = "composer_fixture=pass composer_mode=info:fresh composer_install=pass composer_copy=pass "
	.. "composer_ready=pass:ok composer_cleanup=pass"

--- A scripted host. options override one behaviour at a time; seen records calls.
local function world(options)
	local seen = { saves = {}, removes = {}, ready = {}, levels = {}, installed = options.installed or false }
	local deps = { "deps" }
	seen.deps = deps
	local entry = { sha256 = "digest" }
	seen.entry = entry
	local env = {
		composer_id = "composed", declaration_path = "/cfg/composition.json", deps = deps,
		prerequisite_code = options.prerequisite_code, prerequisite_name = "Python",
		snapshot = function()
			return { installed = seen.installed and { composed = entry } or options.no_table and nil or {},
				active = options.active, record_error = options.record_error }
		end,
		read_fixture = function()
			if options.fixture == nil then return { declaration = "D", keylayout = "K" } end
			return options.fixture, "gone"
		end,
		exists = function(path) return path == "/cfg/composition.json" and seen.declaration == true end,
		read_copy = function() if options.copy == nil then return "copy" end return options.copy or nil end,
		sha256 = function(text, callback) seen.digested = text callback(options.digest or "digest") end,
		log = function(level) seen.levels[#seen.levels + 1] = level end,
	}
	if options.host_ready_async then
		env.host_ready_async = options.host_ready_async
	else
		env.host_ready = options.host_ready or function(info, installed_entry)
			seen.ready[#seen.ready + 1] = { info, installed_entry }
			return "pass", "ok"
		end
	end
	env.registry = {
		composer_save = function(request, on_done, given)
			seen.saves[#seen.saves + 1] = { request, given }
			seen.declaration = options.declaration_kept ~= false
			if options.save then return options.save(seen, on_done) end
			seen.installed = true
			on_done(true, nil, nil, nil, "info")
		end,
		composer_remove = function(on_done, given)
			seen.removes[#seen.removes + 1] = given
			if options.remove then return options.remove(seen, on_done) end
			seen.installed, seen.declaration = false, false
			on_done(true)
		end,
	}
	seen.env = env
	return seen
end

--- Runs the check; returns the steps line, the recorded calls, the result and
--- the number of times it finished.
local function run(options)
	local seen = world(options or {})
	local report = Report.new_report(Check.CHECK_ID)
	local finished = 0
	Check.run(seen.env, report, function() finished = finished + 1 end)
	local result = report.result()
	local line = Report.format_log_line(result)
	return line:match("steps=%d+ (.*)$"), seen, result, finished
end

local function cases(helpers, list)
	for _, case in ipairs(list) do
		local steps, seen, result, finished = run(case.options)
		helpers.assert_eq(steps, case.steps)
		helpers.assert_eq(finished, 1, case.steps)
		helpers.assert_eq(table.concat(seen.levels, ","), case.levels or "", case.steps)
		if case.saves then helpers.assert_eq(#seen.saves, case.saves, case.steps) end
		if case.removes then helpers.assert_eq(#seen.removes, case.removes, case.steps) end
		helpers.assert_eq(result.not_run, case.not_run, case.steps)
	end
end

local function fresh_with(install, rest)
	return "composer_fixture=pass composer_mode=info:fresh composer_install=" .. install .. " " .. rest
end

local function register_start(helpers)
	helpers.describe("composer check start (composer-check-steps)", function()
		helpers.it("installs, verifies with the install's information, and removes", function()
			local steps, seen, result, finished = run()
			helpers.assert_eq(steps, FRESH_OK)
			helpers.assert_eq(result.check, "composer")
			helpers.assert_eq(finished, 1)
			helpers.assert_eq(seen.saves, { { { declaration = "D", keylayout = "K", use = false }, seen.deps } })
			helpers.assert_eq(seen.removes, { seen.deps })
			helpers.assert_eq(seen.ready, { { "info", seen.entry } })
			helpers.assert_eq(seen.digested, "copy")
		end)

		helpers.it("stops at a composition or a record it cannot read", function()
			local unreadable = "composer_fixture=fail:unreadable"
			local list = {}
			for _, fixture in ipairs({ false, "x", { keylayout = "K" }, { declaration = "D" },
				{ declaration = 1, keylayout = "K" }, { declaration = "D", keylayout = 1 } }) do
				list[#list + 1] = { options = { fixture = fixture }, steps = unreadable, levels = "error", saves = 0 }
			end
			list[#list + 1] = { options = { record_error = "broken" }, levels = "warn", saves = 0, removes = 0,
				steps = "composer_fixture=pass composer_mode=fail:record_unreadable" }
			cases(helpers, list)
		end)

		helpers.it("only reads what already exists: installed, active or declared", function()
			local kept = "composer_fixture=pass composer_mode=info:existing composer_install=skip:kept "
			local found = kept .. "composer_copy=pass composer_ready=pass:ok composer_cleanup=skip:kept"
			local missing = kept .. "composer_copy=fail:not_installed composer_ready=skip:no_copy composer_cleanup=skip:kept"
			cases(helpers, {
				{ options = { installed = true }, steps = found, saves = 0, removes = 0 },
				{ options = { active = "composed" }, steps = missing, levels = "warn", saves = 0, removes = 0 },
				{ options = { active = "composed", no_table = true }, steps = missing, levels = "warn", saves = 0 },
			})
			local declared = world({})
			declared.declaration = true
			local report = Report.new_report(Check.CHECK_ID)
			Check.run(declared.env, report, function() end)
			helpers.assert_eq(#declared.saves, 0)
			helpers.assert_true(report.has("composer_install"))
			local steps, seen = run({ active = "other" })
			helpers.assert_eq(steps, FRESH_OK)
			helpers.assert_eq(#seen.saves, 1)
			helpers.assert_eq(select(2, run({ installed = true })).ready[1][1], nil, "no install information to verify")
		end)
	end)
end

local function register_verify(helpers)
	helpers.describe("composer check verification (composer-check-steps)", function()
		helpers.it("fails a copy that cannot be read or no longer matches", function()
			local rest = " composer_ready=skip:no_copy composer_cleanup=pass"
			local list = {}
			for _, copy in ipairs({ false, 5 }) do
				list[#list + 1] = { options = { copy = copy }, steps = fresh_with("pass", "composer_copy=fail:unreadable" .. rest),
					levels = "warn", removes = 1 }
			end
			list[#list + 1] = { options = { digest = "other" }, levels = "warn", removes = 1,
				steps = fresh_with("pass", "composer_copy=fail:digest_mismatch" .. rest) }
			list[#list + 1] = { options = { save = function(_, on_done) on_done(true) end }, levels = "warn", removes = 1,
				steps = fresh_with("pass", "composer_copy=fail:not_installed" .. rest) }
			cases(helpers, list)
		end)

		helpers.it("records the host's readiness, or that its probe raised", function()
			local done = " composer_cleanup=pass"
			cases(helpers, {
				{ options = { host_ready = function() return "info", "pending" end }, removes = 1,
					steps = fresh_with("pass", "composer_copy=pass composer_ready=info:pending" .. done) },
				{ options = { host_ready = function() error("boom") end }, removes = 1, levels = "error",
					steps = fresh_with("pass", "composer_copy=pass composer_ready=fail:probe_raised" .. done) },
				{ options = { host_ready_async = function() error("boom") end }, removes = 1, levels = "error",
					steps = fresh_with("pass", "composer_copy=pass composer_ready=fail:probe_raised" .. done) },
			})
		end)

		helpers.it("takes one answer of an asynchronous probe, then removes once", function()
			local given
			local steps, seen, _, finished = run({ host_ready_async = function(info, entry, ready)
				given = { info, entry }
				ready("pass", "first")
				ready("fail", "second")
			end })
			helpers.assert_eq(steps, fresh_with("pass", "composer_copy=pass composer_ready=pass:first composer_cleanup=pass"))
			helpers.assert_eq(given, { "info", seen.entry })
			helpers.assert_eq(#seen.removes, 1)
			helpers.assert_eq(finished, 1)
		end)

		helpers.it("waits for a probe that answers later", function()
			local answer
			local seen = world({ host_ready_async = function(_, _, ready) answer = ready end })
			local report = Report.new_report(Check.CHECK_ID)
			local finished = 0
			Check.run(seen.env, report, function() finished = finished + 1 end)
			helpers.assert_eq(finished, 0)
			helpers.assert_eq(#seen.removes, 0, "the layout stays until the probe answers")
			answer("pass", "late")
			helpers.assert_eq(finished, 1)
			helpers.assert_eq(#seen.removes, 1)
		end)
	end)
end

local function refusing(code, detail)
	return function(_, on_done) on_done(false, code, detail) end
end

local function register_install(helpers)
	helpers.describe("composer check installation (composer-check-steps)", function()
		helpers.it("fails a refused installation and still removes", function()
			cases(helpers, {
				{ options = { save = refusing("invalid") }, levels = "warn", removes = 1,
					steps = fresh_with("fail:invalid", "composer_cleanup=pass") },
				{ options = { save = refusing(nil) }, levels = "warn",
					steps = fresh_with("fail:failed", "composer_cleanup=pass") },
				{ options = { save = refusing("other", "a: b"), prerequisite_code = "need" }, levels = "warn",
					steps = fresh_with("fail:other", "composer_cleanup=pass") },
			})
		end)

		helpers.it("skips when the install prerequisite is missing, naming the host's reason", function()
			local list = {}
			for _, case in ipairs({ { "python_download_failed: offline", "python_download_failed" },
				{ "no reason", "python_not_installed" }, { "Big: x", "python_not_installed" },
				{ 7, "python_not_installed" } }) do
				list[#list + 1] = { options = { save = refusing("need", case[1]), prerequisite_code = "need" },
					steps = fresh_with("skip:" .. case[2], "composer_cleanup=pass"), levels = "warn", removes = 1,
					not_run = "python_not_installed" }
			end
			cases(helpers, list)
		end)

		helpers.it("fails a save the host cannot dispatch, then removes", function()
			cases(helpers, { { options = { save = function() error("exploded") end }, levels = "error", removes = 1,
				steps = fresh_with("fail:refused", "composer_cleanup=pass") } })
		end)

		helpers.it("does not swallow an error raised after the host answered", function()
			local seen = world({ save = function(_, on_done) on_done(false, "invalid") error("late", 0) end })
			local ok, err = pcall(Check.run, seen.env, Report.new_report(Check.CHECK_ID), function() end)
			helpers.assert_eq({ ok, err }, { false, "late" })
			seen = world({ remove = function(_, on_done) on_done(true) error("late removal", 0) end })
			ok, err = pcall(Check.run, seen.env, Report.new_report(Check.CHECK_ID), function() end)
			helpers.assert_eq({ ok, err }, { false, "late removal" })
		end)
	end)
end

local function register_cleanup(helpers)
	helpers.describe("composer check removal (composer-check-steps)", function()
		local verified = "composer_copy=pass composer_ready=pass:ok composer_cleanup="

		helpers.it("fails a removal that is refused or leaves something behind", function()
			local function answer(ok, code) return function(_, on_done) on_done(ok, code) end end
			cases(helpers, {
				{ options = { remove = answer(false, "busy") }, levels = "error",
					steps = fresh_with("pass", verified .. "fail:busy") },
				{ options = { remove = answer(false) }, levels = "error",
					steps = fresh_with("pass", verified .. "fail:failed") },
				{ options = { remove = function(seen, on_done) seen.declaration = false on_done(true) end },
					steps = fresh_with("pass", verified .. "fail:left_behind") },
				{ options = { remove = function(seen, on_done) seen.installed = false on_done(true) end },
					steps = fresh_with("pass", verified .. "fail:left_behind") },
				{ options = { remove = function() error("exploded") end }, levels = "error",
					steps = fresh_with("pass", verified .. "fail:refused") },
			})
		end)

		helpers.it("accepts a removal after which the host lists no table", function()
			local steps = run({ no_table = true, declaration_kept = false,
				save = function(_, on_done) on_done(false, "invalid") end })
			helpers.assert_eq(steps, fresh_with("fail:invalid", "composer_cleanup=pass"))
		end)

		helpers.it("finishes once however often the host answers", function()
			local steps, _, _, finished = run({ remove = function(seen, on_done)
				seen.installed, seen.declaration = false, false
				on_done(true)
				on_done(false, "again")
			end })
			helpers.assert_eq(steps, FRESH_OK)
			helpers.assert_eq(finished, 1)
		end)
	end)
end

--- Runs a body with the shared tree's locator replaced.
local function with_paths(locator, body)
	local name = "core.fs.engine.paths"
	local saved = package.loaded[name]
	package.loaded[name] = { shared = locator }
	local ok, err = pcall(body)
	package.loaded[name] = saved
	if not ok then error(err, 0) end
end

local function register_reads(helpers)
	helpers.describe("composer check reads (composer-check-steps)", function()
		local files = { ["/s/layouts/data/composer_check/composition.json"] = "D",
			["/s/layouts/data/composer_check/composed.keylayout"] = "K" }
		local function locate(path) return "/s/" .. path end

		helpers.it("reads the two shipped files, or says why it cannot", function()
			with_paths(locate, function()
				helpers.assert_eq({ Check.read_fixture(function(path) return files[path] end) },
					{ { declaration = "D", keylayout = "K" } })
				for _, missing in pairs({ "composition.json", "composed.keylayout" }) do
					local function read(path) if not path:find(missing, 1, true) then return files[path] end end
					helpers.assert_eq({ Check.read_fixture(read) }, { nil, "the shipped check composition is unreadable" })
				end
			end)
			for _, lost in ipairs({ "composition.json", "composed.keylayout" }) do
				with_paths(function(path) if not path:find(lost, 1, true) then return "/s/" .. path end end, function()
					helpers.assert_eq({ Check.read_fixture(function() return "x" end) }, { nil, "the shared tree is unreachable" })
				end)
			end
		end)

		helpers.it("builds the driver's reads over its registry", function()
			local deps, calls = {}, {}
			local registry = {
				snapshot = function(given) return { given = given } end,
				read_local_copy = function(id, given) calls.copy = { id, given } return "text", "second" end,
				sha256_text = function(text, callback, given) calls.sha = { text, callback, given } end,
			}
			local env = {}
			Check.registry_reads(env, registry, deps, "composed", function(path) return files[path] end, nil)
			helpers.assert_eq(env.snapshot().given, deps)
			helpers.assert_eq(select("#", env.read_copy()), 1)
			helpers.assert_eq(env.read_copy(), "text")
			helpers.assert_eq(calls.copy, { "composed", deps })
			local function callback() end
			env.sha256("abc", callback)
			helpers.assert_eq(calls.sha, { "abc", callback, deps })
			with_paths(locate, function()
				helpers.assert_eq(env.read_fixture(), { declaration = "D", keylayout = "K" })
			end)
			Check.registry_reads(env, registry, deps, "composed", nil, function() return "replaced" end)
			helpers.assert_eq(env.read_fixture(), "replaced")
		end)
	end)
end

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
function M.register(helpers)
	register_start(helpers)
	register_verify(helpers)
	register_install(helpers)
	register_cleanup(helpers)
	register_reads(helpers)
end

return M
