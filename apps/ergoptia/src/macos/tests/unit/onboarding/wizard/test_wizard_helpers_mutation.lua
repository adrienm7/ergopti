--- tests/unit/onboarding/wizard/test_wizard_helpers_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Helper Behaviour Tests
--- DESCRIPTION:
--- Checks the wizard's public seams with exact values: the shipped-file reader,
--- the configured values in force, the number-row order, the folder
--- persistence and the retargeted commit path.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.onboarding.wizard_mutation_fixture")

local with_wizard = Fixture.with_wizard
local CONFIG, TAP_HOLD = Fixture.CONFIG, Fixture.TAP_HOLD

local function onboarding_wizard_shipped_data_cases()
	helpers.it("reads the catalogue and the locales through the read-only accessor", function()
		with_wizard(function(_, ctx)
			helpers.assert_eq(ctx.catalogue_reader.driver, "macos")
			helpers.assert_eq(ctx.strings_reader.owner, "onboarding")
			helpers.assert_true(rawequal(ctx.catalogue_reader.read, ctx.strings_reader.read))
			local read = ctx.strings_reader.read
			ctx.files["/shared/x.json"] = "text"
			helpers.assert_eq({ read("x.json") }, { "text" })
			local content, detail = read("missing.json")
			helpers.assert_eq(content, nil)
			helpers.assert_eq(detail, "/shared/missing.json is unreadable")
			ctx.files["/shared/bad"] = 5
			helpers.assert_eq(read("bad"), nil)
		end)
	end)

	helpers.it("serves the page from the shared onboarding folder", function()
		with_wizard(function(wizard, ctx)
			wizard.run(CONFIG)
			helpers.assert_eq(ctx.view.spec.assets_dir, "/shared/ui/onboarding/")
		end)
	end)

	helpers.it("names the metrics store of the typed folder, else of the current one", function()
		with_wizard(function(wizard, ctx)
			helpers.assert_eq(wizard._metrics_path_for("/typed"), "<metrics of /typed>")
			helpers.assert_eq(wizard._metrics_path_for(""), "<metrics of /cfg/>")
			helpers.assert_eq(wizard._metrics_path_for(nil), "<metrics of /cfg/>")
			helpers.assert_eq(wizard._metrics_path_for(3), "<metrics of /cfg/>")
		end)
	end)

	helpers.it("projects a decoded config through the catalogue", function()
		with_wizard(function(wizard, ctx)
			local decoded, mark = { d = 1 }, function() end
			helpers.assert_eq(wizard.config_values(decoded, mark), { ["a.path"] = 1 })
			helpers.assert_true(rawequal(ctx.projected.index, ctx.index))
			helpers.assert_true(rawequal(ctx.projected.decoded, decoded))
			helpers.assert_true(rawequal(ctx.projected.mark, mark))
		end)
	end)
end

helpers.describe("onboarding wizard shipped data", function()
	onboarding_wizard_shipped_data_cases()
end)





-- ==================================
-- ==================================
-- ======= 1/ Values in force =======
-- ==================================
-- ==================================

local BOTH = { ["a.path"] = 1, ["tap.path"] = 2 }

