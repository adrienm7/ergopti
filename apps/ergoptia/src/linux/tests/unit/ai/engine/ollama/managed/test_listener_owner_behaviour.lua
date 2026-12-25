--- tests/unit/ai/engine/ollama/managed/test_listener_owner_behaviour.lua

--- ==============================================================================
--- MODULE: Owned Ollama Listener Behaviour
--- DESCRIPTION:
--- Drives the listener owner through its own /proc readers, over a fake luv and
--- a fake /proc behind io.open: the entries it walks, the pids and descriptors
--- that vanish under it, and the exact bounds and reasons of its refusals.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULE = "ai.engine.ollama.listener_owner"
local PORT, GROUP = 11435, 4243
local HEADER = "  sl  local_address rem_address   st tx_queue rx_queue tr tm->when retrnsmt   uid  timeout inode\n"

--- One /proc/net/tcp row listening on a port.
local function row(inode, port)
	return string.format("   0: 0100007F:%04X 00000000:0000 0A 00000000:00000000 00:00000000 00000000  1000        0 %s 1\n",
		port or PORT, inode)
end

--- One /proc/<pid>/stat line.
local function stat(pid, group)
	return pid .. " (ollama) S 1 " .. group .. " 1 0 -1"
end

--- Runs body with the module's native readers over a fake /proc.
--- @param spec table { files, codes, folders, links, no_luv }: a folder's entries
---   (or a function that raises), and each link's target (or such a function).
--- @param body function Called as body(Listener, state).
local function with_proc(spec, body)
	local state = { opened = 0, closed = 0 }
	local fake = not spec.no_luv and {
		fs_scandir = function(path)
			local entries = spec.folders[path]
			if type(entries) == "function" then return entries() end
			if not entries then return nil, "ENOENT" end
			return { entries = entries, index = 0 }
		end,
		fs_scandir_next = function(iterator)
			iterator.index = iterator.index + 1
			return iterator.entries[iterator.index]
		end,
		fs_readlink = function(path)
			local target = spec.links[path]
			if type(target) == "function" then return target() end
			return target
		end,
	}
	local Listener = helpers.load_module_with_dependency(MODULE, "luv", fake or false)
	local real = io.open
	io.open = function(path, mode)
		if path:sub(1, 6) ~= "/proc/" then return real(path, mode) end
		local text = spec.files[path]
		if not text then return nil, "refused", (spec.codes or {})[path] or 2 end
		state.opened = state.opened + 1
		return {
			read = function(_, format) return format == "*a" and text or nil end,
			close = function() state.closed = state.closed + 1; return true end,
		}
	end
	local ok, failure = pcall(body, Listener, state)
	io.open = real
	assert(ok, failure)
end

--- A /proc whose service (GROUP, plus its runner 4300) holds sockets 500 and 501.
local function service()
	return {
		files = {
			["/proc/net/tcp"] = HEADER .. row(500) .. row(501),
			["/proc/4243/stat"] = stat("4243", GROUP),
			["/proc/4300/stat"] = stat("4300", GROUP),
			["/proc/77/stat"] = stat("77", 77),
		},
		folders = {
			["/proc"] = { "net", "77", "self", "4243", "4300", "sys4" },
			["/proc/4243/fd"] = { "0", "3" }, ["/proc/4300/fd"] = { "1", "7" }, ["/proc/77/fd"] = { "1" },
		},
		links = {
			["/proc/4243/fd/0"] = "/dev/null", ["/proc/4243/fd/3"] = "socket:[500]",
			["/proc/4300/fd/1"] = "pipe:[501]", ["/proc/4300/fd/7"] = "socket:[501]", ["/proc/77/fd/1"] = "/dev/null",
		},
	}
end

--- Asserts one refusal of the ownership question.
local function refused(Listener, reason, port, group, ports)
	local owned, actual = Listener.owned(port or PORT, group or GROUP, ports)
	helpers.assert_eq(owned, false)
	helpers.assert_eq(actual, reason)
end

