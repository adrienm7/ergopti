--- tests/unit/ai/ui/menu/root/test_model_page.lua

--- ==============================================================================
--- MODULE: AI Menu Model Page And Commands
--- DESCRIPTION:
--- The model row and the page it opens: the caption, the context the page is
--- bound to at each build, and the two commands of the submenu that reach the
--- rest of the driver, the test prediction and the restore.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Runs a case with HOME pointing at a scratch folder.
--- @param callback function Receives the folder.
local function with_home(callback)
	local home = os.tmpname()
	assert(os.remove(home))
	assert(require("luv").fs_mkdir(home, 448))
	assert(require("luv").fs_mkdir(home .. "/.huggingface", 448))
	local real_getenv = os.getenv
	os.getenv = function(name) -- luacheck: ignore 122
		if name == "HOME" then return home end
		return real_getenv(name)
	end
	local ok, failure = xpcall(callback, debug.traceback, home .. "/.huggingface/token")
	os.getenv = real_getenv -- luacheck: ignore 122
	os.remove(home .. "/.huggingface/token")
	require("luv").fs_rmdir(home .. "/.huggingface")
	require("luv").fs_rmdir(home)
	if not ok then error(failure, 0) end
end





-- ============================
-- ============================
-- ======= 1/ Model Row =======
-- ============================
-- ============================