local function onboarding_values_in_force_cases_1()
	helpers.it("merges config.toml with the remap settings beside it", function()
		with_wizard(function(wizard, ctx)
			ctx.files[CONFIG] = "toml"
			ctx.decoded.toml = { general = 1 }
			local report = { keys = { "k" } }
			ctx.report = function() return report end
			helpers.assert_eq(wizard._current_values(CONFIG), BOTH)
			helpers.assert_eq(ctx.reads, { CONFIG })
			helpers.assert_eq(ctx.projected.decoded, { general = 1 })
			helpers.assert_eq(ctx.drain(), { "report " .. TAP_HOLD })
			helpers.assert_true(rawequal(ctx.reported.report, report))
			helpers.assert_true(rawequal(ctx.reported.index, ctx.index))
		end)
	end)

	helpers.it("starts from the remap settings alone when config.toml is absent", function()
		with_wizard(function(wizard, ctx)
			helpers.assert_eq(wizard._current_values("/other/config.toml"), { ["tap.path"] = 2 })
			helpers.assert_eq(ctx.drain(), { "report /other/tap_hold.toml" })
			helpers.assert_eq(ctx.projected, nil)
		end)
	end)

	for _, case in ipairs({
		{ "is unreadable", function() return nil, "failed" end, "failed" },
		{ "answers no text", function() return 4, "ok" end, "ok" },
		{ "answers text with a refusal", function() return "toml", "unsafe" end, "unsafe" },
	}) do
		helpers.it("answers nothing when config.toml " .. case[1], function()
			with_wizard(function(wizard, ctx)
				ctx.read_with_status = case[2]
				helpers.assert_eq(wizard._current_values(CONFIG), nil)
				helpers.assert_eq(ctx.drain(),
					{ "error The configuration in force could not be read (" .. case[3] .. ")." })
			end)
		end)
	end

	for label, decode in pairs({
		raises = function() error("syntax") end,
		["answers no table"] = function() return "text" end,
	}) do
		helpers.it("answers nothing when the decoder " .. label, function()
			with_wizard(function(wizard, ctx)
				ctx.files[CONFIG], ctx.decode = "toml", decode
				helpers.assert_eq(wizard._current_values(CONFIG), nil)
				helpers.assert_eq(ctx.drain(), { "error The configuration in force could not be decoded." })
			end)
		end)
	end

	for _, case in ipairs({
		{ "raises", function() error("owner gone", 0) end, "owner gone" },
		{ "refuses", function() return nil, "unsafe file" end, "unsafe file" },
		{ "answers no table", function() return "report" end, "report" },
	}) do
		helpers.it("answers nothing when the remap report " .. case[1], function()
			with_wizard(function(wizard, ctx)
				ctx.report = case[2]
				helpers.assert_eq(wizard._current_values(CONFIG), nil)
				helpers.assert_eq(ctx.drain(), { "report " .. TAP_HOLD,
					"error The tap-hold keys in force could not be read: " .. case[3] .. "." })
				ctx.files[CONFIG] = "toml"
				helpers.assert_eq(wizard._current_values(CONFIG), nil)
			end)
		end)
	end
end

