--- tests/unit/platform/input/uinput_writer/test_kernel_node_identity.lua

--- ==============================================================================
--- MODULE: uinput Writer Kernel Node Identity
--- DESCRIPTION:
--- Which /dev/input node is the Writer's own device: the one whose name lies
--- under the device's own sysfs folder and whose numbers are the ones published
--- there. Anything unclear is refused, never taken for a foreign node.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.uinput_writer_kernel")

local PATH = "/dev/input/event5"
local INPUT = "/sys/devices/virtual/input/input7"

-- open(2) flag words: O_PATH | O_NOFOLLOW | O_CLOEXEC, with O_DIRECTORY for a
-- folder; the numbers file is read, so it has no O_PATH.
local FOLDER, NODE, NUMBERS = 0x2B0000, 0x2A0000, 0xA0000
local HELD_PATHS = { "/", "/dev", "/dev/input", PATH, "/sys", "/sys/devices", "/sys/devices/virtual",
	"/sys/devices/virtual/input", INPUT, INPUT .. "/event5", INPUT .. "/event5/dev" }

--- Asks a fresh Writer over a prepared kernel about a path.
local function ask(prepare, path)
	local kernel = Kernel.new()
	if prepare then prepare(kernel) end
	local session = Kernel.session(kernel)
	local node, disposition = session.issuer.acquire_path(path or PATH)
	return node, disposition, session
end

--- Checks a node that is not accepted, and that nothing of it stays held.
local function assert_not_matched(prepare, expected, message, path)
	local node, disposition, session = ask(prepare, path)
	helpers.assert_eq({ node, disposition }, { nil, expected }, message)
	helpers.assert_eq(session.kernel.held(), 0, message .. ": every descriptor is closed")
	helpers.assert_eq(session.issuer.closed(), true, message)
	session.kernel.check()
	return session
end

--- Prepares the numbers file and the node's own numbers.
local function numbers(content, major, minor)
	return function(kernel)
		kernel.numbers.content = content
		kernel.node.rdev_major, kernel.node.rdev_minor = major or 13, minor or 69
	end
end




-- ============================================
-- ============================================
-- ======= 1/ The Writer's own node ===========
-- ============================================
-- ============================================

