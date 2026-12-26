--- tests/unit/ai/engine/local_servers/test_ports_core_readings_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Descriptor And Machine Readings Boundaries
--- DESCRIPTION:
--- Pins every clause of the discovery descriptor validation and every field and
--- port bound of the ps, lsof and ss parsers of ai/engine/local_servers/ports_core.lua
--- with authored inputs and exact outputs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("ai.engine.local_servers.ports_core")

--- Builds a valid settings-file entry, with some fields replaced.
--- @param changes table|nil Field -> value; false removes the field.
--- @return table config
local function config_with(changes)
	local config = { os = { "linux" }, dir = "~/.srv", file = "settings.json", port_key = "server.port" }
	for key, value in pairs(changes or {}) do
		if value == false then config[key] = nil else config[key] = value end
	end
	return config
end

--- Asserts that a descriptor is refused with one exact reason.
--- @param raw any
--- @param reason string
--- @param label string|nil
local function assert_refused(raw, reason, label)
	local descriptor, actual = Ports.descriptor("srv", raw)
	helpers.assert_eq(descriptor, nil, label)
	helpers.assert_eq(actual, reason, label)
end





-- =====================================
-- =====================================
-- ======= 1/ Descriptor ===============
-- =====================================
-- =====================================

helpers.describe("Local server descriptor validation (ports-core-mutation)", function()
	helpers.it("names its four port sources", function()
		helpers.assert_eq({ Ports.SOURCE_CLI, Ports.SOURCE_CONFIG, Ports.SOURCE_LISTENING, Ports.SOURCE_DEFAULT },
			{ "cli", "config", "listening", "default" })
	end)

	helpers.it("refuses a server without a discovery object, whatever its id", function()
		assert_refused(nil, "server 'srv' has no discovery object")
		assert_refused("omlx", "server 'srv' has no discovery object")
		local descriptor, reason = Ports.descriptor(nil, nil)
		helpers.assert_eq(descriptor, nil)
		helpers.assert_eq(reason, "server 'nil' has no discovery object")
	end)

	helpers.it("copies every list and settings file of a complete descriptor", function()
		local first = config_with({ dir_file = "~/.pointer", key_key = "auth.api_key" })
		local second = config_with({ os = { "macos", "windows", "linux" }, port_key = "port" })
		local descriptor, reason = Ports.descriptor("srv", {
			process_names = { "srv", "srv-server" }, command_lines = { "-m srv" },
			port_flags = { "--port", "-p" }, address_flags = { "--listen" }, config_files = { first, second },
		})
		helpers.assert_eq(reason, nil)
		helpers.assert_eq(descriptor, {
			process_names = { "srv", "srv-server" }, command_lines = { "-m srv" },
			port_flags = { "--port", "-p" }, address_flags = { "--listen" }, config_files = { first, second },
		})
	end)

	helpers.it("completes the absent lists with empty ones", function()
		helpers.assert_eq(Ports.descriptor("srv", { process_names = { "srv" } }),
			{ process_names = { "srv" }, command_lines = {}, port_flags = {}, address_flags = {}, config_files = {} })
		helpers.assert_eq(Ports.descriptor("srv", { command_lines = { "-m srv" } }),
			{ process_names = {}, command_lines = { "-m srv" }, port_flags = {}, address_flags = {}, config_files = {} })
	end)

	helpers.it("needs at least one process name or command line", function()
		local reason = "server 'srv' declares no process name nor command line"
		assert_refused({}, reason)
		assert_refused({ process_names = {}, command_lines = {}, port_flags = { "--port" } }, reason)
		-- As many names as lines is still something to look for
		helpers.assert_eq(Ports.descriptor("srv", { process_names = { "a" }, command_lines = { "b" } }).command_lines, { "b" })
	end)

	for _, key in ipairs({ "process_names", "command_lines", "port_flags", "address_flags" }) do
		helpers.it("refuses a " .. key .. " that is not a dense list of non-empty strings", function()
			local malformed = {
				{ "text", "srv" }, { "false", false }, { "a number first", { 5 } }, { "an empty string first", { "" } },
				{ "a number last", { "srv", 5 } }, { "an empty string last", { "srv", "" } },
				{ "a hole", { [1] = "srv", [3] = "other" } }, { "a keyed table", { name = "srv" } },
			}
			for _, case in ipairs(malformed) do
				local raw = { process_names = { "srv" }, command_lines = { "-m srv" } }
				raw[key] = case[2]
				assert_refused(raw, "server 'srv' discovery." .. key .. " is not a list of strings", case[1])
			end
		end)
	end

	helpers.it("refuses a config_files that is not a list", function()
		assert_refused({ process_names = { "srv" }, config_files = "settings.json" },
			"server 'srv' discovery.config_files is not a list")
		assert_refused({ process_names = { "srv" }, config_files = false },
			"server 'srv' discovery.config_files is not a list")
	end)

	helpers.it("accepts each operating system and every spelling of a dotted key", function()
		for _, os_name in ipairs({ "macos", "linux", "windows" }) do
			local config = config_with({ os = { os_name } })
			helpers.assert_eq(Ports.descriptor("srv", { process_names = { "srv" }, config_files = { config } }).config_files,
				{ config }, os_name)
		end
		for _, key in ipairs({ "p", "port", "_port", "server.port", "a_1.b_2.c", "8" }) do
			local config = config_with({ port_key = key, key_key = key })
			helpers.assert_eq(Ports.descriptor("srv", { process_names = { "srv" }, config_files = { config } }).config_files,
				{ config }, key)
		end
	end)
end)