helpers.describe("AI menu model row", function()
	helpers.it("shows the page's caption of the live model and opens the page", function()
		with_root({ state = { llm_enabled = true }, answers = {
			["switcher.get_display_model_name"] = function(name) return "shown:" .. name end } }, function(world)
			world.build()
			helpers.assert_eq(world.last("switcher.get_display_model_name")[1], "gemma")
			helpers.assert_eq(world.last("models.get_model_info")[1], "shown:gemma")
			local caption = world.last("page.caption")
			helpers.assert_true(caption[1] == world.state)
			helpers.assert_eq({ caption[2], caption[3] }, { "shown:gemma", nil })
			helpers.assert_eq(world.count("api.caption"), 0)
			helpers.assert_eq(world.order({ "page.bind", "page.refresh" }), { "page.bind", "page.refresh" })
			helpers.assert_eq(world.row("page-caption").fn(), "opened")
			helpers.assert_eq(world.count("page.open"), 1)
		end)
	end)

	helpers.it("names the active entry of the API backend", function()
		with_root({ state = { llm_backend = "api" } }, function(world)
			world.build()
			helpers.assert_eq(world.last("page.caption")[3], "api-entry")
		end)
	end)

	helpers.it("explains a thinking model under the model it describes", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			for _, case in ipairs({
				{ { emojis = "⚡ 🧠💭" }, true }, { { emojis = "🧠" }, false }, { {}, false }, { false, false },
			}) do
				world.answers["models.get_model_info"] = case[1]
				world.build()
				helpers.assert_eq(world.item.submenu[4].title, "page-caption")
				helpers.assert_eq(world.item.submenu[5].title,
					case[2] and "menu.llm.thinking_model_info" or "profile-label")
			end
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Page Context =======
-- ===============================
-- ===============================

helpers.describe("AI menu model page context", function()
	helpers.it("binds the page to this menu's owners at each build", function()
		with_root({}, function(world)
			world.build()
			local ctx = world.last("page.bind")[1]
			for key, value in pairs({ state = world.state, keymap = world.keymap, models_mgr = world.models,
				settings_mgr = world.settings, WarmupCtrl = package.loaded["ai.ui.menu.warmup_controller"],
				DEFAULT_STATE = world.menu.DEFAULT_STATE, switch_model = world.switcher.switch_model,
				disable_model = world.switcher.disable_model, save_prefs = world.deps.save_prefs,
				update_menu = world.deps.update_menu,
				get_display_model_name = world.switcher.get_display_model_name,
				reset_llm_health_status = world.menu.reset_llm_health_status,
				native_is_paused = world.script_control.is_paused }) do
				helpers.assert_true(rawequal(ctx[key], value), "wrong port: " .. key)
			end
			helpers.assert_eq(ctx.config_reason(), nil)
			world.answers["migrate.read_only_reason"] = "refused"
			world.answers["migrate.read_only_status"] = "newer"
			helpers.assert_eq(ctx.config_reason(), "menu.read_only.newer_schema")
			world.answers["paths.get"] = ""
			helpers.assert_eq(ctx.config_reason(), "menu.llm.save_unavailable")
		end)
	end)

	helpers.it("reads the pause live, and as paused when it cannot be read", function()
		with_root({}, function(world)
			world.build()
			local is_paused = world.last("page.bind")[1].is_paused
			helpers.assert_eq(is_paused(), false)
			world.paused = true
			helpers.assert_eq(is_paused(), true)
			world.answers["control.is_paused"] = "unknown"
			helpers.assert_eq(is_paused(), true)
			world.answers["control.is_paused"] = function() error(false) end
			helpers.assert_eq(is_paused(), true)
			world.script_control.is_paused = nil
			helpers.assert_eq(is_paused(), false, "the build's own pause state")
			world.deps.script_control = nil
			helpers.assert_eq(is_paused(), false)
			world.build()
			helpers.assert_eq(world.last("page.bind")[1].native_is_paused, nil)
		end)
	end)
end)

helpers.describe("AI menu model page token", function()
	helpers.it("knows whether the Hugging Face CLI holds a token", function()
		with_home(function(path)
			with_root({}, function(world)
				world.build()
				local token_set = world.last("page.bind")[1].hf_token_set
				helpers.assert_eq(token_set(), false)
				for text, expected in pairs({ ["hf_abc\n"] = true, [" \n"] = false, [""] = false,
					["\n\nhf_second_line"] = true }) do
					local file = assert(io.open(path, "w"))
					file:write(text)
					file:close()
					helpers.assert_eq(token_set(), expected)
				end
			end)
		end)
	end)

	helpers.it("holds no token without a home folder or a readable file", function()
		with_root({}, function(world)
			world.build()
			local token_set = world.last("page.bind")[1].hf_token_set
			local real_getenv, real_open = os.getenv, io.open
			local opened, closed = {}, 0
			local ok, failure = pcall(function()
				os.getenv = function() return nil end -- luacheck: ignore 122
				io.open = function(path, mode) -- luacheck: ignore 122
					opened[#opened + 1] = { path, mode }
					return { read = function(_, format) opened[#opened + 1] = format; return nil end,
						close = function() closed = closed + 1 end }
				end
				helpers.assert_eq(token_set(), false)
			end)
			os.getenv, io.open = real_getenv, real_open -- luacheck: ignore 122
			if not ok then error(failure, 0) end
			helpers.assert_eq(opened, { { "/.huggingface/token", "r" }, "*a" })
			helpers.assert_eq(closed, 1)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 3/ Submenu Commands =======
-- ===================================
-- ===================================

helpers.describe("AI menu commands", function()
	helpers.it("runs a test prediction through the keymap", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			world.build()
			local click = world.row("menu.llm.test_prediction").fn
			helpers.assert_eq(click(), "keymap.test_prediction")
			world.forget()
			world.keymap.test_prediction = nil
			helpers.assert_eq(click(), false)
			helpers.assert_eq(world.logged("error"), { "Test prediction refused: the keymap is unavailable." })
		end)
		with_root({ state = { llm_enabled = true }, prepare = function(world) world.deps.keymap = nil end },
			function(world)
				world.build()
				helpers.assert_eq(world.row("menu.llm.test_prediction").fn(), false)
			end)
	end)

	helpers.it("restores the recommended AI settings, even while paused", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			world.paused = true
			world.build()
			local click = world.row("common.restore_recommended").fn
			helpers.assert_eq(click(), true)
			helpers.assert_eq(world.last("apply_preference_scope"), { "llm", "recommended", n = 2 })
			world.answers["apply_preference_scope"] = "queued"
			helpers.assert_eq(click(), false)
			world.deps.apply_preference_scope = nil
			helpers.assert_eq(click(), false)
		end)
	end)

	helpers.it("refuses a retained restore once the file is protected", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			world.build()
			world.forget()
			world.answers["migrate.read_only_reason"] = "refused"
			helpers.assert_eq(world.row("common.restore_recommended").fn(), false)
			helpers.assert_eq(world.count("apply_preference_scope"), 0)
			helpers.assert_eq(world.logged("warn"),
				{ "AI settings restore refused: the configuration is protected from writes." })
			world.answers["migrate.read_only_reason"] = nil
			for _, path in ipairs({ "", 5 }) do
				world.answers["paths.get"] = path
				helpers.assert_eq(world.row("common.restore_recommended").fn(), false)
			end
			helpers.assert_eq(world.count("apply_preference_scope"), 0)
		end)
	end)
end)
