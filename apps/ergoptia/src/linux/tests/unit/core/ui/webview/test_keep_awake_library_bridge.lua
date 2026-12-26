--- tests/unit/core/ui/webview/test_keep_awake_library_bridge.lua

--- ==============================================================================
--- MODULE: Anti-Sleep Library Window Bridge
--- DESCRIPTION:
--- What the Linux ports of the shared library host do: which page messages reach
--- it, what the page is handed, which file dialogs are asked and how the window
--- opens and closes. No dialog, capture or window is real.
--- ==============================================================================

local h = require("tests.helpers")
local Bridge = h.load_module("core.ui.ui.keep_awake_library_bridge")
local Host = require("shortcuts.engine.keep_awake.library_host")
local Capture = require("shortcuts.engine.actions.ocr_capture")
local Chooser = require("apps.ui.chooser")
local Paths = require("settings.engine.paths")
local Json = require("core.text.engine.json")
local Logger = require("core.logger.engine.shim")

local APP = "keep_awake_library"

--- Fields of a module replaced for one case, restored afterwards.
--- @param swaps table Each entry: { module, field, value }.
--- @param body function
local function swapped(swaps, body)
	local held = {}
	for index, swap in ipairs(swaps) do
		held[index] = swap[1][swap[2]]
		swap[1][swap[2]] = swap[3]
	end
	local ok, failure = pcall(body)
	for index = #swaps, 1, -1 do swaps[index][1][swaps[index][2]] = held[index] end
	if not ok then error(failure, 0) end
end

