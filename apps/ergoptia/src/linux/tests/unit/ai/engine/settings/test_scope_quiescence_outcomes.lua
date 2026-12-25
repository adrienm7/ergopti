--- tests/unit/ai/engine/settings/test_scope_quiescence_outcomes.lua

--- ==============================================================================
--- MODULE: AI Preference Scope, Work That Will Not Stop
--- DESCRIPTION:
--- While the running prediction cannot be cancelled the scope neither applies
--- nor reverts, and the log says how each application ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

local LOGGER = "core.logger.engine.shim"
local TAG = "ai.engine.scope "
local OWNERS = { "settings", "trigger_settings", "display_settings", "navigation_settings",
	"profile_settings", "agent_settings", "profiles" }

--- Readers that accept every phase and report the status of the source they read.
local function readers(world)
	for _, name in ipairs(OWNERS) do
		package.loaded["ai.engine.settings." .. name] = {
			configuration_snapshot = function() return {} end,
			restore_configuration = function() return true end,
			reload_configuration = function()
				local _, source = require("ai.engine.preferences").get_many({ "llm.enabled" })
				world.status = source.status
				return true
			end,
			is_enabled = function() return true end,
		}
	end
end

local function recorder(world)
	local logger = setmetatable({}, { __index = function() return function() end end })
	for _, level in ipairs({ "start", "success", "error", "warn" }) do
		logger[level] = function(tag, format, ...)
			world.lines[#world.lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...)
		end
	end
	return logger
end

local function with_scope(body)
	Sandbox.with_config("[llm]\nenabled = true\n", function(path)
		local names = { "settings.engine.paths", "ai.engine.preferences", "ai.engine.scope",
			"ai.engine.prediction.engine", LOGGER }
		for _, name in ipairs(OWNERS) do names[#names + 1] = "ai.engine.settings." .. name end
		local saved = {}
		for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], nil end
		local world = { lines = {}, quiescent = true, backups = {} }
		local ok, err = pcall(function()
			package.loaded[LOGGER] = recorder(world)
			package.loaded["settings.engine.paths"] = { config = function() return path end }
			package.loaded["ai.engine.prediction.engine"] = {
				quiesce_configuration = function() return world.quiescent end,
				acquire_configuration = function() return true end,
				release_configuration = function() return true end,
				configuration_snapshot = function() return {} end,
				apply_configuration = function() return true end,
			}
			readers(world)
			world.path = path
			world.scope = require("ai.engine.scope")
			body(world)
		end)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		os.execute("rm -f '" .. path .. "'.llm-*.bak '" .. path .. ".scope-backup'")
		if not ok then error(err, 0) end
	end)
end

local function owner(world)
	return world.scope.new({ path = world.path, backup_path = world.path .. ".scope-backup" })
end

helpers.describe("Linux AI scope with work that will not stop", function()
	helpers.it("does not apply", function()
		with_scope(function(world)
			world.quiescent = false
			local ok, detail = owner(world).apply("clear")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail, "AI work cancellation remains pending")
		end)
	end)

	helpers.it("does not revert what it applied", function()
		with_scope(function(world)
			local scope = owner(world)
			helpers.assert_eq(scope.apply("clear"), true)
			helpers.assert_eq(world.status, "ok", "the readers read a present candidate")
			world.quiescent = false
			local ok, detail = scope.revert()
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail, "AI work cancellation remains pending")
		end)
	end)

	helpers.it("says how an application started and ended", function()
		with_scope(function(world)
			helpers.assert_eq(world.scope.apply("clear"), true)
			helpers.assert_eq(world.lines, {
				"start " .. TAG .. "AI preference scope clear started.",
				"success " .. TAG .. "AI preference scope clear completed.",
			})
		end)
	end)

	helpers.it("says why an application was refused", function()
		with_scope(function(world)
			world.quiescent = false
			helpers.assert_eq(world.scope.apply("recommended"), false)
			helpers.assert_eq(world.lines[2],
				"error " .. TAG .. "AI preference scope recommended refused: AI work cancellation remains pending.")
		end)
	end)
end)
