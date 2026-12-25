--- tests/unit/diagnostics/engine/field_check/test_session_check_behaviour.lua

--- ==============================================================================
--- MODULE: Session Health Check Behaviour (Linux)
--- DESCRIPTION:
--- Each step's state and value at its edges, over scripted facts, udevadm and
--- libinput output and the notification server's replies.
--- ==============================================================================

local helpers = require("tests.helpers")
local Check = require("diagnostics.engine.field_check.session_check")
local Report = require("diagnostics.engine.field_check.report")

local KEYBOARD = "ID_INPUT_KEYBOARD=1\n"

--- Runs the check over facts and a world of answers.
local function run(facts, world)
	world = world or {}
	local report = Report.new_report("session")
	local calls, finished = {}, 0
	Check.run({
		facts = function() return facts or {} end,
		run = function(argv, done)
			calls[#calls + 1] = table.concat(argv, " ")
			if world.refuse then return nil, world.refuse end
			local key = argv[1] == "libinput" and "libinput" or argv[4]:sub(8)
			local answer = world[key] or { 0, argv[1] == "libinput" and "" or KEYBOARD }
			done(answer[1], answer[2], answer[3])
			if world.twice then done(1, "") end
			return {}
		end,
		bus = function(args, done)
			calls[#calls + 1] = args[5]
			if world.bus_refuse then return nil, world.bus_refuse end
			local answer = world[args[5]]
			if answer == nil then
				answer = { args[5] == "GetServerInformation" and { data = { "srv" } } or { data = { {} } } }
			end
			done(answer[1], answer[2])
			return {}
		end,
	}, report, function() finished = finished + 1 end)
	helpers.assert_eq(finished, 1, "finishes once")
	local by_id, order = {}, {}
	for _, step in ipairs(report.result().steps) do
		by_id[step.id] = { step.state, step.value }
		order[#order + 1] = step.id
	end
	return by_id, order, calls
end

local function devices(extra)
	local base = { keyboard_name = "VK", keyboard = "/dev/input/event1", pointer = "/dev/input/event2" }
	for key, value in pairs(extra or {}) do base[key] = value end
	return base
end

helpers.describe("session check parsers behaviour", function()
	helpers.it("parses udevadm properties, last value and empty values included", function()
		helpers.assert_eq(Check.parse_udev("A=1\nB_2=x=y\nC=\nbad line\n=3\nA=2\n"), { A = "2", B_2 = "x=y", C = "" })
		helpers.assert_eq(Check.parse_udev(nil), {})
	end)

	helpers.it("reads the capabilities of the named device only", function()
		local text = "Device: Other\nCapabilities: pointer\n\nDevice:   VK  \nKernel: /dev/x\nCapabilities:  keyboard tablet-pad\n"
		helpers.assert_eq(Check.parse_libinput(text, "VK"), { keyboard = true, ["tablet-pad"] = true })
		helpers.assert_eq(Check.parse_libinput(text, "Other"), { pointer = true })
		helpers.assert_eq(Check.parse_libinput("Device: VK\nKernel: x\n", "VK"), {})
		helpers.assert_nil(Check.parse_libinput(text, "Missing"))
		helpers.assert_nil(Check.parse_libinput(nil, "VK"))
	end)

	helpers.it("turns free text into a closed token of at most the shared length", function()
		helpers.assert_eq(Check.token("  French (Ergopti) "), "French_Ergopti")
		helpers.assert_eq(Check.token("a.b+c-d"), "a.b+c-d")
		helpers.assert_eq(Check.token("!!x!!"), "x")
		helpers.assert_nil(Check.token("!!!"))
		helpers.assert_nil(Check.token(""))
		helpers.assert_nil(Check.token(nil))
		helpers.assert_nil(Check.token(12))
		helpers.assert_eq(Check.token(string.rep("a", 49)), string.rep("a", 48))
		helpers.assert_eq(Check.token(string.rep("a", 48)), string.rep("a", 48))
	end)
end)

helpers.describe("session check in-process steps behaviour", function()
	helpers.it("answers unknown, unanswered or idle where a fact is absent", function()
		local steps = run({})
		helpers.assert_eq(steps.install_origin, { "info", "unknown" })
		helpers.assert_eq(steps.reload_path, { "fail", "no_launcher" })
		helpers.assert_eq(steps.input_groups, { "fail", "no_input+no_uinput" })
		helpers.assert_eq(steps.uinput_rule, { "fail", "missing" })
		helpers.assert_eq(steps.focus_script, { "skip", "no_compositor_source" })
		helpers.assert_eq(steps.text_automation, { "info", "unbound" })
		helpers.assert_eq(steps.accessibility_bus, { "info", "unknown" })
		helpers.assert_eq(steps.active_layout, { "fail", "unresolved" })
		helpers.assert_eq(steps.kde_layout_watch, { "skip", "not_kde_wayland" })
		helpers.assert_eq(steps.lgi_module, { "fail", "missing" })
		helpers.assert_eq(steps.hook_restarts, { "pass", "0" })
		helpers.assert_eq(steps.emergency_stop, { "pass" })
		helpers.assert_eq(steps.clipboard_restore, { "pass", "0" })
		helpers.assert_eq(steps.dispatch_latency, { "skip", "no_keys" })
		helpers.assert_eq(steps.hotpath_slow, { "info", "0" })
		helpers.assert_eq(steps.virtual_keyboard_class, { "skip", "no_device" })
		helpers.assert_eq(steps.virtual_pointer_class, { "skip", "not_created" })
		helpers.assert_eq(steps.touchpad_not_grabbed, { "pass", "0" })
	end)

	helpers.it("records the steps in their fixed order", function()
		local _, order = run({})
		helpers.assert_eq(order, { "install_origin", "reload_path", "input_groups", "uinput_rule", "focus_script",
			"text_automation", "accessibility_bus", "active_layout", "kde_layout_watch", "lgi_module", "hook_restarts",
			"emergency_stop", "clipboard_restore", "dispatch_latency", "hotpath_slow", "virtual_keyboard_class",
			"virtual_pointer_class", "libinput_keyboard", "touchpad_not_grabbed", "notify_server", "notify_persistence" })
	end)

	helpers.it("names the install, the group missing and the rule's group", function()
		local steps = run({ install = { kind = "deb", launcher = true }, groups = { "uinput" },
			uinput_rule = { present = true, group = "uinput" } })
		helpers.assert_eq(steps.reload_path, { "pass", "deb" })
		helpers.assert_eq(steps.input_groups, { "fail", "no_input" })
		helpers.assert_eq(steps.uinput_rule, { "pass" })
		steps = run({ groups = { "input", "uinput" }, uinput_rule = { present = true } })
		helpers.assert_eq(steps.input_groups, { "pass" })
		helpers.assert_eq(steps.uinput_rule, { "fail", "wrong_group:unknown" })
	end)

	helpers.it("reads each compositor's focus state", function()
		helpers.assert_eq(run({ focus = { desktop = "kde" } }).focus_script, { "fail", "unanswered" })
		helpers.assert_eq(run({ focus = { desktop = "kde", script_state = "error" } }).focus_script, { "fail", "error" })
		helpers.assert_eq(run({ focus = { desktop = "gnome" } }).focus_script, { "pass", "reporting" })
	end)

	helpers.it("names the text automation mode and reason", function()
		helpers.assert_eq(run({ text_automation = { state = "off" } }).text_automation, { "info", "off:none" })
		helpers.assert_eq(run({ text_automation = { state = "a", reason = "b", accessibility = "on" } }).text_automation,
			{ "info", "a:b" })
		helpers.assert_eq(run({ text_automation = { accessibility = "on" } }).accessibility_bus, { "info", "on" })
	end)

	helpers.it("states the KDE watch and lgi", function()
		local steps = run({ layout = { name = "us", kde_wayland = true } })
		helpers.assert_eq(steps.kde_layout_watch, { "fail", "idle" })
		steps = run({ layout = { name = "us", kde_wayland = true, watch = "watching" },
			lgi = { found = true, runtime = "5.1" } })
		helpers.assert_eq(steps.kde_layout_watch, { "pass", "watching" })
		helpers.assert_eq(steps.active_layout, { "pass", "us" })
		helpers.assert_eq(steps.lgi_module, { "pass", "5.1" })
	end)

	helpers.it("judges the hook, the clipboard and the latency sample", function()
		local steps = run({ hook_lifetime = { outages = "2" }, hook_stop = { deliberate = true },
			clipboard_restore_failures = 1, dispatch = { n = 4, sum_ms = 10, max_ms = 7, slow = 3 } })
		helpers.assert_eq(steps.hook_restarts, { "fail", "2" })
		helpers.assert_eq(steps.emergency_stop, { "pass" })
		helpers.assert_eq(steps.clipboard_restore, { "fail", "1" })
		helpers.assert_eq(steps.dispatch_latency, { "info", "average:2.50+maximum:7.00" })
		helpers.assert_eq(steps.hotpath_slow, { "info", "3" })
		steps = run({ hook_stop = { deliberate = false }, dispatch = { n = 1 } })
		helpers.assert_eq(steps.emergency_stop, { "fail", "stopped" })
		helpers.assert_eq(steps.dispatch_latency, { "info", "average:0.00+maximum:0.00" })
	end)
end)

helpers.describe("session check device steps behaviour", function()
	helpers.it("asks udevadm about each virtual device", function()
		local _, _, calls = run({ devices = devices() })
		helpers.assert_eq(calls[1], "udevadm info --query=property --name=/dev/input/event1")
		helpers.assert_eq(calls[2], "udevadm info --query=property --name=/dev/input/event2")
		helpers.assert_eq(calls[3], "libinput list-devices")
	end)

	helpers.it("classifies the virtual keyboard: a keyboard and no pointer of any kind", function()
		local function keyboard(text)
			return run({ devices = devices() }, { ["/dev/input/event1"] = { 0, text } }).virtual_keyboard_class
		end
		helpers.assert_eq(keyboard(KEYBOARD), { "pass" })
		helpers.assert_eq(keyboard("ID_INPUT_KEYBOARD=0\n"), { "fail", "not_keyboard" })
		helpers.assert_eq(keyboard(""), { "fail", "not_keyboard" })
		for property, name in pairs({ ID_INPUT_MOUSE = "mouse", ID_INPUT_TOUCHPAD = "touchpad",
			ID_INPUT_POINTINGSTICK = "pointingstick", ID_INPUT_TABLET = "tablet" }) do
			helpers.assert_eq(keyboard(KEYBOARD .. property .. "=1\n"), { "fail", name }, property)
			helpers.assert_eq(keyboard(KEYBOARD .. property .. "=0\n"), { "pass" })
		end
		helpers.assert_eq(keyboard(KEYBOARD .. "ID_INPUT_TABLET=1\nID_INPUT_MOUSE=1\n"), { "fail", "mouse" })
	end)

	helpers.it("classifies the virtual pointer: a mouse and no keyboard", function()
		local function pointer(text)
			return run({ devices = devices() }, { ["/dev/input/event2"] = { 0, text } }).virtual_pointer_class
		end
		helpers.assert_eq(pointer("ID_INPUT_MOUSE=1\n"), { "pass" })
		helpers.assert_eq(pointer("ID_INPUT_MOUSE=1\n" .. KEYBOARD), { "fail", "keyboard" })
		helpers.assert_eq(pointer("ID_INPUT_TOUCHPAD=1\n"), { "fail", "touchpad" })
		helpers.assert_eq(pointer("X=1\n"), { "fail", "not_pointer" })
	end)

	helpers.it("skips a missing udevadm and fails a refused one", function()
		local steps = run({ devices = devices() }, { refuse = "not_found" })
		helpers.assert_eq(steps.virtual_keyboard_class, { "skip", "no_udevadm" })
		helpers.assert_eq(steps.virtual_pointer_class, { "skip", "no_udevadm" })
		helpers.assert_eq(steps.libinput_keyboard, { "skip", "no_libinput" })
		steps = run({ devices = devices() }, { refuse = "other" })
		helpers.assert_eq(steps.virtual_keyboard_class, { "fail", "error" })
		helpers.assert_eq(steps.libinput_keyboard, { "skip", "unreadable" })
		steps = run({ devices = devices() }, { ["/dev/input/event1"] = { 1, "" }, ["/dev/input/event2"] = { nil, nil, "timeout" } })
		helpers.assert_eq(steps.virtual_keyboard_class, { "fail", "exit" })
		helpers.assert_eq(steps.virtual_pointer_class, { "fail", "timeout" })
		steps = run({ devices = devices() }, { ["/dev/input/event1"] = { nil, nil, nil } })
		helpers.assert_eq(steps.virtual_keyboard_class, { "fail", "error" })
	end)

	helpers.it("takes one answer per command", function()
		local steps = run({ devices = devices() }, { twice = true })
		helpers.assert_eq(steps.virtual_keyboard_class, { "pass" })
	end)

	helpers.it("judges libinput's capabilities of the keyboard", function()
		local function libinput(capabilities, name)
			local text = "Device: " .. (name or "VK") .. "\nCapabilities: " .. capabilities .. "\n"
			return run({ devices = devices() }, { libinput = { 0, text } }).libinput_keyboard
		end
		helpers.assert_eq(libinput("keyboard"), { "pass" })
		helpers.assert_eq(libinput("keyboard pointer touch"), { "fail", "pointer" })
		helpers.assert_eq(libinput("keyboard touch"), { "fail", "touch" })
		helpers.assert_eq(libinput("switch"), { "fail", "not_keyboard" })
		helpers.assert_eq(libinput("keyboard", "Else"), { "skip", "not_listed" })
	end)

	helpers.it("finds a grabbed touchpad among several paths, or says one could not be read", function()
		local facts = { devices = devices(), grabbed = { "/g1", "/g2", "/g3" } }
		local steps, _, calls = run(facts)
		helpers.assert_eq(steps.touchpad_not_grabbed, { "pass", "3" })
		helpers.assert_eq({ calls[4], calls[5], calls[6] }, {
			"udevadm info --query=property --name=/g1", "udevadm info --query=property --name=/g2",
			"udevadm info --query=property --name=/g3" })
		steps = run(facts, { ["/g2"] = { 0, "ID_INPUT_TOUCHPAD=1\n" }, ["/g3"] = { 1, "" } })
		helpers.assert_eq(steps.touchpad_not_grabbed, { "fail", "touchpad_grabbed" })
		steps = run(facts, { ["/g2"] = { 1, "" } })
		helpers.assert_eq(steps.touchpad_not_grabbed, { "pass", "unclassified" })
		steps = run(facts, { ["/g1"] = { 0, "ID_INPUT_TOUCHPAD=0\n" } })
		helpers.assert_eq(steps.touchpad_not_grabbed, { "pass", "3" })
	end)
end)

helpers.describe("session check notification server behaviour", function()
	local function server(facts, world)
		local steps, _, calls = run(facts, world)
		return steps.notify_server, steps.notify_persistence, calls
	end

	helpers.it("needs both a server and notify-send, and names the server", function()
		local one = server({ notify_send = true }, { GetServerInformation = { { data = { "KDE Plasma" } } } })
		helpers.assert_eq(one, { "pass", "KDE_Plasma" })
		helpers.assert_eq(server({ notify_send = true }, { GetServerInformation = { { data = {} } } }), { "pass", "unnamed" })
		helpers.assert_eq(server({ notify_send = false }, {}), { "fail", "no_notify_send" })
	end)

	helpers.it("skips persistence without a server and skips the whole check without busctl", function()
		for _, case in ipairs({
			{ { bus_refuse = "not_found" }, { "skip", "no_busctl" } },
			{ { bus_refuse = "error" }, { "fail", "no_server" } },
			{ { GetServerInformation = { nil, "timeout" } }, { "fail", "no_server" } },
			{ { GetServerInformation = { {} } }, { "fail", "no_server" } },
		}) do
			local notify, persistence, calls = server({ notify_send = true }, case[1])
			helpers.assert_eq(notify, case[2])
			helpers.assert_eq(persistence, { "skip", "no_server" })
			for _, call in ipairs(calls) do helpers.assert_true(call ~= "GetCapabilities") end
		end
	end)

	helpers.it("passes persistence only when the capability is listed", function()
		local function capabilities(data)
			local _, persistence = server({ notify_send = true }, { GetCapabilities = { { data = data } } })
			return persistence
		end
		helpers.assert_eq(Check.PERSISTENCE_CAPABILITY, "persistence")
		helpers.assert_eq(capabilities({ { "body", "persistence" } }), { "pass" })
		helpers.assert_eq(capabilities({ { "body" } }), { "info", "no_persistence" })
		helpers.assert_eq(capabilities({ "persistence" }), { "info", "no_persistence" })
		helpers.assert_eq(capabilities({}), { "info", "no_persistence" })
		local _, persistence = server({ notify_send = true }, { GetCapabilities = { nil, "exit" } })
		helpers.assert_eq(persistence, { "info", "no_persistence" })
	end)
end)
