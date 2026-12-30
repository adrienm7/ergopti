--- tests/unit/platform/focus/secure_field/test_focused_element.lua

--- ==============================================================================
--- MODULE: Focused Element Classification Tests
--- DESCRIPTION:
--- What the detector says when the application, its element or one attribute
--- cannot be read: no verdict from an inspection, a secure field in the cache,
--- and an application left alone only when it did not answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.secure_field_detector"
local AX = "onboarding.adapters.accessibility_permission"
local UNREADABLE = "focused Accessibility element is unavailable"
local object, raises, nothing = World.object, World.raises, World.nothing

--- An accessibility element answering these attributes; a function answers for itself.
local function element(attributes, pid)
	return object({ pid = pid or 4242, attributeValue = function(_, name)
		local answer = attributes[name]
		if type(answer) == "function" then return answer() end
		return answer
	end })
end

--- An application whose focused element is the one given.
local function application_focusing(focused)
	return element({ AXFocusedUIElement = type(focused) == "function" and focused or function() return focused end })
end

--- Runs body over a detector whose Accessibility calls are given; false removes the namespace.
local function with_detector(axuielement, body, front)
	World.with_adapter(MODULE, { native = { axuielement = axuielement or nil,
		application = { frontmostApplication = front or function() return object({ pid = 4242 }) end } } },
		function(detector, reported, native)
			native.axuielement = axuielement or nil
			body(detector, reported)
		end)
end

--- The Accessibility calls of a Mac where every application focuses this element.
local function focusing(focused)
	return { applicationElementForPID = function() return application_focusing(focused) end }
end

local PLAIN = element({ AXRole = "AXTextField" })
local SECURE = element({ AXRole = "AXSecureTextField" })

