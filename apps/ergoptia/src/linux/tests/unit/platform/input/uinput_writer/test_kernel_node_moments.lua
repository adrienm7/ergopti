--- tests/unit/platform/input/uinput_writer/test_kernel_node_moments.lua

--- ==============================================================================
--- MODULE: uinput Writer Kernel Node Moments
--- DESCRIPTION:
--- Answers the kernel may give at the edge of what the node walk accepts, and
--- changes that happen between two of its calls. What is left unclear is refused,
--- and the walk is free again afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")
local Kernel = require("tests.support.platform.uinput_writer_kernel")

local PATH = "/dev/input/event5"

--- Runs a function at the nth next call of one name, then lets the call go on.
local function at_call(kernel, wanted, nth, run)
	local seen = 0
	for ahead = 1, 200 do
		kernel.at(ahead, function(name, detail)
			if name ~= wanted then return nil end
			seen = seen + 1
			if seen == nth then return run(detail) end
		end)
	end
end

helpers.describe("uinput_writer: node answers at the edge", function()
	helpers.it("holds descriptor 0 like any other", function()
		local session = Kernel.session()
		session.kernel.next_descriptor = -1
		local node, disposition = session.issuer.acquire_path(PATH)
		helpers.assert_eq(disposition, "matched")
		helpers.assert_type(session.kernel.descriptors[0], "table", "the root got descriptor 0")
		helpers.assert_eq(session.issuer.retire(node), true)
		helpers.assert_eq(session.kernel.held(), 0)
		session.kernel.check()
	end)

	helpers.it("reads the type of a file that grants no permission", function()
		local kernel = Kernel.new()
		kernel.permissions = 0
		helpers.assert_eq(select(2, Kernel.session(kernel).issuer.acquire_path(PATH)), "matched")
	end)

	helpers.it("refuses a device name without its final zero byte", function()
		local session = Kernel.session()
		at_call(session.kernel, "ioctl", 1, function(detail)
			detail[3].bytes = "input77" .. detail[3].bytes:sub(8)
			return 7
		end)
		helpers.assert_eq({ session.issuer.acquire_path(PATH) }, { nil, "refused" })
		helpers.assert_eq(session.kernel.held(), 0)
	end)
end)

helpers.describe("uinput_writer: node changes between two calls", function()
	helpers.it("does not call a node foreign when its device changed after the numbers were read", function()
		local kernel = Kernel.new()
		kernel.numbers.content = "13:70\n"
		local session = Kernel.session(kernel)
		helpers.assert_eq({ session.issuer.acquire_path(PATH) }, { nil, "nonmatch" })
		kernel.forget()
		at_call(kernel, "pread", 2, function() kernel.sysname = "input8" end)
		helpers.assert_eq({ session.issuer.acquire_path(PATH) }, { nil, "refused" })
		helpers.assert_eq(kernel.held(), 0)
		kernel.check()
	end)

	helpers.it("does not trust a node whose device had another name as the look began", function()
		local session = Kernel.session()
		local node = session.issuer.acquire_path(PATH)
		session.kernel.forget()
		session.kernel.sysname = "input8"
		at_call(session.kernel, "statx", 1, function() session.kernel.sysname = "input7" end)
		helpers.assert_eq(session.issuer.current(node), false)
	end)

	helpers.it("refuses a walk that raises, and walks again afterwards", function()
		local session = Kernel.session()
		at_call(session.kernel, "statx", 3, function() error("statx failed") end)
		helpers.assert_eq({ session.issuer.acquire_path(PATH) }, { nil, "refused" })
		helpers.assert_eq(session.kernel.held(), 0)
		session.kernel.forget()
		helpers.assert_eq(select(2, session.issuer.acquire_path(PATH)), "matched")
	end)
end)

helpers.describe("uinput_writer: a library bound in part", function()
	helpers.it("gives no node source when only the node calls cannot be declared", function()
		local kernel = Kernel.new()
		local declare = kernel.ffi.cdef
		kernel.ffi.cdef = function(text)
			if text:find("Statx", 1, true) then error("invalid C type") end
			return declare(text)
		end
		local session = Kernel.session(kernel)
		helpers.assert_eq(session.token, nil)
		helpers.assert_eq(session.writer.emit(30, 1), true, "the keyboard works without it")
	end)

	helpers.it("lets nothing open the channel while the library is bound", function()
		local kernel = Kernel.new()
		local writer = Channel.load()
		local declare, inside = kernel.ffi.cdef, {}
		kernel.ffi.cdef = function(text)
			inside[#inside + 1] = writer.open()
			return declare(text)
		end
		helpers.assert_eq(Channel.with_modules({ ffi = kernel.ffi }, writer.use_ffi_backend), true)
		helpers.assert_eq(inside, { false, false }, "each declaration tried")
		helpers.assert_eq(#kernel.devices, 0)
		helpers.assert_eq(writer.open(), true)
	end)
end)
