--- tests/support/settings/script_scope_fixture.lua

--- ==============================================================================
--- MODULE: Direct Script Scope Fixture
--- DESCRIPTION:
--- The script scope module over doubles of each neighbour, recorded at its module
--- boundary.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local TARGET = "settings.engine.scope.script_scope"
local ALIASES = {
	["script.locale"] = { "i18n_locale", "core.i18n.engine.i18n" },
	["script.log_level"] = { "log_level", "core.logger.engine.logger" },
	["script.show_error_dialog"] = { "script.show_error_dialog", "diagnostics.ui.error_dialog" },
	["script.reading_font"] = { "script.reading_font", "core.ui.engine.webview.reading_font" },
	["script.reading_spacing"] = { "script.reading_spacing", "core.ui.engine.webview.reading_spacing" },
	["script.confirm_quit"] = { "script.confirm_quit", "core.lifecycle.engine.shutdown.quit_confirmation" },
	["script.dock_icon_with_windows"] = { "script.dock_icon_with_windows", "core.ui.engine.dock_icon" },
}
local OWNED = {
	TARGET, "menu.engine.manifest_reader", "settings.engine.scope.script_scope_runtime",
	"settings.engine.scope.transaction", "settings.engine.scope.fenced_transaction",
	"settings.engine.scope.script_config_authority", "settings.engine.paths", "core.fs.adapters.file_system",
	"core.fs.adapters.storage", "settings.ui.menu.scoped_preferences", "settings.engine.migration.migrate",
}
for _, owner in pairs(ALIASES) do OWNED[#OWNED + 1] = owner[2] end

--- Registers a double under a module name.
local function double(name, module)
	package.loaded[name] = module
	return module
end

--- The native owners, the settings ports and the configured-row authority.
local function double_neighbours(f)
	for _, owner in pairs(ALIASES) do double(owner[2], { module = owner[2] }) end
	f.manifest = double("menu.engine.manifest_reader", { name = "manifest" })
	f.files = double("core.fs.adapters.file_system", { name = "files" })
	f.storage = double("core.fs.adapters.storage", { name = "storage" })
	double("settings.engine.paths", { get = function(key) return "path of " .. key end })
	double("settings.engine.migration.migrate", { read_only_reason = function(path)
		f.asked = path
		return f.read_only
	end })
	f.authority = double("settings.engine.scope.script_config_authority", {})
	for _, name in ipairs({ "adopt", "rewrite_owned", "rewrite_logged", "restore_rewrite", "verify_rewrite" }) do
		f.authority[name] = function(...)
			f.asked = table.pack(...)
			return name .. " answer", name .. " detail"
		end
	end
end

--- The runtime, the transaction, the primary owner and the fence.
local function double_composition(f, record)
	f.runtime = { manifest = { name = "runtime manifest" }, fences = { "fence" }, forget = function()
		record("forget")
		return f.forget_answer
	end }
	double("settings.engine.scope.script_scope_runtime", { new = function(options)
		f.runtime_options = options
		return f.runtime
	end })
	f.transaction = {
		pending = function() return f.transaction_pending == true end,
		committed = function() return f.transaction_committed == true end,
	}
	double("settings.engine.scope.transaction", { new = function(request)
		f.request = request
		return f.transaction
	end })
end

--- The menu preferences owner and the fence around it.
local function double_menu(f, record)
	f.primary = {
		apply = function(mode) record("apply " .. mode); return "applied", "apply detail" end,
		revert = function() return "reverted" end, pending = function() return "primary pending" end,
		retry_restore = function() return "retried" end, release = function() record("primary release") end,
	}
	double("settings.ui.menu.scoped_preferences", { new = function(ports)
		f.ports = ports
		return f.primary
	end })
	double("settings.engine.scope.fenced_transaction", { new = function(options)
		f.fenced = options
		return { name = "owner", release = function()
			record("fenced release")
			return f.release_answer
		end }
	end })
end

--- Runs one case over recorded neighbours.
local function with_scope(body)
	helpers.with_fresh_modules(OWNED, function()
		local f = { log = {} }
		local function record(name) f.log[#f.log + 1] = name end
		double_neighbours(f)
		double_composition(f, record)
		double_menu(f, record)
		f.scope = require(TARGET)
		f.options = { path = "config", files = "menu files", storage_backup_path = function() return "backup" end }
		body(f)
	end)
end

M.ALIASES = ALIASES
M.with_scope = with_scope

return M
