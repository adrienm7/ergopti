--- tests/unit/diagnostics/engine/reports/test_snapshot_behaviour.lua

--- ==============================================================================
--- MODULE: Diagnostic Snapshot Collector Behaviour (Linux)
--- DESCRIPTION:
--- Every probed fact over fixture files and environment, the collected line's
--- fields, and the one-shot prepared emitter.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local MODULE = "diagnostics.engine.reports.snapshot"

local function files(extra)
	local base = {
		["/etc/os-release"] = 'NAME="Arch Linux"\nPRETTY_NAME=Arch\nVERSION_ID=\'2026\'\n',
		["/proc/sys/kernel/osrelease"] = " 6.1.0 \n",
		["/proc/cpuinfo"] = "processor : 0\nmodel name : Fast CPU\nprocessor : 1\nmodel name : Other\n",
		["/proc/meminfo"] = "MemTotal:  100 kB\nMemFree: 1 kB\nMemAvailable:    40 kB\n",
		["/proc/self/status"] = "Name:\tx\nUid:\t1000\t0\t0\n",
	}
	for key, value in pairs(extra or {}) do base[key] = value end
	return base
end

local function env(map)
	return { read = function(path) return map[path] or nil end, exists = function(path) return map[path] ~= nil end }
end

--- Loads the collector with fixed neighbours and environment variables.
local function with_collector(world, body)
	local logger, lines = Doubles.logger()
	local real_getenv = os.getenv
	local snapshot = require("diagnostics.engine.snapshot")
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.ui.engine.display_server"] = { kind = function() return "wayland" end,
			desktop = function() return world.desktop or "" end },
		["updater.engine.version"] = { VERSION = "9.9.9" },
		["settings.engine.paths"] = { get_config_dir = function() return "/home/u/.config/app" end,
			home = function() return "/home/u" end },
		["core.logger.engine.sink"] = { log_dir = function() return "/home/u/logs" end },
		["core.fs.engine.paths"] = { shared_root = function() return "/shared" end,
			driver_root = function() return "/driver" end },
		["core.fs.adapters.file_system"] = { read = function(path) return (world.files or {})[path] end,
			exists = function() return false end },
	}, { MODULE }, function()
		os.getenv = function(name)
			if name == "LC_ALL" or name == "LC_MESSAGES" or name == "LANG" then return (world.locale_env or {})[name] end
			return real_getenv(name)
		end
		local ok, err = pcall(body, require(MODULE), lines, snapshot)
		os.getenv = real_getenv
		if not ok then error(err, 0) end
	end)
end

helpers.describe("snapshot system facts behaviour", function()
	helpers.it("reads each fact from its file, in bytes for memory", function()
		with_collector({ desktop = "KDE", locale_env = { LANG = "fr_FR" } }, function(Collector)
			local facts = Collector.system_facts(env(files()))
			helpers.assert_eq(facts, { os_name = "Arch", os_short_name = "Arch Linux", os_version_id = "2026",
				kernel = "6.1.0", arch = jit.arch, runtime = jit.version, display_server = "wayland", desktop = "KDE",
				cpu_model = "Fast CPU", cpu_cores = 2, ram_total = 102400, ram_free = 40960, locale = "fr_FR" })
		end)
	end)

	helpers.it("leaves every unreadable fact nil", function()
		with_collector({}, function(Collector)
			local facts = Collector.system_facts(env({ ["/proc/sys/kernel/osrelease"] = "  \n",
				["/proc/cpuinfo"] = "nothing", ["/proc/meminfo"] = "junk" }))
			helpers.assert_eq(facts, { arch = jit.arch, runtime = jit.version, display_server = "wayland" })
		end)
	end)

	helpers.it("falls back to NAME, keeps a half-quoted value and unescapes only shell escapes", function()
		with_collector({}, function(Collector)
			local function name(text) return Collector.system_facts(env({ ["/etc/os-release"] = text })).os_name end
			helpers.assert_eq(name("NAME=Plain\n"), "Plain")
			helpers.assert_eq(name('NAME="a\\"b\\\\c\\$d\\`e\\n"\n'), 'a"b\\c$d`e\\n')
			helpers.assert_eq(name('NAME="open\n'), '"open')
			helpers.assert_eq(name('NAME="\n'), '"')
			helpers.assert_eq(name("NAME=''\n"), "")
			helpers.assert_eq(name("name=x\n# NAME=y\n"), nil)
		end)
	end)

	helpers.it("takes the locale from the first non-empty variable", function()
		for _, case in ipairs({
			{ { LC_ALL = "a", LC_MESSAGES = "b", LANG = "c" }, "a" },
			{ { LC_ALL = "", LC_MESSAGES = "b", LANG = "c" }, "b" },
			{ { LC_MESSAGES = "", LANG = "c" }, "c" },
			{ { LANG = "" }, nil },
			{ {}, nil },
		}) do
			with_collector({ locale_env = case[1] }, function(Collector)
				helpers.assert_eq(Collector.system_facts(env({})).locale, case[2])
			end)
		end
	end)

	helpers.it("reads the pid from /proc/self/stat", function()
		with_collector({}, function(Collector)
			helpers.assert_eq(Collector.pid(env({ ["/proc/self/stat"] = "4321 (x) S" })), "4321")
			helpers.assert_nil(Collector.pid(env({ ["/proc/self/stat"] = "x 1" })))
			helpers.assert_nil(Collector.pid(env({})))
		end)
		with_collector({ files = { ["/proc/self/stat"] = "77 y" } }, function(Collector)
			helpers.assert_eq(Collector.pid(), "77", "the daemon's own files by default")
		end)
	end)
end)