helpers.describe("uinput_writer: acquiring its own node", function()
	helpers.it("walks to the node and to its numbers, following no link and leaking no descriptor", function()
		local node, disposition, session = ask()
		helpers.assert_type(node, "table")
		helpers.assert_eq(disposition, "matched")
		local opened, first = {}, nil
		for _, call in ipairs(session.kernel.calls) do
			if call.name == "openat" then
				first = first or call.detail[1]
				opened[#opened + 1] = { call.detail[2], call.detail[3] }
			end
		end
		helpers.assert_eq(first, -100, "the root is opened relative to no descriptor (AT_FDCWD)")
		helpers.assert_eq(opened, { { "/", FOLDER }, { "dev", FOLDER }, { "input", FOLDER }, { "event5", NODE },
			{ "sys", FOLDER }, { "devices", FOLDER }, { "virtual", FOLDER }, { "input", FOLDER }, { "input7", FOLDER },
			{ "event5", FOLDER }, { "dev", NUMBERS } })
		helpers.assert_eq(session.kernel.held(), 11, "each step stays held while the node is")
		session.kernel.forget()
		helpers.assert_eq(session.issuer.current(node), true)
		for _, call in ipairs(session.kernel.calls) do
			helpers.assert_true(call.name ~= "openat" and call.name ~= "close", "an observation opens nothing")
		end
		session.kernel.forget()
		helpers.assert_eq(session.issuer.retire(node), true)
		local closed = {}
		for index, call in ipairs(session.kernel.calls) do closed[index] = call.name .. " " .. call.detail[1] end
		helpers.assert_eq(#closed, 11)
		helpers.assert_eq({ closed[1], closed[11] }, { "close 112", "close 102" }, "the deepest is closed first")
		helpers.assert_eq(session.kernel.held(), 0)
		helpers.assert_eq(session.issuer.current(node), false)
		helpers.assert_eq(session.issuer.retire(node), false, "a node is retired once")
		helpers.assert_eq(session.issuer.closed(), true)
		session.kernel.check()
	end)

	helpers.it("accepts the canonical numbers the kernel can publish", function()
		for _, case in ipairs({ { 13, 69 }, { 0, 5 }, { 13, 0 }, { 10, 20 }, { 4294967295, 1 }, { 1, 4294967295 } }) do
			local _, disposition = ask(numbers(("%.0f:%.0f\n"):format(case[1], case[2]), case[1], case[2]))
			helpers.assert_eq(disposition, "matched", case[1] .. ":" .. case[2])
		end
	end)

	helpers.it("accepts a device name of up to 62 bytes", function()
		for digits, expected in pairs({ [57] = "matched", [58] = "refused" }) do
			local name = "input" .. ("1"):rep(digits)
			local _, disposition = ask(function(kernel)
				kernel.sysname = name
				kernel.add("/sys/devices/virtual/input/" .. name .. "/event5", "dev", Kernel.REGULAR,
					{ content = "13:69\n" })
			end)
			helpers.assert_eq(disposition, expected, "a name that fills the reply may be cut short")
		end
	end)
end)




-- ============================================
-- ============================================
-- ======= 2/ Foreign or unclear nodes ========
-- ============================================
-- ============================================

helpers.describe("uinput_writer: a node that is not its own", function()
	helpers.it("is foreign when the device's folder does not hold its name", function()
		assert_not_matched(function(kernel)
			kernel.add("/dev/input", "event6", Kernel.CHARACTER, { rdev_major = 13, rdev_minor = 70 })
		end, "nonmatch", "another event node", "/dev/input/event6")
	end)

	helpers.it("is foreign when the published numbers are others", function()
		assert_not_matched(numbers("13:70\n"), "nonmatch", "another minor")
		assert_not_matched(numbers("14:69\n"), "nonmatch", "another major")
	end)

	helpers.it("is unclear when the numbers are not exactly two canonical 32-bit integers", function()
		local cases = { "", "\n", "13:69", "13:69\n\n", "13 69\n", " 13:69\n", "013:69\n", "13:069\n", "00:69\n", "13:\n",
			":69\n", "a:b\n", "13:69:1\n", "4294967296:69\n", "13:4294967296\n", ("1"):rep(70) .. ":69\n" }
		for _, content in ipairs(cases) do assert_not_matched(numbers(content), "refused", ("%q"):format(content)) end
	end)

	helpers.it("is unclear when the numbers go on after a short read", function()
		assert_not_matched(function(kernel)
			kernel.numbers.content, kernel.numbers.longest_read = "13:69\n9", 6
		end, "refused", "a prefix that reads as whole")
	end)

	helpers.it("is unclear when the device has no usable name", function()
		for _, name in ipairs({ "", "input", "mouse3", "inputx", "input7x", "xinput7", "input7 ", "input7\0", "input7\0x",
			"../input7" }) do
			local session = assert_not_matched(function(kernel) kernel.sysname = name end, "refused", ("%q"):format(name))
			helpers.assert_eq(#session.kernel.calls, 1, "no folder is opened for an unknown device")
		end
	end)

	helpers.it("is unclear when any folder but the last is missing or closed to it", function()
		for index = 2, #HELD_PATHS do
			local path = HELD_PATHS[index]
			local name = path:match("[^/]+$")
			if path ~= INPUT .. "/event5" then
				assert_not_matched(function(kernel)
					local _, parent = kernel.find(path)
					parent.children[name] = nil
				end, "refused", path .. " is missing")
			end
			assert_not_matched(function(kernel) kernel.find(path).denied = true end, "refused", path .. " is closed")
		end
	end)

	helpers.it("is unclear when a step has another type than expected", function()
		for _, path in ipairs(HELD_PATHS) do
			assert_not_matched(function(kernel) kernel.find(path).reported_kind = Kernel.SYMLINK end, "refused", path)
		end
		for _, kind in ipairs({ Kernel.REGULAR, Kernel.DIRECTORY, Kernel.SYMLINK }) do
			assert_not_matched(function(kernel) kernel.node.kind = kind end, "refused", "node of type " .. kind)
		end
	end)

	helpers.it("is unclear when the kernel does not report the type and the inode", function()
		for _, mask in ipairs({ 0xffe, 0xeff }) do
			assert_not_matched(function(kernel) kernel.node.mask = mask end, "refused", ("mask %x"):format(mask))
		end
	end)
end)

helpers.describe("uinput_writer: a path that names no event node", function()
	helpers.it("is refused before any call", function()
		for _, path in ipairs({ "", "event5", "/dev/input/event", "/dev/input/mouse0", "/dev/input/event5x",
			"x/dev/input/event5", "/dev/input/by-id/event5", "/dev/input/event" .. ("5"):rep(1009) }) do
			local session = assert_not_matched(nil, "kernel-node-unavailable", path:sub(1, 40), path)
			helpers.assert_eq(#session.kernel.calls, 0)
		end
		local session = Kernel.session()
		for _, path in ipairs({ false, 5, {} }) do
			helpers.assert_eq({ session.issuer.acquire_path(path) }, { nil, "kernel-node-unavailable" }, type(path))
		end
		helpers.assert_eq({ session.issuer.acquire_path(nil) }, { nil, "kernel-node-unavailable" }, "nil")
	end)

	helpers.it("is looked for up to 1024 bytes", function()
		local session = assert_not_matched(nil, "refused", "a long name", "/dev/input/event" .. ("5"):rep(1008))
		helpers.assert_true(#session.kernel.calls > 0)
	end)
end)




-- ============================================
-- ============================================
-- ======= 3/ A held node that changes ========
-- ============================================
-- ============================================

--- Every other identity a file can take.
local CHANGES = { ino = 7, dev_major = 1, dev_minor = 7, rdev_major = 14, rdev_minor = 70, reported_kind = 0x6000 }

helpers.describe("uinput_writer: a held node whose files change", function()
	for index, path in ipairs(HELD_PATHS) do
		helpers.it("is no longer current when " .. path .. " is replaced", function()
			local node, _, session = ask()
			local kernel, issuer = session.kernel, session.issuer
			local original, parent = kernel.find(path)
			local held = kernel.descriptors[101 + index]
			helpers.assert_true(held.node == original, "the walk holds " .. path)
			for field, value in pairs(CHANGES) do
				local changed = {}
				for name, kept in pairs(original) do changed[name] = kept end
				changed[field] = value
				if parent then
					parent.children[path:match("[^/]+$")] = changed
					helpers.assert_eq(issuer.current(node), false, "another file under the name, by " .. field)
					parent.children[path:match("[^/]+$")] = original
				end
				held.node = changed
				helpers.assert_eq(issuer.current(node), false, "another file behind the descriptor, by " .. field)
				held.node = original
				helpers.assert_eq(issuer.current(node), true)
			end
		end)
	end

	helpers.it("is no longer current when its device or its numbers change", function()
		local node, _, session = ask()
		local kernel, issuer = session.kernel, session.issuer
		for _, content in ipairs({ "13:70\n", "14:69\n", "13:69" }) do
			kernel.numbers.content = content
			helpers.assert_eq(issuer.current(node), false, ("%q"):format(content))
		end
		kernel.numbers.content = "13:69\n"
		kernel.sysname = "input8"
		helpers.assert_eq(issuer.current(node), false, "another device behind the descriptor")
		kernel.sysname = "input7"
		helpers.assert_eq(issuer.current(node), true)
		kernel.check()
	end)
end)
