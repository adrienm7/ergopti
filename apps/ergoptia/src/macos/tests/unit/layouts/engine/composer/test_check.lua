--- tests/unit/layouts/engine/composer/test_check.lua

--- ==============================================================================
--- MODULE: Layout Composer Check Wiring (macOS)
--- DESCRIPTION:
--- When « Test the composed layout » calls the layout ready to type: after an
--- install the install's own result, for an existing composition what a fresh
--- process reads, and « at the next login » only for a layout macOS lists. Also
--- which collaborators the check uses when a caller names none.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")

local MODULE = "layouts.engine.composer.check"
local SETTINGS = { id = "composed", folder = "layout_composer", declaration_file = "composition.json" }
local NAME = "Ergopti_v2_2_2_plus"
local INPUT_SOURCES = "layouts.engine.input_sources"

--- The input-source module's surface the check reads; its display name is the
--- one the menu shows for an Ergopti layout.
local function input_sources(sources, confirm)
	return {
		format_ergopti_display = function(name) return name == NAME and "Ergopti+ v2.2.2" or nil end,
		list_active_keyboard_layouts = function() return sources end,
		confirm_source_async = confirm,
	}
end

--- The verdicts host_ready_async gives, in order.
local function verdicts(env, info)
	local seen = {}
	env.host_ready_async(info, { keyboard_name = NAME }, function(...) seen[#seen + 1] = { ... } end)
	return seen
end

local function readiness_cases()
	helpers.it("reads an install's own result right after it", function()
		Scope.run(MODULE, {}, function(Check)
			local env = Check.env({ registry = {}, settings = SETTINGS, config_dir = "/cfg/",
				confirm_source = function() error("the install already answered") end })
			for _, case in ipairs({
				{ { enabled = true, pending_activation = true }, { "pass", "enabled" } },
				{ { enabled = false, pending_activation = true }, { "info", "pending_logout" } },
				{ { enabled = false, pending_activation = false }, { "fail", "not_enabled" } },
				{ { enabled = "yes", pending_activation = "yes" }, { "fail", "not_enabled" } },
			}) do
				helpers.assert_eq(verdicts(env, case[1]), { case[2] })
			end
		end)
	end)

	helpers.it("reads a composition that already exists from a fresh process", function()
		local answer, sources, asked = nil, nil, nil
		Scope.run(MODULE, { [INPUT_SOURCES] = input_sources() }, function(Check)
			local env = Check.env({ registry = {}, settings = SETTINGS, config_dir = "/cfg/",
				confirm_source = function(name, options, done)
					asked = { name, options }
					done(answer[1], answer[2], nil)
				end,
				active_sources = function() return sources end })
			for _, case in ipairs({
				{ { false, nil }, {}, { "fail", "live_unreadable" } },
				{ { true, { enabled = true } }, {}, { "pass", "enabled" } },
				{ { true, { enabled = false } }, {}, { "fail", "not_enabled" } },
				{ { true, { enabled = 1 } }, nil, { "fail", "not_enabled" } },
				{ { true, { enabled = false } }, 0, { "fail", "not_enabled" } },
				{ { true, { enabled = false } }, { { id = "ABC" }, { id = NAME } }, { "info", "pending_logout" } },
				{ { true, { enabled = false } }, { { id = "x", name = NAME } }, { "info", "pending_logout" } },
				{ { true, { enabled = false } }, { { id = "x", name = "Ergopti+ v2.2.2" } }, { "info", "pending_logout" } },
				{ { true, { enabled = false } }, { { id = "Ergopti+ v2.2.2", name = "ABC" } }, { "fail", "not_enabled" } },
			}) do
				answer, sources = case[1], case[2]
				for _, info in ipairs({ {}, "installed" }) do helpers.assert_eq(verdicts(env, info), { case[3] }) end
				helpers.assert_eq(verdicts(env, nil), { case[3] })
				helpers.assert_eq(asked, { NAME, {} })
			end
		end)
	end)
end

local function wiring_cases()
	helpers.it("says why it cannot run when the composer's settings are unreadable", function()
		Scope.run(MODULE, {}, function(Check)
			local registry = { composer_settings = function() return nil, "defaults unreadable" end }
			helpers.assert_eq(table.pack(Check.env({ registry = registry })), { n = 2, nil, "defaults unreadable" })
		end)
	end)

	helpers.it("reads the composition where the composer stores it, through the given collaborators", function()
		Scope.run(MODULE, {}, function(Check, lines)
			local deps = { confirm_source = function(_, _, done) done(true, { enabled = true }) end }
			local registry = {
				composer_settings = function() return SETTINGS end,
				snapshot = function(given) return { given = given } end,
				read_local_copy = function(id, given) return { id, given } end,
			}
			local exists = function() return true end
			local env, err = Check.env({ registry = registry, deps = deps, config_dir = "/cfg/", exists = exists,
				read_fixture = function() return "the test's own composition" end })
			helpers.assert_nil(err)
			helpers.assert_eq(env.composer_id, "composed")
			helpers.assert_eq(env.declaration_path, "/cfg/layout_composer/composition.json")
			helpers.assert_true(env.registry == registry and env.deps == deps and env.exists == exists)
			helpers.assert_true(env.snapshot().given == deps)
			helpers.assert_eq(env.read_copy()[1], "composed")
			helpers.assert_true(env.read_copy()[2] == deps)
			helpers.assert_eq(env.read_fixture(), "the test's own composition")
			helpers.assert_eq(verdicts(env, nil), { { "pass", "enabled" } }, "the registry's own fresh read")
			env.log("warn", "step %s", "failed")
			helpers.assert_eq(lines, { { "warn", "keymap.composer_check", "step %s", "failed" } })
		end)
	end)

	helpers.it("uses the driver's registry, files, folder and input sources by default", function()
		local reads = {}
		local files = { read = function(path) reads[#reads + 1] = path; return nil end, exists = function() return false end }
		local registry = { composer_settings = function() return SETTINGS end }
		local listed = input_sources({ { id = NAME } }, function(_, _, done) done(true, { enabled = false }) end)
		Scope.run(MODULE, {
			["core.fs.adapters.file_system"] = files,
			["layouts.engine.registry.registry"] = registry,
			["settings.engine.paths"] = { get_config_dir = function() return "/home/config/" end },
			[INPUT_SOURCES] = listed,
		}, function(Check)
			local env = Check.env()
			helpers.assert_true(env.registry == registry and env.exists == files.exists)
			helpers.assert_nil(env.deps)
			helpers.assert_eq(env.declaration_path, "/home/config/layout_composer/composition.json")
			env.read_fixture()
			helpers.assert_true(#reads > 0, "the shipped composition is read through the file system")
			helpers.assert_eq(verdicts(env, nil), { { "info", "pending_logout" } })
		end)
	end)
end

helpers.describe("layout composer check (macOS): when the layout is ready", readiness_cases)
helpers.describe("layout composer check (macOS): what it is wired to", wiring_cases)
