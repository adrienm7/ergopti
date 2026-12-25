--- tests/unit/platform/input/synthetic_input/test_selection_capture.lua

--- ==============================================================================
--- MODULE: Reading the Selection of the Focused Field
--- DESCRIPTION:
--- The read half of the native selection transaction over a scripted helper:
--- who may ask, what is asked, when the answer is delivered and to whom it is
--- refused, and what a cancel or a stop still owes.
--- ==============================================================================

local h = require("tests.helpers")
local with_owner = require("tests.support.platform.input.synthetic_input.selection_double").run

local FOCUS = "atspi::1.5:/field"
local UNAVAILABLE = { false, "", "selection_unavailable" }

--- Reads once and answers what the callback received.
--- @return table answers One list of results per call.
local function read(owner, world, authorized, context)
	local answers = {}
	world.accepted = owner.read(FOCUS, authorized or function() return true end, function(...)
		answers[#answers + 1] = { ... }
	end, context)
	return answers
end

h.describe("selection read: what it asks", function()
	h.it("asks the helper for the exact field, for its own time", function()
		with_owner(nil, function(owner, world)
			local answers = read(owner, world, nil, 40)
			h.assert_eq({ world.accepted, answers }, { true, {} })
			local request = world.requests[1]
			h.assert_eq(request.field, { bus = ":1.5", path = "/field", role = "text" })
			h.assert_eq({ request.options.timeout_ms, request.options.context_chars, request.options.span }, { world.timeout, 40 })
			h.assert_eq(request.options.owner:match("^selection:"), "selection:")
			h.assert_eq({ request.options.authorized(), owner.is_settled() }, { true, false })
			world.answer({ text = "sel" })
			h.assert_eq(answers, {}, "not before the helper is over")
			world.settle()
			local receipt = answers[1][4]
			h.assert_eq({ #answers, answers[1][1], answers[1][2], answers[1][3], type(receipt) }, { 1, true, "sel", nil, "table" })
			h.assert_eq(receipt, {}, "the receipt says nothing by itself")
			h.assert_eq({ owner.is_settled(), request.options.authorized() }, { true, false })
			world.settle()
			h.assert_eq(#answers, 1)
		end)
	end)

	h.it("delivers an answer that came before the call returned", function()
		with_owner({ inline = { text = "now" } }, function(owner, world)
			local answers = read(owner, world)
			h.assert_eq({ world.accepted, #answers, answers[1][2], owner.is_settled() }, { true, 1, "now", true })
		end)
	end)

	h.it("passes on why there is no selection, and the text at the caret", function()
		for _, case in ipairs({ { { nil, "no_selection", { before = "a" } }, { false, "", "no_selection", nil, { before = "a" } } }, { { nil, nil, nil }, UNAVAILABLE }, { "none", UNAVAILABLE } }) do
			with_owner(nil, function(owner, world)
				local answers = read(owner, world)
				if case[1] ~= "none" then world.answer(unpack(case[1], 1, 3)) end
				world.settle()
				h.assert_eq(answers, { case[2] })
			end)
		end
	end)

	h.it("keeps a selection no longer than the receipt that names it, or than its own life", function()
		for _, action in ipairs({ "forget", "stop" }) do
			with_owner(nil, function(owner, world)
				local answers = read(owner, world)
				local kept = setmetatable({ { text = "private" } }, { __mode = "v" })
				world.answer(kept[1])
				world.settle()
				if action == "stop" then owner.stop() else answers[1] = nil end
				collectgarbage(); collectgarbage()
				h.assert_nil(kept[1], action)
				h.assert_eq(#answers, action == "stop" and 1 or 0)
			end)
		end
	end)

	h.it("needs someone to answer, and its admission callbacks", function()
		with_owner(nil, function(owner, world)
			local ok, err = pcall(owner.read, FOCUS, function() return true end, "x")
			h.assert_eq({ ok, #world.requests }, { false, 0 })
			h.assert_contains(err, "selection read callback required")
			for _, options in ipairs({ "x", {}, { focus_id = print }, { privacy_guard = print }, { focus_id = 1, privacy_guard = print } }) do
				ok, err = pcall(world.module.new, options)
				h.assert_eq(ok, false)
				h.assert_contains(err, "selection admission callbacks required")
			end
			h.assert_true(world.module.new({ focus_id = print, privacy_guard = print }) ~= nil)
		end)
	end)
end)

h.describe("selection read: who may ask", function()
	h.it("starts nothing for an action, a field or a place that is not admitted", function()
		for name, prepare in pairs({
			["not a check"] = function() return "x" end, refused = function() return function() return false end end, vague = function() return function() return 1 end end,
			raising = function() return function() error("gone") end end, private = function(world) world.blocked = true end, unknown = function(world) world.blocked = "?" end,
			["guard raises"] = function(world) world.on_guard = function() error("x") end end, moved = function(world) world.focus = "atspi::1.5:/other" end,
			["focus raises"] = function(world) world.on_focus = function() error("x") end end, ["no field"] = function(world) world.field = nil end,
			["no bus"] = function(world) world.field.native_bus_name = nil end, ["no path"] = function(world) world.field.native_object_path = 7 end,
			["other bus"] = function(world) world.field.native_bus_name = ":1.6" end, ["other path"] = function(world) world.field.native_object_path = "/f" end,
			["no time"] = function(world) world.timeout = 0 end,
		}) do
			with_owner(nil, function(owner, world)
				local answers = read(owner, world, prepare(world))
				h.assert_eq({ world.accepted, answers, #world.requests, owner.is_settled() }, { false, { UNAVAILABLE }, 0, true }, name)
			end)
		end
		with_owner(nil, function(owner, world)
			world.focus, world.field.native_bus_name, world.field.native_object_path = "", "", ""
			local called = 0
			h.assert_eq(owner.read("", function() return true end, function() called = called + 1 end), false)
			h.assert_eq({ called, #world.requests }, { 1, 0 })
		end)
	end)

	h.it("asks the action again after the places it looked at", function()
		with_owner(nil, function(owner, world)
			local allowed = true
			world.on_focus = function() allowed = false end
			local answers = read(owner, world, function() return allowed end)
			h.assert_eq({ answers, #world.requests }, { { UNAVAILABLE }, 0 })
		end)
	end)

	h.it("stops at a stop or a cancel made while it asks", function()
		for _, step in ipairs({ "on_guard", "on_focus" }) do
			for _, action in ipairs({ "stop", "cancel" }) do
				with_owner(nil, function(owner, world)
					world[step] = function() owner[action]() end
					local answers = read(owner, world)
					h.assert_eq({ world.accepted, answers, #world.requests, owner.is_settled() }, { false, { UNAVAILABLE }, 0, true }, step .. " " .. action)
				end)
			end
		end
		for stopped_at = 1, 2 do
			with_owner(nil, function(owner, world)
				local asked = 0
				read(owner, world, function() asked = asked + 1; if asked == stopped_at then owner.stop() end; return true end)
				h.assert_eq({ world.accepted, #world.requests }, { false, 0 }, "stopped at " .. stopped_at)
			end)
		end
	end)

	h.it("takes one read at a time and none after a stop", function()
		with_owner(nil, function(owner, world)
			read(owner, world)
			local second = read(owner, world)
			h.assert_eq({ world.accepted, second, #world.requests }, { false, { UNAVAILABLE }, 1 })
			world.answer({ text = "sel" }); world.settle()
			read(owner, world)
			h.assert_eq(#world.requests, 2)
			world.settle()
			h.assert_eq(owner.stop(), true)
			h.assert_eq({ read(owner, world), world.accepted, #world.requests }, { { UNAVAILABLE }, false, 2 })
		end)
	end)
end)

h.describe("selection read: whom it answers", function()
	h.it("gives no text to a place that changed before the helper was over", function()
		for name, change in pairs({ moved = function(world) world.focus = "atspi::1.5:/other" end, private = function(world) world.blocked = true end,
			revoked = function(world) world.allowed = false end, late = function(world) world.now = world.now + world.timeout + 1 end }) do
			for _, answer in ipairs({ { { text = "secret" } }, { nil, "no_selection", { before = "secret" } } }) do
				with_owner(nil, function(owner, world)
					world.allowed = true
					local answers = read(owner, world, function() return world.allowed end)
					world.answer(unpack(answer, 1, 3))
					change(world)
					world.settle()
					h.assert_eq(answers, { UNAVAILABLE }, name)
				end)
			end
		end
		with_owner(nil, function(owner, world)
			local answers = read(owner, world)
			world.answer(nil, "no_selection")
			world.focus = "atspi::1.5:/other"
			world.settle()
			h.assert_eq(answers, { { false, "", "no_selection" } }, "a reason alone names no text")
		end)
		with_owner(nil, function(owner, world)
			local answers = read(owner, world)
			world.answer({ text = "sel" })
			world.now = world.now + world.timeout
			world.settle()
			h.assert_eq(answers[1][2], "sel", "the last millisecond is in time")
		end)
	end)

	h.it("hears no answer of an action that is over", function()
		with_owner(nil, function(owner, world)
			world.allowed = true
			local answers = read(owner, world, function() return world.allowed end)
			world.allowed = false
			world.answer({ text = "secret" })
			world.allowed = true
			world.settle()
			h.assert_eq(answers, { UNAVAILABLE })
		end)
	end)

	h.it("delivers nothing before the helper really is over", function()
		with_owner(nil, function(owner, world)
			local answers = read(owner, world)
			world.answer({ text = "sel" })
			world.listener()
			world.settled_answer = 1
			world.listener()
			world.settled_answer = "raise"
			world.listener()
			h.assert_eq({ answers, owner.is_settled() }, { {}, false })
			world.settled_answer = nil
			world.settle()
			h.assert_eq(#answers, 1)
		end)
	end)
end)

h.describe("selection read: what a cancel owes", function()
	h.it("ends the helper and waits for it", function()
		for _, action in ipairs({ "cancel", "stop" }) do
			with_owner(nil, function(owner, world)
				local answers = read(owner, world)
				local authorized = world.requests[1].options.authorized
				world.answer({ text = "sel" })
				h.assert_eq({ owner[action](), world.cancels, authorized(), owner.is_settled() }, { false, 1, false, false }, action)
				world.answer({ text = "late" })
				world.settle()
				h.assert_eq({ answers, owner[action](), owner.is_settled() }, { { UNAVAILABLE }, true, true }, action)
			end)
		end
		with_owner(nil, function(owner, world)
			h.assert_eq({ owner.cancel(), world.cancels }, { true, 0 })
			local answers = read(owner, world)
			world.on_cancel = function() world.settle() end
			h.assert_eq({ owner.cancel(), answers }, { true, { UNAVAILABLE } })
			read(owner, world)
			world.on_cancel = function() error("gone") end
			h.assert_eq(owner.cancel(), false)
		end)
	end)

	h.it("is owed for good when nobody can say what the helper does", function()
		for name, change in pairs({
			raise = { start = function() error("half made") end }, text = { start = function() return "x" end },
			["no cancel"] = { without = "cancel" }, ["no settled"] = { without = "is_settled" }, ["no listener"] = { without = "on_settled" },
			refused = { registered = false }, ["told, then refused"] = { registered = function(listener) listener(); return false end, settled_answer = true }, vague = { registered = 1 }, ["listener raises"] = { registered = "raise" },
		}) do
			with_owner(change, function(owner, world)
				local answers = read(owner, world)
				h.assert_eq({ world.accepted, answers, owner.is_settled() }, { false, {}, false }, name)
				h.assert_eq(world.requests[1].options.authorized(), false, name)
				h.assert_eq({ world.cancels == 1, #world.logs }, { name ~= "raise" and name ~= "text" and name ~= "no cancel", name == "raise" and 1 or 0 }, name)
				if world.listener then world.settle() end
				h.assert_eq({ answers, owner.is_settled(), owner.cancel() }, { {}, false, false }, name)
			end)
		end
		with_owner({ start = function() error("x") end }, function(owner, world)
			read(owner, world)
			h.assert_eq(world.logs, { "error: Selection dispatch threw; native ownership remains inconclusive." })
		end)
		with_owner({ start = function() return nil end }, function(owner, world)
			h.assert_eq({ read(owner, world), world.accepted, owner.is_settled() }, { { UNAVAILABLE }, false, true }, "a helper that did not start owes nothing")
		end)
	end)

	h.it("ends a helper that was cancelled while it started", function()
		for _, action in ipairs({ "cancel", "stop" }) do
			with_owner(nil, function(owner, world)
				world.on_start = function() owner[action]() end
				local answers = read(owner, world)
				h.assert_eq({ world.accepted, world.cancels, answers, owner.is_settled() }, { true, 1, {}, false }, action)
				world.settle()
				h.assert_eq({ answers, owner.is_settled() }, { { UNAVAILABLE }, true }, action)
			end)
		end
	end)
end)
