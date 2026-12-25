--- tests/unit/settings/personal_files/test_controls_commit_mutation.lua

--- ==============================================================================
--- MODULE: Personal Metadata Controller, Capture And Commit
--- DESCRIPTION:
--- Drives the controller over in-memory files and recorded owners: the binding it
--- captures and what a commit publishes, or refuses, in which order. The physical
--- composition lives in test_controls_native.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.personal_controls_mutation_fixture")
local with_controller = Fixture.with_controller
local ROOT = Fixture.ROOT
local ID = Fixture.ID
local SOURCE = Fixture.SOURCE
local OVERRIDES = Fixture.OVERRIDES
local WRITE_SOURCE = Fixture.WRITE_SOURCE
local WRITE_OVERRIDES = Fixture.WRITE_OVERRIDES
local RELEASE = Fixture.RELEASE
local OPEN = Fixture.OPEN
local ORIGINAL = Fixture.ORIGINAL
local PUBLISHED = Fixture.PUBLISHED
local calls = Fixture.calls





-- ==========================
-- ==========================
-- ======= 1/ Capture =======
-- ==========================
-- ==========================

helpers.describe("personal metadata capture", function()
	helpers.it("returns the exact record, registry binding and root", function()
		with_controller(nil, function(f)
			helpers.assert_eq(f.binding.root, ROOT)
			helpers.assert_true(rawequal(f.binding.record, f.record) and rawequal(f.binding.native, f.binding_native))
			f.root = ROOT .. "//"
			helpers.assert_eq(f.controller.capture(ID).root, ROOT)
			helpers.assert_eq(f.controller.retry_cleanup(), true, "nothing is owed")
		end)
	end)

	helpers.it("refuses each binding it cannot prove", function()
		with_controller(nil, function(f)
			local capture = f.controller.capture
			helpers.assert_nil(capture("personal"))
			f.adoption_gone = true
			helpers.assert_nil(capture(ID))
			f.adoption_gone = nil
			for _, admitted in ipairs({ false, "admitted" }) do
				f.record.admitted = admitted
				helpers.assert_nil(capture(ID))
			end
			f.record.admitted = true
			local expander = package.loaded["hotstrings.engine.expander"]
			local bind = expander.personal_file_scope_binding
			expander.personal_file_scope_binding = nil
			helpers.assert_nil(capture(ID))
			expander.personal_file_scope_binding = bind
			local native = f.binding_native
			for _, answer in ipairs({ "binding", {}, { current = "text" } }) do
				f.binding_native = answer
				helpers.assert_nil(capture(ID))
			end
			f.binding_native = native
			f.registry_live = "live"
			helpers.assert_nil(capture(ID))
			f.registry_live = nil
			f.stale_adoption = function() return "current" end
			helpers.assert_nil(capture(ID))
			f.stale_adoption = nil
			for _, root in ipairs({ 7, "/other/" }) do
				f.root = root
				helpers.assert_nil(capture(ID))
			end
			f.root = ROOT
			helpers.assert_not_nil(capture(ID))
		end)
	end)
end)





-- =========================
-- =========================
-- ======= 2/ Commit =======
-- =========================
-- =========================

local function publication_cases()
	helpers.it("publishes the overrides, then the source, and releases both owners", function()
		with_controller(nil, function(f)
			helpers.assert_eq(f.apply("probe"), true)
			helpers.assert_eq(f.prepared, { "probe", "delay", 0.5 })
			helpers.assert_eq(f.effective_section, "probe")
			helpers.assert_eq(f.files, PUBLISHED)
			helpers.assert_eq(f.writes, {
				{ path = OVERRIDES, content = "new overrides", expected = { status = "ok", content = "old overrides" } },
				{ path = SOURCE, content = "new source", expected = { status = "ok", content = "old source" } },
			})
			helpers.assert_eq(f.log, calls(OPEN, WRITE_OVERRIDES, WRITE_SOURCE, "adopt new source", "scope capture", RELEASE))
			helpers.assert_eq({ f.owed(), f.lines }, { false, {} })
		end)
	end)

	helpers.it("leaves unchanged overrides alone", function()
		for _, sources in ipairs({
			{ { status = "ok", content = "same" }, { status = "ok", content = "same" } },
			{ { status = "absent" }, { status = "absent", content = "ignored" } },
		}) do
			with_controller(nil, function(f)
				f.plan.override_source, f.plan.override_target = sources[1], sources[2]
				helpers.assert_eq(f.apply(nil), true)
				helpers.assert_eq(f.files, { [SOURCE] = "new source", [OVERRIDES] = "old overrides" })
				helpers.assert_eq(#f.writes, 1)
			end)
		end
	end)

	helpers.it("writes overrides that change from absent to present", function()
		with_controller(nil, function(f)
			f.files[OVERRIDES] = nil
			f.plan.override_source = { status = "absent" }
			helpers.assert_eq(f.apply(nil), true)
			helpers.assert_eq(f.files, PUBLISHED)
			helpers.assert_eq(f.writes[1].expected, { status = "absent" })
		end)
	end)

	helpers.it("checks the effective value of a set field, not of a cleared one", function()
		for _, effective in ipairs({ false, { delay = 0.4 }, {} }) do
			with_controller(nil, function(f)
				f.effective = effective or nil
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.files, f.writes, f.owed() }, { ORIGINAL, {}, false })
				helpers.assert_eq(f.log, calls("config acquire", "native owner", "scope capture", "prepare", "replace", "native inverse", RELEASE))
			end)
		end
		with_controller(nil, function(f)
			f.effective = nil
			helpers.assert_eq(f.apply(nil, "clear"), true)
			helpers.assert_eq(f.prepared, { nil, "delay", nil })
			helpers.assert_eq(f.files, PUBLISHED)
		end)
		with_controller(nil, function(f)
			f.effective = { delay = false }
			helpers.assert_eq(f.apply(nil, false), true, "false is a set value")
			f.effective = nil
		end)
	end)

	helpers.it("refuses a binding that is no longer current without acquiring anything", function()
		for _, lose in ipairs({
			function(f) f.binding = nil end, function(f) f.binding = "binding" end,
			function(f) f.root = 7 end, function(f) f.root = "/other/" end,
			function(f) f.registry_live = false end, function(f) f.registry_live = "live" end,
			function(f) f.stale_adoption = function() return "current" end end,
		}) do
			with_controller(nil, function(f)
				lose(f)
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.log, f.files }, { {}, ORIGINAL })
			end)
		end
	end)
