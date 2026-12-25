--- tests/unit/settings/preferences/test_scoped_preferences_mutation.lua

--- ==============================================================================
--- MODULE: Scoped Preferences Transaction Mutation Guards
--- DESCRIPTION:
--- Port validation, writer-fence admission, transaction wiring, staged apply and
--- exact inverse order of settings/ui/menu/scoped_preferences.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local Fixture = require("tests.support.settings.scoped_preferences_fixture")
local PATH = Fixture.PATH
local with_module = Fixture.with_module
local make_options = Fixture.make_options
local names = Fixture.names





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

helpers.describe("scoped preferences construction", function()
	helpers.it("requires every port with a named refusal", function()
		local cases = {
			{ function(o) o.demotion_feature = "f"; o.demotions = nil end, "scope needs the session demotion owner" },
			{ function(o) o.demotion_feature = "f"; o.demotions = { readopt = function() end } end,
				"scope needs the session demotion owner" },
			{ function(o) o.demotion_feature = "f"; o.demotions = { release_feature = function() end } end,
				"scope needs the session demotion owner" },
			{ function(o) o.checkpoint = nil end, "scope needs the ordinary-save checkpoint" },
			{ function(o) o.checkpoint.capture = nil end, "scope needs the ordinary-save checkpoint" },
			{ function(o) o.checkpoint.replace = nil end, "scope needs the ordinary-save checkpoint" },
			{ function(o) o.checkpoint.restore = nil end, "scope needs the ordinary-save checkpoint" },
			{ function(o) o.runtime.capture = nil end, "scope runtime port missing: capture" },
			{ function(o) o.runtime.apply = nil end, "scope runtime port missing: apply" },
			{ function(o) o.runtime.restore = 1 end, "scope runtime port missing: restore" },
			{ function(o) o.admission = nil end, "scope port missing: admission" },
			{ function(o) o.backup_path = "p" end, "scope port missing: backup_path" },
			{ function(o) o.capture_preferences = nil end, "scope port missing: capture_preferences" },
			{ function(o) o.confirm = function() end end, "a scope asks no question: the confirm port is retired" },
		}
		for _, case in ipairs(cases) do
			with_module(function(M, world)
				local options = make_options(world)
				case[1](options)
				local ok, err = pcall(M.new, options)
				helpers.assert_eq(ok, false, case[2])
				helpers.assert_eq(tostring(err):sub(-#case[2]), case[2])
			end)
		end
	end)

	helpers.it("needs no demotion owner without a demotion feature", function()
		with_module(function(M, world)
			local options = make_options(world)
			options.demotions = nil
			local owner = M.new(options)
			helpers.assert_eq(owner.apply("clear"), true)
		end)
	end)
end)





-- ==================================
-- ==================================
-- ======= 2/ Apply And Fence =======
-- ==================================
-- ==================================

--- Admission and the transaction wiring.
local function admission_cases()
	helpers.it("refuses an unknown mode or selector before admission", function()
		with_module(function(M, world)
			local owner = M.new(make_options(world))
			helpers.assert_eq(owner.apply("other"), false)
			helpers.assert_eq(owner.apply(nil), false)
			helpers.assert_eq(owner.apply("clear", "x"), false)
			helpers.assert_eq(world.admissions, {})
			helpers.assert_eq(world.built, {})
		end)
	end)

	helpers.it("wires the transaction and returns its result under the fence", function()
		with_module(function(M, world)
			local options = make_options(world)
			local owner = M.new(options)
			local select = function() return true end
			helpers.assert_eq(table.pack(owner.apply("recommended", select)), table.pack(true, "applied"))
			helpers.assert_eq(world.admissions[1].label, "Preference scope: gestures")
			local built = world.built[1]
			helpers.assert_true(built.manifest == world.manifest)
			helpers.assert_true(built.select == select)
			helpers.assert_eq(built.path, PATH)
			helpers.assert_eq(built.backup_path, "/cfg/backup.toml")
			helpers.assert_true(built.files == options.files)
			helpers.assert_eq(world.log, { { "apply", "gestures", "recommended" } })
			helpers.assert_eq(world.lines, {})
			helpers.assert_eq(world.default_factory_options, nil)
		end)
	end)

	helpers.it("uses the shared transaction when no factory is injected", function()
		with_module(function(M, world)
			local options = make_options(world)
			options.transaction_factory = nil
			local owner = M.new(options)
			helpers.assert_eq(table.pack(owner.apply("clear")), table.pack(true, "default"))
			helpers.assert_eq(world.default_factory_options.path, PATH)
		end)
	end)

	helpers.it("warns with the reason of an uncommitted scope", function()
		with_module(function(M, world)
			local owner = M.new(make_options(world))
			world.transaction.apply_result = { false, "refused_here" }
			helpers.assert_eq(table.pack(owner.apply("clear")), table.pack(false, "refused_here"))
			helpers.assert_eq(world.lines,
				{ { "scoped_preferences", "Scope gestures did not commit: refused_here." } })
		end)
	end)
end

--- Retained inverses, retries and reverts.
local function inverse_cases()
	helpers.it("settles a retained inverse first and keeps it refused while it stays owed", function()
		with_module(function(M, world)
			local owner = M.new(make_options(world))
			owner.apply("clear")
			world.transaction.pending_value = true
			world.transaction.retry_value = "no"
			helpers.assert_eq(owner.apply("clear"), false)
			helpers.assert_eq(#world.built, 1)
			world.transaction.retry_value = true
			helpers.assert_eq(owner.apply("clear"), true)
			helpers.assert_eq(#world.built, 2)
			helpers.assert_eq(names(world), { "apply", "retry", "retry", "apply" })
		end)
	end)

	helpers.it("answers pending and retries through its claim", function()
		with_module(function(M, world)
			local owner = M.new(make_options(world))
			helpers.assert_eq(owner.pending(), false)
			helpers.assert_eq(owner.retry_restore(), true)
			helpers.assert_eq(world.admissions[1].label, "Preference scope retry: gestures")
			local claim = world.admissions[1].claim
			helpers.assert_eq(claim.pending(), false)
			owner.apply("clear")
			helpers.assert_true(world.admissions[2].claim == claim, "one claim per owner")
			world.transaction.pending_value = true
			helpers.assert_eq(owner.pending(), true)
			helpers.assert_eq(claim.pending(), true)
			helpers.assert_eq(claim.retry_restore(), true)
			world.transaction.retry_value = false
			helpers.assert_eq(owner.retry_restore(), false)
			world.transaction.retry_value = 1
			helpers.assert_eq(claim.retry_restore(), false)
			world.answers.admit = "admitted"
			helpers.assert_eq(owner.retry_restore(), false)
		end)
	end)

	helpers.it("reverts the last commit only under the fence", function()
		with_module(function(M, world)
			local owner = M.new(make_options(world))
			helpers.assert_eq(owner.revert(), false)
			helpers.assert_eq(world.admissions, {})
			owner.release()
			owner.apply("clear")
			helpers.assert_eq(owner.revert(), true)
			helpers.assert_eq(world.admissions[2].label, "Preference scope revert: gestures")
			helpers.assert_true(world.admissions[2].claim == world.admissions[1].claim)
			helpers.assert_eq(world.lines, {})
			world.transaction.revert_result = { "partly", "stuck" }
			helpers.assert_eq(owner.revert(), false)
			helpers.assert_eq(world.lines,
				{ { "scoped_preferences", "Scope gestures revert did not settle: stuck." } })
			owner.release()
			helpers.assert_eq(world.transaction.released, 1)
		end)
	end)
end

helpers.describe("scoped preferences apply", function()
	admission_cases()
	inverse_cases()
end)





-- ====================================
-- ====================================
-- ======= 3/ Transaction Ports =======
-- ====================================
-- ====================================

--- Applies once and returns the ports the transaction was built with.
local function ports(M, world, configure)
	local options = make_options(world)
	if configure then configure(options) end
	local owner = M.new(options)
	owner.apply("clear")
	world.log = {}
	return world.built[1], options
end

--- What a capture reads and refuses.
local function capture_cases()
	helpers.it("captures the loaded source, checkpoint and native snapshot", function()
		with_module(function(M, world)
			local built = ports(M, world)
			local updates = { "u" }
			local snapshot = built.capture({ status = "ok", content = "old" }, "new", updates)
			helpers.assert_true(snapshot.source == world.baseline)
			helpers.assert_eq(snapshot.candidate, { status = "ok", content = "new" })
			helpers.assert_eq(snapshot.checkpoint, { cp = 1 })
			helpers.assert_true(snapshot.native == world.native)
			helpers.assert_eq(world.log, { { "source_snapshot", PATH },
				{ "rt_capture", updates, { status = "ok", content = "old" } }, { "cp_capture" } })
		end)
	end)

	helpers.it("accepts an absent source without comparing contents", function()
		with_module(function(M, world)
			local built = ports(M, world)
			world.baseline = { status = "absent", content = "stale" }
			helpers.assert_eq(built.capture({ status = "absent" }, "new", {}).source, world.baseline)
		end)
	end)

	helpers.it("refuses a source that differs from the loaded preferences", function()
		for _, case in ipairs({
			{ baseline = false, source = { status = "ok", content = "old" } },
			{ baseline = { status = "absent" }, source = { status = "ok", content = "old" } },
			{ baseline = { status = "ok", content = "other" }, source = { status = "ok", content = "old" } },
		}) do
			with_module(function(M, world)
				local built = ports(M, world)
				world.baseline = case.baseline or nil
				local ok, err = pcall(built.capture, case.source, "new", {})
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("scope source differs from loaded preferences$") ~= nil,
					tostring(err))
			end)
		end
	end)

	helpers.it("refuses a missing native snapshot", function()
		with_module(function(M, world)
			local built = ports(M, world)
			world.native = nil
			local ok, err = pcall(built.capture, { status = "ok", content = "old" }, "new", {})
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("scope native snapshot unavailable$") ~= nil, tostring(err))
		end)
	end)
end

--- The staged apply and its exact inverse.
local function stage_cases()
	helpers.it("applies runtime, source and checkpoint, then restores them in that order", function()
		with_module(function(M, world)
			local built = ports(M, world)
			local snapshot = built.capture({ status = "ok", content = "old" }, "new", { "u" })
			world.log = {}
			local decoded, updates = { d = 1 }, { "u" }
			helpers.assert_eq(built.apply(decoded, updates), true)
			helpers.assert_eq(world.log, {
				{ "rt_apply", decoded, updates },
				{ "replace_source", PATH, snapshot.source, snapshot.candidate },
				{ "cp_replace", { cp = 1 }, world.state, { captured = true } },
			})
			helpers.assert_eq(snapshot.demotions, nil)
			helpers.assert_eq(snapshot.source_staged, true)
			helpers.assert_eq(snapshot.staged_checkpoint, { cp = 2 })
			world.log = {}
			helpers.assert_eq(built.restore(snapshot), true)
			helpers.assert_eq(world.log, {
				{ "rt_restore", world.native },
				{ "replace_source", PATH, snapshot.candidate, snapshot.source },
				{ "cp_restore", { cp = 2 }, { cp = 1 } },
			})
			world.log = {}
			helpers.assert_eq(built.restore(snapshot), true)
			helpers.assert_eq(names(world), { "rt_restore" }, "settled stages are not repeated")
		end)
	end)

	helpers.it("releases session demotions with the selected keys and readopts them", function()
		with_module(function(M, world)
			local built = ports(M, world, function(o)
				o.demotion_feature = "llm"
				o.demotion_keys = function(updates) return { "key-of-" .. updates[1] } end
			end)
			local snapshot = built.capture({ status = "ok", content = "old" }, "new", { "u" })
			world.log = {}
			helpers.assert_eq(built.apply({}, { "u" }), true)
			helpers.assert_eq(world.log[2], { "release_feature", "llm", { "key-of-u" } })
			helpers.assert_eq(names(world), { "rt_apply", "release_feature", "replace_source", "cp_replace" })
			world.log = {}
			world.answers.readopt = 1
			helpers.assert_eq(built.restore(snapshot), false)
			helpers.assert_eq(names(world), { "rt_restore", "readopt" })
			world.answers.readopt = true
			world.log = {}
			helpers.assert_eq(built.restore(snapshot), true)
			helpers.assert_eq(world.log[2], { "readopt", { "demoted" } })
			helpers.assert_eq(snapshot.demotions, nil)
			world.log = {}
			built.restore(snapshot)
			helpers.assert_eq(names(world), { "rt_restore" })
		end)
	end)

	helpers.it("releases every demotion of the feature without a key selector", function()
		with_module(function(M, world)
			local built = ports(M, world, function(o) o.demotion_feature = "llm" end)
			built.capture({ status = "ok", content = "old" }, "new", {})
			world.log = {}
			built.apply({}, {})
			helpers.assert_eq(world.log[2], { "release_feature", "llm" })
		end)
	end)
end

--- The first refused stage, applying or restoring.
local function refused_stage_cases()
	helpers.it("stops applying at the first refused stage", function()
		local cases = {
			{ key = "runtime_apply", calls = { "rt_apply" } },
			{ key = "replace_source", calls = { "rt_apply", "replace_source" } },
			{ key = "cp_replace", calls = { "rt_apply", "replace_source", "cp_replace" } },
		}
		for _, case in ipairs(cases) do
			with_module(function(M, world)
				local built = ports(M, world)
				local snapshot = built.capture({ status = "ok", content = "old" }, "new", {})
				world.log = {}
				world.answers[case.key] = 1
				helpers.assert_eq(built.apply({}, {}), false, case.key)
				helpers.assert_eq(names(world), case.calls)
				helpers.assert_eq(snapshot.staged_checkpoint, nil)
				helpers.assert_eq(snapshot.source_staged, case.key == "cp_replace" or nil)
			end)
		end
	end)

	helpers.it("stops restoring at the first refused stage and keeps the debt", function()
		local cases = {
			{ key = "runtime_restore", calls = { "rt_restore" } },
			{ key = "replace_source", calls = { "rt_restore", "replace_source" } },
			{ key = "cp_restore", calls = { "rt_restore", "replace_source", "cp_restore" } },
		}
		for _, case in ipairs(cases) do
			with_module(function(M, world)
				local built = ports(M, world)
				local snapshot = built.capture({ status = "ok", content = "old" }, "new", {})
				built.apply({}, {})
				world.log = {}
				world.answers[case.key] = 1
				helpers.assert_eq(built.restore(snapshot), false, case.key)
				helpers.assert_eq(names(world), case.calls)
				helpers.assert_eq(snapshot.staged_checkpoint, { cp = 2 })
				helpers.assert_eq(snapshot.source_staged, case.key ~= "cp_restore")
			end)
		end
	end)
end

helpers.describe("scoped preferences native ports", function()
	capture_cases()
	stage_cases()
	refused_stage_cases()
end)
