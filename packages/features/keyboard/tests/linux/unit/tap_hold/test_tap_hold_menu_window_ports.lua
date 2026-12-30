--- tests/unit/keyboard/tap_hold/test_tap_hold_menu_window_ports.lua

--- ==============================================================================
--- MODULE: Linux Tap-Hold Windows, what their host gives the shared session
--- DESCRIPTION:
--- The ports of the home row window and of the keyboards editor: the file they
--- read, the order of the picker, the key they hear, the decisions they tell.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAMES = { "tap_hold.ui.home_row", "tap_hold.ui.keyboards_editor", "tap_hold.ui.user_file",
	"tap_hold.engine.home_row_editor", "tap_hold.engine.keyboards_editor", "core.ui.ui.session_window",
	"tap_hold.engine.manager", "gestures.engine.manager", "shortcuts.ui.action_picker.bridge",
	"platform.input.keyboard_hook", "tap_hold.engine.keyboards_apart", "tap_hold.ui.menu_tap_holds",
	"settings.engine.paths" }

--- Runs body with `doubles` in place of the modules, all restored after.
local function replacing(doubles, body)
	local saved = {}
	for _, name in ipairs(NAMES) do saved[name], package.loaded[name] = package.loaded[name], nil end
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, err = xpcall(body, debug.traceback)
	for _, name in ipairs(NAMES) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

