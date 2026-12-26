--- tests/support/ai/models_mutation/downloads/mlx_download_world.lua

--- ==============================================================================
--- MODULE: MLX Download Journaled World
--- DESCRIPTION:
--- Runs the MLX downloader against port fakes that write every effect, in order,
--- to one journal: native tasks, timers, files, signals, window, notifications,
--- menubar icon, log lines and terminal callbacks.
---
--- FEATURES & RATIONALE:
--- 1. One ordered journal: an effect that is lost, doubled, reordered or given
---    another argument changes the text a test compares.
--- 2. One fault hook per event: a test names the journaled event to refuse,
---    raise or re-enter there, so each error path starts at its real boundary.
--- 3. The timer and task fakes keep the contracts of their adapters: a handle
---    lives while handle.timer is set, and only a settled stop clears it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json    = require("core.text.engine.json")
local Manager = require("tests.support.ai.models_mutation.downloads.mlx_download_manager")
local Natives = require("tests.support.ai.models_mutation.downloads.mlx_download_natives")
local Ports   = require("tests.support.ai.models_mutation.downloads.mlx_download_ports")
local State   = require("tests.support.ai.models_mutation.downloads.mlx_download_state")

local M = {}

local MODULE = "ai.ui.menu.models.manager_mlx_download"
local MODULES = {
	"ai.engine.api.network_env",
	"ai.engine.api.opaque_network_admission",
	"ai.ui.menu.models.manager_mlx_repo",
	MODULE,
	"core.events.timer_scheduler",
	"core.fs.adapters.file_system",
	"core.fs.adapters.json_codec",
	"core.i18n.engine.i18n",
	"core.logger.engine.logger",
	"core.process.adapters.task_lifecycle",
	"core.ui.engine.notifications",
	"updater.ui.download_window",
}

M.SESSION = Manager.SESSION
M.LOG = Manager.LOG
M.EXIT = Manager.EXIT
M.PY = Manager.PY
--- Launcher script of the first download.
M.SH = "/tmp/hs_mlx_dl_4321.sh"

--- Refuses a timer the way the scheduler does: a settled handle, not committed.
--- @param handle table
--- @return table handle
--- @return boolean committed
function M.refuse_timer(handle)
	handle.timer = nil
	return handle, false
end

--- Answers a shell command with one exit code.
--- @param code number
--- @return function hook
function M.exits(code)
	return function() return nil, "exit", code end
end

--- Checks that a journal ends its caller once, for one reason, and tells the user
--- that they canceled only when they did.
--- @param journal string Journal text.
--- @param reason string
--- @param label string|nil Case under test.
function M.assert_ended(journal, reason, label)
	local reasons = {}
	for line in journal:gmatch("[^\n]+") do
		reasons[#reasons + 1] = line:match("^cancelled (.*)$") or line:match("^terminal false | (.*)$")
	end
	helpers.assert_eq(table.concat(reasons, ", "), reason, label)
	if reason ~= "user_cancelled" then
		helpers.assert_nil(journal:match("notify <mlx.download_cancelled>"), label)
	end
end

--- Makes a terminated task stop at once.
--- @param world table
--- @param kind string|nil launcher, or tail when absent.
function M.stops(world, kind)
	kind = kind or "tail"
	world.on["task terminate " .. kind] = function()
		world.task(kind).running = false
		return true
	end
end

--- Builds a catalogue that lists the downloaded model second, with requirements.
--- @param requirements table|nil
--- @return table presets
local function catalogue(requirements)
	return { {}, { families = { {}, { models = {
		{ name = "Other", hardware_requirements = { mlx = { download_gb = 7 } } },
		{ name = "Model B", hardware_requirements = requirements },
		{ name = "Model B", hardware_requirements = { mlx = { download_gb = 8 } } },
	} } } } }
end

--- Checks the size estimate a progress takes from the model's catalogue entry.
--- @param first_update function Returns the first window update of a one-gigabyte
---   chunk under one catalogue.
function M.assert_catalogue_estimates(first_update)
	helpers.assert_contains(first_update(catalogue({ mlx = { download_gb = 2.5, ram_gb = 9 } })),
		"window update 40 | 1000000000 | 2500000000 | ")
	helpers.assert_contains(first_update(catalogue({ mlx = { ram_gb = 16 } })),
		"window update 45 | 1000000000 | 2240000000 | ", "without a size, 14 % of the memory need")
	local unknown = "window update 0 | 1000000000 | 0 | __BYTES__:1000000000\n | nil"
	helpers.assert_eq(first_update(catalogue({ mlx = { ram_gb = "16" } })), unknown)
	helpers.assert_eq(first_update(catalogue({ mlx = {} })), unknown)
	helpers.assert_eq(first_update(catalogue({})), unknown)
	helpers.assert_eq(first_update(catalogue(nil)), unknown)
	helpers.assert_eq(first_update({}), unknown, "an unknown model has no percentage")
end

--- Makes the next require load the downloader as if it were installed elsewhere.
--- @param path string Installed path of the module file.
local function preload_from(path)
	local handle = assert(io.open(helpers.driver_root() .. MODULE:gsub("%.", "/") .. ".lua", "rb"))
	local source = handle:read("*a")
	handle:close()
	package.preload[MODULE] = assert(load(source, "@" .. path))
end

--- Runs one test over a fresh downloader, then restores every replaced native.
--- @param plan table {
---   active_tasks = false for a manager without the shared task table,
---   lifecycle = true to pass a requirement lifecycle,
---   login = false, server = false, window = false to leave that collaborator out,
---   installed_path = path the module file is loaded from,
---   presets = model catalogue, python = interpreter path }.
--- @param callback function Receives the world.
function M.run(plan, callback)
	local world = State.new(plan)
	local natives = Natives.build(world)
	local saved = { hs = _G.hs, open = io.open, execute = os.execute, remove = os.remove,
		rename = os.rename, time = os.time, random = math.random }
	local function install(from)
		io.open, os.execute, os.remove = from.open, from.execute, from.remove
		os.rename, os.time, math.random = from.rename, from.time, from.random
	end
	local globals = {}
	for name in pairs(_G) do globals[name] = true end
	local ok, detail = xpcall(function()
		helpers.with_fresh_modules(MODULES, function()
			_G.hs = { json = { encode = function(value)
				return world.answer("encode", Json.encode(value))
			end } }
			for name, module in pairs(Ports.build(world)) do package.loaded[name] = module end
			if plan.window == false then
				package.preload["updater.ui.download_window"] = function() error("no window here", 0) end
			end
			if plan.installed_path then preload_from(plan.installed_path) end
			install(natives)
			Manager.attach(world)
			callback(world)
			for name in pairs(_G) do
				helpers.assert_eq(globals[name], true, "the downloader leaves no global behind: " .. tostring(name))
			end
		end)
	end, debug.traceback)
	package.preload["updater.ui.download_window"] = nil
	package.preload[MODULE] = nil
	install(saved)
	_G.hs = saved.hs
	if not ok then error(detail, 0) end
end

return M
