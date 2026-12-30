--- tests/unit/keyboard/engine/lifecycle_resources/test_init_refusals.lua

--- ==============================================================================
--- MODULE: Remap Bridge Initialization Refusals
--- DESCRIPTION:
--- M.init() answers false, says why, and leaves nothing running when what it
--- needs is missing: an invalid port, an unreadable data file, unsafe settings,
--- an unknown runtime, or a startup save whose file was never released.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

-- What a refused initialization must not have started.
local RESOURCES = { "lease.init", "ke_variables.set_recovery_observer", "watchers.start_input_source_watcher",
	"wake.new", "wake.start", "timer.after", "activation.reconcile" }

--- Boots once and proves the refusal is whole.
--- @param world table
--- @param why string What the error line names.
local function assert_refused(world, why)
	helpers.assert_eq(world.boot(), false, why)
	helpers.assert_true(world.logged("error", why) > 0, "the refusal must be explained: " .. why)
	for _, name in ipairs(RESOURCES) do
		helpers.assert_eq(world.count(name), 0, name .. " must not run once init refused: " .. why)
	end
end





-- ==================================
-- ==================================
-- ======= 1/ What Init Needs =======
-- ==================================
-- ==================================

helpers.describe("the remap bridge refuses to initialize without what it needs", function()
	helpers.it("refuses a file system without its path resolver", function()
		for _, files in ipairs({ false, 5, "files", {}, { expand_path = "~" } }) do
			fixture.with_bridge(nil, function(engine, world)
				helpers.assert_eq(engine.init(files), false)
				helpers.assert_eq(world.logged("error", "expand_path"), 1)
				helpers.assert_eq(world.count("config.load_available_actions"), 0)
			end)
		end
	end)

	helpers.it("refuses each unreadable or empty data file", function()
		for _, loader in ipairs({ "load_available_actions", "load_tap_hold_keys", "load_mod_combos" }) do
			for _, content in ipairs({ "nothing", "empty" }) do
				fixture.with_bridge(function(world)
					world.on["config." .. loader] = function() return content == "empty" and {} or nil end
				end, function(_, world) assert_refused(world, "data files failed to load") end)
			end
		end
	end)

	helpers.it("accepts data files holding one entry each", function()
		fixture.with_bridge(function(world)
			world.answer("config.load_available_actions", { { id = "none" } })
			world.answer("config.load_mod_combos", { { id = "a+b" } })
		end, function(_, world) helpers.assert_eq(world.boot(), true) end)
	end)

	helpers.it("refuses settings it cannot trust", function()
		local cases = {
			{ "config.load_user_config", { nil, "error" }, "user config is unsafe" },
			{ "config.load_user_config", { fixture.saved_settings(), "error" }, "user config is unsafe" },
			{ "config.load_user_config", { nil, "loaded" }, "user config is unsafe" },
			{ "config.load_user_config", { "text", "loaded" }, "user config is unsafe" },
			{ "tap_hold_file.import_legacy", { false, "legacy-unreadable" }, "legacy-unreadable" },
			{ "config.load_user_config", { { runtime = "both", enabled = true }, "loaded" }, "both" },
		}
		for _, case in ipairs(cases) do
			fixture.with_bridge(function(world) world.answer(case[1], case[2][1], case[2][2]) end,
				function(_, world) assert_refused(world, case[3]) end)
		end
	end)

	helpers.it("refuses when the lease controller does not start", function()
		fixture.with_bridge(function(world) world.answer("lease.init", false) end, function(engine, world)
			helpers.assert_eq(world.boot(), false)
			helpers.assert_eq(world.logged("error", "lease controller initialization failed"), 1)
			helpers.assert_eq(world.logged("error", "publication"), 0, "no startup save is to blame")
			helpers.assert_eq(world.count("ke_variables.set_recovery_observer"), 0)
			helpers.assert_eq(engine.is_running(), false)
			world.on["lease.init"] = nil
			helpers.assert_eq(world.boot(), true, "nothing of the refused attempt blocks the next one")
		end)
	end)

	helpers.it("refuses a second initialization and leaves the first one alone", function()
		fixture.with_running(nil, function(engine, world)
			world.forget()
			helpers.assert_eq(world.boot(), false)
			helpers.assert_eq(world.logged("warn", "refused an existing runtime"), 1)
			helpers.assert_eq(#world.order, 0, "the running bridge is not touched")
			helpers.assert_eq(engine.is_running(), true)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Startup Saves =======
-- ================================
-- ================================

--- Settings whose boot must save the renamed Tab action.
--- @param world table
local function old_tab_action(world)
	world.settings.tap_hold_config = { tab = { tap = "cmd_tab", hold = "layer" } }
end

--- Settings of a Mac that never ran the app.
--- @param world table
local function first_launch(world) world.settings_status = "absent" end

-- Each startup save: who asks for it, and how the error names it.
local STARTUP_SAVES = {
	{ prepare = old_tab_action, label = "Startup tab action migration", level = "warn",
		done = "Migrated tab.tap", unsaved = "in memory only", retained = "migration publication remains" },
	{ prepare = first_launch, label = "Startup default configuration", level = "error",
		done = "Default config written", unsaved = "could NOT be written", retained = "publication remains unacknowledged" },
}

helpers.describe("a startup save the bridge cannot finish", function()
	helpers.it("starts anyway when nothing was written, and says the settings are not saved", function()
		for _, save in ipairs(STARTUP_SAVES) do
			for _, answer in ipairs({ { false }, { 1 }, { false, nil, "receipt" }, { nil } }) do
				fixture.with_bridge(function(world)
					save.prepare(world)
					world.answer("config.save_user_config", answer[1], answer[2], answer[3])
				end, function(_, world)
					helpers.assert_eq(world.boot(), true, save.label)
					helpers.assert_eq(world.logged(save.level, save.unsaved), 1, save.label)
					helpers.assert_eq(world.logged(save.level, save.retained), 0, save.label)
					helpers.assert_eq(world.logged("info", save.done), 0, "no save may be announced")
				end)
			end
		end
	end)

	helpers.it("starts without a warning when the save is acknowledged", function()
		for _, save in ipairs(STARTUP_SAVES) do
			fixture.with_bridge(function(world)
				save.prepare(world)
				world.answer("config.save_user_config", true, nil, { id = "receipt" })
			end, function(_, world)
				helpers.assert_eq(world.boot(), true, save.label)
				helpers.assert_eq(world.logged("info", save.done), 1, save.label)
				helpers.assert_eq(world.logged("warn", "") + world.logged("error", ""), 0, save.label)
			end)
		end
	end)

	helpers.it("refuses while a written file is not released, then starts once it is", function()
		for _, save in ipairs(STARTUP_SAVES) do
			local receipt, released = { id = "receipt" }, false
			fixture.with_bridge(function(world)
				save.prepare(world)
				world.answer("config.save_user_config", false, "unverified", receipt)
				world.on["receipt.settle_publication"] = function(file) return file == receipt and released end
			end, function(engine, world)
				assert_refused(world, "startup publication cleanup")
				helpers.assert_eq(world.logged(save.level, save.retained), 1, save.label)
				helpers.assert_eq(world.logged(save.level, save.unsaved), 0, "the file may have been written")
				helpers.assert_eq(engine.has_pending_settings_save(), true)
				world.forget()
				helpers.assert_eq(world.boot(), false, "the same file is still held")
				helpers.assert_eq(world.logged("error", "Karabiner initialization refused", save.label), 1)
				helpers.assert_eq(world.count("config.load_user_config"), 0, "nothing is read before it settles")
				released = true
				world.settings, world.settings_status = fixture.saved_settings(), "loaded"
				helpers.assert_eq(world.boot(), true, "releasing the exact file is enough")
				helpers.assert_eq(engine.has_pending_settings_save(), false)
				helpers.assert_eq(world.count("receipt.restore"), 0, "the user's file is never rewound")
			end)
		end
	end)
end)