helpers.describe("Local server settings-file validation (ports-core-mutation)", function()
	helpers.it("refuses each malformed field of a settings file and names its rank", function()
		local malformed = {
			{ "a number", 5 }, { "text", "settings.json" },
			{ "no os", config_with({ os = false }) }, { "os as text", config_with({ os = "linux" }) },
			{ "an empty os", config_with({ os = {} }) }, { "an unknown os", config_with({ os = { "beos" } }) },
			{ "an unknown os last", config_with({ os = { "linux", "beos" } }) },
			{ "an unknown os first", config_with({ os = { "beos", "linux" } }) },
			{ "no dir", config_with({ dir = false }) }, { "a numeric dir", config_with({ dir = 5 }) },
			{ "an empty dir", config_with({ dir = "" }) },
			{ "no file", config_with({ file = false }) }, { "a numeric file", config_with({ file = 5 }) },
			{ "an empty file", config_with({ file = "" }) },
			{ "no port_key", config_with({ port_key = false }) }, { "a numeric port_key", config_with({ port_key = 5 }) },
			{ "a numeric dir_file", config_with({ dir_file = 5 }) }, { "an empty dir_file", config_with({ dir_file = "" }) },
			{ "a numeric key_key", config_with({ key_key = 5 }) },
		}
		for _, field in ipairs({ "port_key", "key_key" }) do
			for _, key in ipairs({ "", ".port", "-port", "port-", "server-port", "server port", "port\n" }) do
				malformed[#malformed + 1] = { ("%s %q"):format(field, key), config_with({ [field] = key }) }
			end
		end
		for _, case in ipairs(malformed) do
			assert_refused({ process_names = { "srv" }, config_files = { case[2], config_with() } },
				"server 'srv' discovery.config_files[1] is malformed", case[1])
			assert_refused({ process_names = { "srv" }, config_files = { config_with(), case[2] } },
				"server 'srv' discovery.config_files[2] is malformed", case[1])
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Process Rows =============
-- =====================================
-- =====================================

helpers.describe("Process rows (ports-core-mutation)", function()
	helpers.it("reads the pid and the trimmed command of each row", function()
		helpers.assert_eq(Ports.parse_processes("  12 /usr/bin/srv --port 1  \r\n\n345\tpython3 -m  srv\n7 x"), {
			{ pid = 12, command = "/usr/bin/srv --port 1" },
			{ pid = 345, command = "python3 -m  srv" },
			{ pid = 7, command = "x" },
		})
	end)

	helpers.it("skips the rows without a pid or without a command", function()
		helpers.assert_eq(Ports.parse_processes("PID ARGS\n12\n13   \nx 14 srv\n15srv\n16 srv"),
			{ { pid = 16, command = "srv" } })
	end)

	helpers.it("reads nothing from an absent or non-text listing", function()
		for _, reading in ipairs({ "", 12, false }) do
			helpers.assert_eq(Ports.parse_processes(reading), {}, tostring(reading))
			helpers.assert_eq(Ports.parse_lsof(reading), {}, tostring(reading))
			helpers.assert_eq(Ports.parse_ss(reading), {}, tostring(reading))
		end
		helpers.assert_eq(Ports.parse_processes(nil), {})
		helpers.assert_eq(Ports.parse_lsof(nil), {})
		helpers.assert_eq(Ports.parse_ss(nil), {})
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Listening Sockets ========
-- =====================================
-- =====================================

helpers.describe("Listening sockets (ports-core-mutation)", function()
	helpers.it("attributes each lsof address to the pid and command above it", function()
		local text = "p10\ncsrv\nf5\nn127.0.0.1:8181\nf6\nn[::1]:8181 (LISTEN)\r\np20\nn*:9000\np30\nc\nn0.0.0.0:9001\n"
		helpers.assert_eq(Ports.parse_lsof(text), {
			{ pid = 10, host = "127.0.0.1", port = 8181, command = "srv" },
			{ pid = 10, host = "[::1]", port = 8181, command = "srv" },
			{ pid = 20, host = "*", port = 9000 },
			{ pid = 30, host = "0.0.0.0", port = 9001 },
		})
	end)

	helpers.it("ignores an lsof address no readable pid owns", function()
		helpers.assert_eq(Ports.parse_lsof("corphan\nn127.0.0.1:1000\np5\nn127.0.0.1:1001\npbad\ncbad\nn127.0.0.1:1002"),
			{ { pid = 5, host = "127.0.0.1", port = 1001 } })
	end)

	helpers.it("keeps only the lsof addresses that end with a TCP port", function()
		local text = "p5\nn127.0.0.1:0\nn127.0.0.1:1\nn127.0.0.1:65535\nn127.0.0.1:65536\nn*:*\nn127.0.0.1\n"
			.. "n127.0.0.1:80x\nn\nn 127.0.0.1:81\nn:82"
		helpers.assert_eq(Ports.parse_lsof(text), {
			{ pid = 5, host = "127.0.0.1", port = 1 },
			{ pid = 5, host = "127.0.0.1", port = 65535 },
			{ pid = 5, host = "", port = 82 },
		})
	end)

	helpers.it("reads every owner of an ss row at its local address", function()
		local text = 'LISTEN 0 128 127.0.0.1:8080 10.0.0.1:99 users:(("srv",pid=11,fd=3),("worker",pid=12,fd=3))\r\n'
			.. 'LISTEN 0 128 [::1]:8081 [::]:* users:(("",pid=13,fd=4))'
		helpers.assert_eq(Ports.parse_ss(text), {
			{ pid = 11, host = "127.0.0.1", port = 8080, command = "srv" },
			{ pid = 12, host = "127.0.0.1", port = 8080, command = "worker" },
			{ pid = 13, host = "[::1]", port = 8081, command = "" },
		})
	end)

	helpers.it("skips an ss row without an owner, a full address or a valid port", function()
		local owner = ' 0.0.0.0:* users:(("srv",pid=11,fd=3))'
		helpers.assert_eq(Ports.parse_ss("LISTEN 0 128 127.0.0.1:8080 0.0.0.0:*\nLISTEN 0 128\n"
			.. "LISTEN 0 128 127.0.0.1:0" .. owner .. "\nLISTEN 0 128 127.0.0.1:65536" .. owner
			.. "\nLISTEN 0 128 127.0.0.1:http" .. owner .. "\nLISTEN 0 128 *:65535" .. owner),
			{ { pid = 11, host = "*", port = 65535, command = "srv" } })
	end)
end)
