--- tests/unit/platform/system/test_tray_host_check_wording_mut.lua

--- ==============================================================================
--- MODULE: Tray host check: every line it says and every fallback it takes
--- DESCRIPTION:
--- test_tray_host_check.lua covers the decision and the three surfaces. These
--- cases state the exact log lines and texts, in order, and the paths where a
--- surface is absent or fails: no notifier, a notifier that raises, a window
--- that cannot open, no os-release file, a timer that refuses the check.
--- ==============================================================================

local helpers = require("tests.helpers")
local Trace = require("tests.support.menu.native_trace_mut")

local NO_HOST = { watcher = false, host = nil, xembed = false }
local TITLE = "Icon hidden, see gnome-shell-extension-appindicator"
local BODY = "Install gnome-shell-extension-appindicator, then gnome-shell-extension-appindicator again"
local NO_HOST_LINE = "error [tray.host_check] No tray host (watcher false, host nil, XEmbed tray false): the icon and its"
	.. " menu are not visible; telling the user."

local TEXTS = {
	["startup.linux_tray_host_missing_title"] = "Icon hidden, see {1}",
	["startup.linux_tray_host_missing_body"] = "Install {1}, then {1} again",
}

--- A fresh check with complete deps recording into one trace.
--- @param facts table|nil
--- @param reason string|nil
--- @return table check, table deps, table trace
local function check_over(facts, reason)
	local trace = Trace.new()
	local deps = {
		probe = function() return facts, reason end,
		i18n = { get = function(key) return assert(TEXTS[key], "unknown text " .. key) end },
		os_release = "ID=debian\n",
		logger = Trace.logger(trace),
		print = function(...) trace.call("print", ...) end,
		notifier = { send = function(body, opts)
			trace.call("notify", body, opts.title, opts.level)
			return true
		end },
		tray = { showStatusWindow = function(...) trace.call("window", ...) return true end },
	}
	return helpers.fresh_module("tray.host_check"), deps, trace
end




-- ==============================================
-- ==============================================
-- ======= 1/ What is said ======================
-- ==============================================
-- ==============================================