local CTX = { shared_root = "/s", script_dir = "/drv", boot_ms = 123.6, locale = "de", keyboard_layout = "fr",
	log_level = "DEBUG", features_enabled = 3, features_total = 5 }

helpers.describe("snapshot collection behaviour", function()
	helpers.it("fills the cross-driver fields", function()
		with_collector({ desktop = "GNOME" }, function(Collector)
			local values = Collector.collect(CTX, env(files()))
			helpers.assert_eq(values, { driver = "linux", version = "9.9.9", commit = "unknown", os = "Arch Linux",
				os_version = "2026 kernel 6.1.0", arch = jit.arch, runtime = jit.version, elevated = "true", locale = "de",
				keyboard_layout = "fr", display = "wayland GNOME", config_dir = "~/.config/app", logs_dir = "~/logs",
				log_level = "DEBUG", features_enabled = "3/5", boot_ms = "124" })
		end)
	end)

	helpers.it("names the kernel alone, no version, the effective user and no desktop", function()
		with_collector({}, function(Collector)
			local values = Collector.collect({}, env(files({ ["/etc/os-release"] = "NAME=X\n",
				["/proc/self/status"] = "Uid:\t0\t1000\n" })))
			helpers.assert_eq(values.os_version, "kernel 6.1.0")
			helpers.assert_eq(values.display, "wayland")
			helpers.assert_nil(values.boot_ms)
			helpers.assert_nil(values.elevated, "a Uid line needs a preceding newline")
			values = Collector.collect(nil, env(files({ ["/proc/sys/kernel/osrelease"] = "",
				["/proc/self/status"] = "N:\nUid:\t0\t1000\n" })))
			helpers.assert_eq(values.os_version, "2026")
			helpers.assert_eq(values.elevated, "false")
		end)
	end)

	helpers.it("warns once about an unknown commit, naming why", function()
		with_collector({}, function(Collector, lines)
			local commit, source = Collector.resolve_commit({ env = env({}), shared_root = "/s", source_dir = "/d" })
			helpers.assert_eq({ commit, source }, { "unknown", "unknown" })
			helpers.assert_eq(#lines, 1)
			helpers.assert_contains(lines[1], "warn: Build commit unknown: ")
		end)
	end)

	helpers.it("looks in the shipped folders by default", function()
		local head = "0123456789abcdef0123456789abcdef01234567"
		local map = { ["/driver/.git"] = "", ["/driver/.git/HEAD"] = head }
		with_collector({}, function(Collector, lines)
			local commit, source = Collector.resolve_commit({ env = env(map) })
			helpers.assert_eq({ commit, source }, { head:sub(1, 9), "git" })
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("emits one line from the collected values", function()
		with_collector({}, function(Collector, lines, Snapshot)
			local message = Collector.emit(CTX, env(files()))
			helpers.assert_eq(message, Snapshot.format(Collector.collect(CTX, env(files()))))
			local emitted = {}
			for _, line in ipairs(lines) do if line:sub(1, 5) == "info:" then emitted[#emitted + 1] = line end end
			helpers.assert_eq(emitted, { "info: " .. message })
		end)
	end)

end)

helpers.describe("snapshot prepared emitter behaviour", function()
	helpers.it("prepares without logging, then emits the ready metadata once", function()
		with_collector({}, function(Collector, lines)
			local emit = Collector.prepare({ locale = "en", boot_ms = 1, features_enabled = 1, features_total = 2 },
				env(files()))
			local before = #lines
			local message = emit({ locale = "fr", keyboard_layout = "bepo", log_level = "TRACE", features_enabled = 4,
				features_total = 9, boot_ms = 2000.4, driver = "other", config_dir = "/x" })
			helpers.assert_eq(#lines, before + 1)
			for _, part in ipairs({ "driver=linux ", "locale=fr ", "keyboard_layout=bepo ", "log_level=TRACE ",
				"features_enabled=4/9 ", "boot_ms=2000)", "config_dir=~/.config/app " }) do
				helpers.assert_contains(message, part)
			end
			local ok, err = pcall(emit)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "already emitted")
		end)
	end)

	helpers.it("keeps prepared values the ready metadata does not replace", function()
		with_collector({}, function(Collector)
			local emit = Collector.prepare({ locale = "en", boot_ms = 7, features_enabled = 1, features_total = 2 }, env({}))
			local message = emit({})
			helpers.assert_contains(message, "locale=en ")
			helpers.assert_contains(message, "boot_ms=7)")
			helpers.assert_contains(message, "features_enabled=1/2 ")
			local partial = Collector.prepare({ features_enabled = 1, features_total = 2 }, env({}))({ features_total = 3 })
			helpers.assert_contains(partial, "features_enabled=unknown ")
			local plain = Collector.prepare({ locale = "en" }, env({}))()
			helpers.assert_contains(plain, "locale=en ")
		end)
	end)

	helpers.it("refuses metadata that is not a table, and counts that as the one emission", function()
		with_collector({}, function(Collector, lines)
			local emit = Collector.prepare({}, env({}))
			local ok, err = pcall(emit, "x")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "must be a table")
			helpers.assert_eq(pcall(emit, {}), false)
			for _, line in ipairs(lines) do helpers.assert_true(line:sub(1, 5) ~= "info:") end
		end)
	end)
end)
