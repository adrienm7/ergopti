--- tests/unit/platform/focus/test_running_application_reads.lua

--- ==============================================================================
--- MODULE: Running Application Reads
--- DESCRIPTION:
--- Each lookup answers an application of the process list, or nothing when the
--- list, the process or the native call is missing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.running_application"
local object, raises, nothing = World.object, World.raises, World.nothing

--- Runs body while the global `hs` is exactly this value.
local function with_native(native, body)
	World.with_adapter(MODULE, {}, function(running)
		_G.hs = native
		body(running)
	end)
end

--- A Mac whose process list holds these applications.
local function listing(apps)
	return { application = { runningApplications = function() return apps end } }
end

helpers.describe("running application: an exact name", function()
	helpers.it("prefers the application with the highest activation kind, then the first listed", function()
		local cases = {
			{ { 0, 1 }, 2, "a Dock application after an accessory" }, { { 1, 0 }, 1, "a Dock application first" },
			{ { 1, 1 }, 1, "two Dock applications" }, { { -1, -1 }, 1, "two background applications" },
			{ { raises, 0 }, 2, "a kind that cannot be read ranks last" }, { { "9", 0 }, 2, "a kind that is text ranks last" },
			{ { raises, -1 }, 1, "an unreadable kind ranks as a background one" },
			{ { -1, nothing }, 1, "a missing kind ranks as a background one" },
		}
		for _, case in ipairs(cases) do
			local apps = {}
			for index, kind in ipairs(case[1]) do apps[index] = object({ name = "Twin", kind = kind }) end
			with_native(listing(apps), function(running)
				helpers.assert_true(rawequal(running.by_name("Twin"), apps[case[2]]), case[3])
			end)
		end
	end)

	helpers.it("passes over an application whose name cannot be read", function()
		local mail = object({ name = "Mail", kind = 1 })
		with_native(listing({ object({ name = raises, kind = 1 }), mail }), function(running)
			helpers.assert_true(rawequal(running.by_name("Mail"), mail), "the readable one")
			helpers.assert_nil(running.by_name("native refusal"), "a refusal is no name")
		end)
	end)

	helpers.it("answers nil for an empty name even when an application has none", function()
		with_native(listing({ object({ name = "", kind = 1 }), object({ name = 7, kind = 1 }) }), function(running)
			helpers.assert_nil(running.by_name(""), "an empty name")
			helpers.assert_nil(running.by_name(7), "a number is no name")
		end)
	end)
end)

helpers.describe("running application: a bundle identifier", function()
	helpers.it("answers the first process of that bundle, nil without a list", function()
		local first, asked = object({}), {}
		local answers = { ["com.example.mail"] = { first, object({}) }, ["com.example.gone"] = {} }
		with_native({ application = { applicationsForBundleID = function(id) asked[#asked + 1] = id; return answers[id] end } },
			function(running)
				helpers.assert_true(rawequal(running.by_bundle_id("com.example.mail"), first), "the first process")
				helpers.assert_nil(running.by_bundle_id("com.example.gone"), "no process")
				helpers.assert_nil(running.by_bundle_id("com.example.unknown"), "no list")
				helpers.assert_nil(running.by_bundle_id(""), "an empty identifier")
				helpers.assert_nil(running.by_bundle_id(7), "a number is no identifier")
				helpers.assert_eq(asked, { "com.example.mail", "com.example.gone", "com.example.unknown" },
					"only real identifiers reach the system")
			end)
	end)
end)

helpers.describe("running application: the list, the front and this process", function()
	helpers.it("answers what the system lists", function()
		local front, own = object({ pid = 7 }), object({ pid = 42 })
		with_native({ application = { runningApplications = function() return { front, own } end,
			frontmostApplication = function() return front end,
			applicationForPID = function(pid) return pid == 42 and own or nil end }, processInfo = { processID = 42 } },
			function(running)
				helpers.assert_eq(#running.all(), 2, "every application")
				helpers.assert_true(rawequal(running.all()[1], front), "in the system's order")
				helpers.assert_true(rawequal(running.frontmost(), front), "the front application")
				helpers.assert_true(rawequal(running.current(), own), "this process")
				helpers.assert_eq(running.is_current(own), true, "this process is itself")
				helpers.assert_eq(running.is_current(front), false, "another application is not")
			end)
	end)

	helpers.it("answers nothing when the system offers no such read", function()
		for _, native in ipairs({ false, 7, {}, { application = 7 }, { application = {} },
			{ application = { runningApplications = nothing, frontmostApplication = nothing, applicationsForBundleID = nothing,
				applicationForPID = nothing } } }) do
			with_native(native, function(running)
				helpers.assert_eq(running.all(), {}, "an empty list")
				helpers.assert_nil(running.by_name("Mail"), "no application by name")
				helpers.assert_nil(running.by_bundle_id("com.example.mail"), "no application by bundle")
				helpers.assert_nil(running.frontmost(), "nothing in front")
				helpers.assert_nil(running.current(), "no application for this process")
			end)
		end
	end)

	helpers.it("answers no process of its own when only the identifier is known", function()
		for _, application in ipairs({ false, {}, { applicationForPID = 7 } }) do
			with_native({ application = application, processInfo = { processID = 42 } }, function(running)
				helpers.assert_nil(running.current(), "no lookup is offered")
			end)
		end
	end)

	helpers.it("never looks up a process id the system does not give", function()
		for _, process_info in ipairs({ false, 7, {}, { processID = "42" } }) do
			local asked = 0
			with_native({ application = { applicationForPID = function() asked = asked + 1; return object({}) end },
				processInfo = process_info }, function(running)
				helpers.assert_nil(running.current(), "this process is unknown")
				helpers.assert_eq(asked, 0, "no lookup without a number")
				helpers.assert_eq(running.is_current(object({ pid = 42 })), false, "no application is it")
			end)
		end
	end)
end)
