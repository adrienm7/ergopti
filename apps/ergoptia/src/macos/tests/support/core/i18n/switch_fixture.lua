--- tests/support/core/i18n/switch_fixture.lua

--- ==============================================================================
--- MODULE: i18n Switch Fixture
--- DESCRIPTION:
--- Doubles of everything a locale switch touches (owned storage, timer port,
--- configured row, backup files, locale backend), each call recorded in order
--- and answered from a per-case plan, so a refusal at any step can be played.
--- ==============================================================================

local helpers = require("tests.helpers")
local Reads = require("tests.support.core.i18n.reads_fixture")

local M = {}

M.levels = Reads.levels

local MODULES = {
	"core.i18n.engine.i18n", "core.logger.engine.logger", "core.fs.adapters.storage",
	"core.events.timer_scheduler", "core.i18n.engine.locale", "settings.engine.scope.script_scope",
	"settings.engine.paths", "core.fs.adapters.file_system", "core.text.engine.json",
}

--- Records one call and answers from the fixture's plan for that name.
--- @return any Planned value, or the default.
local function answer(f, name, default, ...)
	f.calls[#f.calls + 1] = { name = name, args = table.pack(...) }
	local planned = f.plan[name]
	if type(planned) == "function" then return planned(...) end
	if planned ~= nil then return planned end
	return default
end

function M.count(f, name)
	local total = 0
	for _, call in ipairs(f.calls) do if call.name == name then total = total + 1 end end
	return total
end

function M.last(f, name)
	for index = #f.calls, 1, -1 do if f.calls[index].name == name then return f.calls[index].args end end
end

function M.names(f)
	local list = {}
	for _, call in ipairs(f.calls) do list[#list + 1] = call.name end
	return list
end

--- Runs the callback of the nth timer armed.
function M.fire(f, index) f.timers[index or #f.timers].fn() end

--- The owned settings storage.
local function install_storage(f)
	f.storage = {
		get = function() return f.saved end,
		acquire_owned = function(...) return answer(f, "acquire", true, ...) end,
		capture_owned = function(...)
			f.receipt, f.cells = {}, { i18n_locale = { present = false } }
			if f.plan.capture == false then answer(f, "capture", true, ...); return nil end
			answer(f, "capture", true, ...)
			return f.receipt, f.cells
		end,
		publish_owned = function(...) return answer(f, "publish", true, ...) end,
		restore_owned = function(...) return answer(f, "restore", true, ...) end,
		release_owned = function(...) return answer(f, "release", true, ...) end,
		forget_owned = function(...) return answer(f, "forget", true, ...) end,
	}
	package.loaded["core.fs.adapters.storage"] = f.storage
end

--- The timer port; f.plan.after picks a refused or retained timer.
local function install_scheduler(f)
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, fn)
			local mode = f.plan.after
			if type(mode) == "function" then mode = mode() end
			local committed = mode == nil or mode == "delivered"
			if mode == "nil" then return nil, false end
			local handle = { delay = delay, fn = fn, committed = committed }
			-- "delivered": committed, its native timer already gone.
			if mode ~= "refused" and mode ~= "delivered" then handle.timer = {} end
			f.timers[#f.timers + 1] = handle
			return handle, committed
		end,
		cancel = function(handle)
			f.cancelled = handle
			if not handle.timer then return true end
			if answer(f, "cancel", true, handle) ~= true then return false end
			handle.timer, handle.committed = nil, false
			return true
		end,
	}
end

--- The locale backend and the configured row.
local function install_locale(f)
	f.strings, f.current = { hello = "x" }, "fr"
	package.loaded["core.i18n.engine.locale"] = {
		current_locale = function() return f.current end,
		all = function() return f.strings end,
		set_locale = function() end,
	}
	f.config_receipt = {}
	package.loaded["settings.engine.scope.script_scope"] = {
		rewrite_configured_owned = function(...)
			answer(f, "rewrite", true, ...)
			if f.plan.rewrite_refused then return false, "refused", f.config_receipt end
			return true, nil, f.config_receipt
		end,
		restore_configured_rewrite = function(...) return answer(f, "restore_config", true, ...) end,
		verify_configured_rewrite = function(...) return answer(f, "verify", true, ...) end,
	}
	package.loaded["settings.engine.paths"] = { get = function(...)
		return answer(f, "path", "/cfg/config.toml", ...)
	end }
end

--- The settings paths, the backup files and the encoder.
local function install_files(f)
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(...)
			answer(f, "read", true, ...)
			if f.plan.read then return f.plan.read[1], f.plan.read[2] end
			return f.backup_bytes, "ok"
		end,
		remove_if_unchanged = function(...)
			answer(f, "remove", true, ...)
			if f.plan.remove_refused then return false, nil, nil, f.plan.retry end
			return true
		end,
	}
	package.loaded["core.text.engine.json"] = { encode = function(value)
		answer(f, "encode", true, value)
		if f.plan.encode == false then return nil end
		f.backup_bytes = "backup-bytes"
		return f.backup_bytes
	end }
end

function M.with_i18n(body)
	helpers.with_fresh_modules(MODULES, function()
		local f = { calls = {}, plan = {}, timers = {}, saved = nil, errors = 0, reloads = 0 }
		local logger = Reads.recording_logger(f)
		local record = logger.error
		logger.error = function(...)
			f.errors = f.errors + 1
			record(...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		install_storage(f)
		install_scheduler(f)
		install_locale(f)
		install_files(f)
		local previous = rawget(_G, "hs")
		_G.hs = {
			host = { locale = { current = function() return "sv_SE" end } },
			timer = { absoluteTime = function() return 77 end },
			reload = function() f.reloads = f.reloads + 1 end,
		}
		local ok, err = xpcall(function()
			f.i18n = require("core.i18n.engine.i18n")
			f.injector = function(code) f.current = code end
			f.i18n.set_locale_injector(function(code) return f.injector(code) end)
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(err, 0) end
	end)
end

return M