--- Loads a window module and returns the ports its open() hands the session.
local function ports_of(module, editor, doubles, body)
	local host = { sent = {} }
	doubles["core.ui.ui.session_window"] = {
		new = function(spec)
			host.spec = spec
			return { send = function(_, owner, state) host.sent[#host.sent + 1] = { owner, state } end }
		end,
		page = function() return {} end,
	}
	doubles[editor] = { APP_ID = "app", RECEIVE = "receive", BRIDGE_NAME = "bridge", OFF_REASON = "off",
		DATA_PATH = "x", fingering_path = function() return host.fingering end,
		open = function(_, ports) host.ports = ports("owner") return true end }
	replacing(doubles, function()
		local window = require(module)
		helpers.assert_eq(window.open(), true)
		body(host.ports, host)
	end)
end

--- Runs body(path) over a file holding `text`, removed after.
local function with_file(text, body)
	local path = os.tmpname()
	local file = assert(io.open(path, "w"))
	file:write(text)
	file:close()
	local ok, err = pcall(body, path)
	os.remove(path)
	if not ok then error(err, 0) end
end

helpers.describe("tap_hold (linux): the windows' reader of the user's file", function()
	local function read_at(path)
		local result
		replacing({ ["tap_hold.engine.manager"] = { user_path = function() return path end } }, function()
			result = { pcall(require("tap_hold.ui.user_file").read) }
		end)
		return result[1], result[2]
	end

	helpers.it("answers an empty document without a file, and decodes the one there is", function()
		local ok, document = read_at(os.tmpname() .. ".missing")
		helpers.assert_eq({ ok, document }, { true, {} })
		with_file("[tap_hold]\nenabled = true\n", function(path)
			local read, decoded = read_at(path)
			helpers.assert_eq({ read, decoded.tap_hold.enabled }, { true, true })
		end)
	end)

	helpers.it("refuses a file that cannot be read, naming it", function()
		local ok, failure = read_at("/")
		helpers.assert_eq({ ok, failure }, { false, "the tap-hold file cannot be read: /" })
	end)
end)

helpers.describe("tap_hold (linux): the home row window's ports", function()
	local function home(doubles, body)
		ports_of("tap_hold.ui.home_row", "tap_hold.engine.home_row_editor", doubles, body)
	end

	helpers.it("names itself in the logs, reads the lone tap window and the stored fingering", function()
		local manager = { lone_tap_max_ms = function() return 750 end }
		with_file("{\"profile\":1}", function(path)
			home({ ["tap_hold.engine.manager"] = manager }, function(ports, host)
				helpers.assert_true(type(host.spec.name) == "string" and host.spec.name ~= "")
				helpers.assert_eq(ports.lone_tap_ms(), 750)
				host.fingering = path
				helpers.assert_eq(ports.fingering(), "{\"profile\":1}")
			end)
		end)
	end)

	helpers.it("tells only the decisions of keys the page knows", function()
		local watch
		local manager = { watch_home_row = function(callback) watch = callback return true end }
		home({ ["tap_hold.engine.manager"] = manager }, function(ports)
			local told = {}
			ports.test(function(key, became) told[#told + 1] = { key, became } end)
			local ok = pcall(watch, 33, "modifier")
			pcall(watch, 100000, "letter")
			helpers.assert_eq({ ok, told }, { true, { { "KeyF", "modifier" } } })
			ports.test(nil)
			helpers.assert_nil(watch)
		end)
	end)
end)

helpers.describe("tap_hold (linux): the keyboards editor's ports", function()
	local function editor(doubles, body)
		ports_of("tap_hold.ui.keyboards_editor", "tap_hold.engine.keyboards_editor", doubles, body)
	end

	--- The doubles a pick needs, over these tap actions and labels.
	local function picking(actions, labels, answer)
		local seen = {}
		return seen, {
			["tap_hold.engine.manager"] = { tap_actions = function() return actions end,
				is_tap_action = function() return true end },
			["gestures.engine.manager"] = { get_action_parameter_spec = function() return nil end },
			["tap_hold.ui.menu_tap_holds"] = { _tap_hold_action_label = function(id) return labels[id] or id end },
			["shortcuts.ui.action_picker.bridge"] = { open = function(spec) seen.spec = spec return answer end },
		}
	end

	helpers.it("lists the actions by name, and answers whether the picker opened", function()
		for _, case in ipairs({ { answer = false, opened = false }, { answer = true, opened = true },
			{ opened = true } }) do
			local seen, doubles = picking({ "c", "a", "b" }, { a = "001", b = "002", c = "003" }, case.answer)
			editor(doubles, function(ports, host)
				helpers.assert_true(type(host.spec.name) == "string" and host.spec.name ~= "")
				helpers.assert_eq(ports.pick({ name = "Tab" }, "a", function() end), case.opened)
				local first = {}
				for _, item in ipairs(seen.spec.items) do
					if item.label:match("^00") then first[#first + 1] = item.id end
				end
				helpers.assert_eq(first, { "a", "b", "c" })
				for index = 2, #seen.spec.items do
					helpers.assert_true(seen.spec.items[index - 1].label <= seen.spec.items[index].label, "sorted")
				end
			end)
		end
	end)

	helpers.it("lists actions that share one name", function()
		local actions, labels = {}, {}
		for index = 1, 60 do actions[index], labels["same" .. index] = "same" .. index, "Same" end
		local seen, doubles = picking(actions, labels, true)
		editor(doubles, function(ports)
			ports.pick({ name = "Tab" }, "a", function() end)
			helpers.assert_true(#seen.spec.items >= 60)
		end)
	end)

	helpers.it("hears one unnamed key with its modifiers in the file's order, then stops", function()
		local captures, cancels, receive = 0, 0, nil
		local hook = { capture_position = function(_, heard) captures = captures + 1 receive = heard return {} end,
			cancel_position = function() cancels = cancels + 1 return true end }
		local apart = { usage_of = function(code) return code == 9 and "usage_x" or nil end }
		editor({ ["platform.input.keyboard_hook"] = hook, ["tap_hold.engine.keyboards_apart"] = apart }, function(ports)
			local heard = {}
			ports.hear(true, function(name) heard[#heard + 1] = name end)
			helpers.assert_eq(receive({ native_code = 1, mods = { ctrl = true } }), true)
			helpers.assert_eq(heard, {}, "a key the page hears itself")
			ports.hear(true, function(name) heard[#heard + 1] = name end)
			receive({ native_code = 9, mods = { super = true, shift = true, alt = true, ctrl = true } })
			helpers.assert_eq(heard, { "ctrl_alt_shift_super_usage_x" })
			ports.hear(false)
			helpers.assert_eq({ captures, cancels }, { 2, 0 }, "a key heard leaves nothing to cancel")
			ports.hear(true, function() end)
			ports.hear(false)
			ports.hear(false)
			helpers.assert_eq({ captures, cancels }, { 3, 1 }, "a wait is canceled once")
		end)
	end)
end)
