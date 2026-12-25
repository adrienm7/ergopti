--- tests/unit/platform/input/uinput_writer/test_kernel_node_faults.lua

--- ==============================================================================
--- MODULE: uinput Writer Kernel Node Faults
--- DESCRIPTION:
--- One call at a time fails, or the output is lost, while a node is acquired,
--- observed or retired. Whatever the moment, the answer is a refusal and no
--- descriptor is lost or closed twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Kernel = require("tests.support.platform.uinput_writer_kernel")

local PATH = "/dev/input/event5"

--- Three kernels: the Writer's node, a foreign name, and foreign numbers.
local SCENES = {
	{ name = "its own node", disposition = "matched", prepare = function() end },
	{ name = "a foreign name", disposition = "nonmatch", prepare = function(kernel)
		kernel.find("/sys/devices/virtual/input/input7").children.event5 = nil
	end },
	{ name = "foreign numbers", disposition = "nonmatch", prepare = function(kernel)
		kernel.numbers.content = "13:70\n"
	end },
}

--- Opens a session over a scene.
local function stage(scene)
	local kernel = Kernel.new()
	scene.prepare(kernel)
	return Kernel.session(kernel)
end

--- The names of the calls one acquisition makes in a scene.
local function calls_of(scene)
	local session = stage(scene)
	local _, disposition = session.issuer.acquire_path(PATH)
	helpers.assert_eq(disposition, scene.disposition, scene.name)
	local names = {}
	for index, call in ipairs(session.kernel.calls) do names[index] = call.name end
	return names
end

--- Makes the nth next call fail with an I/O error.
local function fail_at(kernel, nth)
	kernel.at(nth, function() kernel.error = Kernel.EIO; return -1 end)
end

--- How many files were opened after a given call.
local function opened_after(kernel, nth)
	local count = 0
	for index, call in ipairs(kernel.calls) do
		if index > nth and call.name == "openat" then count = count + 1 end
	end
	return count
end

--- Replaces an export of the Writer, which ends the ownership.
local function lose(session) session.writer.capture_output = function() end end




-- ============================================
-- ============================================
-- ======= 1/ Acquisition =====================
-- ============================================
-- ============================================

helpers.describe("uinput_writer: one failed call while acquiring", function()
	for _, scene in ipairs(SCENES) do
		helpers.it("refuses " .. scene.name .. " whichever call fails", function()
			local names = calls_of(scene)
			for nth, name in ipairs(names) do
				local session = stage(scene)
				fail_at(session.kernel, nth)
				local node, disposition = session.issuer.acquire_path(PATH)
				local at = scene.name .. ", " .. name .. " number " .. nth
				helpers.assert_eq({ node, disposition }, { nil, "refused" }, at)
				helpers.assert_eq(opened_after(session.kernel, nth), 0, at .. ": nothing more is opened")
				helpers.assert_eq(session.issuer.closed(), name ~= "close", at .. ": only a failed close is a debt")
				helpers.assert_eq(session.issuer.owner_current(), name ~= "close", at)
				helpers.assert_eq(session.issuer.close(), name ~= "close", at)
				helpers.assert_eq(session.kernel.held(), name == "close" and 1 or 0, at)
				session.kernel.check()
			end
		end)

		helpers.it("refuses " .. scene.name .. " whenever its output is lost", function()
			for nth, name in ipairs(calls_of(scene)) do
				local session = stage(scene)
				session.kernel.at(nth, function() lose(session) end)
				local node, disposition = session.issuer.acquire_path(PATH)
				local at = scene.name .. ", " .. name .. " number " .. nth
				helpers.assert_eq({ node, disposition }, { nil, "refused" }, at)
				helpers.assert_eq(opened_after(session.kernel, nth), 0, at .. ": nothing more is opened")
				helpers.assert_eq(session.kernel.held(), 0, at)
			end
		end)
	end

	helpers.it("keeps a debt when an open raises, as its descriptor is unknown", function()
		local session = stage(SCENES[1])
		session.kernel.at(2, function() error("openat failed") end)
		helpers.assert_eq({ session.issuer.acquire_path(PATH) }, { nil, "refused" })
		helpers.assert_eq(session.issuer.closed(), false)
		helpers.assert_eq({ session.issuer.acquire_path(PATH) }, { nil, "refused" }, "no node is acquired over it")
		helpers.assert_eq(session.issuer.close(), false)
	end)
end)





-- =============================================
-- =============================================
-- ======= 2/ Observation and retirement =======
-- =============================================
-- =============================================

--- Acquires the Writer's node and forgets the calls it took.
local function acquired()
	local session = stage(SCENES[1])
	local node = session.issuer.acquire_path(PATH)
	helpers.assert_type(node, "table")
	session.kernel.forget()
	return session, node
end