local function onboarding_values_in_force_cases_2()
	helpers.it("logs a configuration path that has no folder for remap settings", function()
		with_wizard(function(wizard, ctx)
			helpers.assert_eq(wizard._current_values("config.toml"), nil)
			local log = ctx.drain()
			helpers.assert_eq(#log, 1)
			helpers.assert_contains(log[1], ": no remap settings file beside config.toml")
		end)
	end)
end

helpers.describe("onboarding values in force", function()
	onboarding_values_in_force_cases_1()
	onboarding_values_in_force_cases_2()
end)





-- =============================
-- =============================
-- ======= 2/ Number row =======
-- =============================
-- =============================

local function apply(wizard, ctx)
	local done = 0
	wizard._apply_number_row_then("symbols", CONFIG, function() done = done + 1; ctx.push("done") end)
	return function() return done end
end

local function onboarding_number_row_order_cases_1()
	helpers.it("offers the order only while a layout of ours types", function()
		with_wizard(function(wizard, ctx)
			local reason = "platform_reason.number_row_live_no_layout"
			helpers.assert_eq(wizard._number_row_capability(), true)
			helpers.assert_eq(ctx.drain(), {})
			ctx.number_row.available = function() return false, "no_source_layout" end
			helpers.assert_eq(wizard._number_row_capability(), reason)
			helpers.assert_eq(ctx.drain(), { "debug The wizard greys the number-row order: no_source_layout." })
			ctx.number_row.available = function() return 1, "odd" end
			helpers.assert_eq(wizard._number_row_capability(), reason)
			ctx.drain()
			ctx.number_row.available = function() error("no owner", 0) end
			helpers.assert_eq(wizard._number_row_capability(), reason)
			helpers.assert_eq(ctx.drain(), { "error The number-row capability could not be read: no owner." })
		end)
	end)

	helpers.it("reads the order a batch writes", function()
		with_wizard(function(wizard)
			local leaf = require("settings._generated.keys").LEAF.DIRECT_ACCESS_DIGITS
			local row = { section = "layout", key = leaf, value = "digits" }
			helpers.assert_eq(wizard._number_row_order_written({ { section = "a", key = "b", value = "c" }, row }),
				"digits")
			helpers.assert_eq(wizard._number_row_order_written({ { section = "other", key = leaf, value = "x" } }), nil)
			helpers.assert_eq(wizard._number_row_order_written({ { section = "layout", key = "x", value = "x" } }), nil)
			helpers.assert_eq(wizard._number_row_order_written({ { section = "layout", key = leaf, delete = true } }), nil)
			helpers.assert_eq(wizard._number_row_order_written({ { section = "layout", key = leaf, value = true } }), nil)
			helpers.assert_eq(wizard._number_row_order_written({}), nil)
			helpers.assert_eq(wizard._number_row_order_written(nil), nil)
		end)
	end)

	helpers.it("keeps the stored edges option and waits for the rebuild", function()
		with_wizard(function(wizard, ctx)
			ctx.files[CONFIG] = "toml"
			ctx.decoded.toml = { layout = { number_row_reorder_edges = true } }
			local done = apply(wizard, ctx)
			helpers.assert_eq(ctx.drain(), { "apply symbols edges=true" })
			helpers.assert_eq(ctx.deferred[1].delay, 20)
			helpers.assert_eq(ctx.deferred[1].label, "onboarding.number_row")
			ctx.apply_done(true)
			helpers.assert_eq(ctx.drain(),
				{ "success The onboarding number-row order symbols is applied to the typing layout.", "done" })
			ctx.apply_done(true)
			ctx.run_deferred("onboarding.number_row")
			helpers.assert_eq(done(), 1)
			helpers.assert_eq(#ctx.lines("did not answer"), 0, "an answered rebuild is not reported late")
		end)
	end)
end

local function onboarding_number_row_order_cases_2()
	for label, setup in pairs({
		["is absent"] = function() end,
		["holds no layout table"] = function(ctx) ctx.files[CONFIG] = "toml"; ctx.decoded.toml = { layout = "x" } end,
		["turns the edges off"] = function(ctx)
			ctx.files[CONFIG] = "toml"; ctx.decoded.toml = { layout = { number_row_reorder_edges = "yes" } }
		end,
		["does not decode"] = function(ctx) ctx.files[CONFIG] = "toml"; ctx.decode = function() error("syntax") end end,
		["decodes to no table"] = function(ctx) ctx.files[CONFIG] = "toml"; ctx.decode = function() return 4 end end,
		["is refused"] = function(ctx)
			ctx.decoded.toml = { layout = { number_row_reorder_edges = true } }
			ctx.read_with_status = function() return "toml", "unsafe" end
		end,
		["answers no text"] = function(ctx)
			ctx.decode = function() return { layout = { number_row_reorder_edges = true } } end
			ctx.read_with_status = function() return 4, "ok" end
		end,
	}) do
		helpers.it("leaves the edges off when config.toml " .. label, function()
			with_wizard(function(wizard, ctx)
				setup(ctx)
				apply(wizard, ctx)
				helpers.assert_eq(ctx.drain(), { "apply symbols edges=false" })
			end)
		end)
	end

	helpers.it("goes on after a refused rebuild", function()
		with_wizard(function(wizard, ctx)
			local done = apply(wizard, ctx)
			ctx.drain()
			ctx.apply_done(false, "no_layout")
			helpers.assert_eq(ctx.drain(),
				{ "warn The onboarding number-row order symbols is stored, not applied: no_layout.", "done" })
			helpers.assert_eq(done(), 1)
		end)
	end)

	helpers.it("goes on after a rebuild that never answers", function()
		with_wizard(function(wizard, ctx)
			local done = apply(wizard, ctx)
			ctx.drain()
			ctx.run_deferred("onboarding.number_row")
			helpers.assert_eq(ctx.drain(),
				{ "warn The onboarding number-row rebuild did not answer; the reload goes on.", "done" })
			ctx.apply_done(true)
			helpers.assert_eq(done(), 1)
		end)
	end)

	for _, answer in ipairs({ false, 1 }) do
		helpers.it("applies nothing when its bound answers " .. tostring(answer), function()
			with_wizard(function(wizard, ctx)
				ctx.defer = function() return answer end
				local done = apply(wizard, ctx)
				helpers.assert_eq(ctx.drain(), {
					"error The onboarding number-row rebuild could not be bounded; the reload goes on now.", "done" })
				helpers.assert_eq(done(), 1)
			end)
		end)
	end

	helpers.it("goes on when the rebuild raises", function()
		with_wizard(function(wizard, ctx)
			ctx.apply = function() error("owner gone", 0) end
			local done = apply(wizard, ctx)
			helpers.assert_eq(ctx.drain(), { "apply symbols edges=false",
				"error The onboarding number-row order could not be applied: owner gone.", "done" })
			helpers.assert_eq(done(), 1)
		end)
	end)
end

helpers.describe("onboarding number-row order", function()
	onboarding_number_row_order_cases_1()
	onboarding_number_row_order_cases_2()
end)





-- ==================================
-- ==================================
-- ======= 3/ Folder and path =======
-- ==================================
-- ==================================

local function onboarding_folder_persistence_cases()
	helpers.it("requires an explicit acknowledgement", function()
		with_wizard(function(wizard)
			local function persist(answer, detail)
				return { wizard._persist_config_dir({ persist_config_dir_for_wizard = function(dir)
					helpers.assert_eq(dir, "/new")
					if answer == "raise" then error("disk", 0) end
					return answer, detail
				end }, "/new") }
			end
			helpers.assert_eq(persist(true), { true })
			helpers.assert_eq(persist(false, "read only"), { false, "read only" })
			helpers.assert_eq(persist(false), { false, "write was not confirmed" })
			helpers.assert_eq(persist(1), { false, "write was not confirmed" })
			helpers.assert_eq(persist("raise"), { false, "disk" })
			for _, bridge in ipairs({ "x", {}, { persist_config_dir_for_wizard = 1 } }) do
				helpers.assert_eq({ wizard._persist_config_dir(bridge, "/new") },
					{ false, "config path persistence is unavailable" })
			end
			helpers.assert_eq({ wizard._persist_config_dir(nil, "/new") },
				{ false, "config path persistence is unavailable" })
		end)
	end)

	helpers.it("resolves the commit path again and logs a retarget", function()
		with_wizard(function(wizard, ctx)
			local function resolve(value, fallback)
				return wizard._resolve_commit_path({ get = function(key)
					helpers.assert_eq(key, "ConfigTomlPath")
					if value == "raise" then error("gone") end
					return value
				end }, fallback)
			end
			helpers.assert_eq(resolve("/same", "/same"), "/same")
			helpers.assert_eq(ctx.drain(), {})
			helpers.assert_eq(resolve("/new", "/old"), "/new")
			helpers.assert_eq(ctx.drain(), { "info Config write retargeted to '/new' (was '/old')." })
			for _, value in ipairs({ "relative", "", 5, "/a\0b", "raise" }) do
				helpers.assert_eq(resolve(value, "/old"), nil)
			end
			helpers.assert_eq(ctx.drain(), {})
			helpers.assert_eq(wizard._resolve_commit_path(nil, "/old"), nil)
			helpers.assert_eq(wizard._resolve_commit_path("x", "/old"), nil)
			helpers.assert_eq(wizard._resolve_commit_path({}, "/old"), nil)
		end)
	end)

	helpers.it("runs the wizard only while config.toml does not exist", function()
		with_wizard(function(wizard, ctx)
			helpers.assert_eq(wizard.should_run("/cfg/config.toml"), true)
			ctx.files["/cfg/config.toml"] = "x"
			helpers.assert_eq(wizard.should_run("/cfg/config.toml"), false)
			helpers.assert_eq(wizard.should_run(""), false)
			helpers.assert_eq(wizard.should_run(nil), false)
			helpers.assert_eq(wizard.should_run(4), false)
		end)
	end)
end

helpers.describe("onboarding folder persistence", function()
	onboarding_folder_persistence_cases()
end)
