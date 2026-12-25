--- tests/unit/ai/ui/menu/models/test_manager_parameter_units.lua

--- ==============================================================================
--- MODULE: Model Parameter Units In The Menu
--- DESCRIPTION:
--- A count written in millions or thousands reads in billions, as on the model
--- browser page (menu-parameter-units).
--- ==============================================================================

local helpers = require("tests.helpers")

local PRESETS = {
	{ families = { { models = {
		{ name = "millions", parameters = { total = "350M" } },
		{ name = "thousands", parameters = { total = "500K", active = "250K" } },
		{ name = "billions", parameters = { total = "30.5B", active = "3B" } },
		{ name = "mixture", parameters = { total = "8x7B" } },
	} } } },
}

local STUBBED = {
	"core.logger.engine.logger", "core.ui.engine.dialog_util", "core.i18n.engine.i18n",
	"core.fs.engine.paths", "core.fs.adapters.json_codec", "core.events.timer_scheduler",
	"core.process.adapters.shell_runner", "platform.focus.running_application", "ai.engine",
	"ai.ui.menu.models.manager_mlx", "ai.ui.menu.models.manager_ollama",
	"ai.ui.menu.requirement_operation_registry", "ai.ui.menu.models.manager",
}

--- The menu's manager over the catalogue above, everything it drives left empty.
local function with_manager(body)
	local saved_hs, saved_open, saved = _G.hs, io.open, {}
	for _, name in ipairs(STUBBED) do saved[name] = package.loaded[name] end
	local ok, err = xpcall(function()
		local function quiet() return setmetatable({}, { __index = function() return function() return {} end end }) end
		for _, name in ipairs(STUBBED) do package.loaded[name] = quiet() end
		package.loaded["ai.ui.menu.models.manager"] = nil
		package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		package.loaded["core.fs.engine.paths"] = { shared_llm_path = function() return "models.json" end }
		package.loaded["core.fs.adapters.json_codec"] = { decode = function() return PRESETS end }
		io.open = function(path, mode)
			if path ~= "models.json" then return saved_open(path, mode) end
			return { read = function() return "[]" end, close = function() return true end }
		end
		_G.hs = quiet()
		body(require("ai.ui.menu.models.manager").new({}))
	end, debug.traceback)
	_G.hs, io.open = saved_hs, saved_open
	for _, name in ipairs(STUBBED) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("menu models — parameter units", function()
	helpers.it("reads millions and thousands as fractions of a billion", function()
		with_manager(function(manager)
			local function counts(name)
				local info = manager.get_model_info(name)
				return info.params, info.params_active
			end
			local total, active = counts("millions")
			helpers.assert_eq(total, 0.35)
			helpers.assert_eq(active, 0.35)
			total, active = counts("thousands")
			helpers.assert_eq(total, 0.0005)
			helpers.assert_eq(active, 0.00025)
			total, active = counts("billions")
			helpers.assert_eq(total, 30.5)
			helpers.assert_eq(active, 3)
			helpers.assert_eq(counts("mixture"), 8)
		end)
	end)
end)