end

local function owner_refusal_cases()
	helpers.it("releases the configuration when an owner or the plan is refused", function()
		for _, case in ipairs({
			{ "config acquire", "acquired", { "config acquire" } },
			{ "native owner", "none", { "config acquire", "native owner", "scope capture", "config release" } },
			{ "scope capture", "none", { "config acquire", "native owner", "scope capture", "config release" } },
			{ "prepare", "none", { "config acquire", "native owner", "scope capture", "prepare", "config release" } },
		}) do
			with_controller(nil, function(f)
				f.answers[case[1]] = case[2]
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.log, f.files, f.owed() }, { case[3], ORIGINAL, false })
			end)
		end
	end)

	helpers.it("commits only on the literal acknowledgement of each native wrapper", function()
		for _, wrapper in ipairs({ "run_answer", "replace_answer" }) do
			with_controller(nil, function(f)
				f[wrapper] = "committed"
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false }, "both files are restored")
				helpers.assert_eq(f.log, calls(OPEN, WRITE_OVERRIDES, WRITE_SOURCE, "adopt new source", "native inverse",
					WRITE_SOURCE, "adopt old source", WRITE_OVERRIDES, RELEASE))
			end)
		end
	end)

	helpers.it("writes nothing once the native or the scope owner is lost", function()
		for _, lose in ipairs({
			function(f) f.answers["native capture"] = "captured" end,
			function(f) f.hooks["native capture"] = function() f.scope = "scope" end end,
			function(f) f.hooks.prepare = function() f.root = "/other/" end end,
			function(f) f.hooks.prepare = function() f.native_live = "live" end end,
			function(f) f.hooks.prepare = function() f.stale_adoption = function() return false end end end,
		}) do
			with_controller(nil, function(f)
				lose(f)
				helpers.assert_eq(f.apply(nil), false)
				helpers.assert_eq({ f.files, f.writes }, { ORIGINAL, {} })
				helpers.assert_eq(f.log[#f.log - (f.owed() and 0 or #RELEASE)], "native inverse", "nothing was adopted")
				for _, call in ipairs(f.log) do helpers.assert_true(call ~= "adopt new source") end
			end)
		end
	end)

	helpers.it("adopts nothing when the owner is lost during the source write", function()
		with_controller(nil, function(f)
			f.script = { function(path, content) f.files[path] = content; return true end, function(path, content)
				f.files[path], f.scope = content, false
				return true
			end }
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.log, calls(OPEN, WRITE_OVERRIDES, WRITE_SOURCE, "native inverse"))
			f.scope = true
			helpers.assert_eq(f.retry(), true)
			helpers.assert_eq({ f.files, f.owed() }, { ORIGINAL, false })
		end)
	end)

	helpers.it("expects the registry binding to change while it replaces the source", function()
		with_controller(nil, function(f)
			f.hooks.prepare = function() f.registry_live = false end
			helpers.assert_eq(f.apply(nil), true)
			helpers.assert_eq(f.files, PUBLISHED)
		end)
	end)

	helpers.it("commits only on the literal adoption of the new source", function()
		with_controller(nil, function(f)
			f.answers["adopt new source"] = "adopted"
			f.stale_adoption = function() return true end
			helpers.assert_eq(f.apply(nil), false)
			helpers.assert_eq(f.files, ORIGINAL)
		end)
	end)
end

helpers.describe("personal metadata commit", function()
	publication_cases()
	owner_refusal_cases()
end)