--- Runs a case over scripted authorities.
--- @param body function Receives the world: the state to pass and what happened.
local function with_world(body)
	local world = { hosts = {}, scripts = {}, hidden = {}, shown = {}, picks = {}, logs = {}, removed = {} }
	world.manager = {
		current_epoch = function(app)
			h.assert_eq(app, APP)
			if world.epoch_error then error("gone") end
			return world.epoch
		end,
		eval_js = function(app, script)
			h.assert_eq(app, APP)
			world.scripts[#world.scripts + 1] = script
		end,
		show = function(app)
			world.shown[#world.shown + 1] = app
			return world.show_answer
		end,
		hide = function(app) world.hidden[#world.hidden + 1] = app end,
	}
	world.library = { name = "store" }
	world.vision = {
		refresh_display_scale = function()
			world.scale_reads = (world.scale_reads or 0) + 1
			return 1.5
		end,
		import_image = function(source, destination, callback)
			world.imported = { source = source, destination = destination, callback = callback }
		end,
	}
	world.auto_click = { library = function() return world.library end, vision = function() return world.vision end }
	world.i18n = { get = function(key) return "t:" .. key end }
	world.shell = { name = "shell" }
	world.modal = function() end
	world.files = {
		read_with_status = function(path)
			if path == "/there" then return "bytes", "ok" end
			return "partial", "unreadable"
		end,
		write = function(path, bytes)
			world.written = { path, bytes }
			return world.write_answer
		end,
	}
	world.state = { webview_manager = world.manager, i18n = world.i18n, shell = world.shell, modal = world.modal,
		file_system = world.files, auto_click = world.auto_click }
	local swaps = {
		{ Host, "new", function(ports)
			local host = { ports = ports, messages = {} }
			host.on_message = function(message) host.messages[#host.messages + 1] = message end
			world.hosts[#world.hosts + 1] = host
			return host
		end },
		{ Capture, "select_region", function(callback) world.captured = callback end },
		{ Capture, "remove_capture", function(path) world.removed[#world.removed + 1] = path end },
		{ Chooser, "pick_path", function(shell, title, folder, start, modal, options)
			world.picks[#world.picks + 1] = { shell = shell, title = title, folder = folder, start = start,
				modal = modal, save = options.save, filter = options.filter }
			return world.pick_answer, "cancelled"
		end },
		{ Paths, "home", function() return "/home/fixture" end },
	}
	for _, level in ipairs({ "info", "warn", "error" }) do
		swaps[#swaps + 1] = { Logger, level, function(source)
			assert(source == "bridge.hsKeepAwake", "the log names its module")
			world.logs[#world.logs + 1] = level
		end }
	end
	Bridge.reset()
	swapped(swaps, function() body(world) end)
	Bridge.reset()
end

--- The ports of the host built for a first message.
local function ports_of(world)
	Bridge.on_message({ action = "edit" }, world.state)
	local first = world.hosts[1]
	return first.ports
end

h.describe("anti-sleep library bridge: page messages", function()
	h.it("answers the bridge name the page posts to", function()
		h.assert_eq(Bridge.bridge_name, "hsKeepAwake")
	end)

	h.it("keeps one host per page and builds a new one when a page reports ready", function()
		with_world(function(world)
			local first, second, third = { action = "ready" }, { action = "edit" }, { action = "ready" }
			h.assert_nil(Bridge.on_message(first, world.state))
			Bridge.on_message(second, world.state)
			h.assert_eq(#world.hosts, 1)
			h.assert_true(world.hosts[1].messages[1] == first and world.hosts[1].messages[2] == second)
			Bridge.on_message(third, world.state)
			h.assert_eq(#world.hosts, 2)
			h.assert_true(world.hosts[2].messages[1] == third)
			Bridge.reset()
			Bridge.on_message(second, world.state)
			h.assert_eq(#world.hosts, 3, "a closed window leaves no host behind")
		end)
	end)

	h.it("ignores what is not a message table", function()
		with_world(function(world)
			for _, payload in ipairs({ "ready", 4, true }) do h.assert_nil(Bridge.on_message(payload, world.state)) end
			h.assert_nil(Bridge.on_message(nil, world.state))
			h.assert_eq(#world.hosts, 0)
		end)
	end)

	h.it("handles only the page the manager still shows", function()
		local cases = {
			{ name = "current", epoch = 3, context = { epoch = 3 }, handled = true },
			{ name = "older", epoch = 4, context = { epoch = 3 }, handled = false },
			{ name = "closed", epoch = nil, context = { epoch = 3 }, handled = false },
			{ name = "manager raises", epoch = 3, fails = true, context = { epoch = 3 }, handled = false },
			{ name = "no context", epoch = 4, context = nil, handled = true },
			{ name = "no epoch", epoch = 4, context = {}, handled = true },
		}
		for _, case in ipairs(cases) do
			with_world(function(world)
				world.epoch, world.epoch_error = case.epoch, case.fails
				Bridge.on_message({ action = "edit" }, world.state, case.context)
				h.assert_eq(#world.hosts, case.handled and 1 or 0, case.name)
				h.assert_eq(world.logs, case.handled and {} or { "info" }, case.name)
			end)
		end
		with_world(function(world)
			world.manager.current_epoch = nil
			Bridge.on_message({ action = "edit" }, world.state, { epoch = 3 })
			h.assert_eq(#world.hosts, 1, "a manager without epochs cannot refuse")
		end)
	end)
end)

h.describe("anti-sleep library bridge: host ports", function()
	h.it("builds the host over the driver's library for Linux", function()
		with_world(function(world)
			local ports = ports_of(world)
			h.assert_true(ports.library == world.library)
			h.assert_eq(ports.os_name, "linux")
			h.assert_eq(ports.separator, "/")
			h.assert_eq(ports.translate("a.key"), "t:a.key")
		end)
	end)

	h.it("calls the page function with the payload, and nothing when it cannot be encoded", function()
		with_world(function(world)
			local ports = ports_of(world)
			ports.push("onDoc", { ok = true })
			h.assert_eq(world.scripts, { "if(window.onDoc) window.onDoc(" .. Json.encode({ ok = true }) .. ")" })
			ports.push("onDoc", { bad = function() end })
			h.assert_eq(#world.scripts, 1)
			h.assert_eq(world.logs, { "error" })
		end)
	end)

	h.it("reads the display scale only once a region was drawn", function()
		with_world(function(world)
			local ports, answers = ports_of(world), {}
			ports.capture_region(function(...) answers[#answers + 1] = { ... } end)
			h.assert_nil(world.scale_reads, "not before the drawing")
			world.captured(nil, "cancelled")
			h.assert_nil(world.scale_reads)
			h.assert_eq(answers[1][2], "cancelled")
			h.assert_nil(answers[1][3])
			world.captured("/tmp/region.png")
			h.assert_eq(answers[2], { "/tmp/region.png", nil, 1.5 })
		end)
	end)

	h.it("converts the image file the user picks into a private PNG", function()
		with_world(function(world)
			local ports = ports_of(world)
			world.pick_answer = "/pictures/a.webp"
			local done = function() end
			ports.convert_image(done)
			h.assert_eq(world.picks[1], { shell = world.shell, title = "t:keepawake.library.import_image",
				folder = false, start = "/home/fixture/", modal = world.modal, save = false })
			h.assert_eq(world.imported.source, "/pictures/a.webp")
			h.assert_true(world.imported.callback == done)
			local destination = world.imported.destination
			h.assert_eq(destination:sub(1, 1), "/")
			h.assert_eq(destination:sub(-4), ".png")
			h.assert_nil(io.open(destination:sub(1, -5), "rb"), "the name reservation is removed")
		end)
	end)

	h.it("converts nothing when no image is picked", function()
		with_world(function(world)
			local answer
			ports_of(world).convert_image(function(...) answer = { ... } end)
			h.assert_eq(answer, { nil, "cancelled" })
			h.assert_nil(world.imported)
			h.assert_eq(world.logs, { "info" })
		end)
	end)
end)

h.describe("anti-sleep library bridge: host ports (2)", function()
	h.it("asks a save panel for an export and an open panel for an import", function()
		with_world(function(world)
			local ports = ports_of(world)
			world.pick_answer = "/chosen.json"
			h.assert_eq(ports.save_path("night.json"), "/chosen.json")
			h.assert_eq(world.picks[1], { shell = world.shell, title = "t:keepawake.library.export", folder = false,
				start = "/home/fixture/night.json", modal = world.modal, save = true, filter = "*.json" })
			h.assert_eq(ports.open_path(), "/chosen.json")
			h.assert_eq(world.picks[2], { shell = world.shell, title = "t:keepawake.library.import", folder = false,
				start = "/home/fixture/", modal = world.modal, save = false, filter = "*.json" })
			h.assert_eq(world.logs, {})
		end)
	end)

	h.it("reads, writes and removes files through the driver's file owners", function()
		with_world(function(world)
			local ports = ports_of(world)
			h.assert_eq(ports.read_file("/there"), "bytes")
			h.assert_nil(ports.read_file("/broken"), "a partial read is not a file")
			world.write_answer = true
			h.assert_eq(ports.write_file("/out", "data"), true)
			h.assert_eq(world.written, { "/out", "data" })
			world.write_answer = "yes"
			h.assert_eq(ports.write_file("/out", "data"), false, "only an exact success counts")
			ports.remove_file("/tmp/x.png")
			h.assert_eq(world.removed, { "/tmp/x.png" })
		end)
	end)

	h.it("closes the window and forgets its host", function()
		with_world(function(world)
			ports_of(world).close()
			h.assert_eq(world.hidden, { APP })
			Bridge.on_message({ action = "edit" }, world.state)
			h.assert_eq(#world.hosts, 2)
		end)
	end)

	h.it("uses the driver's own modules when the state injects none", function()
		with_world(function(world)
			local names = { webview_manager = "core.ui.ui.webview_manager", i18n = "core.i18n.engine.i18n",
				file_system = "core.fs.adapters.file_system", auto_click = "shortcuts.engine.actions.auto_click",
				shell = "core.process.adapters.shell_runner" }
			local swaps = {}
			for field, name in pairs(names) do swaps[#swaps + 1] = { package.loaded, name, world[field]
				or world.state[field] } end
			swapped(swaps, function()
				world.epoch = 4
				Bridge.on_message({ action = "edit" }, nil, { epoch = 3 })
				h.assert_eq(#world.hosts, 0, "an older page of the driver's own manager")
				Bridge.on_message({ action = "edit" })
				local ports = world.hosts[1].ports
				h.assert_true(ports.library == world.library)
				h.assert_eq(ports.translate("k"), "t:k")
				h.assert_eq(ports.read_file("/there"), "bytes")
				world.pick_answer = "/p"
				ports.open_path()
				h.assert_true(world.picks[1].shell == world.shell)
				ports.close()
				h.assert_eq(world.hidden, { APP })
			end)
		end)
	end)
end)

h.describe("anti-sleep library bridge: opening", function()
	h.it("shows the library window and reports a refusal", function()
		local cases = { { answer = true, shown = true }, { answer = nil, shown = true }, { answer = false, shown = false } }
		for _, case in ipairs(cases) do
			with_world(function(world)
				world.show_answer = case.answer
				h.assert_eq(Bridge.open(world.state), case.shown)
				h.assert_eq(world.shown, { APP })
				h.assert_eq(world.logs, case.shown and {} or { "warn" })
			end)
		end
		with_world(function(world)
			swapped({ { package.loaded, "core.ui.ui.webview_manager", world.manager } }, function()
				world.show_answer = true
				h.assert_eq(Bridge.open(), true)
				h.assert_eq(world.shown, { APP })
			end)
		end)
	end)
end)
