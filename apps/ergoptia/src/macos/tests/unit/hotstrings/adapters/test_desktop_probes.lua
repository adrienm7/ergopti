--- tests/unit/hotstrings/adapters/test_desktop_probes.lua

--- ==============================================================================
--- MODULE: Hotstring Desktop Adapters
--- DESCRIPTION:
--- What the templates and the per-application rules read from macOS, and what
--- they answer when a read raises or has nothing to give.
--- ==============================================================================

local helpers = require("tests.helpers")

local DESKTOP = "hotstrings.adapters.template_desktop"
local FRONT = "hotstrings.adapters.front_application"

local function raises() error("unreadable") end

--- Runs `body` over a fresh adapter and this `hs`, restoring the former one.
local function with_adapter(name, fake, body, modules)
	local names = { name, "core.logger.engine.logger" }
	for module in pairs(modules or {}) do names[#names + 1] = module end
	local original = _G.hs
	_G.hs = fake
	local ok, failure = pcall(helpers.with_fresh_modules, names, function()
		local logs = {}
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, message, ...)
				logs[#logs + 1] = level .. " " .. string.format(message, ...)
				logs.tag = tag
			end
		end })
		for module, double in pairs(modules or {}) do package.loaded[module] = double end
		body(require(name), logs)
	end)
	_G.hs = original
	if not ok then error(failure, 0) end
end

local function application(bundle, name, title)
	return {
		bundleID = function() return bundle end,
		name = function() return name end,
		focusedWindow = function()
			return title and { title = function() return title end } or nil
		end,
	}
end

