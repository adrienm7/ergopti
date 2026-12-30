--- tests/unit/layouts/engine/registry/test_registry_lifetime.lua

--- ==============================================================================
--- MODULE: Layout Registry Lifetime (Linux)
--- DESCRIPTION:
--- A shutdown revokes every workflow: a child, a download or a write that ends
--- later changes nothing and answers nobody. These cases stop the registry at
--- each stage of each operation, then state what the next start selects again,
--- what the layout manager is shown and what a caller without a usable registry
--- is told.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")
local Stage = require("tests.support.layouts.engine.registry.registry_stage")

local DAMAGED = "the installed-layouts record is not valid JSON"

-- One call of each operation, on a machine with ergol installed.
local OPERATIONS = {
	install = function(R, done, deps) return R.install("ergol", done, deps) end,
	install_local = function(R, done, deps) return R.install_local(Stage.entry("own"), "text", done, deps) end,
	install_system = function(R, done, deps) return R.install_system("ergopti", done, deps) end,
	uninstall = function(R, done, deps) return R.uninstall("ergol", done, deps) end,
	select = function(R, done, deps) return R.select("ergol", done, deps) end,
	apply_rows = function(R, done, deps) return R.apply_rows("ergol", { order = "digits" }, done, deps) end,
}

--- A machine that can run every operation.
local function machine(options)
	options.installed = { "ergol" }
	local R, deps, stage = Stage.new(options)
	deps.install_kind, deps.system_installer = "package", "/pkg/install.sh"
	deps.has_program = function() return true end
	return R, deps, stage
end

