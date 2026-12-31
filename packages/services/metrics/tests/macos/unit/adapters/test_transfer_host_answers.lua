--- tests/unit/metrics/adapters/test_transfer_host_answers.lua

--- ==============================================================================
--- MODULE: Statistics Transfer Host Answers
--- DESCRIPTION:
--- The words, buttons and paths the macOS host gives the shared transfer
--- service: which file remembers the copy, what each panel is asked, and what a
--- refusal is called.
--- ==============================================================================

local helpers = require("tests.helpers")

local HOST = "metrics.adapters.transfer_host"
local NS_PER_MS = 1000000
local BUTTONS = { ok = "common.ok", cancel = "common.cancel", close = "common.close" }

--- Loads the host over recording modules.
--- @param body function Receives the port table, the world and the module.
local function with_host(body)
	local world = { asked = {}, errors = {}, listed = 0, status = "present", ns = 0, read = {} }
	local function record(name, ...) world.asked[#world.asked + 1] = { name, ... } end
	local logger = helpers.make_logger_stub()
	logger.error = function(tag, message) world.errors[#world.errors + 1] = { tag, message } end
	local doubles = {
		["core.logger.engine.logger"] = logger,
		["core.fs.adapters.file_system"] = { directory_status = function() return world.status end },
		["core.fs.engine.dir"] = { entries = function() world.listed = world.listed + 1; return {} end },
		["core.fs.engine.file_head"] = { read = function(path) world.read[#world.read + 1] = path; return nil, "absent" end },
		["settings.engine.paths"] = { cache_dir = function() return "/cache" end, metrics_dir = function() end,
			get_config_dir = function() end },
		["metrics.engine.transfer.transfer_service"] = { owner = function(build) world.build = build; return {} end },
		["core.i18n.engine.i18n"] = { get = function(key) return key end },
		["core.ui.engine.notifications"] = { notify = function(...) record("notify", ...) end },
		["core.ui.engine.dialog_util"] = {
			block_alert = function(...) record("alert", ...); return world.button end,
			text_prompt = function(...) record("prompt", ...); return world.button, "typed" end,
		},
		["core.ui.adapters.file_panel"] = { choose_file = function(...) record("open", ...); return "/chosen" end },
		["metrics.engine.privacy.vault"] = { read_mark = function() return "mark" end },
		["metrics.engine.privacy.text_cipher"] = { is_sealing = function() return true end },
	}
	local owned = { HOST }
	for name in pairs(doubles) do owned[#owned + 1] = name end
	helpers.with_fresh_modules(owned, function()
		for name, double in pairs(doubles) do package.loaded[name] = double end
		local Host = helpers.load_with_stubs(HOST, { timer = { absoluteTime = function() return world.ns end } })
		body(world.build(function() end), world, Host)
	end)
end

--- Runs a callback under another HOME; false stands for none.
local function under_home(home, callback)
	local real = os.getenv
	os.getenv = function(name) if name == "HOME" then return home or nil end return real(name) end
	local ok, failure = pcall(callback)
	os.getenv = real
	return ok, failure
end

helpers.describe("transfer host paths and clock", function()
	helpers.it("keeps the copy's state in the app's support folder of this account", function()
		with_host(function(ports, world)
			for _, home in ipairs({ "/Users/me", "/Users/me/" }) do assert(under_home(home, ports.read_state)) end
			local folder, name = world.read[1]:match("^/Users/me/(Library/Application Support/.*[^/])/([^/]+)$")
			helpers.assert_true(folder ~= nil, world.read[1])
			helpers.assert_eq(name, require("metrics.engine.privacy.vault_data").backup.state_file)
			helpers.assert_eq(world.read[2], world.read[1])
		end)
	end)

	helpers.it("reads no state without an absolute home", function()
		with_host(function(ports, world)
			for _, home in ipairs({ false, "", "Users/me" }) do
				local ok, failure = under_home(home, ports.read_state)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(failure), "needs an absolute HOME")
			end
			helpers.assert_eq(world.read, {})
		end)
	end)

	helpers.it("answers milliseconds, a calendar day and the vault's own answers", function()
		with_host(function(ports, world)
			world.ns = 7 * NS_PER_MS
			helpers.assert_eq(ports.now_ms(), 7.0)
			helpers.assert_true(ports.date():match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil)
			helpers.assert_eq({ ports.read_mark(), ports.is_sealing() }, { "mark", true })
		end)
	end)
end)

helpers.describe("transfer host words", function()
	helpers.it("asks each dialog with its own buttons and style", function()
		with_host(function(ports, world)
			local dialogs = ports.dialogs
			local function nothing() end
			dialogs.remind()
			dialogs.confirm("t", "b", nothing)
			dialogs.show_code("t", "b", "copy it", nothing, nothing)
			dialogs.ask("t", "q", nothing)
			dialogs.ask_secret("t", "q", nothing)
			dialogs.choose("t", "b", "yes", "no", nothing)
			dialogs.busy("t", "b")
			dialogs.inform("t", "b")
			dialogs.refuse("t", "b")
			dialogs.choose_open("t", nothing)
			helpers.assert_eq(world.asked, {
				{ "notify", "dialog.metrics.vault_title", "dialog.metrics.vault_reminder", "warning" },
				{ "alert", "t", "b", BUTTONS.ok, BUTTONS.cancel },
				{ "alert", "t", "b", BUTTONS.close, "copy it" },
				{ "prompt", "t", "q", "", BUTTONS.ok, BUTTONS.cancel, false },
				{ "prompt", "t", "q", "", BUTTONS.ok, BUTTONS.cancel, true },
				{ "alert", "t", "b", "yes", "no" },
				{ "notify", "t", "b", "info" },
				{ "alert", "t", "b", BUTTONS.ok, nil, "informational" },
				{ "alert", "t", "b", BUTTONS.ok, nil, "warning" },
				{ "open", "t", "backup" },
			})
		end)
	end)

	helpers.it("starts the app again after the message, and says when it cannot", function()
		local COORDINATOR = "core.lifecycle.engine.shutdown.termination_coordinator"
		with_host(function(ports, world)
			helpers.with_fresh_modules({ COORDINATOR }, function()
				local reasons, refusals, later, answer = {}, 0, nil, true
				local function refused() refusals = refusals + 1 end
				package.loaded[COORDINATOR] = { request_reload_owned = function(reason, on_refused)
					reasons[#reasons + 1], later = reason, on_refused
					if answer == "throws" then error("no owner") end
					return answer
				end }
				ports.dialogs.restart("t", "b", refused)
				helpers.assert_eq(world.asked, { { "alert", "t", "b", BUTTONS.ok, nil, "informational" } })
				helpers.assert_eq({ reasons, refusals }, { { "config_restore" }, 0 })
				later("the old one stayed")
				helpers.assert_eq(refusals, 1, "refused during the handoff")
				for index, value in ipairs({ false, "throws" }) do
					answer = value
					ports.dialogs.restart("t", "b", refused)
					helpers.assert_eq(refusals, index + 1)
				end
				helpers.assert_eq(#world.errors, 3)
			end)
		end)
	end)

	helpers.it("names a program, a folder and an engine that are not there", function()
		with_host(function(ports)
			for fragment, call in pairs({
				["unknown program curl"] = function() ports.tool("curl") end,
				["not a transfer work folder"] = function() ports.remove_work("/cache/db.sqlite") end,
				["the metrics engine attached nothing"] = function() ports.wanted() end,
			}) do
				local ok, failure = pcall(call)
				helpers.assert_eq(ok, false, fragment)
				helpers.assert_contains(tostring(failure), fragment)
			end
		end)
	end)
end)

helpers.describe("transfer host left work", function()
	helpers.it("lists no cache that does not exist, and asks one that is refused", function()
		for status, listed in pairs({ absent = 0, error = 1, present = 1 }) do
			with_host(function(_, world, Host)
				world.status = status
				Host.attach({})
				helpers.assert_eq(world.listed, listed, status)
			end)
		end
	end)

	helpers.it("reports a step that failed under the transfer's name", function()
		with_host(function(ports, world)
			helpers.with_fresh_modules({ "clipboard.adapters.clipboard" }, function()
				package.loaded["clipboard.adapters.clipboard"] = { write_transient = function() return false end }
				ports.dialogs.copy("secret")
			end)
			helpers.assert_eq(world.errors[1][1], "metrics.transfer")
		end)
	end)
end)
