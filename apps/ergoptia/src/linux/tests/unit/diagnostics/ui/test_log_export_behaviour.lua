--- tests/unit/diagnostics/ui/test_log_export_behaviour.lua

--- ==============================================================================
--- MODULE: Log Export Behaviour (Linux)
--- DESCRIPTION:
--- The native services of the export (destination folder, notice, clipboard,
--- reveal), every refusal of the listing, reading and publication, and the
--- warnings of a clipboard or a file manager that refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local NOW = { year = 2026, month = 11, day = 25, hour = 9, min = 7, sec = 3 }
local ARCHIVE = "Ergopti-logs_2026-11-25_09-07-03.zip"

local function new_world()
	return {
		existing = {}, listing = { ["/l"] = { { name = "a.log", kind = "file" }, { name = "sub", kind = "directory" } },
			["/d"] = {}, ["/l/crash"] = {} },
		content = "body", zipped = "ZIP", copy = true, reveal = true, move = true, chmod = true,
		files = {}, removed = {}, notices = {}, copies = {}, reveals = {}, selected = { { folder = "logs", name = "a.log", archive = "a.log" } },
		env = {}, downloads = "/h/Downloads",
	}
end

local function doubles(world, logger)
	return {
		["core.logger.engine.shim"] = logger,
		["core.fs._generated.app_dirs"] = { crash_reports_dir = "crash" },
		["core.fs.engine.native_directory"] = { entries = function(dir)
			if world.list_raises then error("boom", 0) end
			local entries = world.listing[dir]
			if entries == nil then return nil, world.list_message or "gone", world.list_code or "ENOENT" end
			return entries
		end },
		["core.logger.engine.log_export"] = {
			select = function(listing) world.listed = listing; return world.selected end,
			scrub_text = function(text) return "scrubbed " .. text end,
			archive_name = function(now)
				assert(now == NOW)
				return ARCHIVE
			end,
		},
		["core.fs.engine.zip_writer"] = { build = function(entries, now)
			world.entries, world.zip_now = entries, now
			return world.zipped
		end },
		["core.fs.adapters.file_system"] = {
			exists = function(path) return world.existing[path] == true end,
			read = function(path)
				world.reads = world.reads or {}
				world.reads[#world.reads + 1] = path
				return world.content
			end,
			write_new = function(path, bytes)
				world.written = { path, bytes }
				if world.write_refusal then return nil, world.write_refusal end
				return true
			end,
		},
		luv = { fs_chmod = function(path, mode)
			world.chmodded = { path, mode }
			if world.chmod == "raise" then error("chmod raised", 0) end
			if world.chmod then return true end
			return nil, "EPERM"
		end },
		["core.fs.engine.no_replace_move"] = { move = function(from, to)
			world.moved = { from, to }
			if world.move then return true end
			return false, "EEXIST"
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return key == "log_export.done" and "saved %s" or "T:" .. key end },
		["core.logger.engine.sink"] = { log_dir = function() return "/l" end,
			capture_redactor = function() return function(line) return line end end },
		["settings.engine.paths"] = { default_logs_dir = function() return "/d" end,
			account_home = function() return world.home end },
		["metrics.engine.maintenance"] = { downloads_dir = function(getenv)
			world.getenv = getenv
			return world.downloads, world.downloads_reason
		end },
		["platform.focus.application_notifier"] = { send = function(message, opts)
			world.notices[#world.notices + 1] = { message, opts }
			return true
		end },
		["clipboard.adapters.clipboard"] = { write = function(text) world.copies[#world.copies + 1] = text; return world.copy end },
		["apps.adapters.desktop_opener"] = { open = function(folder, done, cb)
			world.reveals[#world.reveals + 1] = folder
			world.reveal_done, world.reveal_guard = done, cb
			return world.reveal
		end },
	}
end

--- Runs the export on native services; returns its result.
local function run(world)
	local logger, lines = Doubles.logger()
	world.lines = lines
	local saved_getenv, saved_remove = os.getenv, os.remove
	local result
	Doubles.with(doubles(world, logger), { "diagnostics.ui.log_export" }, function()
		os.getenv = function(name)
			if name == "XDG_DESKTOP_DIR" then return world.env.XDG_DESKTOP_DIR end
			return saved_getenv(name)
		end
		os.remove = function(path) world.removed[#world.removed + 1] = path; return true end
		local saved_date = os.date
		os.date = function(format, ...)
			if format == "*t" then return NOW end
			return saved_date(format, ...)
		end
		local ok, value = pcall(function() return require("diagnostics.ui.log_export").run() end)
		os.date = saved_date
		os.getenv, os.remove = saved_getenv, saved_remove
		if not ok then error(value, 0) end
		result = value
		if world.after then world.after() end
	end)
	os.getenv, os.remove = saved_getenv, saved_remove
	return result
end

local function downloads_world(change)
	local world = new_world()
	world.existing["/h/Downloads"] = true
	for key, value in pairs(change or {}) do world[key] = value end
	return world
end

local function last_error(world)
	local found
	for _, line in ipairs(world.lines) do
		if line:sub(1, 6) == "error:" then found = line end
	end
	return found
end

helpers.describe("log export behaviour", function()
	helpers.it("lists the three folders, archives the scrubbed copies and publishes them privately", function()
		local world = downloads_world()
		helpers.assert_eq(run(world), true)
		helpers.assert_eq(world.listed, { platform = "linux", today = os.date("%Y-%m-%d"), logs = { "a.log" },
			default = {}, crash_reports = {} })
		helpers.assert_eq(world.reads, { "/l/a.log" })
		helpers.assert_eq(world.entries, { { name = "a.log", data = "scrubbed body" } })
		helpers.assert_true(rawequal(world.zip_now, NOW))
		helpers.assert_eq(world.written[2], "ZIP")
		helpers.assert_contains(world.written[1], "/h/Downloads/." .. ARCHIVE .. ".")
		helpers.assert_eq(world.written[1]:sub(-8), ".partial")
		helpers.assert_eq(world.chmodded, { world.written[1], 384 })
		helpers.assert_eq(world.moved, { world.written[1], "/h/Downloads/" .. ARCHIVE })
		helpers.assert_eq(world.removed, {})
		helpers.assert_eq(world.copies, { "/h/Downloads/" .. ARCHIVE })
		helpers.assert_eq(world.reveals, { "/h/Downloads" })
		helpers.assert_eq(world.notices, { { "saved /h/Downloads/" .. ARCHIVE,
			{ title = "T:log_export.done_title", level = "info" } } })
		helpers.assert_eq(world.lines, { "start: Exporting the logs as one archive.",
			"success: Exported 1 log file(s) to /h/Downloads/" .. ARCHIVE .. "." })
		helpers.assert_eq(world.reveal_guard(), true)
	end)

	helpers.it("warns when the clipboard or the file manager refuses, and still says where it is", function()
		local world = downloads_world({ copy = false, reveal = false })
		helpers.assert_eq(run(world), true)
		helpers.assert_eq(world.lines[3], "warn: The exported archive path could not be copied to the clipboard.")
		helpers.assert_eq(world.lines[4], "warn: The exported logs folder could not be revealed.")
		helpers.assert_eq(#world.notices, 1)
	end)

	helpers.it("warns when the file manager later answers a failure", function()
		for _, case in ipairs({ { { ok = false }, 3 }, { "junk", 3 }, { { ok = true }, 2 } }) do
			local world = downloads_world()
			world.after = function() world.reveal_done(case[1]) end
			run(world)
			helpers.assert_eq(#world.lines, case[2])
		end
	end)

	helpers.it("falls back to the desktop: the variable, else Desktop in the account's home", function()
		local world = downloads_world({ downloads = false, env = { XDG_DESKTOP_DIR = "/x/desk" } })
		world.existing["/x/desk"] = true
		helpers.assert_eq(run(world), true)
		helpers.assert_eq(world.reveals, { "/x/desk" })

		for _, desk in ipairs({ false, "" }) do
			world = downloads_world({ downloads = "/h/Downloads", env = { XDG_DESKTOP_DIR = desk or nil }, home = "/h" })
			world.existing = { ["/h/Desktop"] = true }
			helpers.assert_eq(run(world), true, "a Downloads folder that does not exist is passed over")
			helpers.assert_eq(world.reveals, { "/h/Desktop" })
		end
	end)

	helpers.it("refuses without either folder, naming why", function()
		for _, case in ipairs({
			{ { downloads = false, downloads_reason = "no HOME" }, " (no HOME)" },
			{ { home = "/h", env = { XDG_DESKTOP_DIR = "/absent" } }, "" },
			{ { downloads = false }, "" },
		}) do
			local world = new_world()
			for key, value in pairs(case[1]) do world[key] = value end
			helpers.assert_eq(run(world), false)
			helpers.assert_eq(last_error(world),
				"error: The logs could not be exported: neither the Downloads nor the Desktop folder exists" .. case[2] .. ".")
			helpers.assert_eq(world.notices, { { "T:log_export.failed", { title = "T:log_export.failed_title", level = "error" } } })
			helpers.assert_nil(world.written)
		end
	end)
end)

helpers.describe("log export behaviour", function()
	helpers.it("removes the partial file of every refused publication step", function()
		for _, case in ipairs({
			{ { write_refusal = "full" }, "cannot write %s: full" },
			{ { chmod = false }, "cannot restrict %s: EPERM" },
			{ { chmod = "raise" }, "cannot restrict %s: chmod raised" },
			{ { move = false }, "cannot move the archive to /h/Downloads/" .. ARCHIVE .. ": EEXIST" },
		}) do
			local world = downloads_world(case[1])
			helpers.assert_eq(run(world), false)
			local temporary = world.written[1]
			helpers.assert_eq(last_error(world),
				"error: The logs could not be exported: " .. case[2]:format(temporary) .. ".")
			helpers.assert_eq(world.removed, { temporary })
			helpers.assert_eq(world.copies, {})
			helpers.assert_eq(world.reveals, {})
		end
	end)

	helpers.it("refuses an unlistable folder or an unreadable file without writing", function()
		for _, case in ipairs({
			{ { list_raises = true }, "cannot list " },
			{ { listing = {}, list_code = "EACCES", list_message = "denied" }, ": denied." },
			{ { content = false }, "cannot read /l/a.log." },
		}) do
			local world = downloads_world(case[1])
			helpers.assert_eq(run(world), false)
			helpers.assert_contains(last_error(world), case[2])
			helpers.assert_nil(world.written)
			helpers.assert_eq(world.notices[1][1], "T:log_export.failed")
		end
	end)

	helpers.it("treats absent folders as empty and says there is nothing to export", function()
		local world = downloads_world({ listing = {}, selected = {} })
		helpers.assert_eq(run(world), false)
		helpers.assert_eq(world.listed.logs, {})
		helpers.assert_eq(world.notices, { { "T:log_export.empty", { title = "T:log_export.failed_title", level = "warning" } } })
		helpers.assert_eq(world.lines[2], "warn: There is no log to export.")
		helpers.assert_nil(world.written)
	end)

	helpers.it("reports an unexpected raise of the build as the failure reason", function()
		local world = downloads_world({ selected = 4 })
		helpers.assert_eq(run(world), false)
		helpers.assert_contains(last_error(world), "The logs could not be exported: ")
		helpers.assert_eq(world.notices[1][1], "T:log_export.failed")
	end)
end)
