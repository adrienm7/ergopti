--- tests/support/settings/scoped_preferences_fixture.lua

--- ==============================================================================
--- MODULE: Scoped Preferences Fixture
--- DESCRIPTION:
--- A fresh scoped-preferences module over recording ports, and its fully wired
--- options.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = { "settings.ui.menu.scoped_preferences", "core.logger.engine.logger",
	"menu.engine.manifest_reader", "settings.engine.scope.transaction" }

local PATH = "/cfg/config.toml"

--- Runs a scenario against a fresh module over recording ports.
--- @param scenario function fn(module, world)
local function with_module(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local world = { lines = {}, log = {}, admissions = {}, built = {}, manifest = { manifest = true } }
		package.loaded["core.logger.engine.logger"] = { warn = function(scope, text, ...)
			world.lines[#world.lines + 1] = { scope, string.format(text, ...) }
		end }
		package.loaded["menu.engine.manifest_reader"] = world.manifest
		package.loaded["settings.engine.scope.transaction"] = { new = function(options)
			world.default_factory_options = options
			return { apply = function() return true, "default" end, pending = function() return false end }
		end }
		scenario(require("settings.ui.menu.scoped_preferences"), world)
	end)
end

--- Builds a fully wired options table over call logs.
--- @param world table
local function make_options(world)
	local function log(...) world.log[#world.log + 1] = { ... } end
	world.answers = { runtime_apply = true, runtime_restore = true, replace_source = true, cp_replace = true,
		cp_restore = true, readopt = true, admit = true }
	local answers = world.answers
	local state = { live = true }
	world.state = state
	world.baseline = { status = "ok", content = "old" }
	world.native = { native = true }
	world.transaction = { pending_value = false, retry_value = true, apply_result = { true, "applied" },
		revert_result = { true }, released = 0 }
	local tx = world.transaction
	tx.apply = function(scope, mode)
		log("apply", scope, mode)
		if tx.on_apply then tx.on_apply(world.built[#world.built]) end
		return tx.apply_result[1], tx.apply_result[2]
	end
	tx.pending = function() return tx.pending_value end
	tx.retry_restore = function() log("retry"); return tx.retry_value end
	tx.revert = function() log("revert"); return tx.revert_result[1], tx.revert_result[2] end
	tx.release = function() tx.released = tx.released + 1 end
	return {
		scope = "gestures", path = PATH, files = { "files" },
		state = state,
		preferences = {
			source_snapshot = function(path) log("source_snapshot", path); return world.baseline end,
			replace_source = function(path, from, to) log("replace_source", path, from, to); return answers.replace_source end,
		},
		checkpoint = {
			capture = function() log("cp_capture"); return { cp = 1 } end,
			replace = function(expected, next_state, next_preferences)
				log("cp_replace", expected, next_state, next_preferences)
				return answers.cp_replace, { cp = 2 }
			end,
			restore = function(staged, prior) log("cp_restore", staged, prior); return answers.cp_restore end,
		},
		runtime = {
			capture = function(updates, source) log("rt_capture", updates, source); return world.native end,
			apply = function(decoded, updates) log("rt_apply", decoded, updates); return answers.runtime_apply end,
			restore = function(native) log("rt_restore", native); return answers.runtime_restore end,
		},
		demotions = {
			release_feature = function(feature, keys) log("release_feature", feature, keys); return { "demoted" } end,
			readopt = function(demoted) log("readopt", demoted); return answers.readopt end,
		},
		admission = function(label, fn, claim)
			world.admissions[#world.admissions + 1] = { label = label, claim = claim }
			if answers.admit == true then return fn() end
			return answers.admit
		end,
		backup_path = function() return "/cfg/backup.toml" end,
		capture_preferences = function() return { captured = true } end,
		transaction_factory = function(options)
			world.built[#world.built + 1] = options
			return tx
		end,
	}
end

--- Names of the logged port calls.
local function names(world)
	local out = {}
	for _, entry in ipairs(world.log) do out[#out + 1] = entry[1] end
	return out
end

M.PATH = PATH
M.with_module = with_module
M.make_options = make_options
M.names = names

return M
