--- _shared/tests/lua/layouts/offline_install_contract.lua

--- ==============================================================================
--- MODULE: Offline Layout Install Contract
--- DESCRIPTION:
--- Regression (maintainer report 2026-12-18): installing or updating a layout
--- on an offline machine wrote an ERROR to the errors file, although only the
--- catalogue refresh before it had learned that a missing network is no fault.
--- Both Lua drivers run their real layouts.engine.registry.registry install
--- through this contract; test_catalogue.ahk holds the Windows twin.
--- ==============================================================================

--- Registers the contract.
--- @param helpers table Driver assertion and registration API.
--- @param ports table { manager(options) -> registry, deps, state, run(call) -> result,
---   index_url, index_text, layout_url, layout_text, logger = the module name of
---   the logger the driver's registry writes to }.
return function(helpers, ports)
	local EXTENSION_FILE = "/manifest.toml"

	--- Runs one install whose requests to the failing URLs are never answered.
	--- @param case table { fails = "index"|"layout"|"extension", kind, status }
	--- @return table result, table lines The install's outcome and its log lines by level.
	local function install(case)
		local registry, deps = ports.manager({
			served = { [ports.index_url] = ports.index_text, [ports.layout_url] = ports.layout_text },
		})
		-- Nothing shipped: the layout can only come from the network.
		deps.bundled_dir, deps.bundled_index = nil, false
		local serve = deps.transport.get
		deps.transport.get = function(url, headers, timeout_ms, callback)
			local fails = (case.fails == "index" and url == ports.index_url)
				or (case.fails == "layout" and url == ports.layout_url)
				or (case.fails == "extension" and url:sub(-#EXTENSION_FILE) == EXTENSION_FILE)
			if not fails then return serve(url, headers, timeout_ms, callback) end
			callback(case.status, "", "fixture failure", {}, case.kind and { cause = "fixture", kind = case.kind } or nil)
		end
		local Logger = require(ports.logger)
		local saved, lines = {}, { info = {}, warn = {}, error = {} }
		for level, sink in pairs(lines) do
			saved[level] = Logger[level]
			Logger[level] = function(_, message, ...)
				sink[#sink + 1] = select("#", ...) > 0 and string.format(message, ...) or message
			end
		end
		local ran, result = pcall(ports.run, function(done) registry.install("ergol", done, deps) end)
		for level, original in pairs(saved) do Logger[level] = original end
		if not ran then error(result, 0) end
		return result, lines, registry
	end

	local function shows(lines)
		for _, line in ipairs(lines) do
			if line:find("The 'ergol' layout was not installed", 1, true) then return true end
		end
		return false
	end

	helpers.describe("an install without a network (offline-layout-install)", function()
		for _, case in ipairs({
			{ name = "the index, offline", fails = "index", status = 0, kind = "offline", offline = true },
			{ name = "the layout, offline", fails = "layout", status = 0, kind = "offline", offline = true },
			{ name = "its extension, offline", fails = "extension", status = 0, kind = "offline", offline = true },
			{ name = "a refused certificate", fails = "layout", status = 0, kind = "error" },
			{ name = "a timeout", fails = "layout", status = 0, kind = "unavailable" },
			{ name = "an unanswered request without a receipt", fails = "layout", status = 0 },
			{ name = "an HTTP 500", fails = "layout", status = 500 },
		}) do
			helpers.it(case.name .. " is logged at " .. (case.offline and "INFO" or "ERROR"), function()
				local result, lines, registry = install(case)
				helpers.assert_eq(result.ok, false)
				helpers.assert_eq(result.detail, registry.FAILURE_DOWNLOAD, "the page still explains the failed download")
				helpers.assert_eq(shows(lines.info), case.offline == true, "a missing network is logged at INFO")
				helpers.assert_eq(shows(lines.error), case.offline ~= true, "only a fault is an ERROR")
			end)
		end
	end)
end