helpers.describe("front application adapter", function()
	local function front_of(app, processInfo)
		return { application = { frontmostApplication = app }, processInfo = processInfo }
	end

	helpers.it("names the application in front, or says it could not read it", function()
		with_adapter(FRONT, front_of(function() return application("com.example.a", "A") end), function(Front)
			helpers.assert_eq({ Front.frontmost_bundle_id() }, { true, "com.example.a" })
			helpers.assert_eq({ Front.frontmost_identity() }, { true, "com.example.a", "A" })
		end)
		with_adapter(FRONT, front_of(function() return nil end), function(Front)
			helpers.assert_eq({ Front.frontmost_bundle_id() }, { true })
			helpers.assert_eq({ Front.frontmost_identity() }, { true })
			helpers.assert_eq(select("#", Front.frontmost_identity()), 3, "read, bundle and name, both absent")
		end)
		with_adapter(FRONT, front_of(raises), function(Front)
			helpers.assert_eq((Front.frontmost_bundle_id()), false)
			helpers.assert_eq((Front.frontmost_identity()), false)
		end)
	end)

	helpers.it("reports each activation and nothing else", function()
		local seen, started, emit = {}, 0, nil
		local fake = { application = { watcher = { activated = 5, new = function(callback)
			emit = callback
			return { start = function() started = started + 1 end }
		end } } }
		with_adapter(FRONT, fake, function(Front)
			local watcher = Front.watch(function(bundle, name) seen[#seen + 1] = { bundle, name } end)
			helpers.assert_not_nil(watcher)
			helpers.assert_eq(started, 1)
			emit("B", 4, application("com.example.b", "B"))
			helpers.assert_eq(seen, {})
			emit("B", 5, application("com.example.b", "B"))
			emit(7, 5, { bundleID = raises })
			emit("C", 5, nil)
			helpers.assert_eq(seen, { { "com.example.b", "B" }, {}, { nil, "C" } })
		end)
	end)

	helpers.it("watches nothing without the watcher, and names its own bundle", function()
		for _, fake in ipairs({ {}, { application = {} } }) do
			with_adapter(FRONT, fake, function(Front) helpers.assert_nil(Front.watch(function() end)) end)
		end
		with_adapter(FRONT, { processInfo = { bundleID = "com.example.own" } }, function(Front)
			helpers.assert_eq(Front.own_bundle_id(), "com.example.own")
		end)
		with_adapter(FRONT, { processInfo = false }, function(Front)
			helpers.assert_nil(Front.own_bundle_id())
		end)
	end)
end)

helpers.describe("template desktop adapter: the window and the machine", function()
	local function desktop(app)
		return { application = { frontmostApplication = function() return app end } }
	end

	helpers.it("reads the title only when asked", function()
		with_adapter(DESKTOP, desktop(application("com.example.a", "A", "Draft")), function(Desktop)
			helpers.assert_eq(Desktop.frontmost(false), { name = "A", bundle_id = "com.example.a" })
			helpers.assert_eq(Desktop.frontmost(true), { name = "A", bundle_id = "com.example.a", title = "Draft" })
		end)
		for _, app in ipairs({ application("b", "B", nil),
			{ bundleID = function() return "b" end, name = function() return "B" end, focusedWindow = function()
				return { title = raises }
			end } }) do
			with_adapter(DESKTOP, desktop(app), function(Desktop)
				helpers.assert_eq(Desktop.frontmost(true).title, "")
			end)
		end
		with_adapter(DESKTOP, desktop(nil), function(Desktop)
			helpers.assert_nil(Desktop.frontmost(true))
			helpers.assert_nil(Desktop.address_bar(function() return "never" end))
		end)
		local asked = 0
		local fake = desktop(nil)
		fake.axuielement = { applicationElement = function() asked = asked + 1; error("no application") end }
		with_adapter(DESKTOP, fake, function(Desktop)
			helpers.assert_nil(Desktop.address_bar(function() return "never" end))
			helpers.assert_eq(asked, 0, "Accessibility is not asked without an application")
		end)
	end)

	helpers.it("walks the focused window's Accessibility tree", function()
		local root = { attributeValue = function(_, name) return "root:" .. name end }
		local fake = desktop(application("a", "A"))
		fake.axuielement = { applicationElement = function()
			return { attributeValue = function(_, name) return name == "AXFocusedWindow" and root or nil end }
		end }
		with_adapter(DESKTOP, fake, function(Desktop)
			helpers.assert_eq(Desktop.address_bar(function(node, tree)
				return table.concat({ tree.children(node), tree.role(node), tree.value(node) }, " ")
			end), "root:AXChildren root:AXRole root:AXValue")
		end)
		for _, given in ipairs({ { url = "https://a.example/" }, "https://a.example/" }) do
			root = { attributeValue = function(_, name) return name == "AXURL" and given or nil end }
			with_adapter(DESKTOP, fake, function(Desktop)
				helpers.assert_eq(Desktop.address_bar(function(node, tree) return tree.url(node) end), "https://a.example/")
			end)
		end
		fake.axuielement = { applicationElement = raises }
		with_adapter(DESKTOP, fake, function(Desktop)
			helpers.assert_nil(Desktop.address_bar(function() return "never" end))
		end)
	end)

	helpers.it("answers the user, the machine, the locale, the battery and a new identifier", function()
		local fake = { host = { names = function() return { "studio.local", "other" } end,
			locale = { current = function() return "fr_FR" end }, uuid = function() return "AB-CD" end },
			battery = { percentage = function() return 41 end },
			fs = { pathToAbsolute = function(path) return "/real" .. path end } }
		with_adapter(DESKTOP, fake, function(Desktop)
			helpers.assert_eq(Desktop.host(), "studio")
			helpers.assert_eq(Desktop.locale(), "fr_FR")
			helpers.assert_eq(Desktop.battery_percent(), 41)
			helpers.assert_eq(Desktop.uuid(), "ab-cd")
			helpers.assert_eq(Desktop.real_path("/x"), "/real/x")
			helpers.assert_eq(Desktop.user(), os.getenv("USER"))
		end)
		for _, names in ipairs({ function() return {} end, function() return nil end, raises }) do
			with_adapter(DESKTOP, { host = { names = names } }, function(Desktop)
				helpers.assert_nil(Desktop.host())
				helpers.assert_nil(Desktop.battery_percent())
			end)
		end
	end)
end)

helpers.describe("template desktop adapter: what it starts", function()
	helpers.it("runs AppleScript by its absolute path and stops only what started", function()
		for _, started in ipairs({ true, false }) do
			local ran, terminated = {}, 0
			local runner = { run = function(binary, arguments, done)
				ran = { binary, arguments[1], arguments[2], done }
				return started, { terminate = function() terminated = terminated + 1 end }
			end }
			with_adapter(DESKTOP, {}, function(Desktop)
				local done = function() end
				Desktop.run_osascript("return 1", done)()
				helpers.assert_eq(ran, { "/usr/bin/osascript", "-e", "return 1", done })
				helpers.assert_eq(terminated, started and 1 or 0)
			end, { ["core.process.adapters.shell_runner"] = runner })
		end
	end)

	helpers.it("plays the beep, and says when the sound is missing", function()
		local played, asked = 0, nil
		local fake = { sound = { getByName = function(name)
			asked = name
			return { play = function() played = played + 1; return true end }
		end } }
		with_adapter(DESKTOP, fake, function(Desktop)
			helpers.assert_eq(Desktop.beep(), true)
			helpers.assert_eq({ played, asked }, { 1, "Funk" })
		end)
		with_adapter(DESKTOP, { sound = { getByName = function() return nil end } }, function(Desktop, logs)
			helpers.assert_eq(Desktop.beep(), false)
			helpers.assert_eq(logs, { "warn The system sound Funk is unavailable; no beep was played.",
				tag = "hotstrings.adapters.template_desktop" })
		end)
		with_adapter(DESKTOP, { sound = { getByName = function() return { play = raises } end } }, function(Desktop)
			helpers.assert_eq(Desktop.beep(), false)
		end)
	end)

	helpers.it("opens an address only when macOS accepts it", function()
		for _, answer in ipairs({ true, false }) do
			local opened
			with_adapter(DESKTOP, { urlevent = { openURL = function(url) opened = url; return answer end } },
				function(Desktop)
					helpers.assert_eq(Desktop.open_url("https://example.com"), answer)
					helpers.assert_eq(opened, "https://example.com")
				end)
		end
	end)

	helpers.it("names the personal folder without its trailing slash, or none", function()
		for given, expected in pairs({ ["/u/mine//"] = "/u/mine", ["/u/mine"] = "/u/mine", [""] = false }) do
			local paths = { get = function(key) return key == "PersonalHotstringsDir" and given or nil end }
			with_adapter(DESKTOP, {}, function(Desktop)
				helpers.assert_eq(Desktop.personal_folder() or false, expected)
			end, { ["settings.engine.paths"] = paths })
		end
		with_adapter(DESKTOP, {}, function(Desktop)
			helpers.assert_nil(Desktop.personal_folder())
		end, { ["settings.engine.paths"] = { get = function() return 4 end } })
	end)
end)