helpers.describe("tray host check: the exact words", function()

	helpers.it("(host-check-words) tells the log, the console, the notifier and the window, in that order", function()
		local check, deps, trace = check_over(NO_HOST)
		helpers.assert_eq(check.check(deps), false)
		helpers.assert_eq(trace.lines, {
			NO_HOST_LINE,
			'print("' .. TITLE .. '")',
			'print("' .. BODY .. '")',
			'notify("' .. BODY .. '", "' .. TITLE .. '", "warning")',
			'window("' .. TITLE .. '", "' .. BODY .. '")',
		})
	end)

	helpers.it("(host-check-words) logs the facts of a session that shows icons", function()
		local check, deps, trace = check_over({ watcher = true, host = true, xembed = false })
		helpers.assert_eq(check.check(deps), true)
		helpers.assert_eq(trace.lines,
			{ "info [tray.host_check] Tray host present (watcher true, host true, XEmbed tray false)." })
	end)

	helpers.it("(host-check-words) logs why the session could not be read, and answers nothing", function()
		local check, deps, trace = check_over(nil, "no address")
		local answers = { n = select("#", check.check(deps)), (check.check(deps)) }
		helpers.assert_eq(answers, { n = 1 })
		helpers.assert_eq(trace.lines[1], "error [tray.host_check] Tray host check could not read the session (no address);"
			.. " the icon may not be visible.")
		helpers.assert_eq(#trace.lines, 2, "one line per check")
	end)

	helpers.it("(host-check-words) only a plain yes counts as a watcher or a tray", function()
		local check = check_over(NO_HOST)
		helpers.assert_eq(check.has_host({ watcher = "unknown", host = true, xembed = false }), false)
		helpers.assert_eq(check.has_host({ watcher = false, host = true, xembed = "unknown" }), false)
		helpers.assert_eq(check.has_host({ watcher = true, host = false, xembed = true }), true)
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 2/ A surface that is missing =========
-- ==============================================
-- ==============================================

helpers.describe("tray host check: a surface that cannot speak", function()

	--- The lines after the console's.
	--- @param change function Alters the deps.
	--- @return table lines
	local function after_console(change)
		local check, deps, trace = check_over(NO_HOST)
		change(deps)
		helpers.assert_eq(check.check(deps), false, "the user was still told")
		local lines = {}
		for index = 4, #trace.lines do lines[#lines + 1] = trace.lines[index] end
		return lines
	end

	local WINDOW_LINE = 'window("' .. TITLE .. '", "' .. BODY .. '")'
	local WINDOW_ERROR = "error [tray.host_check] The no-tray-host window could not be shown."

	helpers.it("(host-check-words) no notifier, or one that cannot send, leaves the window", function()
		helpers.assert_eq(after_console(function(deps) deps.notifier = nil end), { WINDOW_LINE })
		helpers.assert_eq(after_console(function(deps) deps.notifier = { send = "unavailable" } end), { WINDOW_LINE })
	end)

	helpers.it("(host-check-words) a notifier that raises is logged and does not stop the window", function()
		helpers.assert_eq(after_console(function(deps)
			deps.notifier = { send = function() error("bus gone", 0) end }
		end), { "error [tray.host_check] The no-tray-host notification failed: bus gone.", WINDOW_LINE })
	end)

	helpers.it("(host-check-words) a window that did not open is logged, no tray at all is not", function()
		local notice = 'notify("' .. BODY .. '", "' .. TITLE .. '", "warning")'
		helpers.assert_eq(after_console(function(deps)
			deps.tray = { showStatusWindow = function() return false end }
		end), { notice, WINDOW_ERROR })
		helpers.assert_eq(after_console(function(deps)
			deps.tray = { showStatusWindow = function() return "shown" end }
		end), { notice, WINDOW_ERROR })
		helpers.assert_eq(after_console(function(deps) deps.tray = nil end), { notice })
	end)

	helpers.it("(host-check-words) the console is the process's own when none is given", function()
		local check, deps, trace = check_over(NO_HOST)
		local own = deps.print
		deps.print, deps.notifier, deps.tray = nil, nil, nil
		Trace.with(_G, { print = own }, function() check.check(deps) end)
		helpers.assert_eq(trace.lines, { NO_HOST_LINE, 'print("' .. TITLE .. '")', 'print("' .. BODY .. '")' })
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 3/ The distribution ==================
-- ==============================================
-- ==============================================

helpers.describe("tray host check: which distribution this is", function()

	local PAGE = "https://extensions.gnome.org/extension/615/appindicator-support/"

	helpers.it("(host-check-words) names one package for the three families that carry it", function()
		local check = check_over(NO_HOST)
		helpers.assert_eq(check.EXTENSION_PACKAGES, {
			arch = "gnome-shell-extension-appindicator",
			debian = "gnome-shell-extension-appindicator",
			fedora = "gnome-shell-extension-appindicator",
		})
		helpers.assert_eq(check.EXTENSION_PAGE, PAGE)
		helpers.assert_eq(check.extension_source("ID=alpine\n"), PAGE)
		helpers.assert_eq(check.extension_source(nil), PAGE)
	end)

	--- The trace of a check that reads os-release itself.
	--- @param etc any What /etc/os-release is.
	--- @param usr any What /usr/lib/os-release is.
	--- @return table lines The file reads, then the title said.
	local function read_from(etc, usr)
		local check, deps, trace = check_over(NO_HOST)
		deps.os_release, deps.notifier, deps.tray = nil, nil, nil
		local files = {
			["/etc/os-release"] = etc and Trace.file(trace, etc) or "absent",
			["/usr/lib/os-release"] = usr and Trace.file(trace, usr) or "absent",
		}
		Trace.with(io, { open = Trace.opener(trace, files) }, function() check.check(deps) end)
		table.remove(trace.lines, 1)
		table.remove(trace.lines)
		return trace.lines
	end

	helpers.it("(host-check-words) reads /etc/os-release, then its vendor copy, then names the page", function()
		helpers.assert_eq(read_from("ID=fedora\n", "ID=alpine\n"), {
			'io.open("/etc/os-release", "r")', 'file:read("*a")', "file:close()", 'print("' .. TITLE .. '")' })
		helpers.assert_eq(read_from(nil, "ID=arch\n"), {
			'io.open("/etc/os-release", "r")', 'io.open("/usr/lib/os-release", "r")', 'file:read("*a")', "file:close()",
			'print("' .. TITLE .. '")' })
		helpers.assert_eq(read_from(nil, nil), {
			'io.open("/etc/os-release", "r")', 'io.open("/usr/lib/os-release", "r")',
			'print("Icon hidden, see ' .. PAGE .. '")' })
	end)

	helpers.it("(host-check-words) a given os-release is not read again from disk", function()
		local check, deps, trace = check_over(NO_HOST)
		Trace.with(io, { open = Trace.opener(trace, { ["/etc/os-release"] = "absent" }) }, function() check.check(deps) end)
		helpers.assert_eq(trace.lines[2], 'print("' .. TITLE .. '")')
	end)

end)




-- ==============================================
-- ==============================================
-- ======= 4/ When it runs ======================
-- ==============================================
-- ==============================================

helpers.describe("tray host check: its timer", function()

	--- Schedules a check on a timer giving one answer.
	--- @param answer any
	--- @return any armed, table trace, function|nil armed_fn
	local function schedule_with(answer)
		local check, deps, trace = check_over(NO_HOST)
		deps.timings = Trace.timings({ ["ui.tray_host_check_delay_ms"] = 2500 })
		local later
		deps.after = function(seconds, fn)
			trace.call("after", seconds)
			later = fn
			return answer
		end
		return check.schedule(deps), trace, later
	end

	helpers.it("(host-check-words) waits the configured delay, in seconds, then runs the check", function()
		local armed, trace, later = schedule_with(true)
		helpers.assert_eq(armed, true)
		helpers.assert_eq(trace.take(), { "after(2.5)" })
		later()
		helpers.assert_eq(trace.lines[1], NO_HOST_LINE)
	end)

	helpers.it("(host-check-words) a timer that did not arm the check is logged", function()
		for _, answer in ipairs({ false, "queued" }) do
			local armed, trace = schedule_with(answer)
			helpers.assert_eq(armed, false)
			helpers.assert_eq(trace.lines, { "after(2.5)", "error [tray.host_check] Tray host check could not be scheduled;"
				.. " a missing tray host would go unsaid." })
		end
	end)

end)
