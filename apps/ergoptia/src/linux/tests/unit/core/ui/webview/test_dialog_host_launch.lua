--- tests/unit/core/ui/webview/test_dialog_host_launch.lua

--- ==============================================================================
--- MODULE: Dialog Host Started As A Program
--- DESCRIPTION:
--- What the dialog host does when the interpreter runs its file: the trees it
--- puts on the search path, where it refuses to run, and which exit status it
--- leaves with. Run in process over its own environment; no display is opened.
--- ==============================================================================

local h = require("tests.helpers")
local run = require("tests.support.core.network.probe_script").run
local Host = require("core.ui.ui.dialog_host")

local PATHS = "core.fs.engine.paths"
local SCRIPT = "/" .. ("core.ui.ui.dialog_host"):gsub("%.", "/") .. ".lua"
local UNREADABLE = "ergopti dialog: the --text-file cannot be read and removed\n"

--- Starts the host as the program at a path, on a request it must refuse unopened.
--- @param path string The path the interpreter was given.
--- @param change table|nil { env, shared (false finds none), arguments }
--- @return table outcome See the probe script runner.
local function start(path, change)
	change = change or {}
	local arguments = change.arguments or { "--info", "--text-file=/nonexistent/dialog-text" }
	arguments[0] = path
	return run("ui/ui/dialog_host", { chunkname = "@" .. path, arguments = arguments, env = change.env, modules = {
		[PATHS] = {
			driver_root = function() return "/driver" end,
			shared_root_from = function(root) return change.shared ~= false and root .. "/shared" or nil end,
		},
	} })
end

h.describe("dialog host as a program: its trees", function()
	h.it("(dialog-host-launch) searches its own tree, then the shared one before it", function()
		for path, root in pairs({ ["/opt/driver" .. SCRIPT] = "/opt/driver", [SCRIPT:sub(2)] = ".", ["linux" .. SCRIPT] = "linux" }) do
			for _, driver in ipairs({ false, "" }) do
				local outcome = start(path, { env = { ERGOPTI_LITERAL_DRIVER_ROOT = driver or nil } })
				h.assert_nil(outcome.error, path)
				local expected = "/driver/shared/?.lua;" .. root .. "/?.lua;"
				h.assert_eq(outcome.path:sub(1, #expected), expected, path)
			end
		end
	end)

	h.it("(dialog-host-launch) refuses a place it cannot search", function()
		for path, reason in pairs({
			["/opt/other.lua"] = "the dialog host runs from its driver tree",
			["/opt/a;b" .. SCRIPT] = "a driver root with template bytes needs the literal loader",
			["/opt/a?b" .. SCRIPT] = "a driver root with template bytes needs the literal loader",
		}) do
			local outcome = start(path)
			h.assert_contains(outcome.error, reason)
			h.assert_nil(outcome.exit, path)
		end
		h.assert_contains(start("/opt/driver" .. SCRIPT, { shared = false }).error, "the dialog host finds no shared tree")
	end)
end)

h.describe("dialog host as a program: its answer", function()
	h.it("(dialog-host-launch) exits with the status of its dialog", function()
		for _, guard in ipairs({ false, "" }) do
			local outcome = start("/opt/driver" .. SCRIPT, { env = { [Host.GUARD_VARIABLE] = guard or nil } })
			h.assert_eq({ outcome.exit, outcome.errors, outcome.error }, { Host.EXIT_IO_ERROR, UNREADABLE })
		end
	end)

	h.it("(dialog-host-launch) records the request instead under the test runner", function()
		local record = os.tmpname()
		local outcome = start("/opt/driver" .. SCRIPT, { arguments = { "--info", "--title=A" },
			env = { [Host.GUARD_VARIABLE] = record, [Host.GUARD_CASE_VARIABLE] = "one" } })
		local file = assert(io.open(record, "rb"))
		local recorded = file:read("*a")
		file:close()
		os.remove(record)
		h.assert_eq({ outcome.exit, recorded }, { Host.EXIT_UNAVAILABLE, "one\t--info A\n" })
	end)

	h.it("(dialog-host-launch) runs nothing when it is only imported", function()
		local outcome = run("ui/ui/dialog_host", { arguments = { [0] = "/opt/other.lua", "--info" } })
		h.assert_eq({ outcome.exit, outcome.error, outcome.errors }, { nil, nil, "" })
	end)
end)
