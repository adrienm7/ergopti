--- tests/unit/keyboard/engine/config/test_home_row_window.lua

--- ==============================================================================
--- MODULE: Home Row Window Test (macOS)
--- DESCRIPTION:
--- The host between the page and the remap facade: a change goes through the
--- menu's commit, and the rules of Karabiner stand aside for the test field alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local MODULES = { "tap_hold.ui.home_row", "core.ui.ui.session_window", "keyboard.ui.typed_layout", "settings.engine.paths",
	"keyboard.adapters.karabiner.ke_variables" }

--- Runs body(host) with the window opened over a real tap_hold.toml.
local function with_window(document, body)
	helpers.with_stub_scope(MODULES, function()
		local folder = helpers.temp_dir() .. "/mac-home-row-window-" .. tostring(os.time())
		assert(require("lfs").mkdir(folder))
		local path, toml = folder .. "/tap_hold.toml", require("core.text.engine.toml_codec")
		local host = { document = document, commits = 0, variables = {}, tap_holds = true }
		local function store()
			local file = assert(io.open(path, "wb")); assert(file:write(toml.encode(host.document))); assert(file:close())
		end
		store()
		package.loaded["keyboard.ui.typed_layout"] = { now = function() return "Test", { base = {} } end }
		package.loaded["settings.engine.paths"] = { get = function() return path end, get_config_dir = function() return folder end }
		package.loaded["keyboard.adapters.karabiner.ke_variables"] = { set = function(name, value)
			host.variables[#host.variables + 1] = name .. "=" .. value
			return true
		end }
		package.loaded["core.ui.ui.session_window"] = { new = function(spec)
			host.spec = spec
			return { open = function(_, create) host.owner = create(); return true end,
				send = function(_, _, message) host.pushed = message end }
		end }
		package.loaded["tap_hold.ui.home_row"] = nil
		local called, detail = xpcall(function()
			require("tap_hold.ui.home_row").open({
				edit_document = function(mutate) mutate(host.document) store() return true end,
				get_lone_modifier_tap_max_ms = function() return 500 end,
				get_tap_holds_enabled = function() return host.tap_holds end,
			}, function(mutate)
				host.commits = host.commits + 1
				return mutate()
			end)
			host.first = host.owner.session:handle("ready")
			function host.send(message)
				message.session = host.first.session
				return (host.owner.session:handle(message))
			end
			body(host)
		end, debug.traceback)
		os.remove(path)
		assert(require("lfs").rmdir(folder))
		if not called then error(detail, 0) end
	end)
end

helpers.describe("the window of the home row modifiers (home-row-window)", function()
	helpers.it("opens the page on the Mac's own order, and saves through the menu's commit", function()
		with_window({}, function(host)
			helpers.assert_eq({ host.spec.app_id, host.spec.bridge, host.spec.receive }, { "home_row", "home_row_bridge", "receiveHomeRow" })
			helpers.assert_eq({ host.first.platform, host.first.settings.preset }, { "macos", "cags" })
			helpers.assert_nil(host.first.fingering)
			local state = host.send({ action = "set", home_row = { enabled = true } })
			helpers.assert_eq({ state.notice, state.settings.enabled, host.commits }, { "saved", true, 1 })
			host.tap_holds = false
			helpers.assert_eq(host.send({ action = "set", home_row = {} }).reason, "home_row.off_reason")
		end)
	end)

	helpers.it("sets the rules aside while the field is tried, and decides the page's keys", function()
		with_window({ home_row = { enabled = true } }, function(host)
			host.send({ action = "test", on = true })
			host.send({ action = "key", code = "KeyF", value = 1, at = 1000 })
			host.send({ action = "tick", at = 1250 })
			helpers.assert_eq(host.pushed.deadline, false)
			host.owner.session:close()
			helpers.assert_eq(host.variables, { "ke_held_hr_test_field=1", "ke_held_hr_test_field=0" })
		end)
	end)
end)