helpers.describe("uinput_writer: one failed call while observing", function()
	helpers.it("refuses this observation only", function()
		local session, node = acquired()
		helpers.assert_eq(session.issuer.current(node), true)
		local total = #session.kernel.calls
		for nth = 1, total do
			session.kernel.forget()
			fail_at(session.kernel, nth)
			helpers.assert_eq(session.issuer.current(node), false, "call " .. nth)
			helpers.assert_eq(session.issuer.current(node), true, "the next observation is clean")
		end
		helpers.assert_eq(session.issuer.closed(), true)
		helpers.assert_eq(session.kernel.held(), 11)
		session.kernel.check()
	end)

	helpers.it("refuses it whenever the output is lost, or a call raises", function()
		local session, node = acquired()
		helpers.assert_eq(session.issuer.current(node), true)
		local original = session.writer.capture_output
		for nth = 1, #session.kernel.calls do
			session.kernel.forget()
			session.kernel.at(nth, function() lose(session) end)
			helpers.assert_eq(session.issuer.current(node), false, "lost at call " .. nth)
			session.writer.capture_output = original
			session.kernel.forget()
			session.kernel.at(nth, function() error("call failed") end)
			helpers.assert_eq(session.issuer.current(node), false, "raised at call " .. nth)
			helpers.assert_eq(session.issuer.current(node), true, "the next observation is clean")
		end
	end)
end)

helpers.describe("uinput_writer: a refused close while retiring", function()
	for name, answer in pairs({ ["fails"] = function() return -1 end, ["raises"] = function() error("close failed") end }) do
		helpers.it("keeps a debt and still closes the rest once when it " .. name, function()
			for nth = 1, 11 do
				local session, node = acquired()
				local other = session.issuer.acquire_path(PATH)
				session.kernel.forget()
				session.kernel.at(nth, answer)
				helpers.assert_eq(session.issuer.retire(node), false, "close " .. nth)
				helpers.assert_eq(#session.kernel.calls, 11, "every descriptor of the node is closed once")
				helpers.assert_eq(session.issuer.closed(), false)
				helpers.assert_eq(session.issuer.owner_current(), false)
				helpers.assert_eq(session.issuer.current(other), false, "a debt ends the other nodes too")
				helpers.assert_eq(session.issuer.retire(node), false, "and is never retried")
				helpers.assert_eq(#session.kernel.calls, 11)
				helpers.assert_eq(session.issuer.close(), false)
				helpers.assert_eq(session.kernel.held(), 1, "the other node was still released")
				session.kernel.check()
			end
		end)
	end

	helpers.it("closes every node the issuer still holds", function()
		local session = acquired()
		helpers.assert_type(session.issuer.acquire_path(PATH), "table")
		helpers.assert_eq(session.kernel.held(), 22)
		helpers.assert_eq(session.issuer.close(), true)
		helpers.assert_eq(session.kernel.held(), 0)
		helpers.assert_eq(session.issuer.closed(), true)

		session = acquired()
		session.kernel.at(4, function() return -1 end)
		helpers.assert_eq(session.issuer.close(), false)
		helpers.assert_eq(session.kernel.held(), 1)
		helpers.assert_eq(session.issuer.closed(), false)
	end)
end)

helpers.describe("uinput_writer: node calls made from inside a system call", function()
	helpers.it("are refused while a node is acquired, observed or retired", function()
		local session, node = acquired()
		local issuer, inside = session.issuer, nil
		local function try() inside = { issuer.current(node), (select(2, issuer.acquire_path(PATH))) } end
		session.kernel.at(3, try)
		local other = issuer.acquire_path(PATH)
		helpers.assert_type(other, "table", "the outer acquisition goes on")
		helpers.assert_eq(inside, { false, "kernel-node-unavailable" }, "while acquiring")
		inside = nil
		session.kernel.at(3, try)
		helpers.assert_eq(issuer.current(node), true, "the outer observation goes on")
		helpers.assert_eq(inside, { false, "kernel-node-unavailable" }, "while observing")
		inside = nil
		session.kernel.at(3, try)
		helpers.assert_eq(issuer.retire(other), true)
		helpers.assert_eq(inside, { false, "kernel-node-unavailable" }, "while retiring")
		helpers.assert_eq(issuer.current(node), true, "the ports are free again")
	end)

	helpers.it("leave a node unresolved when it is retired during its own observation", function()
		local session, node = acquired()
		local issuer, retired = session.issuer, nil
		session.kernel.at(3, function() retired = issuer.retire(node) end)
		helpers.assert_eq(issuer.current(node), false, "a node given up is not current")
		helpers.assert_eq(retired, false)
		helpers.assert_eq(session.kernel.held(), 11, "its descriptors were not closed under the observation")
		helpers.assert_eq(issuer.closed(), false, "so the issuer cannot claim to be closed")
		helpers.assert_eq(issuer.owner_current(), false)
		helpers.assert_eq(issuer.close(), false)
	end)
end)
