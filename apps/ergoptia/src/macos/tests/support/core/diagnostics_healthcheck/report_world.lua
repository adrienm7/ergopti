--- tests/support/core/diagnostics_healthcheck/report_world.lua

--- ==============================================================================
--- MODULE: Diagnostics Report Fixture (macOS)
--- DESCRIPTION:
--- The real report module over recording ports: the native opener with each of
--- its refusals, the folder probes, the collector and the desktop services.
--- ==============================================================================

local helpers = require("tests.helpers")
local Share = require("diagnostics.engine.healthcheck.share")

local MODULE = "diagnostics.ui.healthcheck.report"

-- The application's version field, named after the project's layout brand
local VERSION_FIELD = require("core.text._generated.identifiers").product_names.layout:lower() .. "_version"

local SCOPE = {
	MODULE, "core.logger.engine.logger", "core.process.adapters.shell_runner", "core.events.timer_scheduler",
	"core.timing.engine.timings", "core.i18n.engine.i18n", "diagnostics.ui.healthcheck.core",
	"core.fs.adapters.file_system", "clipboard.adapters.clipboard", "core.ui.ui.builder",
	"platform.focus.application_notifier", "core.ui.engine.dialog_util", "settings.engine.paths",
}

-- The documents a host works from, as the bridge loads them
local DOCUMENTS = require("diagnostics.engine.healthcheck.snapshot").load_config(require("core.fs.engine.paths").shared)

--- A minimal collected snapshot.
--- @return table
local function snapshot()
	return { schema_version = 2, driver = "macos", generated_at = "2026-09-24T10:00:00Z",
		sections = { versions = { [VERSION_FIELD] = "2.4.0" }, paths = { diagnostics_dir = "/logs/diagnostics" } } }
end

--- A fresh recording world.
--- @return table
local function new_world()
	local world = {
		tasks = {}, timers = {}, outcomes = {}, errors = {}, warns = {}, infos = {}, fs = {}, mkdirs = {},
		current = true, spawn = {}, runs = {}, notices = {}, alerts = {}, urls = {}, copied = {}, creates = {},
		successes = {},
	}
	return world
end

