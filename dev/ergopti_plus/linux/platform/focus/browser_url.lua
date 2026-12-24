--- platform/focus/browser_url.lua

--- ==============================================================================
--- MODULE: Active Browser Address (Linux)
--- DESCRIPTION:
--- The address of the page shown by the focused browser, for the `url` and
--- `domain` variables of a hotstring output template. It asks a one-shot AT-SPI
--- child (platform/focus/browser_url_worker.lua) under a hard deadline.
---
--- WHAT IT CAN AND CANNOT DO:
--- 1. Firefox and the Chromium family publish the address of the visible page
---    through the accessibility bus. A Chromium browser does so only once
---    accessibility is switched on for it (a screen reader running, or
---    `--force-renderer-accessibility`); without it the answer is
---    `no_browser_url`, never a guessed address.
--- 2. It works the same under X11 and Wayland, because it never asks the
---    compositor: the application itself answers. It cannot read a browser that
---    runs without an accessibility bus (a bare window manager, a sandbox that
---    hides the bus) and says `permission_missing` for the bus and
---    `not_supported` for a machine without libatspi.
--- 3. The child, not the daemon, takes the risk of a hung application: the
---    parent waits at most the template prefetch deadline.
---
--- The address is a value from the user's screen: it is returned to the caller
--- and never logged.
--- ==============================================================================

local ShellRunner = require("core.process.adapters.shell_runner")
local Interpreter = require("core.process.interpreter")
local Paths = require("core.fs.engine.paths")
local Timings = require("core.timing.engine.timings")
local SystemCommands = require("core.process.engine.system_commands")

local M = {}

-- What the worker prints, and the reason each refusal is reported as.
local REASON_OF = {
	not_browser = "no_browser_url",
	no_document = "no_browser_url",
	no_bus = "permission_missing",
	unsupported = "not_supported",
}

--- Reads the address of the focused browser's visible page.
--- @param timeout_ms number The deadline; the child is killed at it.
--- @param deps table|nil { run = function(command) -> ok, output } (tests).
--- @return string|nil url The address; nil with a reason otherwise.
--- @return string|nil reason One of the provider reasons of the template contract.
function M.read(timeout_ms, deps)
	assert(type(timeout_ms) == "number" and timeout_ms > 0, "browser_url.read needs a positive deadline")
	local run = deps and deps.run or ShellRunner.exec_checked
	local executable = Interpreter.from_arguments(arg) or "luajit"
	local seconds = math.max(1, math.ceil(timeout_ms / 1000))
	-- The child requires no driver module, so it takes the walk limits as arguments.
	local command = string.format("%s -s KILL %ds %s %s %d %d 2>/dev/null", SystemCommands.path("timeout"), seconds,
		ShellRunner.quote(executable),
		ShellRunner.quote(Paths.driver_root() .. "/platform/focus/browser_url_worker.lua"),
		Timings.count("hotstrings", "atspi_browser_walk_max_depth"),
		Timings.count("hotstrings", "atspi_browser_walk_max_nodes"))
	local ok, output = run(command)
	if ok ~= true or type(output) ~= "string" then return nil, "unavailable" end
	local address = output:match("^URL:([^\n]+)")
	if address then return address end
	local refusal = output:match("^NONE:(%a[%w_]*)")
	return nil, REASON_OF[refusal] or "unavailable"
end

return M
