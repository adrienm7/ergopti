--- tests/unit/platform/input/uinput_writer/test_kernel_source_issuer.lua

--- ==============================================================================
--- MODULE: uinput Writer Kernel Source Issuer
--- DESCRIPTION:
--- Who may ask which kernel node is the Writer's own: only a token issued over
--- the native library, by the original functions, while the captured output and
--- every system call it relies on are still the ones that were captured.
--- ==============================================================================

local helpers = require("tests.helpers")
local Channel = require("tests.support.platform.uinput_writer_channel")
local Kernel = require("tests.support.platform.uinput_writer_kernel")

local PATH = "/dev/input/event5"

--- A replacement for any port.
local function impostor() end

--- Opens a session of which only the Writer stays referenced.
--- @return table writer, table kept The token and the library, weakly held.
local function dropped_session()
	local session = Kernel.session()
	return session.writer, setmetatable({ token = session.token, library = session.kernel.ffi }, { __mode = "v" })
end

--- Opens a Writer whose library is described by a prepared kernel; gives its token.
local function token_over(prepare)
	local kernel = Kernel.new()
	prepare(kernel)
	local session = Kernel.session(kernel)
	helpers.assert_eq(session.writer.emit(30, 1), true, "the ordinary channel works anyway")
	return session.token
end




-- ============================================
-- ============================================
-- ======= 1/ Issuing a token =================
-- ============================================
-- ============================================

helpers.describe("uinput_writer: issuing a kernel source", function()
	helpers.it("needs a 64-bit x64 or arm64 kernel and the expected statx layout", function()
		helpers.assert_type(token_over(impostor), "table")
		helpers.assert_type(token_over(function(kernel) kernel.ffi.arch = "arm64" end), "table")
		helpers.assert_eq(token_over(function(kernel) kernel.ffi.arch = "ppc" end), nil)
		helpers.assert_eq(token_over(function(kernel) kernel.wide = false end), nil)
		for field, offset in pairs({ size = 248, mode = 30, ino = 40, rdev_major = 132, rdev_minor = 136 }) do
			helpers.assert_eq(token_over(function(kernel) kernel.layout[field] = offset end), nil, field)
		end
	end)

	helpers.it("declares its types once for one library", function()
		local kernel = Kernel.new()
		local session = Kernel.session(kernel)
		local writer = session.writer
		helpers.assert_eq(writer.close(), true)
		helpers.assert_eq(Channel.with_modules({ ffi = kernel.ffi }, writer.use_ffi_backend), true)
		helpers.assert_eq(writer.open(), true)
		writer.capture_output()
		helpers.assert_type(writer.capture_kernel_source(), "table", "a second binding still joins its nodes")
	end)

	helpers.it("needs a captured output that no reservation holds", function()
		local kernel = Kernel.new()
		local writer = Channel.load()
		Channel.with_modules({ ffi = kernel.ffi }, writer.use_ffi_backend)
		helpers.assert_eq(writer.capture_kernel_source(), nil, "nothing is open")
		writer.open()
		helpers.assert_type(writer.capture_kernel_source(), "table", "issuing captures the output itself")
		local token = writer.acquire_transaction((writer.capture_output()))
		helpers.assert_eq(writer.capture_kernel_source(), nil, "a transaction holds the output")
		helpers.assert_eq(writer.release_transaction(token), true)
		helpers.assert_type(writer.capture_kernel_source(), "table")
	end)

	helpers.it("never issues over a backend that is not the native library", function()
		local session = Channel.new()
		session.own()
		helpers.assert_eq(session.writer.capture_kernel_source(), nil)
	end)

	helpers.it("answers only through the original functions", function()
		local writer = Kernel.session().writer
		local capture = writer.capture_kernel_source
		for _, name in ipairs({ "capture_kernel_source", "capture_output" }) do
			local original = writer[name]
			writer[name] = impostor
			helpers.assert_eq(capture(), nil, name)
			writer[name] = original
		end
		local token, ports = capture(), writer.kernel_source_ports
		helpers.assert_type(ports(token), "table")
		helpers.assert_eq(ports({}), nil, "a forged token")
		for _, name in ipairs({ "capture_kernel_source", "kernel_source_ports" }) do
			local original = writer[name]
			writer[name] = impostor
			helpers.assert_eq(ports(token), nil, name)
			writer[name] = original
		end
		local issuer = ports(token)
		for _, name in ipairs({ "owner_current", "acquire_path", "current", "retire", "closed", "close" }) do
			local original = issuer[name]
			issuer[name] = impostor
			helpers.assert_eq(ports(token), nil, name .. " was replaced")
			issuer[name] = original
		end
		helpers.assert_true(rawequal(ports(token), issuer))
	end)
end)

