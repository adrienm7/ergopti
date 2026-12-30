--- tests/e2e/startup_child.lua

--- ==============================================================================
--- MODULE: One Daemon Start Of The Installed Driver
--- DESCRIPTION:
--- Runs the REAL ergopti_hotstrings.lua main() with every module loaded (the
--- tray included, rows recorded without GTK), from the folder the installer
--- publishes (tests/e2e/startup_scenarios.lua stages lib/ergopti/{linux,_shared}),
--- with only the operating-system edges replaced: the keyboard hook hands its
--- callbacks to nobody, uinput writes nowhere, the output layout is an identity
--- table and the event loop plays thirty virtual seconds on the whole-second
--- clock the daemon falls back to without luv.
---
--- Usage (from the installed driver folder):
---   luajit tests/e2e/startup_child.lua <device-file> <action> <driver-folder>
---     [<config.toml to seed>]
--- Actions: boot (start and idle), restore_recommended (start, then the menu's
--- « Restore recommended values », committed through the same composition the
--- row calls), delimiters_add (persist a custom delimiter through its owner),
--- delimiters_verify (check its state after a cold start), delimiters_edit
--- (the tray's toggle and Delete rows, then a refused write rolled back and
--- retried) and delimiters_verify_edit (that edit after a cold start).
--- Output: the daemon's log lines, E2E_* observation lines and a
--- final E2E_DONE line.
--- ==============================================================================

local DEVICE, ACTION, DRIVER, SEED = arg[1], arg[2], arg[3], arg[4]
assert(DEVICE and ACTION and DRIVER, "usage: startup_child.lua <device> <action> <driver folder>")
arg = { "--device", DEVICE, "--tray" }

-- This child runs from the checkout and from an installed copy, whose shared
-- trees may have two names.
local CommonFolder = assert(loadfile("core/fs/engine/common_folder.lua"))()
local TREE_PROBE = "/core/lifecycle/engine/entry_guard.lua"
local SHARED
for _, name in ipairs({ CommonFolder.CHECKOUT, CommonFolder.PACKAGE }) do
	local probe = not SHARED and io.open("../" .. name .. TREE_PROBE, "rb")
	if probe then probe:close(); SHARED = "../" .. name end
end
assert(SHARED, "no shared tree beside the driver")
package.path = "./?.lua;./?/init.lua;" .. SHARED .. "/?.lua;" .. SHARED .. "/?/init.lua;" .. package.path

require("tests.win_compat").install()

--- Prints one observation line for the parent.
--- @param kind string
--- @param detail any
local function record(kind, detail)
	print("E2E_" .. kind .. " " .. (tostring(detail):gsub("[\r\n]+", " | ")))
end

-- The whole-second clock the daemon uses without luv, advanced only by the
-- soak below, so delayed start-up work (the updater's boot delay, the tray's
-- periodic refresh) runs within a bounded, deterministic time.
-- Control discovery independently with typed ordinary listener refusal while
-- retaining production policy and native signal ownership.
-- The real HTTP adapter and errors remain observable for every unrelated owner.
package.preload["core.network.adapters.http_client"] = function()
	return require("tests.support.owned_http_fixture").local_discovery(dofile("core/network/adapters/http_client.lua"))
end

local system_time = os.time
local clock_seconds = system_time()
os.time = function(date)
	if date ~= nil then return system_time(date) end
	return clock_seconds
end

-- Only Monotonic captures the deliberately degraded clock. Restore the native
-- runtime before Main loads: signals and their close acknowledgments are real.
local previous_luv, previous_preload = package.loaded.luv, package.preload.luv
package.loaded.luv = nil
package.preload.luv = function() error("the scripted clock selects the coarse source") end
local clock_loaded, coarse_clock = pcall(require, "core.logger.engine.monotonic")
package.loaded.luv, package.preload.luv = previous_luv, previous_preload
assert(clock_loaded, coarse_clock)
assert(coarse_clock.backend() == "os.time" and not coarse_clock.has_hires(), "expected real coarse clock")





-- =============================================
-- =============================================
-- ======= 1/ The installed-driver guard =======
-- =============================================
-- =============================================

