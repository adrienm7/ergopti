--- _shared/tests/lua/metrics/menu_commands_contract.lua

--- ==============================================================================
--- MODULE: Metrics Menu Commands Contract
--- DESCRIPTION:
--- Both Lua drivers replay it. The shared builder must route every metrics
--- command id to its own port, pass arguments and results through, and refuse
--- a missing or unknown port; the driver's real metrics menu must hand the
--- renderer one distinct function per command id.
--- ==============================================================================

local M = {}

--- Fake ports that record which port ran, with what, and answer a marker.
--- @return table ports, table calls
local function recording_ports()
	local MenuCommands = require("metrics.engine.view.menu_commands")
	local ports, calls = {}, {}
	for group, names in pairs(MenuCommands.PORTS) do
		ports[group] = {}
		for _, name in ipairs(names) do
			local port = group .. "." .. name
			ports[group][name] = function(...)
				-- LuaJIT has no table.pack.
				calls[#calls + 1] = { port = port, args = { n = select("#", ...), ... } }
				return "answered:" .. port
			end
		end
	end
	return ports, calls
end

--- Registers the contract.
--- @param helpers table The driver's test helpers.
--- @param capture function Builds this driver's real metrics menu and returns its command table.
function M.register(helpers, capture)
	local MenuCommands = require("metrics.engine.view.menu_commands")

	helpers.describe("metrics menu commands (shared contract)", function()
		helpers.it("routes every command id to its own port, arguments and result unchanged", function()
			local ports, calls = recording_ports()
			local commands = MenuCommands.build(ports)
			local seen = {}
			for _, wire in ipairs(MenuCommands.WIRING) do
				helpers.assert_true(seen[wire.id] == nil, wire.id .. " is wired once")
				seen[wire.id] = true
				local before = #calls
				local result = commands[wire.id]("row", 7)
				local port = wire.group .. "." .. wire.port
				helpers.assert_eq(#calls, before + 1, wire.id .. " runs exactly one port")
				helpers.assert_eq(calls[#calls].port, port, wire.id .. " runs " .. port)
				helpers.assert_eq(calls[#calls].args[1], "row", wire.id .. " receives its first argument")
				helpers.assert_eq(calls[#calls].args[2], 7, wire.id .. " receives its second argument")
				helpers.assert_eq(result, "answered:" .. port, wire.id .. " returns its port's answer")
			end
			local count = 0
			for _ in pairs(commands) do count = count + 1 end
			helpers.assert_eq(count, #MenuCommands.WIRING, "the table holds only the wired command ids")
		end)

		helpers.it("refuses a missing group, a missing port and an unknown one", function()
			local ports = recording_ports()
			ports.windows = nil
			helpers.assert_true(not pcall(MenuCommands.build, ports), "a missing port group is refused")
			ports = recording_ports()
			ports.wpm_widget.toggle_graph = nil
			helpers.assert_true(not pcall(MenuCommands.build, ports), "a missing port function is refused")
			ports = recording_ports()
			ports.extra = {}
			helpers.assert_true(not pcall(MenuCommands.build, ports), "an unknown port group is refused")
			ports = recording_ports()
			ports.filters.other = function() end
			helpers.assert_true(not pcall(MenuCommands.build, ports), "an unknown port function is refused")
		end)

		helpers.it("the driver's metrics menu answers every command id with its own function", function()
			local commands = capture()
			helpers.assert_type(commands, "table", "the metrics menu hands the renderer its commands")
			local owner = {}
			for _, wire in ipairs(MenuCommands.WIRING) do
				local fn = commands[wire.id]
				helpers.assert_type(fn, "function", wire.id .. " is handled on this driver")
				helpers.assert_true(owner[fn] == nil,
					wire.id .. " has its own handler, not " .. tostring(owner[fn]) .. "'s")
				owner[fn] = wire.id
			end
		end)
	end)
end

return M
