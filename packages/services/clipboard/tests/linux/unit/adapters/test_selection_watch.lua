--- tests/unit/clipboard/adapters/test_selection_watch.lua

--- ==============================================================================
--- MODULE: Clipboard Watch and Reader Tests (Linux)
--- DESCRIPTION:
--- When the history starts to listen, what it hears, and when it gives up, under
--- Wayland and X11; then how a content is read: which formats, how much at most.
--- Stand-in programs answer, except to the bound of a read, which is the process
--- owner's.
--- ==============================================================================

local helpers = require("tests.helpers")
local Counter = require("clipboard.adapters.wayland_selection_counter")
local DisplayServer = require("core.ui.engine.display_server")
local Reader = require("clipboard.adapters.selection_reader")
local Watch = require("clipboard.adapters.selection_watch")

--- Runs a body over scripted programs, on a session of this kind.
local function with_session(wayland, options, body)
	local held = DisplayServer.is_wayland
	DisplayServer.is_wayland = function() return wayland end
	local world = { events = {}, programs = {}, timers = {} }
	world.ports = {
		has_command = function(name) return not (options.missing or {})[name] end,
		getenv = function(name) return name == "DISPLAY" and (options.display or ":0") or nil end,
		after = function(_, fn)
			world.timers[#world.timers + 1] = fn
			return #world.timers
		end,
		cancel = function(handle) world.timers[handle] = nil end,
		start_process = function(executable, arguments, process_options, done)
			local program = { name = executable, arguments = arguments, out = process_options.on_output, done = done }
			world.programs[#world.programs + 1] = program
			return { started = true, cancel = function() program.canceled = true end }
		end,
	}
	world.listener = {
		on_begin = function(tool) world.events[#world.events + 1] = "begin " .. tool end,
		on_change = function() world.events[#world.events + 1] = "change" end,
		on_end = function() world.events[#world.events + 1] = "end" end,
	}
	local ok, failure = pcall(body, world)
	Watch.stop()
	Counter.stop()
	DisplayServer.is_wayland = held
	if not ok then error(failure, 0) end
end

helpers.describe("clipboard watch under Wayland", function()
	helpers.it("takes the first line for what was there, the others for copies", function()
		with_session(true, {}, function(world)
			Watch.start(world.listener, world.ports)
			helpers.assert_eq(#world.events, 0)
			world.programs[1].out("\n", "stdout")
			world.programs[1].out("\n\n", "stdout")
			helpers.assert_eq(world.events, { "begin wl-paste", "change", "change" })
			Watch.stop()
			helpers.assert_true(world.programs[1].canceled)
		end)
	end)

	helpers.it("hears the first copy made on an empty clipboard", function()
		with_session(true, {}, function(world)
			Watch.start(world.listener, world.ports)
			world.timers[1]()
			world.programs[1].out("\n", "stdout")
			helpers.assert_eq(world.events, { "begin wl-paste", "change" })
		end)
	end)

	helpers.it("shares the tap-hold check's watcher, and leaves it running", function()
		with_session(true, {}, function(world)
			helpers.assert_true(Counter.start(world.ports))
			world.programs[1].out("\n", "stdout")
			Watch.start(world.listener, world.ports)
			helpers.assert_eq(#world.programs, 1, "one watcher for both")
			world.programs[1].out("\n", "stdout")
			helpers.assert_eq(world.events, { "begin wl-paste", "change" })
			Watch.stop()
			helpers.assert_nil(world.programs[1].canceled)
			helpers.assert_eq((Counter.read()), 2)
			world.programs[1].out("\n", "stdout")
			helpers.assert_eq(#world.events, 2, "a stopped watch hears nothing")
			Counter.stop()
			helpers.assert_true(world.programs[1].canceled)
		end)
	end)

	helpers.it("listens to nothing without wl-paste, and may be asked again", function()
		with_session(true, { missing = { ["wl-paste"] = true } }, function(world)
			local listener = { on_change = function() end, on_end = function() end }
			helpers.assert_eq(Counter.listen(listener, world.ports), false)
			helpers.assert_eq(#world.programs, 0)
			helpers.assert_eq(Counter.listen(listener, world.ports), false, "no listener was kept")
		end)
		with_session(true, {}, function(world)
			local start = world.ports.start_process
			world.ports.start_process = function() return { started = false, error = "ENOENT" } end
			local listener = { on_change = function() end, on_end = function() end }
			helpers.assert_eq(Counter.listen(listener, world.ports), false)
			world.ports.start_process = start
			helpers.assert_eq(Counter.listen(listener, world.ports), true)
			helpers.assert_eq((pcall(Counter.listen, listener, world.ports)), false, "one listener at a time")
			Counter.unlisten()
			helpers.assert_true(world.programs[1].canceled)
		end)
	end)

	helpers.it("goes through Xwayland where the compositor offers no watch, else gives up", function()
		with_session(true, {}, function(world)
			Watch.start(world.listener, world.ports)
			world.programs[1].done()
			helpers.assert_eq(#world.programs, 2)
			world.programs[2].out("ready\n", "stdout")
			helpers.assert_eq(world.events, { "begin xclip" })
		end)
		with_session(true, { display = "" }, function(world)
			Watch.start(world.listener, world.ports)
			world.programs[1].done()
			helpers.assert_eq(world.events, { "end" })
		end)
	end)
end)

helpers.describe("clipboard watch under X11", function()
	helpers.it("hears whole lines only, once the worker listens", function()
		with_session(false, {}, function(world)
			Watch.start(world.listener, world.ports)
			world.programs[1].out("rea", "stdout")
			helpers.assert_eq(#world.events, 0)
			world.programs[1].out("dy\nchan", "stdout")
			world.programs[1].out("ge\nchange\n", "stdout")
			helpers.assert_eq(world.events, { "begin xclip", "change", "change" })
			world.programs[1].done()
			world.programs[1].out("change\n", "stdout")
			helpers.assert_eq(world.events[4], "end")
			helpers.assert_eq(#world.events, 4)
		end)
	end)

	helpers.it("does not start without the program that reads the formats", function()
		with_session(false, { missing = { xclip = true } }, function(world)
			Watch.start(world.listener, world.ports)
			helpers.assert_eq(#world.programs, 0)
			helpers.assert_eq(world.events, { "end" })
		end)
	end)
end)

helpers.describe("clipboard reader", function()
	--- A reader whose programs answer from a table of formats.
	local function reader_of(tool, targets)
		local calls = {}
		return Reader.new(tool, function(name, arguments, options, done)
			helpers.assert_eq(name, tool)
			calls[#calls + 1] = table.concat(arguments, " ")
			local listing = calls[#calls]:find("TARGETS", 1, true) or calls[#calls]:find("list-types", 1, true)
			local answer = listing and table.concat(targets.names, "\n") .. "\n" or nil
			for index = 1, #arguments do answer = answer or targets[arguments[index]] end
			-- Without a format, the tool gives the text.
			if not calls[#calls]:find("%-t") then answer = answer or targets.UTF8_STRING end
			if answer then options.on_output(answer, "stdout") end
			done({ ok = answer ~= nil })
			return { started = true, cancel = function() end }
		end), calls
	end

	helpers.it("tells a password manager's copy from its formats alone", function()
		for _, tool in ipairs({ Watch.TOOL.WAYLAND, Watch.TOOL.X11 }) do
			local reader, calls = reader_of(tool, { names = { "text/plain", "UTF8_STRING", "x-kde-passwordManagerHint" },
				["x-kde-passwordManagerHint"] = "secret" })
			local offers
			reader.offers(function(answer) offers = answer end)
			helpers.assert_true(offers.concealed)
			for _, call in ipairs(calls) do helpers.assert_nil(call:find("UTF8_STRING", 1, true), "the text is not asked for") end
		end
	end)

	helpers.it("reads a text and a picture of an ordinary copy", function()
		local reader = reader_of(Watch.TOOL.X11, { names = { "UTF8_STRING", "image/png" }, UTF8_STRING = "hello", ["image/png"] = "PNG bytes" })
		local offers, text, picture
		reader.offers(function(answer) offers = answer end)
		helpers.assert_eq(offers.concealed, false)
		helpers.assert_true(offers.text)
		helpers.assert_true(offers.picture)
		reader.text(100, function(answer) text = answer end)
		helpers.assert_eq(text, "hello")
		reader.picture(100, function(answer) picture = answer end)
		helpers.assert_eq(picture, "PNG bytes")
	end)

	helpers.it("stops the read under way, whose answer never comes", function()
		local canceled, answered = 0, false
		local reader = Reader.new(Watch.TOOL.X11, function()
			return { started = true, cancel = function() canceled = canceled + 1 end }
		end)
		reader.cancel()
		helpers.assert_eq(canceled, 0, "nothing is read yet")
		reader.text(100, function() answered = true end)
		reader.cancel()
		reader.cancel()
		helpers.assert_eq({ canceled, answered }, { 1, false })
	end)

	helpers.it("drops a content past the bound, through the real process owner", function()
		local uv = require("luv")
		local OwnedProcess = require("core.process.adapters.owned_process")
		local reader = Reader.new(Watch.TOOL.X11, function(_, _, options, done)
			return OwnedProcess.start("/usr/bin/head", { "-c", "5000", "/dev/zero" }, options, done)
		end)
		local function read(most)
			local answered, answer = false, nil
			reader.picture(most, function(bytes) answered, answer = true, bytes end)
			uv.update_time()
			local deadline = uv.now() + 10000
			while not answered and uv.now() < deadline do
				uv.run("nowait")
				uv.sleep(1)
				uv.update_time()
			end
			helpers.assert_true(answered)
			return answer
		end
		helpers.assert_eq(#read(5000), 5000)
		helpers.assert_nil(read(4999))
	end)
end)
