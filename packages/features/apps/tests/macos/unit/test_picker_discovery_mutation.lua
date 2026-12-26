--- tests/unit/apps/test_picker_discovery_mutation.lua

--- ==============================================================================
--- MODULE: Application Picker Discovery Mutation Guards
--- DESCRIPTION:
--- Discovery argv, folder admission, choices, cache boundaries and start
--- receipts of apps/engine/picker.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.menu.picker_mutation_fixture")

local with_picker = Fixture.with_picker
local messages = Fixture.messages
local discover = Fixture.discover
local finish = Fixture.finish


local SCOPE = "app_picker"
local FIND_TAIL = { "-maxdepth", "2", "-name", "*.app", "-not", "-name", ".*", "-print0" }

--- The expected argv for a set of roots.
local function argv(...)
	local out = { "-H" }
	for _, root in ipairs({ ... }) do out[#out + 1] = root end
	for _, token in ipairs(FIND_TAIL) do out[#out + 1] = token end
	return out
end

local function folder_cases()
	helpers.it("refuses a missing callback", function()
		with_picker(function(picker, world)
			picker.discover_apps("nope")
			helpers.assert_eq(messages(world, "error"), { "discover_apps() requires a callback — nothing discovered." })
			helpers.assert_eq(world.spawns, {})
		end)
	end)

	helpers.it("refuses a HOME that is not absolute", function()
		for _, home in ipairs({ false, "relative/home", "" }) do
			with_picker(function(picker, world)
				world.home = home or nil
				helpers.assert_eq(discover(picker), { { success = false } })
				helpers.assert_eq(messages(world, "error"),
					{ "Application discovery requires an absolute HOME directory; discovery refused." })
				helpers.assert_eq(world.spawns, {})
			end)
		end
	end)

	helpers.it("scans the required and user application folders with find", function()
		with_picker(function(picker, world)
			world.home = "/Users/t//"
			discover(picker)
			helpers.assert_eq(world.spawns[1].bin, "/usr/bin/find")
			helpers.assert_eq(world.spawns[1].args, argv("/Applications", "/System/Applications",
				"/Users/t/Applications"))
			helpers.assert_eq(world.lines, { { "debug", SCOPE, "Discovering installed applications…" } })
		end)
	end)

	helpers.it("skips an absent user folder and never repeats a required root", function()
		with_picker(function(picker, world)
			world.statuses["/Users/t/Applications"] = "absent"
			discover(picker)
			helpers.assert_eq(world.spawns[1].args, argv("/Applications", "/System/Applications"))
			helpers.assert_eq(messages(world, "debug")[2],
				"Optional user Applications directory is absent; scanning system applications only.")
			world.home = "/"
			discover(picker)
			helpers.assert_eq(world.spawns[2].args, argv("/Applications", "/System/Applications"))
		end)
	end)

	helpers.it("refuses a required or unclassifiable folder", function()
		with_picker(function(picker, world)
			world.statuses["/System/Applications"] = "absent"
			helpers.assert_eq(discover(picker), { { success = false } })
			helpers.assert_eq(messages(world, "error"), { "Cannot validate required application directory "
				.. "'/System/Applications' (absent); discovery refused: detail of /System/Applications." })
			helpers.assert_eq(world.spawns, {})
		end)
		with_picker(function(picker, world)
			world.statuses["/Users/t/Applications"] = "error"
			helpers.assert_eq(discover(picker), { { success = false } })
			helpers.assert_eq(messages(world, "error"), { "Cannot classify optional user Applications directory; "
				.. "discovery refused: detail of /Users/t/Applications." })
			helpers.assert_eq(world.spawns, {})
		end)
	end)
end

local function listing_cases()
	helpers.it("turns the bundle list into sorted, unique, iconed choices", function()
		with_picker(function(picker, world)
			local sized = {}
			local image = { setSize = function(_, size) sized[#sized + 1] = size end }
			local stubborn = { setSize = function() error("cannot size") end }
			world.plists["/A/beta.app"] = { CFBundleIdentifier = "id.beta" }
			world.plists["/A/Alpha.app"] = { CFBundleIdentifier = "id.alpha" }
			world.plists["/A/gamma.app"] = { CFBundleIdentifier = "id.gamma" }
			world.plists["/A/delta.app"] = "junk"
			world.icons = { ["id.beta"] = image, ["id.alpha"] = "raise", ["id.gamma"] = stubborn }
			local results = discover(picker)
			finish(world, 1, "/A/beta.app", "/A/Alpha.app", "/A/beta.app", "/A/notes.txt", "/A/gamma.app", "/A/delta.app")
			helpers.assert_eq(results[1].success, true)
			local choices = results[1].choices
			helpers.assert_eq(choices, {
				{ text = "Alpha", subText = "/A/Alpha.app", bundleID = "id.alpha", appPath = "/A/Alpha.app" },
				{ text = "beta", subText = "/A/beta.app", image = image, bundleID = "id.beta", appPath = "/A/beta.app" },
				{ text = "delta", subText = "/A/delta.app", appPath = "/A/delta.app" },
				{ text = "gamma", subText = "/A/gamma.app", image = stubborn, bundleID = "id.gamma",
					appPath = "/A/gamma.app" },
			})
			helpers.assert_eq(sized, { { w = 18, h = 18 } })
			helpers.assert_eq(world.icon_requests, { "id.beta", "id.alpha", "id.gamma" })
			helpers.assert_eq(messages(world, "info"), { "Application discovery completed (4 app(s))." })
		end)
	end)

	helpers.it("accepts an empty listing", function()
		with_picker(function(picker, world)
			local results = discover(picker)
			world.spawns[1].done(0, "")
			helpers.assert_eq(results, { { choices = {}, success = true } })
		end)
	end)

	helpers.it("sorts many equally named bundles without failing", function()
		with_picker(function(picker, world)
			local results = discover(picker)
			local paths = {}
			for index = 1, 60 do paths[index] = "/A/" .. index .. "/Same.app" end
			finish(world, 1, table.unpack(paths))
			helpers.assert_eq(#results[1].choices, 60)
		end)
	end)

	helpers.it("refuses failed, missing and truncated output without caching it", function()
		local cases = {
			{ 1, "/A/a.app\0", "Application discovery failed (exit 1); result was not cached." },
			{ 0, nil, "Application discovery returned nothing (exit 0)." },
			{ 0, "/A/a.app\0/A/b", "Application discovery returned incomplete path framing; result was not cached." },
		}
		for _, case in ipairs(cases) do
			with_picker(function(picker, world)
				local results = discover(picker)
				world.spawns[1].done(case[1], case[2])
				world.spawns[1].done(0, "")
				helpers.assert_eq(results, { { success = false } })
				helpers.assert_eq(messages(world, "warn"), { case[3] })
				discover(picker)
				helpers.assert_eq(#world.spawns, 2)
			end)
		end
	end)
end

local function cache_cases()
	helpers.it("serves the cache for sixty seconds of the same HOME only", function()
		with_picker(function(picker, world)
			local first = discover(picker)
			finish(world, 1, "/A/a.app")
			for _, offset in ipairs({ 0, 59 }) do
				world.now = 1000 + offset
				local cached = discover(picker)
				helpers.assert_eq(cached[1].success, true)
				helpers.assert_true(cached[1].choices == first[1].choices)
			end
			helpers.assert_eq(#world.spawns, 1)
			helpers.assert_eq(messages(world, "debug")[2], "Serving 1 application(s) from cache.")
			for _, offset in ipairs({ 60, -1 }) do
				world.now = 1000 + offset
				discover(picker)
			end
			helpers.assert_eq(#world.spawns, 3)
			world.now = 1000
			world.home = "/Users/other"
			discover(picker)
			helpers.assert_eq(#world.spawns, 4)
		end)
	end)

	helpers.it("does not let an obsolete scan replace the cache", function()
		with_picker(function(picker, world)
			local old = discover(picker)
			local new = discover(picker)
			finish(world, 2, "/A/new.app")
			finish(world, 1, "/A/old.app")
			helpers.assert_eq(old[1].choices[1].text, "old")
			helpers.assert_eq(discover(picker)[1].choices[1].text, "new")
			helpers.assert_eq(new[1].choices[1].text, "new")
			local found = false
			for _, message in ipairs(messages(world, "debug")) do
				if message == "Obsolete application discovery completed; shared cache was not replaced." then found = true end
			end
			helpers.assert_true(found)
		end)
	end)
end

local function start_cases()
	helpers.it("reports a scan that does not start", function()
		for _, mode in ipairs({ "false", "truthy", "raise" }) do
			with_picker(function(picker, world)
				if mode == "false" then world.started = false
				elseif mode == "truthy" then world.started = 1
				else world.start_raises = true end
				world.on_start = function(done) done(0, "") end
				local results = discover(picker)
				world.spawns[1].done(0, "")
				helpers.assert_eq(results, { { success = false } })
				helpers.assert_eq(messages(world, "error"), { "Could not start the application discovery subprocess." })
			end)
		end
	end)

	helpers.it("delivers the first inline completion after the start receipt", function()
		with_picker(function(picker, world)
			local order = {}
			world.on_start = function(done)
				done(0, "/A/first.app\0")
				done(0, "/A/second.app\0")
				order[#order + 1] = "started"
			end
			picker.discover_apps(function(choices, success)
				order[#order + 1] = choices[1].text .. tostring(success)
			end)
			helpers.assert_eq(order, { "started", "firsttrue" })
		end)
	end)
end

helpers.describe("picker discovery", function()
	folder_cases()
	listing_cases()
	cache_cases()
	start_cases()
end)
