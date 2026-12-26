--- tests/unit/updater/engine/install/test_boot_ready_token.lua

--- ==============================================================================
--- MODULE: Boot Ready Token
--- DESCRIPTION:
--- The token decides whether an update is kept or rolled back: it is written
--- once, whole or not at all, only at a path of the installer's shape, and a
--- failed write leaves nothing that could read as ready.
--- ==============================================================================

local helpers = require("tests.helpers")

local Token = helpers.load_module("updater.engine.boot_ready_token")

local PATH = "/tmp/ergopti-boot-ready.a1B2/ready"
local WORDS = { foreign = "foreign", absent = "absent %s", no_pid = "no pid", ready = "ready %s", quit = "quit %s" }

local function disk(failures)
	failures = failures or {}
	local state = { files = {}, removed = {}, content = "" }
	local fs = {
		open = function(path, mode)
			helpers.assert_eq(mode, "wb")
			if failures.open then return nil, "no folder" end
			return {
				write = function(_, ...)
					if failures.write then return nil, "disk full" end
					state.files[path] = table.concat({ ... })
					return true
				end,
				close = function()
					if failures.close then return nil, "close failed" end
					return true
				end,
			}
		end,
		rename = function(from, to)
			if failures.rename then return nil, "cross device" end
			state.files[to], state.files[from] = state.files[from], nil
			return true
		end,
		remove = function(path) state.removed[#state.removed + 1] = path; state.files[path] = nil end,
	}
	return state, fs
end

local function reporter(failures, environment, pid)
	local state, fs = disk(failures)
	local lines = {}
	local function log(level)
		return function(tag, format, ...) lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...) end
	end
	local built = Token.new({
		logger = { info = log("info"), warn = log("warn"), error = log("error"), success = log("success") },
		tag = "boot", words = WORDS, pid = function() return pid end,
		getenv = function(name) return environment and environment[name] end,
		io_open = fs.open, rename = fs.rename, remove = fs.remove,
	})
	return built, state, lines
end

local ENV = { [Token.ENVIRONMENT] = PATH }

