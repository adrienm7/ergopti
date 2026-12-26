--- tests/unit/hotstrings/engine/template/test_providers_system.lua

--- ==============================================================================
--- MODULE: Template Providers Over The Real Sources (Linux)
--- DESCRIPTION:
--- A fetch given no sources reads the driver's own owners: the clipboard, the
--- window, the browser reader, the personal information, the configuration
--- folder, the session language and the file system. Each owner is replaced by
--- a recorder for the length of one case.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local Providers = require("hotstrings.engine.template.providers")
local Timings = require("core.timing.engine.timings")

local SMALL = Timings.count("hotstrings", "template_small_file_bytes")

--- The system owners a default fetch reaches, recording their arguments.
local function owners(calls)
	local function record(name, ...) calls[#calls + 1] = { name, ... } end
	local files = {
		["/sys/class/power_supply/B/type"] = "Battery", ["/sys/class/power_supply/B/capacity"] = "12",
		["/proc/sys/kernel/hostname"] = "box\n", ["/cfg/note"] = "note body",
	}
	local listing = { "B" }
	return {
		["clipboard.adapters.clipboard"] = { read_checked = function() return true, "clip" end,
			has_primary_reader = function() return false end,
			read_selection = function(emit, sleep) emit("ctrl+c"); sleep(5); return true, "sel" end },
		["core.events.loop"] = { sleep_ms = function(ms) record("sleep", ms) end },
		["gestures.engine.combo_emitter"] = { press = function(combo) record("press", combo) end },
		["platform.focus.window_info"] = { getFocused = function() return { appId = "app.id", windowTitle = "Title" } end },
		["hotstrings.engine.word_reset"] = { is_terminal_app = function(app) record("terminal", app); return false end },
		["platform.focus.browser_url"] = { read = function(ms) record("url", ms); return "https://x/" end },
		["hotstrings.engine.dynamic.manager"] = { template_field = function(field) return "field " .. field end },
		["settings.engine.paths"] = { get_config_dir = function() return "/cfg" end },
		["core.i18n.engine.locale"] = { current_locale = function() return "es" end },
		["core.fs.adapters.file_system"] = { read_bounded = function(path, max)
			record("read", path, max)
			return files[path], files[path] and "ok" or "absent"
		end },
		luv = {
			fs_realpath = function(path) return path end,
			fs_scandir = function(path) record("scandir", path); return { index = 0 } end,
			fs_scandir_next = function(handle) handle.index = handle.index + 1; return listing[handle.index] end,
		},
	}
end

--- Fetches the named variables with no injected source.
local function fetch(names, stubs)
	local values
	Seams.with_modules(stubs, function()
		values = Providers.fetch(names, { limits = { file_max_bytes = 99 }, deadline_ms = 500,
			now_ms = function() return 0 end })
	end)
	return values
end

--- The calls of one owner.
local function calls_of(calls, name)
	local found = {}
	for _, call in ipairs(calls) do
		if call[1] == name then found[#found + 1] = { unpack(call, 2) } end
	end
	return found
end

helpers.describe("template providers over the real sources (hotstring-templates)", function()
	helpers.it("reads every variable from its owner (hotstring-templates)", function()
		local calls = {}
		local values = fetch({ { name = "clipboard" }, { name = "selection" }, { name = "url" }, { name = "title" },
			{ name = "pi", argument = "iban" }, { name = "lang" }, { name = "host" }, { name = "battery" },
			{ name = "file", argument = "note" }, { name = "user" } }, owners(calls))
		helpers.assert_eq(values["clipboard:"], { value = "clip" })
		helpers.assert_eq(values["selection:"], { value = "sel" })
		helpers.assert_eq(values["url:"], { value = "https://x/" })
		helpers.assert_eq(values["title:"], { value = "Title" })
		helpers.assert_eq(values["pi:iban"], { value = "field iban" })
		helpers.assert_eq(values["lang:"], { value = "es" })
		helpers.assert_eq(values["host:"], { value = "box" })
		helpers.assert_eq(values["battery:"], { value = "12" })
		helpers.assert_eq(values["file:note"], { value = "note body" })
		helpers.assert_eq(values["user:"].value, os.getenv("USER") or os.getenv("LOGNAME"))
		helpers.assert_eq(calls_of(calls, "press"), { { "ctrl+c" } })
		helpers.assert_eq(calls_of(calls, "sleep"), { { 5 } })
		helpers.assert_eq(calls_of(calls, "terminal"), { { "app.id" } })
		helpers.assert_eq(calls_of(calls, "url"), { { 500 } })
		helpers.assert_eq(calls_of(calls, "scandir"), { { "/sys/class/power_supply" } })
		helpers.assert_eq(calls_of(calls, "read"), {
			{ "/proc/sys/kernel/hostname", SMALL }, { "/sys/class/power_supply/B/type", SMALL },
			{ "/sys/class/power_supply/B/capacity", SMALL }, { "/cfg/note", 99 },
		})
	end)

	helpers.it("answers that a file and a battery are unavailable without the native file library (hotstring-templates)", function()
		local stubs = owners({})
		stubs.luv = false
		local values
		local lines = Seams.logs(function()
			values = fetch({ { name = "file", argument = "note" }, { name = "battery" } }, stubs)
		end)
		helpers.assert_eq(Seams.level(lines, "error"), {}, "a missing library is an answer, not a fault")
		helpers.assert_eq(values["file:note"], { reason = "unavailable" })
		helpers.assert_eq(values["battery:"], { reason = "unavailable" })
	end)

	helpers.it("lists no battery when the power directory cannot be opened (hotstring-templates)", function()
		local stubs = owners({})
		stubs.luv.fs_scandir = function() return nil end
		local values
		local lines = Seams.logs(function() values = fetch({ { name = "battery" } }, stubs) end)
		helpers.assert_eq(values["battery:"], { reason = "unavailable" })
		helpers.assert_eq(Seams.level(lines, "error"), {})
	end)
end)