helpers.describe("Owned Ollama listener over /proc", function()
	helpers.it("proves every listening socket through the group's descriptors, and closes each file", function()
		with_proc(service(), function(Listener, state)
			local owned, reason = Listener.owned(PORT, GROUP)
			helpers.assert_eq(owned, true, tostring(reason))
			helpers.assert_true(state.opened >= 4, "the tables and stat lines were read")
			helpers.assert_eq(state.closed, state.opened)
			helpers.assert_eq(Listener.listening(PORT), { ["500"] = true, ["501"] = true })
		end)
	end)

	helpers.it("never opens a descriptor folder of a process outside the group", function()
		local spec, walked = service(), 0
		spec.folders["/proc/77/fd"] = function() walked = walked + 1; return nil end
		with_proc(spec, function(Listener)
			helpers.assert_eq(Listener.owned(PORT, GROUP), true)
			helpers.assert_eq(walked, 0)
		end)
	end)

	helpers.it("a pid whose stat vanished or is malformed proves nothing, and does not stop the walk", function()
		for _, text in ipairs({ false, "4300 ollama S 1 4243", "4300 (ollama" }) do
			local spec = service()
			spec.files["/proc/4300/stat"] = text or nil
			with_proc(spec, function(Listener) refused(Listener, "listener_foreign") end)
		end
	end)

	helpers.it("a member whose descriptors are hidden or unreadable proves nothing", function()
		for _, folder in ipairs({ false, function() error("EACCES") end }) do
			local spec = service()
			spec.folders["/proc/4300/fd"] = folder or nil
			with_proc(spec, function(Listener) refused(Listener, "listener_foreign") end)
		end
	end)

	helpers.it("a descriptor that closes during the walk is skipped, whatever its error says", function()
		local spec = service()
		spec.links["/proc/4300/fd/7"] = function() error("socket:[501]", 0) end
		with_proc(spec, function(Listener) refused(Listener, "listener_foreign") end)
		spec = service()
		spec.links["/proc/4243/fd/0"] = nil
		spec.links["/proc/4300/fd/1"] = function() error("ENOENT") end
		with_proc(spec, function(Listener) helpers.assert_eq(Listener.owned(PORT, GROUP), true) end)
	end)

	helpers.it("an unlistable /proc, or a host without luv, is named unreadable", function()
		for _, folder in ipairs({ false, function() error("EACCES") end }) do
			local spec = service()
			spec.folders["/proc"] = folder or nil
			with_proc(spec, function(Listener) refused(Listener, "listener_processes_unreadable") end)
		end
		local spec = service()
		spec.no_luv = true
		with_proc(spec, function(Listener)
			refused(Listener, "listener_processes_unreadable")
			helpers.assert_eq(Listener.listening(PORT), { ["500"] = true, ["501"] = true })
		end)
	end)

	helpers.it("an absent IPv6 table is tolerated, one that cannot be read refuses the answer", function()
		for code, expected in pairs({ [1] = false, [2] = true, [3] = false, [13] = false }) do
			local spec = service()
			spec.codes = { ["/proc/net/tcp6"] = code }
			with_proc(spec, function(Listener)
				if expected then helpers.assert_eq(Listener.owned(PORT, GROUP), true)
				else refused(Listener, "listener_table_unreadable") end
			end)
		end
		-- The IPv4 table is required, even with the errno an absent one gives.
		local spec = service()
		spec.files["/proc/net/tcp6"], spec.files["/proc/net/tcp"] = spec.files["/proc/net/tcp"], nil
		with_proc(spec, function(Listener) refused(Listener, "listener_table_unreadable") end)
	end)
end)

helpers.describe("Owned Ollama listener bounds", function()
	local Listener = helpers.load_module(MODULE)
	--- Ports over one listening socket, held by a one-process group.
	local function ports(port, group, inode)
		local files = { ["/proc/net/tcp"] = HEADER .. row(inode or 500, port), ["/proc/9/stat"] = stat("9", group) }
		return { read = function(path) return files[path], 2 end, pids = function() return { "9" } end,
			links = function() return { 12, "socket:[500]" } end }
	end

	helpers.it("admits the whole TCP port range and nothing beside it", function()
		for _, port in ipairs({ 1, 80, 65535 }) do
			helpers.assert_eq(Listener.owned(port, GROUP, ports(port, GROUP)), true, "port " .. port)
		end
		for _, port in ipairs({ 0, -1, 65536, 1.5, "11435" }) do
			local inodes, reason = Listener.listening(port, ports(0, GROUP))
			helpers.assert_nil(inodes, "port " .. port)
			helpers.assert_eq(reason, "listener_port_invalid", "port " .. port)
		end
		refused(Listener, "listener_port_invalid", 0, GROUP, ports(0, GROUP))
	end)

	helpers.it("admits any whole positive group and refuses the others", function()
		for _, group in ipairs({ 1, 2, 4243 }) do
			helpers.assert_eq(Listener.owned(PORT, group, ports(PORT, group)), true, "group " .. group)
		end
		for _, group in ipairs({ 0, -1, 2.5, "4243" }) do
			refused(Listener, "listener_owner_unknown", PORT, group, ports(PORT, group))
		end
	end)

	helpers.it("a listening row without a socket inode is no listener", function()
		for _, inode in ipairs({ "0", "x500" }) do
			refused(Listener, "listener_absent", PORT, GROUP, ports(PORT, GROUP, inode))
		end
	end)

	helpers.it("a member whose links the port cannot name holds nothing", function()
		local fake = ports(PORT, GROUP)
		fake.links = function() return nil end
		refused(Listener, "listener_foreign", PORT, GROUP, fake)
	end)
end)

return true