helpers.describe("uinput_writer: issuing a kernel source, part 2", function()
	helpers.it("keeps neither a dropped token nor a dropped library alive", function()
		local writer, kept = dropped_session()
		collectgarbage()
		collectgarbage()
		helpers.assert_eq(kept.token, nil, "the token")
		helpers.assert_type(kept.library, "table", "the open channel still uses its library")
		helpers.assert_eq(writer.close(), true)
		-- The last channel's calls are kept to recognise it, until another one opens.
		helpers.assert_eq(Channel.with_modules({ ffi = Kernel.new().ffi }, writer.use_ffi_backend), true)
		helpers.assert_eq(writer.open(), true)
		-- Compiled traces hold the functions they inlined, whoever dropped them.
		if type(jit) == "table" then jit.flush() end
		collectgarbage()
		collectgarbage()
		helpers.assert_eq(kept.library, nil, "the library of a replaced channel")
	end)
end)




-- ============================================
-- ============================================
-- ======= 2/ Staying current =================
-- ============================================
-- ============================================

helpers.describe("uinput_writer: a current kernel source", function()
	helpers.it("ends with any system call or function it relies on", function()
		local session = Kernel.session()
		local issuer, ffi, writer = session.issuer, session.kernel.ffi, session.writer
		local node = issuer.acquire_path(PATH)
		helpers.assert_eq(issuer.current(node), true)
		local relied = { [ffi.C] = { "openat", "ergopti_uinput_statx107", "pread", "close", "ioctl" },
			[ffi] = { "new", "string", "errno" }, [writer] = { "capture_kernel_source", "capture_output" } }
		for owner, names in pairs(relied) do
			for _, name in ipairs(names) do
				local original = owner[name]
				owner[name] = impostor
				session.kernel.forget()
				helpers.assert_eq(issuer.owner_current(), false, name)
				helpers.assert_eq(issuer.current(node), false, name)
				helpers.assert_eq({ issuer.acquire_path(PATH) }, { nil, "refused" }, name)
				helpers.assert_eq(#session.kernel.calls, 0, name .. " is not called")
				owner[name] = original
				helpers.assert_eq(issuer.owner_current(), true, name)
			end
		end
		helpers.assert_eq(issuer.current(node), true)
	end)

	helpers.it("ends with its output, a reservation, or its own close", function()
		local session = Kernel.session()
		local issuer, writer = session.issuer, session.writer
		local token = writer.acquire_transaction(session.capability)
		helpers.assert_eq(issuer.owner_current(), false, "a reservation")
		writer.release_transaction(token)
		helpers.assert_eq(issuer.owner_current(), true)
		helpers.assert_eq(issuer.close(), true)
		helpers.assert_eq(issuer.owner_current(), false, "its close")
		helpers.assert_eq(issuer.acquire_path(PATH), nil)
		helpers.assert_eq(issuer.closed(), true)
		helpers.assert_eq(issuer.close(), true, "closing again finds nothing")

		local other = writer.kernel_source_ports(writer.capture_kernel_source())
		helpers.assert_eq(other.owner_current(), true, "another issuer is not affected")
		helpers.assert_eq(writer.close(), true)
		helpers.assert_eq(other.owner_current(), false, "the end of the output")
		writer.open()
		writer.capture_output()
		helpers.assert_eq(other.owner_current(), false, "a successor on the same library")
	end)

	helpers.it("knows only the nodes it issued", function()
		local session = Kernel.session()
		local issuer = session.issuer
		local node = issuer.acquire_path(PATH)
		local other = session.writer.kernel_source_ports(session.writer.capture_kernel_source())
		helpers.assert_eq(other.current(node), false)
		helpers.assert_eq(other.retire(node), false)
		helpers.assert_eq(issuer.current({}), false)
		helpers.assert_eq(issuer.retire({}), false)
		helpers.assert_eq(issuer.current(node), true, "a refused retirement leaves the node alone")
	end)
end)
