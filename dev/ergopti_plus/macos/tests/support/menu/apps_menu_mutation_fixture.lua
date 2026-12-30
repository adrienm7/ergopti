--- tests/support/menu/apps_menu_mutation_fixture.lua

--- ==============================================================================
--- MODULE: Applications Menu Mutation Fixture
--- DESCRIPTION:
--- A fresh apps/ui/menu/apps.lua per scenario over recording ports: logger,
--- declaration, directory listing, native tasks and the Hammerspoon host.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local MODULES = { "apps.ui.menu.apps", "core.logger.engine.logger", "core.fs.engine.paths",
	"core.i18n.engine.i18n", "menu.engine.manifest_menu", "core.process.adapters.task_lifecycle",
	"core.fs.engine.dir", "apps.ui.cloner_python_offer", "ai.engine.bootstrap.managed_pyobjc",
	"platform.focus.running_application", "core.events.timer_scheduler" }

local APPS = "/drv/apps"
M.SCOPE, M.APPS = "menu_apps", APPS

--- A plain copy of the declaration the menu admits.
function M.declaration()
	return {
		top_level = { { id = "other", type = "row" }, { id = "apps", type = "group", i18n = "menu.apps.title" } },
		apps_menu = { { id = "apps_installed", type = "provider" } },
		apps_empty_rows = { { id = "none", i18n = "menu.apps.none" } },
	}
end

local function install_logger(world)
	local logger = {}
	for _, level in ipairs({ "warn", "trace", "done", "info", "error", "debug" }) do
		logger[level] = function(scope, text, ...)
			world.lines[#world.lines + 1] = { level, scope, string.format(text, ...) }
			if world.on_log then world.on_log(level) end
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.fs.engine.paths"] = { shared = function(rel)
		world.shared_rel = rel
		return world.locales_dir
	end }
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return "t:" .. key end,
		get_locale = function() return world.locale end,
	}
end

local function install_manifest(world)
	local manifest = {}
	manifest.get_root = function() return world.root end
	manifest.group_row = function(section, id, rows, extra)
		world.group_rows[#world.group_rows + 1] = { section, id, rows, extra }
		if world.group_row then return world.group_row(section, id, rows) end
		return { title = id, submenu = rows }
	end
	manifest.build = function(...)
		local args = table.pack(...)
		world.builds[#world.builds + 1] = args
		if world.build then return world.build(args) end
		return { provided = args[6].apps_installed() }
	end
	manifest.template_rows = function(name)
		world.templates[#world.templates + 1] = name
		return world.template
	end
	package.loaded["menu.engine.manifest_menu"] = manifest
	world.manifest = manifest
end

local function install_process(world)
	package.loaded["core.fs.engine.dir"] = { try_entries_quiet = function(dir)
		world.scans[#world.scans + 1] = dir
		local entries = world.dirs[dir]
		if entries == nil then return nil, false end
		if entries == "partial" then return { "x.app" }, false end
		return entries, true
	end }
	package.loaded["core.process.adapters.task_lifecycle"] = {
		native = function(label, path, done, stream, arguments)
			if world.no_task then return nil end
			local task = { label = label, path = path, done = done, stream = stream, arguments = arguments }
			function task:isRunning()
				if world.is_running == "raise" then error("cannot inspect") end
				return world.is_running
			end
			world.tasks[#world.tasks + 1] = task
			return task
		end,
		start = function(task, label)
			world.started = { task, label }
			return world.start_result
		end,
		terminate = function(task, label) world.terminated[#world.terminated + 1] = { task, label } end,
	}
	package.loaded["apps.ui.cloner_python_offer"] = { open = function(owner, launch)
		world.offers[#world.offers + 1] = { owner, launch }
		return "offered"
	end }
	package.loaded["ai.engine.bootstrap.managed_pyobjc"] = { default = function() return "pyobjc-owner" end }
	package.loaded["platform.focus.running_application"] = { all = function() return world.running end }
	package.loaded["core.events.timer_scheduler"] = { after = function(seconds, fn)
		world.after[#world.after + 1] = { seconds, fn }
	end }
end

local function install_canvas(world)
	return { new = function(frame)
		if world.no_canvas then return nil end
		local canvas = { frame = frame, deleted = 0, elements = {} }
		function canvas:appendElements(element)
			self.elements[#self.elements + 1] = element
			if world.on_render then world.on_render() end
		end
		function canvas:imageFromCanvas()
			if world.render_raises then error("render broke") end
			return "sized:" .. self.elements[1].image
		end
		function canvas:delete()
			if world.on_delete then world.on_delete(self) end
			if world.delete_raises then error("delete broke") end
			self.deleted = self.deleted + 1
		end
		world.canvases[#world.canvases + 1] = canvas
		return canvas
	end }
end

local function install_host(world)
	_G.hs = {
		configdir = "/conf/",
		fs = { attributes = function(path)
			world.stats = path
			if world.attributes_raise then error("stat broke") end
			return world.attributes[path]
		end },
		application = { infoForBundlePath = function(path) return world.plists[path] end },
		image = { imageFromPath = function(path)
			world.image_calls = (world.image_calls or 0) + 1
			world.loaded[#world.loaded + 1] = path
			if world.images[path] == "raise" then error("decode broke") end
			return world.images[path]
		end },
		canvas = install_canvas(world),
		host = { locale = { current = function() return world.host_locale end } },
	}
	world.attributes[APPS] = { mode = "directory" }
	world.dirs[APPS] = {}
end

--- Runs a scenario against a fresh menu over recording ports.
--- @param scenario function fn(menu, world, ctx)
function M.with_menu(scenario)
	helpers.with_fresh_modules(MODULES, function()
		local original_hs = rawget(_G, "hs")
		local world = { lines = {}, root = M.declaration(), dirs = {}, plists = {}, images = {}, attributes = {},
			scans = {}, loaded = {}, canvases = {}, group_rows = {}, builds = {}, templates = {}, tasks = {},
			terminated = {}, after = {}, running = {}, offers = {}, locale = "de", host_locale = "it_IT",
			start_result = true, locales_dir = "/shared/locales", template = {} }
		install_logger(world)
		install_manifest(world)
		install_process(world)
		install_host(world)
		local ok, failure = xpcall(function()
			scenario(require("apps.ui.menu.apps"), world, { base_dir = "/drv//" })
		end, debug.traceback)
		_G.hs = original_hs
		if not ok then error(failure, 0) end
	end)
end

--- Declares bundles in the scanned folder.
function M.bundles(world, ...)
	world.dirs[APPS] = { ... }
end

--- Messages of one level.
function M.messages(world, level)
	local out = {}
	for _, line in ipairs(world.lines) do
		if line[1] == level then out[#out + 1] = line[3] end
	end
	return out
end

--- Builds and returns the provided rows.
function M.rows_of(menu, world, ctx)
	local parent = menu.build(ctx)
	helpers.assert_true(parent ~= nil, "the menu built")
	return parent.submenu.provided
end

return M
