--- tests/unit/ai/engine/local_servers/test_ports_core_resolution_mutation.lua

--- ==============================================================================
--- MODULE: Local Server Port Resolution Boundaries
--- DESCRIPTION:
--- Pins which source gives a server its port in ai/engine/local_servers/ports_core.lua
--- (command line, settings file, listening sockets, catalogue default), with the
--- complete result record of every branch, the files read and the settings-file key.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ports = require("ai.engine.local_servers.ports_core")

local BASE = "http://127.0.0.1:8000/v1"
local UNLISTED = "process list unreadable"

--- Builds a descriptor for the process "srv" from its optional parts.
--- @param parts table|nil { port_flags, address_flags, config_files }.
--- @return table descriptor
local function descriptor_with(parts)
	parts = parts or {}
	return assert(Ports.descriptor("srv", { process_names = { "srv" }, port_flags = parts.port_flags,
		address_flags = parts.address_flags, config_files = parts.config_files }))
end

--- Builds a Linux settings-file entry.
--- @param changes table|nil Fields to add or replace.
--- @return table config
local function config_with(changes)
	local config = { os = { "linux" }, dir = "~/.srv", file = "s.json", port_key = "server.port" }
	for key, value in pairs(changes or {}) do config[key] = value end
	return config
end

--- Builds a resolution context over fake files. A table is a decoded settings
--- file, a string is raw text the decoder refuses, true decodes to a scalar.
--- @param files table|nil Path -> content.
--- @param os_name string|nil
--- @return table context
--- @return table reads The paths read, in order.
local function context_with(files, os_name)
	local reads, decoded = {}, {}
	return {
		os = os_name or "linux", home = "/home/u",
		read_file = function(path)
			reads[#reads + 1] = path
			local content = (files or {})[path]
			if content == nil or type(content) == "string" then return content end
			decoded["json " .. path] = content
			return "json " .. path
		end,
		decode_json = function(raw)
			if decoded[raw] == nil then error("not JSON") end
			return decoded[raw]
		end,
	}, reads
end

--- Resolves "srv" running as pid 7 with the given arguments.
--- @param parts table|nil See descriptor_with.
--- @param arguments string|nil
--- @param files table|nil See context_with.
--- @param os_name string|nil
--- @return table result
--- @return table reads
local function resolve_running(parts, arguments, files, os_name)
	local context, reads = context_with(files, os_name)
	local command = "/bin/srv" .. (arguments and (" " .. arguments) or "")
	return Ports.resolve("srv", descriptor_with(parts), BASE, { { pid = 7, command = command } }, context), reads
end





-- =====================================
-- =====================================
-- ======= 1/ Command Line =============
-- =====================================
-- =====================================

helpers.describe("Command-line port (ports-core-mutation)", function()
	helpers.it("a server without a process is not running and reads no file", function()
		local context, reads = context_with({ ["/home/u/.srv/s.json"] = { server = { port = 8181 } } })
		local result = Ports.resolve("srv", descriptor_with({ config_files = { config_with() } }), BASE,
			{ { pid = 3, command = "other" } }, context)
		helpers.assert_eq(result, { id = "srv", running = false, pids = {}, base_url = BASE, port = 8000,
			detail = "no running process" })
		helpers.assert_eq(reads, {})
	end)

	helpers.it("takes the first port among the matching processes and keeps every pid", function()
		local context = context_with()
		local result = Ports.resolve("srv", descriptor_with({ port_flags = { "--port" } }), BASE, {
			{ pid = 1, command = "other --port 1000" }, { pid = 2, command = "srv" },
			{ pid = 3, command = "srv --port 3000" }, { pid = 4, command = "srv --port 4000" },
		}, context)
		helpers.assert_eq(result, { id = "srv", running = true, pids = { 2, 3, 4 }, base_url = "http://127.0.0.1:3000/v1",
			port = 3000, source = "cli", detail = "--port" })
	end)

	helpers.it("reads a port or an address flag in both spellings", function()
		local flags = { port_flags = { "--port", "-p" }, address_flags = { "--listen", "-l", "--url" } }
		local cases = {
			{ "--port 81", 81, "--port" }, { "--port=82", 82, "--port" }, { "-p 83", 83, "-p" }, { "x -p=84 y", 84, "-p" },
			{ "--listen 0.0.0.0:85", 85, "--listen" }, { "--listen=[::1]:86", 86, "--listen" }, { "-l :87", 87, "-l" },
			{ "-l=h:88", 88, "-l" }, { "-l=:88", 88, "-l" },
			{ "--url=h:10086", 10086, "--url" }, { "--port 1", 1, "--port" }, { "--port 65535", 65535, "--port" },
			-- The first argument that gives a port wins, whatever its flag
			{ "--listen h:89 --port 90", 89, "--listen" }, { "-p 91 --port 92", 91, "-p" },
			{ "--port 0 -p 93", 93, "-p" }, { "--listen h --port 94", 94, "--port" }, { "--port --port 95", 95, "--port" },
		}
		for _, case in ipairs(cases) do
			local result = resolve_running(flags, case[1])
			helpers.assert_eq(result, { id = "srv", running = true, pids = { 7 }, port = case[2], source = "cli",
				detail = case[3], base_url = "http://127.0.0.1:" .. case[2] .. "/v1" }, case[1])
		end
	end)

	helpers.it("leaves an argument that passes no valid port to the next source", function()
		local flags = { port_flags = { "--port" }, address_flags = { "--listen" } }
		for _, arguments in ipairs({ "--port", "--port=", "--port 0", "--port 65536", "--port 80.5", "--port -5", "--port x",
			"--portal 81", "--portal=81", "--port:81", "x--port=81", "81", "--listen", "--listen=", "--listen 81",
			"--listen h:81/x", "--listen h:0", "--listen h:65536", "--listened=h:81", "--listen:h:81" }) do
			helpers.assert_eq(resolve_running(flags, arguments),
				{ id = "srv", running = true, pids = { 7 }, base_url = BASE, port = 8000, needs_listeners = true }, arguments)
		end
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Settings Files ===========
-- =====================================
-- =====================================

helpers.describe("Settings-file port (ports-core-mutation)", function()
	--- The record of a server whose settings file gave the port.
	--- @param port number
	--- @param path string
	--- @return table result
	local function from_config(port, path)
		return { id = "srv", running = true, pids = { 7 }, port = port, source = "config", detail = path,
			base_url = "http://127.0.0.1:" .. port .. "/v1" }
	end

	helpers.it("reads the dotted key of the file under the home folder", function()
		local path = "/home/u/.srv/s.json"
		local result, reads = resolve_running({ config_files = { config_with() } }, nil, { [path] = { server = { port = 8181 } } })
		helpers.assert_eq(result, from_config(8181, path))
		helpers.assert_eq(reads, { path })
	end)

	helpers.it("accepts a numeric text and both ends of the TCP range", function()
		local path = "/home/u/.srv/s.json"
		for value, port in pairs({ ["8182"] = 8182, [1] = 1, [65535] = 65535 }) do
			helpers.assert_eq(resolve_running({ config_files = { config_with({ port_key = "port" }) } }, nil,
				{ [path] = { port = value } }), from_config(port, path))
		end
	end)

	helpers.it("expands only a leading home mark and trims the trailing slashes of a folder", function()
		local cases = {
			{ "~", "/home/u/s.json" }, { "~/", "/home/u/s.json" }, { "~/a/b//", "/home/u/a/b/s.json" },
			{ "/abs", "/abs/s.json" }, { "/", "/s.json" }, { "~other/a", "~other/a/s.json" }, { "/a/~/b", "/a/~/b/s.json" },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(resolve_running({ config_files = { config_with({ dir = case[1] }) } }, nil,
				{ [case[2]] = { server = { port = 8181 } } }), from_config(8181, case[2]), case[1])
		end
	end)

	helpers.it("follows a pointer file to the folder the user moved", function()
		local parts = { config_files = { config_with({ dir_file = "~/.pointer" }) } }
		local cases = { { "  /moved/data/ \n", "/moved/data/s.json" }, { "~/moved", "/home/u/moved/s.json" },
			{ " \n", "/home/u/.srv/s.json" }, { nil, "/home/u/.srv/s.json" } }
		for index = 1, 4 do
			local pointer, path = cases[index][1], cases[index][2]
			local result, reads = resolve_running(parts, nil,
				{ ["/home/u/.pointer"] = pointer, [path] = { server = { port = 8181 } } })
			helpers.assert_eq(result, from_config(8181, path))
			helpers.assert_eq(reads, { "/home/u/.pointer", path })
		end
	end)

	helpers.it("reports why each settings file gave no port", function()
		local path = "/home/u/.srv/s.json"
		local cases = {
			{ nil, "no port" }, { "{", "malformed JSON" }, { true, "malformed JSON" }, { {}, "no port" },
			{ { server = {} }, "no port" }, { { server = 5 }, "no port" }, { { port = 8181 }, "no port" },
			{ { server = { port = 0 } }, "server.port is not a TCP port" },
			{ { server = { port = 65536 } }, "server.port is not a TCP port" },
			{ { server = { port = 80.5 } }, "server.port is not a TCP port" },
			{ { server = { port = "auto" } }, "server.port is not a TCP port" },
			{ { server = { port = {} } }, "server.port is not a TCP port" },
		}
		for index = 1, 12 do
			helpers.assert_eq(resolve_running({ config_files = { config_with() } }, nil, { [path] = cases[index][1] }),
				{ id = "srv", running = true, pids = { 7 }, base_url = BASE, port = 8000, needs_listeners = true,
					detail = path .. ": " .. cases[index][2] }, "case " .. index)
		end
	end)

	helpers.it("tries the files of this operating system in order until one gives a port", function()
		local parts = { config_files = {
			config_with({ os = { "macos" }, dir = "/mac" }), config_with({ os = { "linux", "windows" }, dir = "/one" }),
			config_with({ os = { "macos", "linux" }, dir = "/two" }), config_with({ dir = "/three" }),
		} }
		local files = { ["/mac/s.json"] = { server = { port = 1111 } }, ["/one/s.json"] = "{",
			["/two/s.json"] = { server = { port = 2222 } }, ["/three/s.json"] = { server = { port = 3333 } } }
		local result, reads = resolve_running(parts, nil, files)
		helpers.assert_eq(result, from_config(2222, "/two/s.json"))
		helpers.assert_eq(reads, { "/one/s.json", "/two/s.json" })
		helpers.assert_eq(resolve_running(parts, nil, files, "macos"), from_config(1111, "/mac/s.json"))

		files["/two/s.json"], files["/three/s.json"] = nil, { server = { port = 0 } }
		helpers.assert_eq(resolve_running(parts, nil, files), { id = "srv", running = true, pids = { 7 }, base_url = BASE,
			port = 8000, needs_listeners = true,
			detail = "/one/s.json: malformed JSON; /two/s.json: no port; /three/s.json: server.port is not a TCP port" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Settings-File Key ========
-- =====================================
-- =====================================

helpers.describe("Settings-file key (ports-core-mutation)", function()
	helpers.it("a running server carries the key of its settings file, even with a command-line port", function()
		local parts = { port_flags = { "--port" }, config_files = { config_with({ key_key = "auth.api_key" }) } }
		local files = { ["/home/u/.srv/s.json"] = { auth = { api_key = "sk-1" }, server = { port = 8181 } } }
		helpers.assert_eq(resolve_running(parts, "--port 81", files), { id = "srv", running = true, pids = { 7 }, port = 81,
			base_url = "http://127.0.0.1:81/v1", source = "cli", detail = "--port", api_key = "sk-1" })
		local result = resolve_running(parts, nil, files)
		helpers.assert_eq({ result.api_key, result.port, result.source }, { "sk-1", 8181, "config" })
	end)

	helpers.it("a file without a key_key is not read for a key", function()
		local result, reads = resolve_running({ port_flags = { "--port" }, config_files = { config_with() } }, "--port 81",
			{ ["/home/u/.srv/s.json"] = { auth = { api_key = "sk-1" } } })
		helpers.assert_eq(result.api_key, nil)
		helpers.assert_eq(result.port, 81)
		helpers.assert_eq(reads, {})
	end)

	helpers.it("skips an unusable key and another system's file for the next usable one", function()
		local parts = { config_files = {
			config_with({ os = { "macos" }, dir = "/mac", key_key = "key" }), config_with({ dir = "/none" }),
			config_with({ os = { "linux", "macos" }, dir = "/one", key_key = "key" }), config_with({ dir = "/two", key_key = "key" }),
		} }
		local files = { ["/mac/s.json"] = { key = "sk-mac" }, ["/none/s.json"] = { key = "sk-none" },
			["/two/s.json"] = { key = "sk-two" } }
		for _, key in ipairs({ "", 5, {}, false, "sk 1", "sk-1\n", "\tsk-1", "sk\0001", "sk\1271" }) do
			files["/one/s.json"] = { key = key }
			helpers.assert_eq(resolve_running(parts, nil, files).api_key, "sk-two", helpers.inspect(key))
		end
		files["/one/s.json"] = nil
		helpers.assert_eq(resolve_running(parts, nil, files).api_key, "sk-two", "an absent file")
		files["/one/s.json"] = { key = "sk-one" }
		helpers.assert_eq(resolve_running(parts, nil, files).api_key, "sk-one", "the first usable key wins")
		helpers.assert_eq(resolve_running(parts, nil, files, "macos").api_key, "sk-mac")
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Unlisted Servers =========
-- =====================================
-- =====================================

helpers.describe("Resolution without a process list (ports-core-mutation)", function()
	--- Resolves "srv" without a process list.
	--- @param config_files table
	--- @param files table|nil
	--- @return table result
	local function resolve_unlisted(config_files, files)
		return Ports.resolve_unlisted("srv", descriptor_with({ config_files = config_files }), BASE, (context_with(files)))
	end

	helpers.it("uses the settings-file port and key, its pids unknown", function()
		helpers.assert_eq(resolve_unlisted({ config_with({ key_key = "key" }) },
			{ ["/home/u/.srv/s.json"] = { key = "sk-1", server = { port = 8181 } } }),
			{ id = "srv", running = true, pids = {}, port = 8181, base_url = "http://127.0.0.1:8181/v1", source = "config",
				detail = "/home/u/.srv/s.json; " .. UNLISTED, api_key = "sk-1" })
	end)

	helpers.it("else asks for every listening port and keeps the settings problem", function()
		helpers.assert_eq(resolve_unlisted({}),
			{ id = "srv", running = true, pids = {}, port = 8000, base_url = BASE, needs_all_listeners = true, detail = UNLISTED })
		helpers.assert_eq(resolve_unlisted({ config_with() }, { ["/home/u/.srv/s.json"] = "{" }),
			{ id = "srv", running = true, pids = {}, port = 8000, base_url = BASE, needs_all_listeners = true,
				detail = UNLISTED .. "; /home/u/.srv/s.json: malformed JSON" })
	end)
end)