helpers.describe("secure field: leaving an unanswering application alone", function()
	--- Classifies an element while recording which processes are put in the cooldown.
	local function cooled(focused)
		local marked = {}
		World.with_adapter(MODULE, { modules = { [AX] = { UNANSWERED_ERROR = "no.answer",
			mark_unanswered = function(pid) marked[#marked + 1] = pid end } } }, function(detector)
			-- The detector bound the real module when it loaded: read it again over the double.
			package.loaded[MODULE] = nil
			detector = require(MODULE)
			detector.isElementSecure(focused)
		end)
		return marked
	end

	local function refusal(detail) return function() return nil, detail end end

	helpers.it("marks the process of each read left unanswered", function()
		helpers.assert_eq(cooled(element({ AXRole = refusal("AX: no.answer (-25204)"), AXSubrole = refusal("no.answer") }, 77)),
			{ 77, 77 }, "both reads of process 77")
	end)

	helpers.it("marks nothing for any other outcome", function()
		local cases = {
			{ "another refusal", refusal("no such attribute") },
			{ "a wording that only resembles it", refusal("no answer") },
			{ "a detail that is not text", refusal({}) },
			{ "a value beside the detail", function() return "AXTextField", "no.answer" end },
			{ "a raised refusal", function() error("no.answer", 0) end },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(cooled(element({ AXRole = case[2] }, 77)), {}, case[1])
		end
		helpers.assert_eq(cooled(element({ AXRole = refusal("no.answer") }, raises)), {}, "a process that cannot be named")
	end)
end)

helpers.describe("secure field: inspecting one application", function()
	helpers.it("tells why nothing was classified", function()
		local reachable = focusing(PLAIN)
		local cases = {
			{ reachable, nil, "PID", "no application" }, { reachable, object({ pid = raises }), "PID", "a quit application" },
			{ reachable, object({ pid = "42" }), "PID", "a process id that is text" },
			{ false, 42, "API", "no Accessibility namespace" }, { {}, 42, "API", "no element lookup" },
			{ { applicationElementForPID = nothing }, 42, UNREADABLE, "no application element" },
			{ focusing(nothing), 42, UNREADABLE, "nothing focused" },
			{ { applicationElementForPID = raises }, 42, "native refusal", "a raised refusal" },
		}
		for _, case in ipairs(cases) do
			with_detector(case[1], function(detector)
				for _, inspect in ipairs({ detector.inspectFocusedElement, detector.inspectFocusedElementWithReceipt }) do
					local answers = table.pack(inspect(case[2]))
					helpers.assert_nil(answers[1], case[4] .. " has no verdict")
					helpers.assert_contains(answers[2], case[3], case[4] .. " is explained")
					helpers.assert_nil(answers[3], case[4] .. " has no element")
				end
			end)
		end
	end)

	helpers.it("hands over the very element it classified", function()
		for _, case in ipairs({ { PLAIN, false }, { SECURE, true } }) do
			with_detector(focusing(case[1]), function(detector)
				local secure, detail, focused = detector.inspectFocusedElementWithReceipt(42)
				helpers.assert_eq(secure, case[2], "the verdict")
				helpers.assert_nil(detail, "no failure")
				helpers.assert_true(rawequal(focused, case[1]), "the same element")
				helpers.assert_eq(select("#", detector.inspectFocusedElement(42)), 2, "a plain inspection keeps it private")
			end)
		end
	end)

	helpers.it("calls the absence of an element not secure and incompletely known", function()
		with_detector(false, function(detector, reported)
			local known
			helpers.assert_eq(detector.isElementSecure(nil, function(complete) known = complete end), false, "no element")
			helpers.assert_eq(known, false, "nothing was read")
			helpers.assert_eq(detector.isElementSecure(nil), false, "an observer is optional")
			helpers.assert_eq(reported(), {}, "no read failed")
		end)
	end)
end)

helpers.describe("secure field: the cached verdict", function()
	local function refused() return nil, "Messaging failed" end

	helpers.it("fails closed after a plain field when the next read classifies nothing", function()
		local lookup = { application = application_focusing(PLAIN) }
		local front = { ask = function() return object({ pid = 4242 }) end }
		local failures = {
			{ "no application in front", function() front.ask = nothing end },
			{ "an unreadable front application", function() front.ask = raises end },
			{ "no process id", function() front.ask = function() return object({ pid = nothing }) end end },
			{ "a refused focus read", function() lookup.application = application_focusing(refused) end },
			{ "a raised focus read", function() lookup.application = application_focusing(raises) end },
			{ "no application element", function() lookup.application = nil end },
		}
		local healthy_application, healthy_front = lookup.application, front.ask
		with_detector({ applicationElementForPID = function() return lookup.application end }, function(detector)
			for _, failure in ipairs(failures) do
				lookup.application, front.ask = healthy_application, healthy_front
				detector.refresh()
				helpers.assert_eq(detector.isSecureField(), false, "a plain field before " .. failure[1])
				failure[2]()
				detector.refresh()
				helpers.assert_eq(detector.isSecureField(), true, failure[1])
			end
		end, function() return front.ask() end)
	end)

	helpers.it("traces only a refusal to name the front application", function()
		for _, case in ipairs({ { nothing, {} }, { raises, { "debug " .. MODULE } } }) do
			with_detector(focusing(PLAIN), function(detector, reported)
				detector.refresh()
				helpers.assert_eq(reported(), case[2], "the reported lines")
			end, case[1])
		end
	end)

	helpers.it("tells its observer once whether the field was known, and in which process", function()
		local cases = {
			{ focusing(PLAIN), nil, true, 4242, "a plain field" }, { focusing(SECURE), nil, true, 4242, "a secure field" },
			{ focusing(element({})), nil, false, 4242, "a field without a role" },
			{ focusing(nothing), nil, false, nil, "nothing focused" },
			{ focusing(PLAIN), nothing, false, nil, "no application" }, { focusing(PLAIN), raises, false, nil, "a refusal" },
		}
		for _, case in ipairs(cases) do
			with_detector(case[1], function(detector)
				local seen = {}
				detector.refresh(function(known, pid) seen[#seen + 1] = { known = known, pid = pid } end)
				helpers.assert_eq(seen, { { known = case[3], pid = case[4] } }, case[5])
			end, case[2])
		end
	end)

	helpers.it("refuses an observer that cannot be called", function()
		with_detector(focusing(PLAIN), function(detector)
			local ok, message = pcall(detector.refresh, "observer")
			helpers.assert_eq(ok, false, "text is no observer")
			helpers.assert_contains(message, "observer", "the refusal names it")
			helpers.assert_eq(detector.isSecureField(), true, "nothing was classified")
		end)
	end)
end)