local function shutdown()
	helpers.it("refuses every operation once stopped, without a word to its caller", function()
		for name, call in pairs(OPERATIONS) do
			local R, deps, stage = machine({})
			helpers.assert_eq(R.shutdown(), true)
			local looked = 0
			for _, port in ipairs({ "exists", "read" }) do
				local ask = deps[port]
				deps[port] = function(...) looked = looked + 1; return ask(...) end
			end
			local outcome = Stage.ask(function(done) return call(R, done, deps) end)
			helpers.assert_eq({ outcome.dispatched, outcome.answers, #stage.runs, looked }, { false, {}, 0, 0 }, name)
		end
		local quiet, unsupported, elsewhere = machine({ session = "tty" })
		quiet.shutdown()
		OPERATIONS.apply_rows(quiet, function() end, unsupported)
		helpers.assert_eq(#elsewhere.logged.warn, 0, "not even that its session is unsupported")
		local R, deps, stage = machine({ session = "x11", files = { [Stage.SELECTION] = "ergol\n" } })
		R.shutdown()
		local settings, asked = R.settings, 0
		R.settings = function() asked = asked + 1; return nil, "unreadable" end
		for name, call in pairs(OPERATIONS) do helpers.assert_eq(call(R, function() end, nil), false, name) end
		helpers.assert_eq(asked, 0, "nor reads its own settings")
		R.restore_session_selection(nil, nil)
		R.watch_session_reloads(nil)
		R.composer_open(function() end, nil)
		R.settings = settings
		helpers.assert_eq(#stage.logged.error, 0, "a stopped registry has nothing to complain about")
		local refused = function() error("a stopped registry answers nobody") end
		helpers.assert_eq({ R.refresh(refused, deps), R.restore_session_selection(refused, deps), R.watch_session_reloads(deps),
			R.composer_open(refused, deps) }, { false, false, false, false })
	end)

	helpers.it("drops what ends after the stop, whichever step it was", function()
		for name, call in pairs(OPERATIONS) do
			for _, session in ipairs({ "wayland", "x11" }) do
				local R, deps, stage = machine({ hold = true, session = session })
				local outcome = Stage.ask(function(done) return call(R, done, deps) end)
				helpers.assert_eq({ outcome.dispatched, #stage.runs }, { true, 1 }, name)
				R.shutdown()
				local before, said = #stage.trace, #stage.logged.warn
				stage.runs[1].answer(name == "install_system" and { stdout = "METHOD=clean\n" } or Stage.OK)
				helpers.assert_eq({ outcome.answers, #stage.trace, #stage.runs }, { {}, before, 1 }, name)
				helpers.assert_eq({ #stage.logged.error, #stage.logged.warn }, { 0, said }, name .. ": a stop is no failure")
			end
		end
	end)
end

local function stopped_changes()
	helpers.it("ends an operation at the change the stop happened in, whichever it was", function()
		--- Runs an operation that is stopped inside its nth change of the disk.
		--- @return boolean reached False when it makes fewer changes.
		local function stopped_at(nth, name)
			-- Hyprland forgets a selection, so selecting there writes too.
			local R, deps, stage = machine({ desktop = "hyprland", on_stop = function() return false end })
			local changes, traced = 0, nil
			for _, change in ipairs({ "write", "delete" }) do
				local perform = deps[change]
				deps[change] = function(...)
					changes = changes + 1
					if changes == nth then R.shutdown(); traced = #stage.trace + 1 end
					return perform(...)
				end
			end
			local outcome = Stage.ask(function(done) return OPERATIONS[name](R, done, deps) end)
			if traced == nil then return false end
			local step = name .. ", change " .. nth
			helpers.assert_eq({ outcome.answers, #stage.trace }, { {}, traced }, step)
			-- A half removed layout is a fact worth its log line; nothing else is.
			if name ~= "uninstall" then
				helpers.assert_eq(#stage.logged.error, 0, step)
				-- A selection frees its slot before it writes the record.
				helpers.assert_eq(R.snapshot(deps).busy ~= nil, name ~= "select", step)
			end
			return true
		end
		local stops = 0
		for _, name in ipairs({ "install", "install_local", "uninstall", "select", "apply_rows" }) do
			local nth = 1
			while stopped_at(nth, name) do nth, stops = nth + 1, stops + 1 end
		end
		helpers.assert_true(stops > 15, "every kind of change was stopped in")
	end)

	helpers.it("does nothing with an installer report the stop happened in, whichever it was", function()
		--- Runs an operation stopped while the installer's nth report is decoded.
		--- @return boolean reached False when it reads fewer reports.
		local function stopped_at(nth, name, session)
			local R, deps, stage = machine({ session = session, desktop = "hyprland" })
			local reports, after = 0, nil
			for _, port in ipairs({ "exists", "read", "encode_json" }) do
				local ask = deps[port]
				deps[port] = function(...)
					if after then after = after + 1 end
					return ask(...)
				end
			end
			local decode, said = deps.decode_json, nil
			local function lines() return { #stage.trace, #stage.logged.warn, #stage.logged.error, #stage.logged.success } end
			deps.decode_json = function(text)
				local decoded = decode(text)
				if type(decoded) == "table" and decoded.ok ~= nil then reports = reports + 1 end
				if reports == nth and after == nil then R.shutdown(); after, said = 0, lines() end
				return decoded
			end
			local outcome = Stage.ask(function(done) return OPERATIONS[name](R, done, deps) end)
			if after == nil then return false end
			local step = name .. " on " .. session .. ", report " .. nth
			helpers.assert_eq({ outcome.answers, after, lines() }, { {}, 0, said }, step)
			helpers.assert_eq(R.snapshot(deps).active, "", step)
			return true
		end
		local stops = 0
		for _, name in ipairs({ "install", "install_local", "uninstall", "select", "apply_rows" }) do
			for _, session in ipairs({ "wayland", "x11" }) do
				local nth = 1
				while stopped_at(nth, name, session) do nth, stops = nth + 1, stops + 1 end
			end
		end
		helpers.assert_eq(stops, 11, "one report an operation, two for the rows of an X11 session")
	end)
end

local function shutdown_owners()
	helpers.it("cancels each transport once and answers for the children", function()
		local R, _, stage = machine({ on_stop = function() return false end })
		helpers.assert_eq(R.shutdown(), false, "a child is still running")
		stage.on_stop = function() error("gone", 0) end
		helpers.assert_eq(R.shutdown(), false)
		stage.on_stop = function() return "maybe" end
		helpers.assert_eq(R.shutdown(), false)
		stage.on_stop = function() return true end
		helpers.assert_eq({ R.shutdown(), R.shutdown() }, { true, true })
		helpers.assert_eq(stage.trace, { "cancel http layout_registry", "cancel digest layout_registry", "stop children",
			"stop children", "stop children", "stop children", "stop children" })
		R, _, stage = machine({ cancel_raises = true })
		helpers.assert_eq(R.shutdown(), true, "a transport that raises does not keep the daemon")
		helpers.assert_eq(#stage.trace, 3)
	end)

	helpers.it("refuses a stop inside a stop", function()
		local R, _, stage = machine({})
		local inner = nil
		stage.on_stop = function() inner = R.shutdown(); return true end
		helpers.assert_eq({ R.shutdown(), inner }, { true, false })
	end)

	helpers.it("ends the watches the session started, and loads none to end it", function()
		local names = { "layouts.engine.emulation.x11_layout_reapply", "layouts.engine.hyprland_reload_watch", "layouts.engine.kde_layout_watch" }
		local ended, doubles = {}, {}
		for index, name in ipairs(names) do doubles[name] = { shutdown = function() ended[#ended + 1] = index end } end
		local R = machine({})
		Logged.with(doubles, function() R.shutdown() end)
		helpers.assert_eq(ended, { 1, 2, 3 })
	end)

	helpers.it("frees the operation it interrupted, and forgets nothing while a child runs", function()
		local R, deps, stage = machine({ hold = true, on_stop = function() return false end })
		R.select("ergol", function() end, deps)
		R.shutdown()
		helpers.assert_eq(R.snapshot(deps).busy, { id = "ergol", action = "select" })
		stage.on_stop = function() return true end
		R.shutdown()
		helpers.assert_nil(R.snapshot(deps).busy)
		local called, problem = pcall(function() R._reset() end)
		helpers.assert_eq(called, false, "a stopped registry is not reused")
		helpers.assert_contains(tostring(problem), "still owns")
		helpers.assert_contains(tostring(problem), "test_registry_lifetime.lua", "the caller's line is named")
		local other, other_deps, other_stage = machine({ children_settled = false })
		helpers.assert_true(not pcall(other._reset), "nor one whose child still runs")
		other_stage.children_settled = true
		other.select("ergol", function() end, other_deps)
		helpers.assert_eq(other.snapshot(other_deps).active, "ergol")
		other._reset()
		helpers.assert_eq(other.snapshot(other_deps).active, "")
	end)

	helpers.it("drops an answer from before a reset", function()
		for name, call in pairs(OPERATIONS) do
			local R, deps, stage = machine({ hold = true })
			local outcome = Stage.ask(function(done) return call(R, done, deps) end)
			R.refresh(nil, deps)
			helpers.assert_eq(R.snapshot(deps).error.code, "http", name)
			R._reset()
			helpers.assert_eq({ R.snapshot(deps).busy, R.snapshot(deps).error }, {}, name .. ": a fresh registry knows nothing")
			stage.runs[1].answer(Stage.OK)
			helpers.assert_eq(outcome.answers, {}, name)
		end
	end)
end

local function reset_refresh()
	helpers.it("downloads nothing for an installation from before a reset", function()
		local R, deps, stage = machine({})
		deps.local_source = true
		deps.registry_changes = function(_, callback) callback(" M index.json", nil) end
		local read, resets = deps.read, 0
		deps.read = function(path)
			if path == Stage.RECORD and resets == 0 then resets = 1; R._reset() end
			return read(path)
		end
		local outcome = Stage.ask(function(done) return OPERATIONS.install(R, done, deps) end)
		helpers.assert_eq({ resets, outcome.answers }, { 1, {} })
		helpers.assert_nil(stage.acquired)
	end)
end

local function slot()
	helpers.it("runs one operation at a time, whichever asks", function()
		for name, call in pairs(OPERATIONS) do
			local R, deps, stage = machine({ hold = true })
			R.select("ergol", function() end, deps)
			local outcome = Stage.ask(function(done) return call(R, done, deps) end)
			helpers.assert_eq({ outcome.dispatched, outcome.answers },
				{ false, { { false, "busy", "another layout operation is still running" } } }, name)
			helpers.assert_eq({ #stage.runs, #stage.logged.warn }, { 1, 1 }, name)
			helpers.assert_eq(R.snapshot(deps).busy, { id = "ergol", action = "select" }, name)
		end
	end)

	helpers.it("reports why nothing was installed for all users", function()
		local function absent(name) return function(deps) deps[name] = nil end end
		for name, case in pairs({
			unlisted = { "ergol", function() end, "warn", { false, "unsupported_platform", "'ergol' cannot be installed for all users here" } },
			no_script = { "ergopti", absent("system_installer"), nil,
				{ false, "helpers_missing", "the system XKB installer is not shipped with this driver" } },
			no_pkexec = { "ergopti", function(deps) deps.has_program = function() return false end end, "error",
				{ false, "pkexec_missing", "pkexec is not installed" } },
		}) do
			local R, deps, stage = machine({})
			case[2](deps)
			local outcome = Stage.ask(function(done) return R.install_system(case[1], done, deps) end)
			helpers.assert_eq({ outcome.dispatched, outcome.answers, #stage.runs }, { false, { case[4] }, 0 }, name)
			if case[3] then helpers.assert_eq(#stage.logged[case[3]], 1, name) end
		end
		local R, deps, stage = machine({ answers = { { exit_code = 1 } } })
		local outcome = Stage.ask(function(done) return R.install_system("ergopti", done, deps) end)
		helpers.assert_eq({ outcome.dispatched, outcome.answers[1][2], #stage.logged.error }, { true, "system_install_failed", 1 })
	end)

	helpers.it("names the operation under way", function()
		for name, call in pairs(OPERATIONS) do
			local R, deps = machine({ hold = true })
			call(R, function() end, deps)
			helpers.assert_eq(R.snapshot(deps).busy, { id = ({ install_local = "own", install_system = "ergopti" })[name] or "ergol",
				action = name == "install_local" and "install" or name }, name)
		end
	end)

	helpers.it("needs no callback", function()
		for name, call in pairs(OPERATIONS) do
			local R, deps, stage = machine({ answers = { { stdout = "METHOD=clean\n" } } })
			if name ~= "install_system" then stage.answers = {} end
			helpers.assert_eq(call(R, nil, deps), true, name)
			helpers.assert_nil(R.snapshot(deps).busy, name)
			helpers.assert_true(#stage.logged.start > 0, name)
			helpers.assert_eq(#stage.logged.success, #stage.logged.start, name .. ": what started ended")
		end
	end)
end

local function next_start()
	helpers.it("selects again the layout of a session that forgot it", function()
		for name, case in pairs({
			x11 = { { session = "x11" }, true }, hyprland = { { desktop = "hyprland" }, true },
			gnome = { { desktop = "gnome" }, false }, tty = { { session = "tty", desktop = "hyprland" }, false },
		}) do
			case[1].files = { [Stage.SELECTION] = " ergol \n" }
			local R, deps, stage = machine(case[1])
			local outcome = Stage.ask(function(done) return R.restore_session_selection(done, deps) end)
			helpers.assert_eq({ outcome.dispatched, outcome.answers }, { case[2], case[2] and { { true, { id = "ergol" } } } or {} }, name)
			helpers.assert_eq(#stage.runs, case[2] and 1 or 0, name)
		end
	end)

	helpers.it("forgets a recorded layout that is not installed, and only that one", function()
		for name, case in pairs({ gone = { "bepo\n" }, damaged_id = { "../x" }, empty = { "" } }) do
			local R, deps, stage = machine({ session = "x11", files = { [Stage.SELECTION] = case[1] } })
			helpers.assert_eq(R.restore_session_selection(nil, deps), false, name)
			helpers.assert_eq({ stage.trace, #stage.logged.warn }, { { "delete " .. Stage.SELECTION }, 1 }, name)
		end
		local R, deps, stage = machine({ session = "x11" })
		helpers.assert_eq({ R.restore_session_selection(nil, deps), stage.trace, #stage.logged.warn }, { false, {}, 0 }, "nothing recorded")
		R, deps, stage = machine({ session = "x11", files = { [Stage.SELECTION] = "bepo" }, refused_delete = Stage.SELECTION })
		R.restore_session_selection(nil, deps)
		helpers.assert_eq(#stage.logged.warn, 2)
	end)

	helpers.it("reports a layout it could not select again when nobody else will", function()
		-- The selection says that it failed, then the start says what that means.
		for errors, answer in pairs({ [0] = Stage.OK, [2] = Stage.report({ ok = false, detail = "refused" }) }) do
			local R, deps, stage = machine({ session = "x11", files = { [Stage.SELECTION] = "ergol" }, answers = { answer } })
			helpers.assert_eq(R.restore_session_selection(nil, deps), true)
			helpers.assert_eq({ #stage.logged.info, #stage.logged.error }, { 1, errors })
		end
	end)

	helpers.it("follows the reloads of Hyprland alone, selecting again at each", function()
		for name, case in pairs({ hyprland = { { desktop = "hyprland" }, "watched" }, gnome = { {}, false },
			x11 = { { session = "x11", desktop = "hyprland" }, false } }) do
			case[1].files = { [Stage.SELECTION] = "ergol" }
			local R, deps, stage = machine(case[1])
			local reload = nil
			deps.reload_watch = { start = function(handler) reload = handler; return "watched" end }
			helpers.assert_eq(R.watch_session_reloads(deps), case[2], name)
			helpers.assert_eq(reload ~= nil, case[2] ~= false, name)
			if reload then reload(); reload() end
			helpers.assert_eq(#stage.runs, reload and 2 or 0, name)
		end
		local R, deps = machine({ desktop = "hyprland" })
		local started = 0
		deps.desktop_is = nil
		Logged.with({ ["layouts.engine.hyprland_reload_watch"] = { start = function() started = started + 1; return true end },
			["core.ui.engine.display_server"] = { desktop_is = function(name) return name == "hyprland" end } }, function()
			helpers.assert_eq(R.watch_session_reloads(deps), true)
		end)
		helpers.assert_eq(started, 1, "the shipped watch and the session's own desktop by default")
	end)

	helpers.it("reads the session's type and desktop as the environment declares them", function()
		local R = machine({})
		local real_getenv, declared = os.getenv, nil
		os.getenv = function(name) if name == "XDG_SESSION_TYPE" then return declared end return real_getenv(name) end
		local answers = {}
		local ok, problem = pcall(Logged.with, { ["core.ui.engine.display_server"] = { desktop_is = function(name) return name == "kde" end } }, function()
			for index, value in ipairs({ "X11", "wayland", "tty", false }) do
				declared = value or nil
				answers[index] = { R.live_path() }
				answers[index][1] = tostring(answers[index][1])
			end
		end)
		os.getenv = real_getenv
		if not ok then error(problem, 0) end
		helpers.assert_eq(answers, { { "x11", "x11" }, { "wayland", "wayland" }, { "nil", "tty" }, { "nil", "" } })
		for name, live in pairs({ gnome = "wayland", kde = "wayland", hyprland = "wayland", sway = "nil" }) do
			helpers.assert_eq(tostring((R.live_path({ session_type = function() return "wayland" end,
				desktop_is = function(asked) return asked == name end }))), live, name)
		end
	end)
end

local function shown()
	helpers.it("shows the shipped catalogue until a refresh, then the refreshed one", function()
		local R, deps = machine({})
		local first = R.snapshot(deps)
		helpers.assert_eq({ first.source, first.platform, first.active, first.index.layouts[1].id }, { "bundled", "linux", "", "ergol" })
		helpers.assert_eq(first.installed, { ergol = Stage.entry("ergol") })
		local seen = nil
		helpers.assert_eq(R.refresh(function(outcome) seen = outcome end, deps), true)
		helpers.assert_eq({ seen.source, seen.error.code }, { "bundled", "http" })
		helpers.assert_eq(R.snapshot(deps).error, seen.error)
		helpers.assert_eq(R.refresh(nil, deps), true, "nobody has to wait for it")
		deps.bundled_index = false
		local bare = Stage.new()
		helpers.assert_eq({ bare.snapshot(deps).source, bare.snapshot(deps).index }, { "none" })
	end)

	helpers.it("lists a recorded layout only while its file is there, and names a damaged record", function()
		local R, deps, stage = machine({})
		stage.files[Stage.DIR .. "ergol.keylayout"] = nil
		helpers.assert_eq(R.snapshot(deps).installed, {})
		stage.files[Stage.RECORD] = "damaged"
		local snapshot = R.snapshot(deps)
		helpers.assert_eq({ snapshot.record_error, snapshot.installed, #stage.logged.error }, { DAMAGED, {}, 1 })
	end)

	helpers.it("offers no separate way to add a layout to the desktop", function()
		helpers.assert_eq((machine({})).capabilities({ install_kind = "flatpak" }), {
			install_system = { scope = "none", reason = "layout_manager.reason_system_install_linux_sandbox" },
			add_source = { scope = "none", reason = "layout_manager.reason_add_source_linux" },
		})
	end)
end

local function unusable()
	helpers.it("answers with the operation's own code when the registry cannot be read", function()
		local R, _, stage = machine({})
		R.settings = function() return nil, "defaults.json is unreadable" end
		local cannot = "defaults.json is unreadable"
		for name, code in pairs({ install = "download_failed", install_local = "write_failed", install_system = "system_install_failed",
			uninstall = "record_failed", select = "select_failed", apply_rows = "write_failed" }) do
			local outcome = Stage.ask(function(done) return OPERATIONS[name](R, done, nil) end)
			helpers.assert_eq({ outcome.dispatched, outcome.answers }, { false, { { false, code, cannot } } }, name)
		end
		helpers.assert_eq({ R.restore_session_selection(nil, nil), R.watch_session_reloads(nil) }, { false, false })
		helpers.assert_eq({ R.composer_copy(nil) }, { nil, cannot })
		local errors = #stage.logged.error
		helpers.assert_eq(errors, 4, "install, install for all, restore and watch say it in the log too")
		local snapshot = R.snapshot(nil)
		helpers.assert_eq({ snapshot.source, snapshot.installed, snapshot.capabilities.install_system.scope }, { "none", {}, "listed" })
	end)

	helpers.it("refuses each page request in the shape its page reads", function()
		local R, _, stage = machine({})
		R.settings = function() return nil, "unreadable" end
		local WRITE = { false, "write_failed", "unreadable" }
		local function call(name, ...)
			local arguments = { ... }
			return Stage.ask(function(done)
				arguments[#arguments + 1] = done
				return R[name](arguments[1], arguments[2], nil)
			end)
		end
		for _, name in ipairs({ "composer_emulate", "source_save", "source_export", "studio_save", "studio_remove", "studio_corpus" }) do
			local outcome = call(name, {})
			helpers.assert_eq({ outcome.dispatched, outcome.answers }, { false, { WRITE } }, name)
		end
		for _, name in ipairs({ "composer_remove", "studio_list" }) do
			local outcome = call(name)
			helpers.assert_eq({ outcome.dispatched, outcome.answers }, { false, { WRITE } }, name)
		end
		helpers.assert_eq(call("composer_save", {}).answers, { { false, "write_failed", "unreadable", false } }, "and nothing is used")
		helpers.assert_eq(call("source_open").answers, { { {} } })
		helpers.assert_eq(call("composer_open").answers, {})
		helpers.assert_contains(stage.logged.error[1], "unreadable")
	end)
end

helpers.describe("layout registry lifetime: shutdown", shutdown)
helpers.describe("layout registry lifetime: a stop inside a change", stopped_changes)
helpers.describe("layout registry lifetime: what a shutdown ends", shutdown_owners)
helpers.describe("layout registry lifetime: a reset during an installation", reset_refresh)
helpers.describe("layout registry lifetime: the operation slot", slot)
helpers.describe("layout registry lifetime: the next start", next_start)
helpers.describe("layout registry lifetime: what is shown", shown)
helpers.describe("layout registry lifetime: an unusable registry", unusable)
