--- tests/support/updater/install_session.lua

--- ==============================================================================
--- MODULE: Release Install Session World
--- DESCRIPTION:
--- The versions window's install session over ports that record what the page
--- and the log were told, for the tests of its sequence.
--- ==============================================================================

local Install = require("updater.engine.release_install")

local M = {}

M.RECEIPT = { code = 7 }

--- A contract offering retry and the proxy settings, recording what it read.
--- @param w table The world.
--- @return table contract
function M.contract(w)
	return {
		classify = function(receipt, capabilities)
			w.receipts[#w.receipts + 1], w.capabilities = receipt, capabilities
			return { cause = "proxy" }
		end,
		actions = function(cause, capabilities)
			w.asked = { cause, capabilities }
			return { { id = "retry" }, { id = "settings" } }
		end,
	}
end

--- One session: every port succeeds unless overrides says otherwise. A port set
--- to false is absent.
--- @param overrides table|nil
--- @return table world { session, ports, reports, logs, calls, done, progress }
function M.world(overrides)
	local w = { reports = {}, owners = {}, logs = {}, calls = {}, receipts = {} }
	local logger = {}
	for _, level in ipairs({ "error", "warn", "info", "success", "start" }) do
		logger[level] = function(tag, message, ...)
			w.logs[#w.logs + 1] = level .. " " .. tag .. " " .. string.format(message, ...)
			if w.on_log then w.on_log(level) end
		end
	end
	local function called(name, ...)
		local answer = { ... }
		return function(...)
			w.calls[#w.calls + 1] = name
			return unpack(answer)
		end
	end
	local ports = {
		blocked = called("blocked"),
		find_release = function(tag) return { tag = tag } end,
		backup = called("backup", { path = "/backup" }),
		resolve_asset = called("resolve", { name = "asset" }),
		download = function(_, _, done, owner, progress)
			w.calls[#w.calls + 1] = "download"
			w.done, w.progress, w.download_owner = done, progress, owner
			return true
		end,
		install = called("install", true),
		restart = called("restart", true),
		report = function(message, owner)
			w.reports[#w.reports + 1], w.owners[#w.reports + 1] = message, owner
		end,
		logger = logger,
		log = "tag",
	}
	for name, port in pairs(overrides or {}) do
		if port == false then ports[name] = nil else ports[name] = port end
	end
	w.ports = ports
	w.session = Install.new(ports)

	function w.phases()
		local out = {}
		for index, message in ipairs(w.reports) do out[index] = message.phase end
		return table.concat(out, " ")
	end
	function w.last() return w.reports[#w.reports] end
	function w.said(text) return table.concat(w.logs, "\n"):find(text, 1, true) ~= nil end
	function w.count(name)
		local total = 0
		for _, call in ipairs(w.calls) do if call == name then total = total + 1 end end
		return total
	end
	--- Installs a release and delivers its download.
	function w.run(tag, ...)
		local started = w.session.install(tag or "v2", "main")
		if w.done then
			if select("#", ...) == 0 then w.done("/file") else w.done(...) end
		end
		return started
	end
	return w
end

return M
