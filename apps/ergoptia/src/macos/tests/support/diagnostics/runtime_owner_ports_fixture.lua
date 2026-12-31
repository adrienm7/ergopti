--- tests/support/diagnostics/runtime_owner_ports_fixture.lua

--- ==============================================================================
--- MODULE: Owned Runtime Ports Fixture
--- DESCRIPTION:
--- Loads diagnostics/adapters/runtime_owner_ports.lua over recording fakes, a
--- modelled file system and a chosen runtime manifest.
--- ==============================================================================

local helpers = require("tests.helpers")
local swapped = require("tests.support.diagnostics.swapped_fields")

local M = {}

local TARGET = "diagnostics.adapters.runtime_owner_ports"
local ENV = require("core.text._generated.identifiers").field_report.environment
local PATHS = { ARTIFACT_HOME = "~/art", CLOSED_OTHER_MARKER = "~/cfg/closed", INSTALL_JOURNAL = "~/art/journal",
	RUNTIME_DIR = "/lib/current", FORMER_DIRS = { "/lib/former", "/lib/older" } }

M.MANIFEST = {
	runtime = { version = "1.2.3", sha256 = "abc" },
	virtual_hid_device = { marker = "vhid" },
}

--- Loads the module over fakes.
--- @param options table { fakes, manifest (table|false|"raise"), env, dev }.
--- @param body function fn(module, world).
function M.with_module(options, body)
	local world = { errors = {}, warnings = {}, execs = {}, reporters = {}, files = {}, deleted = {},
		written = {}, prepared = {}, reloads = 0, opened = {}, notices = {}, dofiles = {} }
	local logger = helpers.make_logger_stub()
	logger.error = function(_, format, ...) world.errors[#world.errors + 1] = string.format(format, ...) end
	logger.warn = function(_, format, ...) world.warnings[#world.warnings + 1] = string.format(format, ...) end
	local fs = {
		expand_path = function(path) return (path:gsub("^~", "/home/u")) end,
		exists = function(path) return world.files[path] ~= nil end,
		read = function(path) local v = world.files[path]; return v ~= true and v or nil end,
		write = function(path, content) world.written[#world.written + 1] = { path, content }; return world.write_result end,
		prepare_parent_for_create = function(path) world.prepared[#world.prepared + 1] = path; return world.prepare_result end,
		delete = function(path) world.deleted[#world.deleted + 1] = path; return world.delete_result end,
	}
	world.write_result, world.prepare_result, world.delete_result = true, true, true
	local all = {
		["core.logger.engine.logger"] = logger,
		["core.fs.adapters.file_system"] = fs,
		["diagnostics.adapters.field_check_ports"] = { exec = function(...) world.execs[#world.execs + 1] = { ... } end },
		["keyboard.adapters.karabiner.ke_paths"] = { OWNED = PATHS },
		["core.lifecycle.engine.dev_source"] = { is_active = function() return options.dev == true end },
		["core.i18n.engine.i18n"] = { get = function(key) return "text:" .. key end },
		["core.ui.engine.notifications"] = { notify = function(...) world.notices[#world.notices + 1] = { ... } end },
		["keyboard.engine.runtime.install_progress"] = { reporter = function(origin, retry)
			local item = { origin = origin, retry = retry }
			world.reporters[#world.reporters + 1] = item
			return item
		end },
		["ai.ui.owned_runtime_install"] = { OUTCOME = { RUNNING = "running", FAILED = "failed" } },
	}
	for name, fake in pairs(options.fakes or {}) do all[name] = fake end
	local names = { TARGET }
	for name in pairs(all) do names[#names + 1] = name end
	local manifest = options.manifest
	if manifest == nil then manifest = M.MANIFEST end
	local real_dofile, real_getenv = dofile, os.getenv
	helpers.with_stub_scope(names, function()
		for name, fake in pairs(all) do package.loaded[name] = fake end
		swapped(_G, { dofile = function(path)
			if not path:match("/remap%-runtime/manifest%.lua$") then return real_dofile(path) end
			world.dofiles[#world.dofiles + 1] = path
			if manifest == "raise" then error("unreadable") end
			return manifest
		end }, function()
			swapped(os, { getenv = function(name)
				if name == ENV then return options.env end
				return real_getenv(name)
			end }, function()
				swapped(hs, { reload = function() world.reloads = world.reloads + 1 end,
					urlevent = { openURL = function(url) world.opened[#world.opened + 1] = url; return "opened" end },
					timer = { absoluteTime = function() return 2500000000 end } }, function()
					body(require(TARGET), world)
				end)
			end)
		end)
	end)
end

--- Manifest readers that answer the fields of the manifest they are given.
--- @return table
function M.manifest_fake()
	return {
		unpinned = function(m) return m.missing end,
		virtual_hid_version = function(m) return m.pkg end,
		virtual_hid_extension_version = function(m) return m.ext end,
		pinned = function(m) return m.pinned, m.why end,
	}
end

return M