--- The logger and the folder probes.
--- @param world table
local function install_logger_and_fs(world)
	local function into(list)
		return function(_, message, ...) list[#list + 1] = string.format(message, ...) end
	end
	local noop = function() end
	package.loaded["core.logger.engine.logger"] = {
		start = noop, success = into(world.successes), done = noop, trace = noop, debug = noop,
		error = into(world.errors), warn = into(world.warns), info = into(world.infos),
		today_log_path = function() return world.log_path end,
		logs_dir = function() return world.logs_dir end,
	}
	hs = { fs = {
		attributes = function(path, what)
			assert(what == "mode")
			return world.fs[path]
		end,
		mkdir = function(path)
			world.mkdirs[#world.mkdirs + 1] = path
			if not world.mkdir_refused then
				world.fs[path] = "directory"
				world.fs[(path:gsub("(.)/$", "%1"))] = "directory"
			end
		end,
	} }
end

--- The deadline owner.
--- @param world table
local function install_timing(world)
	package.loaded["core.timing.engine.timings"] = {
		sec = function(section, key)
			assert(section == "ui" and key == "desktop_open_timeout_ms")
			return 7
		end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(delay, callback)
			local timer = { delay = delay, callback = callback, cancelled = 0 }
			world.timers[#world.timers + 1] = timer
			if world.spawn.timer_hook then world.spawn.timer_hook() end
			return timer, not world.spawn.timer_refused
		end,
		cancel = function(timer)
			timer.cancelled = timer.cancelled + 1
			return not world.spawn.stop_refused
		end,
	}
end

--- The native task factory, with every refusal in world.spawn.
--- @param world table
local function install_opener(world)
	package.loaded["core.process.adapters.shell_runner"] = {
		spawn = function(bin, args, done)
			local how = world.spawn
			if how.hook then how.hook() end
			local task = { bin = bin, args = args, terminated = 0, started = 0, settled = how.born_settled or false }
			world.tasks[#world.tasks + 1] = task
			function task.start()
				task.started = task.started + 1
				if how.start_throws then error("controlled start") end
				return not how.start_refused
			end
			function task.terminate()
				task.terminated = task.terminated + 1
				if how.terminate_throws then error("controlled terminate") end
				return not how.terminate_refused
			end
			function task.isSettled()
				if how.query_throws then error("controlled query") end
				return task.settled
			end
			function task.onSettled(callback)
				if how.observer_throws then error("controlled observer") end
				task.observer = callback
				return not how.observer_refused
			end
			function task.finish(code)
				task.settled = true
				done(code)
				if task.observer then task.observer() end
			end
			if how.missing then task[how.missing] = nil end
			if how.nothing then return nil end
			return task
		end,
	}
end

--- The collector, clipboard, browser, notice and alert ports.
--- @param world table
local function install_services(world)
	package.loaded["core.i18n.engine.i18n"] = {
		get = function(key) return "<" .. key .. ">" end,
		format = function(key, value) return "<" .. key .. "|" .. value .. ">" end,
		get_locale = function() return "fr" end,
	}
	package.loaded["diagnostics.ui.healthcheck.core"] = {
		run = function(options)
			world.runs[#world.runs + 1] = options
			return snapshot()
		end,
		config = function() return DOCUMENTS end,
	}
	package.loaded["core.fs.adapters.file_system"] = {
		create_if_absent = function(path, text)
			world.creates[#world.creates + 1] = { path = path, text = text }
			local answer = world.create_answer and world.create_answer(#world.creates, path) or { true }
			return table.unpack(answer, 1, 3)
		end,
	}
	package.loaded["clipboard.adapters.clipboard"] = {
		write = function(text) world.copied[#world.copied + 1] = text return world.clipboard_answer end,
	}
	package.loaded["core.ui.ui.builder"] = {
		open_http_url = function(url) world.urls[#world.urls + 1] = url return world.url_answer end,
	}
	package.loaded["platform.focus.application_notifier"] = {
		send = function(title, options)
			world.notices[#world.notices + 1] = { title = title, options = options }
			return true
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = function(...)
			world.alerts[#world.alerts + 1] = { ... }
			return world.clicked
		end,
	}
	package.loaded["settings.engine.paths"] = {
		is_initialized = function() return world.paths_ready end,
		get_config_dir = function() return "/cfg/" end,
	}
end

--- Runs body over the real module and recording ports.
--- @param body function(Report, world)
local function with_report(body)
	local saved_getenv = os.getenv
	local ok, err = pcall(helpers.with_stub_scope, SCOPE, function()
		local world = new_world()
		install_logger_and_fs(world)
		install_timing(world)
		install_opener(world)
		install_services(world)
		body(require(MODULE), world)
	end)
	os.getenv = saved_getenv
	if not ok then error(err, 0) end
end

--- One case over a fresh module.
--- @param name string
--- @param body function(Report, world)
local function case(name, body)
	helpers.it(name, function() with_report(body) end)
end

--- Reveals one file through the real opener and records its outcomes.
--- @return table request
local function reveal(Report, world, path)
	return Report.reveal_in_finder(path or "/x/report.md", function(result)
		world.outcomes[#world.outcomes + 1] = result
	end, function() return world.current end)
end

--- Performs one page action and returns its completions.
--- @return table results
local function perform(Report, world, action, paths, overrides)
	local results = {}
	Report.perform(action, paths or {}, DOCUMENTS, {}, overrides, snapshot(), {
		current = function() return true end,
		complete = function(result) results[#results + 1] = result end,
	})
	return results
end

--- The sharing text the page would send back.
--- @return string
local function approved_text()
	return Share.document(snapshot(), DOCUMENTS.schema, "<" .. DOCUMENTS.schema.share_policy.notice_key .. ">").text
end

return {
	MODULE = MODULE, DOCUMENTS = DOCUMENTS, snapshot = snapshot, case = case,
	reveal = reveal, perform = perform, approved_text = approved_text,
}
