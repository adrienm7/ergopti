--- tests/support/menu/picker_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Application Picker Mutation Fixture
--- DESCRIPTION:
--- A fresh apps/engine/picker.lua over recording ports, and the steps the
--- picker mutation suites share.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = { "apps.engine.picker", "core.process.adapters.shell_runner", "core.fs.adapters.file_system",
	"core.timing.engine.deferred_work", "core.logger.engine.logger", "core.i18n.engine.i18n",
	"platform.focus.window_manager" }

--- Replaces the logger, translator, file, process, timer and window ports.
--- @param world table Recording world of one scenario.
local function install_ports(world)
	local logger = {}
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(scope, text, ...)
			world.lines[#world.lines + 1] = { level, scope, string.format(text, ...) }
			if world.on_log then world.on_log(level, string.format(text, ...)) end
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key)
		if key == "app_picker.exclude_current" then return "Exclude {app} ({app})" end
		return "t:" .. key
	end }
	package.loaded["core.fs.adapters.file_system"] = { directory_status = function(path)
		local status = world.statuses[path]
		if status == nil then status = "present" end
		return status, "detail of " .. path
	end }
	package.loaded["core.process.adapters.shell_runner"] = { spawn = function(bin, args, done)
		local spawn = { bin = bin, args = args, done = done }
		world.spawns[#world.spawns + 1] = spawn
		return { start = function()
			if world.on_start then world.on_start(done) end
			if world.start_raises then error("spawn broke") end
			return world.started
		end }
	end }
	package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, fn, label)
		world.deferred[#world.deferred + 1] = { delay = delay, fn = fn, label = label }
		if world.defer_raises then error("timer broke") end
		if world.defer_result ~= nil then return world.defer_result end
		return true
	end }
	package.loaded["platform.focus.window_manager"] = { own_pid = function() return world.own_pid end }
end

--- Installs the native hs double.
--- @param world table Recording world of one scenario.
local function install_hs(world)
	_G.hs = {
		timer = { absoluteTime = function()
			world.clock = world.clock + 2500000
			return world.clock
		end },
		application = {
			frontmostApplication = function() return world.front end,
			infoForBundlePath = function(path) return world.plists[path] end,
		},
		image = { imageFromAppBundle = function(bundle)
			world.icon_requests[#world.icon_requests + 1] = bundle or "<none>"
			local icon = world.icons[bundle]
			if icon == "raise" then error("no image") end
			return icon
		end },
		styledtext = { new = function(text, style) return { text = text, style = style } end },
		chooser = { new = function(callback)
			if world.construct then return world.construct(callback) end
			local chooser = { callback = callback, deleted = 0, calls = {} }
			function chooser:placeholderText(text) self.calls[#self.calls + 1] = { "placeholder", text }; return self end
			function chooser:choices(rows) self.calls[#self.calls + 1] = { "choices", rows }; return self end
			function chooser:bgDark(flag) self.calls[#self.calls + 1] = { "dark", flag }; return self end
			function chooser:show()
				self.calls[#self.calls + 1] = { "show" }
				if world.on_show then return world.on_show(self) end
				return self
			end
			function chooser:delete()
				self.deleted = self.deleted + 1
				if world.on_delete then world.on_delete(self) end
			end
			world.choosers[#world.choosers + 1] = chooser
			return chooser
		end },
	}
end

--- Runs a scenario against a fresh picker over recording ports.
--- @param scenario function fn(picker, world)
function M.with_picker(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local original_hs, original_getenv, original_time = rawget(_G, "hs"), os.getenv, os.time
		local world = { lines = {}, spawns = {}, statuses = {}, choosers = {}, deferred = {}, styled = {},
			icons = {}, plists = {}, now = 1000, home = "/Users/t", started = true, own_pid = 77, front = nil,
			clock = 0, changes = {}, icon_requests = {} }
		os.time = function() return world.now end
		os.getenv = function(key)
			if key == "HOME" then return world.home end
			return original_getenv(key)
		end
		install_ports(world)
		install_hs(world)
		local ok, failure = xpcall(function()
			scenario(require("apps.engine.picker"), world)
		end, debug.traceback)
		_G.hs, os.getenv, os.time = original_hs, original_getenv, original_time
		if not ok then error(failure, 0) end
	end)
end

--- Messages of one level.
function M.messages(world, level)
	local out = {}
	for _, line in ipairs(world.lines) do
		if line[1] == level then out[#out + 1] = line[3] end
	end
	return out
end

--- Starts one discovery and collects its deliveries.
function M.discover(picker)
	local results = {}
	picker.discover_apps(function(choices, success) results[#results + 1] = { choices = choices, success = success } end)
	return results
end

--- Builds the picker menu and returns its rows.
function M.build(picker, world, apps, placeholder)
	return picker.build_menu(apps, function(new_apps) world.changes[#world.changes + 1] = new_apps end, placeholder)
end

--- The row whose label is the given key.
local function row_labelled(rows, label)
	for _, row in ipairs(rows) do
		if row.label == label then return row end
	end
	error("no row labelled " .. label)
end

--- Clicks "add another application".
function M.add(rows) row_labelled(rows, "t:app_picker.add_another_app").action() end

--- Completes a scan with the given bundle paths.
function M.finish(world, index, ...)
	local out = ""
	for _, path in ipairs({ ... }) do out = out .. path .. "\0" end
	world.spawns[index or #world.spawns].done(0, out)
end

return M