helpers.describe("boot ready token", function()
	helpers.it("(boot-token) only the installer's own path is written", function()
		local function admitted(value) return { Token.admitted(function() return value end) } end
		helpers.assert_eq(admitted(PATH), { PATH })
		helpers.assert_eq(admitted(nil), {})
		helpers.assert_eq(admitted(""), {})
		helpers.assert_eq(admitted(5), {})
		for _, foreign in ipairs({
			"/etc/passwd", "tmp/ergopti-boot-ready.a1/ready", "/tmp/ergopti-boot-ready.a1/other",
			"/tmp/ergopti-boot-ready./ready", "/tmp/ergopti-boot-ready.a-1/ready",
			"/tmp/../etc/ergopti-boot-ready.a1/ready", "/tmp/./ergopti-boot-ready.a1/ready",
			"/tmp/ergopti-boot-ready.a1/ready.bak",
		}) do
			helpers.assert_eq(admitted(foreign), { nil, true }, foreign)
		end
	end)

	helpers.it("(boot-token) a ready report is the pid, renamed into place, once", function()
		local built, state, lines = reporter(nil, ENV, "42")
		helpers.assert_eq(built.report("menu drawn"), true)
		helpers.assert_eq(state.files, { [PATH] = "42\n" })
		helpers.assert_eq(lines, { "success boot ready menu drawn" })
		helpers.assert_eq(built.report("again"), false)
		helpers.assert_eq(#lines, 1)
		built.reset()
		helpers.assert_eq(built.report("again"), true)
	end)

	helpers.it("(boot-token) no watcher, a foreign path or no pid writes nothing", function()
		local built, state, lines = reporter(nil, {}, "42")
		helpers.assert_eq(built.report("boot"), false)
		helpers.assert_eq(built.report_quit("menu"), false)
		helpers.assert_eq({ state.files, lines }, { {}, {} })
		built, state, lines = reporter(nil, { [Token.ENVIRONMENT] = "/etc/passwd" }, "42")
		helpers.assert_eq(built.report("boot"), false)
		helpers.assert_eq(built.report_quit("menu"), false)
		helpers.assert_eq(state.files, {})
		helpers.assert_eq(lines, { "warn boot foreign", "warn boot foreign" })
		built, state, lines = reporter(nil, ENV, nil)
		helpers.assert_eq(built.report("boot"), false)
		helpers.assert_eq(state.files, {})
		helpers.assert_eq(lines, { "error boot no pid" })
	end)

	helpers.it("(boot-token) a failed write leaves no partial report and says why", function()
		for failure, detail in pairs({ open = "no folder", write = "disk full", close = "close failed",
			rename = "cross device" }) do
			local built, state, lines = reporter({ [failure] = true }, ENV, "42")
			helpers.assert_eq(built.report("boot"), false, failure)
			helpers.assert_eq(state.files, {}, failure)
			helpers.assert_eq(state.removed, failure == "open" and {} or { PATH .. ".tmp" }, failure)
			helpers.assert_eq(lines, { "info boot absent " .. detail }, failure)
		end
	end)

	helpers.it("(boot-token) a quit is reported once and replaces nothing when refused", function()
		local built, state, lines = reporter(nil, ENV, "42")
		helpers.assert_eq(built.report_quit("menu"), true)
		helpers.assert_eq(state.files, { [PATH] = Token.QUIT_REPORT .. "\n" })
		helpers.assert_eq(lines, { "success boot quit menu" })
		helpers.assert_eq(built.report_quit("menu"), false)
		built.reset()
		helpers.assert_eq(built.report_quit("menu"), true)
		built, state, lines = reporter({ rename = true }, ENV, "42")
		helpers.assert_eq(built.report_quit("signal"), false)
		helpers.assert_eq(state.files, {})
		helpers.assert_eq(lines, { "info boot absent cross device" })
	end)
end)

helpers.describe("boot ready token", function()
	helpers.it("(boot-token) a driver must give every word and reader", function()
		local logger = {}
		local complete = { logger = logger, tag = "boot", words = WORDS, pid = function() end }
		helpers.assert_true(Token.new(complete).report ~= nil)
		local function refused(change, message)
			local opts = {}
			for name, value in pairs(complete) do opts[name] = value end
			change(opts)
			local ok, reason = pcall(Token.new, opts)
			helpers.assert_eq(ok, false, message)
			helpers.assert_contains(reason, message)
		end
		refused(function(o) o.logger = nil end, "the boot-ready token needs its logger and tag")
		refused(function(o) o.tag = 1 end, "the boot-ready token needs its logger and tag")
		refused(function(o) o.pid = "1" end, "the boot-ready token needs its pid reader")
		refused(function(o) o.words = nil end, "the boot-ready token needs its 'foreign' log line")
		for name in pairs(WORDS) do
			refused(function(o)
				local words = {}
				for key, value in pairs(WORDS) do words[key] = value end
				words[name] = nil
				o.words = words
			end, "the boot-ready token needs its '" .. name .. "' log line")
		end
		local ok, reason = pcall(Token.new, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "the boot-ready token needs its logger and tag")
	end)
end)

helpers.describe("boot ready token and the update watcher", function()
	helpers.it("(boot-token) a Quit is reported with the word the watcher compares", function()
		local built, state = reporter(nil, ENV, "7")
		built.report_quit()
		helpers.assert_eq(state.files[PATH], "quit\n")
	end)

	helpers.it("(boot-token) short folder names are ordinary, a climbing path is foreign", function()
		local function admitted(value) return { Token.admitted(function() return value end) } end
		for _, path in ipairs({ "/a/ergopti-boot-ready.a1/ready", "/ab/ergopti-boot-ready.a1/ready" }) do
			helpers.assert_eq(admitted(path), { path })
		end
		for _, path in ipairs({ "/./ergopti-boot-ready.a1/ready", "/../ergopti-boot-ready.a1/ready" }) do
			helpers.assert_eq(admitted(path), { nil, true }, path)
		end
	end)
end)