-- The installed driver folder is the package: a write there is user data kept
-- in a folder every update replaces, and a read of a file the package does not
-- ship is user data looked up there (hardening-b-installed-layout). Only calls
-- made from the package's own Lua are judged.
-- The daemon runs from the installed driver folder, so a relative path is
-- inside the package, and so is an absolute one under lib/ergopti/.
local install_prefix = DRIVER:gsub("/+$", ""):gsub("/[^/]+$", "") .. "/"
local function inside(path)
	if type(path) ~= "string" or path == "" then return false end
	if path:sub(1, 1) ~= "/" then return true end
	return path:sub(1, #install_prefix) == install_prefix
end
-- A package has no tree under the checkout's name: the driver looks for it there
-- by this one file before it takes its own, and by no other.
local ABSENT_TREE = CommonFolder.CHECKOUT ~= SHARED:sub(4) and "/../" .. CommonFolder.CHECKOUT .. TREE_PROBE or nil
local function looks_for_tree(path)
	return ABSENT_TREE ~= nil and path:sub(-#ABSENT_TREE) == ABSENT_TREE
end
local function production_caller()
	for level = 3, 7 do
		local info = debug.getinfo(level, "Sl")
		if not info then return nil end
		local source = (info.source or ""):gsub("^@", "")
		if source:find("tests/", 1, true) or source:find("=", 1, true) then return nil end
		if source ~= "" and source:sub(1, 1) ~= "[" then return source .. ":" .. tostring(info.currentline) end
	end
	return nil
end
local real_open = io.open
io.open = function(path, mode)
	if inside(path) then
		local caller = production_caller()
		if caller then
			if type(mode) == "string" and mode:find("[wa+]") then
				record("DRIVER_WRITE", caller .. " opens " .. path .. " (" .. mode .. ")")
			else
				local fh = real_open(path, "r")
				if fh then fh:close()
				elseif not path:find("build_stamp%.txt$") and not looks_for_tree(path) then
					record("DRIVER_READ_MISSING", caller .. " reads " .. path)
				end
			end
		end
	end
	return real_open(path, mode)
end

-- User-visible error dialogs: the owned dialog's errors, and notifications raised
-- at the error level.
local function watch_command(command)
	if type(command) == "string" and command:find("dialog_host%.lua'%s+%-%-error") then
		record("DIALOG", command:sub(1, 200))
	end
end
local real_execute, real_popen = os.execute, io.popen
os.execute = function(command, ...) watch_command(command); return real_execute(command, ...) end
io.popen = function(command, ...) watch_command(command); return real_popen(command, ...) end
-- A feature switched off is announced at the error level on purpose
-- (_shared/menu/engine/feature_notice.lua); the delimiter steps name the one they cause.
local expected_off_notice = nil
package.preload["platform.system.notifier"] = function()
	-- The notification service is an operating-system edge like the keyboard: a
	-- host that has notify-send but no session bus fails every notice, which
	-- would then read as an error of the daemon. The notice still leaves through
	-- the driver's own asynchronous runner, as a program that accepts it.
	local shell = require("core.process.adapters.shell_runner")
	local has_command, run_async = shell.has_command, shell.run_async
	shell.has_command = function(binary, ...)
		if binary == "notify-send" then return true end
		return has_command(binary, ...)
	end
	shell.run_async = function(executable, args, ...)
		if executable == "notify-send" then return run_async("true", {}, ...) end
		return run_async(executable, args, ...)
	end
	local notifier = dofile("platform/system/notifier.lua")
	local send = notifier.send
	notifier.send = function(message, opts)
		if type(opts) == "table" and opts.level == "error" then
			if expected_off_notice ~= nil and tostring(message) == expected_off_notice then
				record("NOTICE", "feature off: " .. tostring(message))
			else
				record("DIALOG", "notification: " .. tostring(message))
			end
		end
		return send(message, opts)
	end
	return notifier
end





-- ================================
-- ================================
-- ======= 2/ OS edges ============
-- ================================
-- ================================

package.preload["layouts.adapters.keyboard_layout"] = function()
	-- The layout is controlled; opaque plan custody is actual KeyboardLayout logic.
	return require("tests.support.layouts.cohort_fixture").layout(function() return 30 end)
end
package.preload["platform.input.uinput_writer"] = function()
	-- Capability/reservation lifecycle is real Writer logic; syscalls are controlled.
	return require("tests.fakes").uinput_writer()
end
package.preload["platform.focus.atspi_focus_watch"] = function()
	return require("tests.support.platform.focus_watch_fixture")
end
package.preload["platform.focus.secure_field_detector"] = function()
	return {
		invalidateFocus = function() return 1 end,
		publishFocus = function() return true end,
		refresh = function() return true, "insecure" end,
		isSecureField = function() return false end,
		getVerdict = function() return "insecure" end,
		currentEpoch = function() return 1 end,
		isSecureApp = function() return false end,
		isUrlBar = function() return false end,
	}
end
-- A user state: the config.toml the wizard, or an older release, left in the
-- configuration folder the daemon resolves for this HOME.
if SEED and SEED ~= "" then
	local target = require("settings.engine.paths").config("config.toml")
	assert(os.execute("mkdir -p '" .. target:match("^(.*)/[^/]+$") .. "'"), "cannot create the configuration folder")
	local source = assert(real_open(SEED, "rb"))
	local content = source:read("*a")
	source:close()
	-- Stamped at the oldest version, so the boot climbs the chain as a release file does.
	if not content:find("schema_version%s*=") then
		local registry = assert(real_open(DRIVER .. "/" .. SHARED .. "/settings/data/config_schema/migrations.toml", "rb"))
		local text = registry:read("*a")
		registry:close()
		content = "[_meta]\nschema_version = " .. assert(text:match("\noldest_version = (%d+)")) .. "\n\n" .. content
	end
	local fh = assert(real_open(target, "wb"))
	fh:write(content)
	fh:close()
end

local hook = require("platform.input.keyboard_hook")
hook.start = function() end
hook.isRunning = function() return true end
hook.get_mode = function() return "scripted" end
hook.held_text_modifier_codes = function() return {} end
hook.emergency_stop = function(why) record("EMERGENCY_STOP", why) end
hook.pump = function() return 0 end

-- The tray: rows kept, not drawn. The delimiter steps click the latest tree it
-- was handed, as GTK would.
local published_menu = nil
package.preload["tray.adapters.appindicator"] = function()
	local live = false
	return {
		is_available = function() return true end,
		create = function() live = true; return true end,
		set_icon = function() return true end,
		set_menu = function(items) published_menu = items; return true end,
		pump = function() return 0 end,
		-- No GLib context behind this fake: the idle wait polls input alone.
		wait_companion = function() return nil end,
		destroy = function() live = false end,
		is_live = function() return live end,
	}
end

-- WebKit windows open through the manager's native seam: the page is built and
-- routed as in production, the GTK window is not drawn. The error window is a
-- user-visible error like a dialog.
package.preload["core.ui.ui.webview_manager"] = function()
	local manager = dofile("core/ui/ui/webview_manager.lua")
	manager._create_gtk_window = function(app_name)
		if app_name == "error_dialog" then record("DIALOG", "the error window opened") end
		record("WINDOW", app_name)
		return true
	end
	manager._destroy_gtk_window = function() return true end
	return manager
end

-- The menu context the tray builds, kept for the recommended restore.
local menu_ctx = nil
package.preload["menu.ui.builder.builder"] = function()
	local builder = dofile("menu/ui/builder/builder.lua")
	local build = builder.build
	builder.build = function(ctx)
		menu_ctx = ctx
		return build(ctx)
	end
	return builder
end

--- A user delimiter's rows in the tray's published word-delimiter submenu: its toggle,
--- found by the label its user typed, and the row after it when that row is
--- its Delete command.
--- @param label string The custom delimiter's label.
--- @return table|nil toggle, table|nil delete
local function delimiter_rows(label)
	local i18n = require("core.i18n.engine.i18n")
	local section = i18n.get("menu.hotstrings.word_expanders")
	local delete = i18n.get("menu.hotstrings.delete_delimiter")
	local function title_of(row)
		return type(row) == "table" and type(row.title) == "string" and (row.title:gsub("^%s+", "")) or ""
	end
	local function search(items, inside)
		for index, row in ipairs(items or {}) do
			local title = title_of(row)
			-- The label alone, or followed by the consumed suffix.
			local named = title == label or title:sub(1, #label + 1) == label .. " "
			if inside and named and type(row.fn) == "function" then
				local after = items[index + 1]
				return row, title_of(after) == delete and after or nil
			end
			local toggle, removal = search(row.menu, inside or title == section)
			if toggle then return toggle, removal end
		end
	end
	return search(published_menu, false)
end

--- The Hotstrings category's own enable row in the published tray: the one
--- row of that submenu an off category leaves clickable.
--- @return table|nil row
local function hotstrings_switch()
	local title = require("core.i18n.engine.i18n").get("menu.hotstrings.enable")
	local function search(items)
		for _, row in ipairs(items or {}) do
			if type(row) == "table" and row.title == title and type(row.fn) == "function" then return row end
			local found = type(row) == "table" and search(row.menu) or nil
			if found then return found end
		end
	end
	return search(published_menu)
end

-- Long enough for every deferred start-up step (the longest, the AI warm-up,
-- waits 2 s; the error window 0.25 s), short enough to keep the suite fast.
local SOAK_SECONDS = 30

package.preload["core.events.loop"] = function()
	-- The real deferred queue: start-up schedules work on it.
	local adapter = dofile("core/events/loop.lua")
	local function settle_metrics()
		local uv, collector = require("luv"), require("metrics.engine.keystats")
		if not collector.has_flush_debt() then return end
		record("FACT", "metrics_pending_before_pump=" .. tostring(collector.is_flush_pending()))
		local deadline = uv.hrtime() + require("core.timing.engine.timings").ms("keystats", "sqlite_operation_timeout_ms") * 1e6
		-- Virtual seconds must not age a real SQLite child before its stdin and
		-- COMMIT callbacks have had a native loop turn. Its deadline is unchanged.
		repeat
			uv.run("nowait")
			collector.pump_flush()
			if not collector.has_flush_debt() then break end
			assert(uv.hrtime() < deadline, "metrics native acknowledgement exceeded its canonical deadline")
			uv.sleep(1)
		until false
		assert(collector.get_flush_status().committed == true, "expected a real SQLite COMMIT")
		record("FACT", "metrics_native_commit=true")
	end
	local inventory_owner, inventory_pending
	local function settle_inventory(deadline)
		local profiles = package.loaded["ai.engine.settings.profiles"]
		if profiles == nil then
			assert(inventory_owner == nil, "the inventory owner disappeared during startup")
			return
		end
		if inventory_owner == nil then
			assert(type(profiles) == "table" and type(profiles.model_inventory_pending) == "function",
				"the startup inventory requires its physical pending API")
			inventory_owner, inventory_pending = profiles, profiles.model_inventory_pending
		end
		local function pending()
			assert(package.loaded["ai.engine.settings.profiles"] == inventory_owner
				and inventory_owner.model_inventory_pending == inventory_pending,
				"the startup inventory owner or pending API changed")
			local value = inventory_pending()
			assert(package.loaded["ai.engine.settings.profiles"] == inventory_owner
				and inventory_owner.model_inventory_pending == inventory_pending,
				"the startup inventory owner or pending API changed")
			assert(type(value) == "boolean", "the startup inventory pending acknowledgement must be boolean")
			return value
		end
		local uv = require("luv")
		while pending() do
			assert(uv.hrtime() < deadline, "startup inventory exceeded the native soak window")
			uv.run("nowait")
			assert(uv.hrtime() < deadline, "startup inventory exceeded the native soak window")
			if pending() then
				assert(uv.hrtime() < deadline, "startup inventory exceeded the native soak window")
				uv.sleep(1)
			end
		end
	end
	local function soak(loop)
		local deadline = require("luv").hrtime() + SOAK_SECONDS * 1e9
		for _ = 1, SOAK_SECONDS do
			clock_seconds = clock_seconds + 1
			if type(loop.onIdle) == "function" then loop.onIdle() end
			if type(loop.onPeriodic) == "function" then loop.onPeriodic() end
			adapter._run_idle_tick()
			settle_metrics()
			-- Native inventory callbacks must acknowledge closure before the next
			-- virtual second can age their unchanged five-second HTTP deadline.
			settle_inventory(deadline)
		end
	end
	local native_run = adapter.run
	local function play(loop)
		adapter._run_idle_tick()
		soak(loop)
		if ACTION == "restore_recommended" then
			if type(menu_ctx) ~= "table" then
				record("SCENARIO_FAILED", "the tray never built its menu context")
			else
				local GlobalScope = require("settings.engine.scope.global_scope")
				-- The layout category may settle after a child answers: the loop runs on.
				local settled
				GlobalScope.apply("recommended", GlobalScope.participants(menu_ctx), function(committed, report)
					settled = { committed = committed, report = report }
				end)
				soak(loop)
				local committed, report = settled and settled.committed, settled and settled.report
				record("FACT", "restore_committed=" .. tostring(committed))
				if committed ~= true then
					record("SCENARIO_FAILED", "the recommended restore did not commit: "
						.. tostring(settled == nil and "it never settled" or (report and report.detail)))
				end
			end
		elseif ACTION == "delimiters_add" or ACTION == "delimiters_verify" then
			local Terminators = require("layouts.engine.layers.terminators")
			local Settings = require("hotstrings.engine.matcher.terminator_settings")
			if ACTION == "delimiters_add" then
				record("FACT", "delimiter_added=" .. tostring(Terminators.add_custom_terminator("custom_µ", "µ", "µ", false)))
				record("FACT", "delimiter_committed=" .. tostring(Settings.persist()))
			end
			local path = require("settings.engine.paths").config("config.toml")
			local source = io.open(path, "rb")
			local bytes = source and source:read("*a") or ""
			if source then source:close() end
			local document = require("core.text.engine.toml_codec").decode(bytes)
			local hotstrings = type(document) == "table" and document.hotstrings or nil
			local list = type(hotstrings) == "table" and hotstrings.terminators or nil
			local first = type(list) == "table" and list[1] or nil
			local second = type(list) == "table" and list[2] or nil
			local verified = type(first) == "table" and first.key == "custom_¤" and first.future == "kept"
				and type(second) == "table" and second.key == "custom_µ" and second.char == "µ" and second.consume == false
				and #list == 2 and hotstrings.unknown == "kept"
				and type(document.other) == "table" and document.other.value == 42
				and bytes:find("# Keep this user comment.", 1, true) ~= nil
				and Terminators.is_terminator("¤") and Terminators.is_terminator("µ")
				and Terminators.terminator_is_consumed("¤") and not Terminators.terminator_is_consumed("µ")
			record("FACT", "custom_list_verified=" .. tostring(verified == true))
		elseif ACTION == "delimiters_edit" or ACTION == "delimiters_verify_edit" then
			local Terminators = require("layouts.engine.layers.terminators")
			local Codec = require("core.text.engine.toml_codec")
			local path = require("settings.engine.paths").config("config.toml")
			local function bytes()
				local source = real_open(path, "rb")
				local content = source and source:read("*a") or ""
				if source then source:close() end
				return content
			end
			--- The saved enabled state of the hand-written ¤ delimiter, nil when absent.
			local function saved_state()
				local document = Codec.decode(bytes())
				local hotstrings = type(document) == "table" and document.hotstrings or {}
				local states = type(hotstrings.terminator_states) == "table" and hotstrings.terminator_states or {}
				return states["custom_¤"]
			end
			--- Clicks a published row, then lets one idle tick publish the redrawn tray.
			--- @param row table
			local function click(row)
				row.fn()
				loop.onIdle()
			end
			--- Clicks the ¤ toggle the tray published last.
			local function click_toggle()
				local toggle = delimiter_rows("¤")
				if not toggle then return false end
				expected_off_notice = string.format(require("core.i18n.engine.i18n").get("notify.word_expander_prefix"),
					(toggle.title:gsub("^%s+", "")))
				click(toggle)
				expected_off_notice = nil
				return true
			end
			if ACTION == "delimiters_edit" then
				-- The seed enables no hotstring section, so the category reads off
				-- and its submenu is greyed but for its enable row (b76cfff999): the
				-- delimiter rows are unreachable until the user turns Hotstrings on
				-- from that row, as here.
				local switch = hotstrings_switch()
				local greyed = delimiter_rows("¤") == nil and switch ~= nil and switch.checked ~= true
				if switch then click(switch) end
				local enabled = hotstrings_switch()
				record("FACT", "delimiter_rows_greyed_while_off=" .. tostring(greyed
					and enabled ~= nil and enabled.checked == true))
				record("FACT", "delimiter_toggled_off=" .. tostring(click_toggle() and not Terminators.is_terminator("¤")
					and saved_state() == false))
				local _, removal = delimiter_rows("µ")
				if removal then click(removal) end
				record("FACT", "delimiter_deleted=" .. tostring(removal ~= nil and not Terminators.is_terminator("µ")
					and delimiter_rows("µ") == nil and not bytes():find("custom_µ", 1, true)))
				-- A refused write: the folder is read-only, which root ignores.
				local id = io.popen("id -u")
				local uid = id and id:read("*l") or ""
				if id then id:close() end
				if uid == "0" then
					record("FACT", "delimiter_refusal=skipped_root")
				else
					local folder = path:match("^(.*)/[^/]+$")
					local before = bytes()
					assert(os.execute("chmod 0555 '" .. folder .. "'"), "cannot make the configuration folder read-only")
					local clicked = click_toggle()
					local rolled_back = clicked and bytes() == before and not Terminators.is_terminator("¤")
					assert(os.execute("chmod 0755 '" .. folder .. "'"), "cannot make the configuration folder writable")
					-- The retry turns it on (its default, so no saved key), then off again.
					local retried = click_toggle() and Terminators.is_terminator("¤") and saved_state() == nil
					local final = click_toggle() and not Terminators.is_terminator("¤") and saved_state() == false
					record("FACT", "delimiter_refusal=" .. tostring(rolled_back and retried and final))
				end
			end
			local document = Codec.decode(bytes())
			local hotstrings = type(document) == "table" and document.hotstrings or nil
			local list = type(hotstrings) == "table" and hotstrings.terminators or nil
			local first = type(list) == "table" and list[1] or nil
			local verified = type(first) == "table" and first.key == "custom_¤" and first.future == "kept"
				and #list == 1 and hotstrings.unknown == "kept" and saved_state() == false
				and type(document.other) == "table" and document.other.value == 42
				and bytes():find("# Keep this user comment.", 1, true) ~= nil
				and not Terminators.is_terminator("¤") and not Terminators.is_terminator("µ")
				and Terminators.is_terminator_enabled("custom_¤") == false
			record("FACT", "edited_list_verified=" .. tostring(verified == true))
		elseif ACTION ~= "boot" then
			record("SCENARIO_FAILED", "unknown action " .. tostring(ACTION))
		end
		-- hardening-e-presets: the navigation layer the tap-holds can enter.
		local layer_keys = 0
		local ok_tap, TapHold = pcall(require, "tap_hold.engine.manager")
		if ok_tap then
			local ok_keys, keys = pcall(TapHold.keys)
			for _, key in pairs(ok_keys and keys or {}) do
				if type(key) == "table" and key.enabled ~= false and key.hold_layer == "nav" then
					layer_keys = layer_keys + 1
				end
			end
		end
		local bindings = 0
		local ok_nav, layer = pcall(function()
			return require("keyboard.engine.layers.nav_layer").load({
				shared_root = require("core.fs.engine.paths").shared_root(),
				config_dir = TapHold.user_path():match("^(.*)[/\\][^/\\]+$"),
			})
		end)
		if not ok_nav then record("FACT", "nav_layer_error=" .. tostring(layer)) end
		if ok_nav then for _ in pairs(layer) do bindings = bindings + 1 end end
		record("FACT", "nav_layer_bindings=" .. bindings)
		record("FACT", "nav_layer_keys=" .. layer_keys)
	end
	adapter.run = function(loop)
		local uv, signals = require("luv"), require("core.lifecycle.engine.shutdown.signal_handlers")
		local active_signals = 0
		uv.walk(function(handle)
			if uv.handle_get_type(handle) == "signal" and uv.is_active(handle) then
				active_signals = active_signals + 1
			end
		end)
		-- SIGINT, SIGTERM, SIGHUP and the reload control's SIGUSR1.
		assert(not signals.is_settled() and active_signals == 4,
			"expected real native signal ownership, found " .. active_signals .. " active signal handle(s)")
		play(loop)
		-- The scripted loop cannot acknowledge libuv close callbacks by returning.
		-- Deliver the real terminal signal, then let the actual loop retire every
		-- owner through Main's unchanged shutdown coordinator before returning.
		if not signals.is_settled() then
			local listening = false
			uv.walk(function(handle)
				if uv.handle_get_type(handle) == "signal" and uv.is_active(handle) then listening = true end
			end)
			if listening then assert(uv.kill(uv.os_getpid(), "sigterm") == 0, "could not request native shutdown") end
			native_run(loop)
		end
		assert(signals.is_settled(), "native signal close acknowledgments remain pending")
		local retained_signals = 0
		uv.walk(function(handle)
			if uv.handle_get_type(handle) == "signal" then retained_signals = retained_signals + 1 end
		end)
		assert(retained_signals == 0, "native signal handles survived clean shutdown")
	end

	return adapter
end

dofile("ergopti_hotstrings.lua")
record("DONE", ACTION)
