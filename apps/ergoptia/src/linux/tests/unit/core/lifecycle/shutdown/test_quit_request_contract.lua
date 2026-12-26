--- tests/unit/core/lifecycle/shutdown/test_quit_request_contract.lua

--- ==============================================================================
--- MODULE: Tray Quit Request Contract
--- DESCRIPTION:
--- The refusals and reports of the Quit handler: an incomplete construction, a
--- shutdown that declines, an exit the abandoned reload already started, and one
--- warning per refusal. The admission flows are covered by test_quit_request.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.shutdown.quit_request"
local SHIM = "core.logger.engine.shim"

--- Loads a private quit request whose log levels are recorded.
--- @return table module
--- @return table levels
local function load_quit()
	local levels, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		-- A line under another tag is not this module's report.
		logger[level] = function(tag) levels[#levels + 1] = tag == MODULE and level or "untagged" end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, module = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(module, 0) end
	return module, levels
end

--- Complete ports of an idle daemon that accepts a Quit.
--- @param changes table|nil Ports to replace.
--- @return table ports
local function ports_with(changes)
	local function no() return false end
	local ports = { shutdown = { is_requested = no, request = function() return true end },
		reload_in_flight = no, abandon_reload = no, writer_active = no, publication_pending = no,
		apply_pause_layout = no, report_update_quit = no, notify_refused = no,
		schedule = function() return true end, now = function() return 0 end, timeout = 10, poll = 1 }
	for name, port in pairs(changes or {}) do ports[name] = port end
	return ports
end

helpers.describe("quit request: construction", function()
	helpers.it("names what an incomplete set of ports lacks", function()
		local Quit = load_quit()
		local cases = { { nil, "its ports" } }
		for _, name in ipairs({ "reload_in_flight", "abandon_reload", "writer_active", "publication_pending",
			"apply_pause_layout", "report_update_quit", "schedule", "now", "notify_refused" }) do
			cases[#cases + 1] = { ports_with({ [name] = 7 }), "needs the " .. name .. " port" }
		end
		cases[#cases + 1] = { ports_with({ timeout = "10" }), "its bounds" }
		cases[#cases + 1] = { ports_with({ poll = "1" }), "its bounds" }
		cases[#cases + 1] = { ports_with({ shutdown = 7 }), "the shutdown owner" }
		cases[#cases + 1] = { ports_with({ shutdown = { request = print } }), "the shutdown owner" }
		cases[#cases + 1] = { ports_with({ shutdown = { is_requested = print } }), "the shutdown owner" }
		for _, case in ipairs(cases) do
			local ok, detail = pcall(Quit.new, case[1])
			helpers.assert_eq(ok, false, case[2])
			helpers.assert_contains(detail, case[2])
		end
	end)

	helpers.it("refuses a Quit whose source has no name", function()
		local quit = load_quit().new(ports_with())
		for _, reason in ipairs({ "", 7, false }) do
			local ok, detail = pcall(quit, reason)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "names its source")
		end
	end)

	helpers.it("needs both the handler and the notice of a notifying Quit", function()
		local Quit = load_quit()
		for _, pair in ipairs({ { nil, print }, { print, nil } }) do
			local ok, detail = pcall(Quit.notifying, pair[1], pair[2])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "its handler and its notice")
		end
	end)
end)

helpers.describe("quit request: outcome", function()
	helpers.it("reports a port that raised and is silent when none did", function()
		local function raise() error("refused") end
		for label, case in pairs({
			none = { { reload_in_flight = function() return true end }, {} },
			cancellation = { { reload_in_flight = function() return true end, abandon_reload = raise }, { "error" } },
			watcher = { { report_update_quit = raise }, { "error" } },
			layout = { { apply_pause_layout = raise }, { "error" } },
		}) do
			local Quit, levels = load_quit()
			helpers.assert_eq(Quit.new(ports_with(case[1]))(), true, label)
			helpers.assert_eq(levels, case[2], label)
		end
	end)

	helpers.it("answers false when the shutdown declines and no exit is running", function()
		local Quit = load_quit()
		for _, reloading in ipairs({ true, false }) do
			local declining = ports_with({ reload_in_flight = function() return reloading end,
				shutdown = { is_requested = function() return false end, request = function() return false end } })
			helpers.assert_eq(Quit.new(declining)(), false, "reload in flight: " .. tostring(reloading))
		end
	end)

	helpers.it("counts the exit an abandoned reload had started, without a layout switch", function()
		local Quit = load_quit()
		local switched = false
		helpers.assert_eq(Quit.new(ports_with({ reload_in_flight = function() return true end,
			apply_pause_layout = function() switched = true end,
			shutdown = { is_requested = function() return true end, request = function() return false end } }))(), true)
		helpers.assert_eq(switched, false, "the exit under way already owns the layout")
	end)

	helpers.it("warns once about a refusal at once, and once for each step of an expired wait", function()
		local Quit, levels = load_quit()
		local exiting = { is_requested = function() return true end, request = function() return false end }
		helpers.assert_eq(Quit.new(ports_with({ shutdown = exiting }))(), false)
		helpers.assert_eq(levels, { "warn" })
		Quit, levels = load_quit()
		local clock = 0
		local accepted = Quit.new(ports_with({ writer_active = function() return true end,
			now = function() clock = clock + 10; return clock end }))()
		helpers.assert_eq(accepted, false, "the deadline has passed")
		helpers.assert_eq(levels, { "warn", "warn" }, "one for the wait, one for its end")
	end)
end)
