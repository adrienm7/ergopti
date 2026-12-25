--- tests/unit/diagnostics/ui/test_log_openers_behaviour.lua

--- ==============================================================================
--- MODULE: Log Openers Behaviour (macOS)
--- DESCRIPTION:
--- Exact answers and log lines of diagnostics/ui/log_openers.lua: only a true
--- from the opener counts, every refusal is logged, and an errors file that
--- cannot be classified is never reported as an empty day.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.log_openers", "core.logger.engine.logger", "settings.engine.paths",
	"core.ui.engine.notifications", "core.fs.adapters.file_system", "core.i18n.engine.i18n" }

local FOLDER, TODAY, ERRORS = "/l/", "/l/today.log", "/l/errors.log"

--- Loads the openers over scripted collaborators.
--- @param setup table { status, attributes, follow = fn, can_create, notify }
--- @param body function(openers, world)
local function with_openers(setup, body)
	helpers.with_stub_scope(MODULES, function()
		local world = { errors = {}, infos = {}, opened = {}, notified = {} }
		local logger = helpers.make_logger_stub()
		logger.logs_dir = function() return FOLDER end
		logger.today_log_path = function() return TODAY end
		logger.today_errors_path = function() return ERRORS end
		logger.error = function(module, message, ...)
			world.errors[#world.errors + 1] = module .. "|" .. string.format(message, ...)
		end
		logger.info = function(_, message, ...) world.infos[#world.infos + 1] = string.format(message, ...) end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["settings.engine.paths"] = { ensure_dir = function(path)
			world.ensured = path
			return setup.can_create
		end }
		package.loaded["core.fs.adapters.file_system"] = { path_status = function(path)
			helpers.assert_eq(path, ERRORS)
			return setup.status, setup.attributes
		end }
		package.loaded["core.ui.engine.notifications"] = { notify = function(message)
			world.notified[#world.notified + 1] = message
			return setup.notify, "denied by macOS"
		end }
		local openers = helpers.load_with_stubs("diagnostics.ui.log_openers", { fs = {
			attributes = function(path) world.followed = path; return (setup.follow or function() return nil end)() end,
		} })
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "[" .. key .. "]" end }
		package.loaded["diagnostics.ui.log_openers"] = nil
		openers = require("diagnostics.ui.log_openers")
		world.open = function(result)
			return function(target) world.opened[#world.opened + 1] = target; return result end
		end
		body(openers, world)
	end)
end

helpers.describe("log openers behaviour", function()
	for _, name in ipairs({ "open_logs_folder", "open_today_log", "open_today_errors" }) do
		helpers.it(name .. " refuses a missing opener with its reason", function()
			with_openers({ can_create = true, status = "absent", notify = true }, function(openers, world)
				local ok, err = pcall(openers[name], "not a function")
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "log openers need an asynchronous opener function")
				helpers.assert_eq(#world.notified, 0)
			end)
		end)
	end

	helpers.it("blames the caller for a missing opener", function()
		with_openers({}, function(openers)
			local ok, err = pcall(function() openers.open_today_log(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "test_log_openers_behaviour.lua:")
		end)
	end)

	helpers.it("counts only a true from the opener", function()
		with_openers({ can_create = true, status = "present", attributes = { mode = "file" } }, function(openers, world)
			for _, name in ipairs({ "open_logs_folder", "open_today_log", "open_today_errors" }) do
				helpers.assert_eq(openers[name](world.open(true)), true, name)
				helpers.assert_eq(openers[name](world.open("started")), false, name)
				helpers.assert_eq(openers[name](world.open(nil)), false, name)
			end
			helpers.assert_eq(world.opened, { FOLDER, FOLDER, FOLDER, TODAY, TODAY, TODAY, ERRORS, ERRORS, ERRORS })
			helpers.assert_eq(world.ensured, FOLDER)
		end)
	end)

	helpers.it("requires the folder to be acknowledged as created", function()
		with_openers({ can_create = "yes" }, function(openers, world)
			helpers.assert_eq(openers.open_logs_folder(world.open(true)), false)
			helpers.assert_eq(#world.opened, 0)
			helpers.assert_eq(world.errors, { "log_openers|Logs folder '/l/' could not be created; nothing opened." })
		end)
	end)

	local unreadable = {
		{ "a status error", { status = "error" } },
		{ "a present path without attributes", { status = "present", attributes = "file" } },
		{ "a present path with no attributes at all", { status = "present" } },
		{ "a directory", { status = "present", attributes = { mode = "directory" } } },
		{ "a link to a directory", { status = "present", attributes = { mode = "link" },
			follow = function() return { mode = "directory" } end } },
		{ "a link to nothing", { status = "present", attributes = { mode = "link" }, follow = function() return nil end } },
		{ "a link whose target cannot be read", { status = "present", attributes = { mode = "link" },
			follow = function() error("denied") end } },
	}
	for _, case in ipairs(unreadable) do
		helpers.it("opens nothing and announces nothing for " .. case[1], function()
			with_openers(case[2], function(openers, world)
				helpers.assert_eq(openers.open_today_errors(world.open(true)), false)
				helpers.assert_eq(#world.opened, 0)
				helpers.assert_eq(#world.notified, 0)
				helpers.assert_eq(world.errors, { "log_openers|Today's errors file could not be inspected; nothing opened." })
			end)
		end)
	end

	helpers.it("follows a link to a file", function()
		with_openers({ status = "present", attributes = { mode = "link" },
			follow = function() return { mode = "file" } end }, function(openers, world)
			helpers.assert_eq(openers.open_today_errors(world.open(true)), true)
			helpers.assert_eq(world.followed, ERRORS)
			helpers.assert_eq(world.opened, { ERRORS })
		end)
	end)
end)

helpers.describe("log openers behaviour (continued)", function()

	helpers.it("tells an empty day with the translated sentence and logs where it looked", function()
		with_openers({ status = "absent", notify = true }, function(openers, world)
			helpers.assert_eq(openers.open_today_errors(world.open(true)), true)
			helpers.assert_eq(world.notified, { "[menu.debug.no_errors_today]" })
			helpers.assert_eq(world.infos, { "No errors file for today at '/l/errors.log'; the user is told instead." })
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("logs why the empty-day notice failed", function()
		with_openers({ status = "absent", notify = "sent" }, function(openers, world)
			helpers.assert_eq(openers.open_today_errors(world.open(true)), false)
			helpers.assert_eq(world.errors, { "log_openers|The no-errors-today notification failed: denied by macOS." })
		end)
	end)
end)
