--- diagnostics/adapters/runtime_owner_ports.lua

--- ==============================================================================
--- MODULE: Owned Runtime Ports (Hammerspoon)
--- DESCRIPTION:
--- The real Mac side of keyboard/adapters/runtime/owner.lua: file existence,
--- read-only launchd and system extension queries, the detection and the consented
--- closing of another Karabiner, the pinned artifact, the physical capture and a
--- timer. Only required when the user opts in to the owned runtime.
---
--- FEATURES & RATIONALE:
--- 1. Read-Only Observation: launchd is only ever asked to print a job and the
---    system extension tool only to list; the privileged jobs belong to the
---    installer.
--- 2. One Place Acts On Stock Karabiner: coexistence is keyboard/adapters/karabiner/coexistence.lua,
---    which runs Karabiner's own quit steps and only when the owner holds the
---    user's consent.
--- 3. No Process Here: the Console is owned by the launcher's installed-source
---    role behind the capture port, so this module spawns nothing.
--- 4. Artifact From The Manifest: the pinned artifact is whatever
---    vendor/remap-runtime/manifest.json pins completely; an unpinned manifest is a
---    named refusal, never a guessed driver version.
--- 5. One Command Runner: bounded commands reuse the field check's runner.
--- 6. Fetched Into the app's Folder: the first admission downloads and verifies
---    the pinned artifact through keyboard/adapters/runtime/artifact_fetch.lua,
---    then every later one reuses that copy without the network.
--- 7. Driver-Only Update On Request: the pinned VirtualHIDDevice replaces an
---    incompatible one only through keyboard/adapters/runtime/vhid_update.lua,
---    which the Tap-Holds row starts after the user's confirmation.
--- 8. First Install On Request: the runtime is installed only through
---    keyboard/adapters/runtime/install.lua, which the « not installed » row
---    starts after the user's confirmation.
--- 9. Visible Install: the artifact fetch, the install, the driver update and
---    the approval watch each get a reporter of
---    keyboard/engine/runtime/install_progress.lua, so every step reaches the
---    progress window and the menu bar (field report 2026-12-16). The parts
---    that run without a dialog of their own offer « Retry » as a reload,
---    which starts them again; a field run gets no modal offer.
--- ==============================================================================

local M = {}

local FileSystem = require("core.fs.adapters.file_system")
local FieldCheckPorts = require("diagnostics.adapters.field_check_ports")
local NativePath = require("core.fs.engine.native_path")
local Logger = require("core.logger.engine.logger")
local Origin = require("keyboard.engine.runtime_install_names").ORIGIN

local LOG = "remap.runtime_owner_ports"

-- Seconds an observation may take before it is a failure rather than an answer.
local COMMAND_TIMEOUT = 5
-- launchctl's exit status for a service that is not loaded.
local UNKNOWN_SERVICE_STATUS = 113

--- Whether a loaded job's process runs, from its `launchctl print` text: the
--- job's own fields stand one tab deep, those of its endpoints deeper.
--- @param output string|nil The text of a successful print.
--- @return boolean|nil running Nil when the text names no state of the job.
local function job_running(output)
	local state = ("\n" .. tostring(output or "")):match("\n\tstate = ([^\n]*)")
	if state == nil then return nil end
	return state == "running"
end

-- The runtime manifest, relative to this module's directory.
local MANIFEST_RELATIVE = "../../vendor/remap-runtime/manifest.lua"

--- Reads the shipped runtime manifest.
--- @return table|nil manifest Nil when it cannot be read.
local function load_manifest()
	local directory = NativePath.directory_prefix(debug.getinfo(1, "S").source:sub(2)) or "./"
	local loaded, manifest = pcall(dofile, directory .. MANIFEST_RELATIVE)
	if not loaded or type(manifest) ~= "table" then return nil end
	return manifest
end

--- Reads and judges the shipped runtime manifest.
--- @return table|nil pinned The owner's pinned facts.
--- @return string|nil reason Why there are none.
local function pinned_artifact()
	local manifest = load_manifest()
	if not manifest then return nil, "the runtime manifest could not be read" end
	return require("keyboard.adapters.runtime.manifest").pinned(manifest)
end

--- How many pin fields of the shipped runtime manifest are still unpinned.
--- @return integer|nil count Nil when the manifest cannot be read.
function M.unpinned_count()
	local manifest = load_manifest()
	if not manifest then return nil end
	return #require("keyboard.adapters.runtime.manifest").unpinned(manifest)
end

--- The VirtualHIDDevice package version the shipped manifest pins.
--- @return string|nil version Nil when unreadable or not pinned.
function M.virtual_hid_version()
	local manifest = load_manifest()
	if not manifest then return nil end
	return require("keyboard.adapters.runtime.manifest").virtual_hid_version(manifest)
end

--- The driver extension version the pinned package installs, the one the
--- system extension listing reports and runtime_vhid.assess compares.
--- @return string|nil version Nil when unreadable or not pinned.
function M.virtual_hid_extension_version()
	local manifest = load_manifest()
	if not manifest then return nil end
	return require("keyboard.adapters.runtime.manifest").virtual_hid_extension_version(manifest)
end

--- Whether the pinned artifact was downloaded and verified: its receipt names
--- the pinned digest (the same test as OwnedRuntimeDownloadedHelper.swift).
--- @return string state `fetched:<version>`, `absent`, `mismatch` or `unpinned`.
function M.artifact_receipt_state()
	local manifest = load_manifest()
	local runtime = manifest and manifest.runtime
	if type(runtime) ~= "table" or type(runtime.version) ~= "string" or type(runtime.sha256) ~= "string" then
		return "unpinned"
	end
	local receipt = FileSystem.expand_path(require("keyboard.adapters.karabiner.ke_paths").OWNED.ARTIFACT_HOME
		.. "/" .. runtime.version .. "/receipt")
	if FileSystem.exists(receipt) ~= true then return "absent" end
	return FileSystem.read(receipt) == runtime.sha256 .. "\n" and ("fetched:" .. runtime.version) or "mismatch"
end

--- Whether a developer field run drives the runtime: it must get no modal dialog.
--- @return boolean active
local function field_run()
	return os.getenv(require("core.text._generated.identifiers").field_report.environment) ~= nil
		or require("core.lifecycle.engine.dev_source").is_active()
end

--- A progress reporter for one part of the install.
--- @param origin string The part (artifact_fetch, install, driver_update, approval).
--- @param retry_by_reload boolean Whether a failure offers « Retry » as a reload.
--- @return table reporter
local function reporter(origin, retry_by_reload)
	local retry = nil
	if retry_by_reload and not field_run() then retry = function() hs.reload() end end
	return require("keyboard.engine.runtime.install_progress").reporter(origin, retry)
end

local fetcher

--- Downloads and verifies the pinned artifact the first time, then reuses it.
--- One fetcher serves admission and the field run, so they share one fetch.
--- @param callback function fn(ok, payload|reason, explanation).
function M.fetch_artifact(callback)
	local manifest = load_manifest()
	if not manifest then
		return callback(false, "artifact_unpinned", "the runtime manifest could not be read")
	end
	fetcher = fetcher or require("keyboard.adapters.runtime.artifact_fetch").new({
		exec = FieldCheckPorts.exec,
		network_command = function(curl_args)
			return require("keyboard.engine.network_download").command("REMAP-RUNTIME", curl_args)
		end,
		exists = FileSystem.exists,
		read = FileSystem.read,
		write = function(path, content) return FileSystem.write(path, content) == true end,
		expand = FileSystem.expand_path,
		-- The first-start fetch runs by itself at launch: an offline Mac must
		-- still start without a modal dialog (the boot contract the E2E boot
		-- holds). The progress window and the Tap-Holds menu name the failure.
		progress = reporter(Origin.ARTIFACT_FETCH, false),
	})
	fetcher.ensure(manifest.runtime, callback)
end

local vhid_updater

--- The one VirtualHIDDevice updater, created on first use for the driver-only
--- update and the first install's driver fetch alike. The update path once built
--- it without its network port, which vhid_update.lua requires, so the
--- driver-only update threw before any step and the user saw nothing.
--- @return table updater { update, fetch } (keyboard/adapters/runtime/vhid_update.lua).
local function driver_updater()
	vhid_updater = vhid_updater or require("keyboard.adapters.runtime.vhid_update").new({
		exec = FieldCheckPorts.exec,
		expand = FileSystem.expand_path,
		network_command = function(curl_args)
			return require("keyboard.engine.network_download").command("VIRTUAL-HID", curl_args)
		end,
		progress = reporter(Origin.DRIVER_UPDATE, false),
	})
	return vhid_updater
end

--- Replaces the installed VirtualHIDDevice with the pinned driver, once the
--- user confirmed it (keyboard/adapters/runtime/vhid_update.lua).
--- @param callback function fn(ok, reason|nil, explanation|nil).
function M.update_virtual_hid(callback)
	local Update = require("keyboard.adapters.runtime.vhid_update")
	local manifest = load_manifest()
	if not manifest then
		return callback(false, Update.REASON.UNPINNED, "the runtime manifest could not be read")
	end
	driver_updater().update(manifest.virtual_hid_device, callback)
end

local runtime_installer

--- The one owned runtime installer, created on first use.
--- @return table installer { install, repair } (keyboard/adapters/runtime/install.lua).
local function installer()
	runtime_installer = runtime_installer or require("keyboard.adapters.runtime.install").new({
		launcher = function() return require("keyboard.adapters.karabiner.lease_helper").resolve() end,
		exec = FieldCheckPorts.exec,
		exists = FileSystem.exists,
		fetch_driver = function(fetched)
			local Update = require("keyboard.adapters.runtime.vhid_update")
			local manifest = load_manifest()
			if not manifest then return fetched(false, Update.REASON.UNPINNED, "the runtime manifest could not be read") end
			driver_updater().fetch(manifest.virtual_hid_device, fetched)
		end,
		diagnose_launcher = function(token)
			require("keyboard.adapters.runtime.launcher_identity_diagnostic").run_once(token)
		end,
		progress = reporter(Origin.INSTALL, false),
	})
	return runtime_installer
end

--- Installs the owned runtime through the signed launcher's install role, once
--- the user confirmed it (keyboard/adapters/runtime/install.lua).
--- @param callback function fn(ok, reason|nil, detail|nil).
function M.install_runtime(callback)
	installer().install(callback)
end

--- Repairs the service of an already installed owned runtime through the
--- signed launcher's repair role, once the user confirmed it (MRT-004).
--- @param callback function fn(ok, reason|nil, detail|nil).
function M.repair_runtime(callback)
	installer().repair(callback)
end

--- The persisted record that the app closed the user's own Karabiner.
--- @return table marker { get, set, clear }.
function M.marker()
	local path = FileSystem.expand_path(require("keyboard.adapters.karabiner.ke_paths").OWNED.CLOSED_OTHER_MARKER)
	return {
		get = function() return FileSystem.exists(path) == true end,
		set = function()
			return FileSystem.prepare_parent_for_create(path) == true and FileSystem.write(path, "closed\n") == true
		end,
		clear = function() return FileSystem.delete(path) == true end,
	}
end

--- The persisted journal of the last confirmed install attempt: `<count>|<outcome>`.
--- @return table journal { read() -> { count, outcome }|nil, write(count, outcome) -> ok, clear() -> ok }.
function M.install_journal()
	local path = FileSystem.expand_path(require("keyboard.adapters.karabiner.ke_paths").OWNED.INSTALL_JOURNAL)
	local outcomes = require("ai.ui.owned_runtime_install").OUTCOME
	local known = {}
	for _, outcome in pairs(outcomes) do known[outcome] = true end
	return {
		read = function()
			if FileSystem.exists(path) ~= true then return nil end
			local text = FileSystem.read(path)
			local count, outcome
			-- Not `a and b`: that would keep the first capture only.
			if type(text) == "string" then count, outcome = text:match("^(%d+)|(%l+)\n?$") end
			count = math.tointeger(tonumber(count))
			if not count or not known[outcome] then
				Logger.warn(LOG, "The owned runtime install journal is unreadable; it counts as no attempt.")
				return nil
			end
			return { count = count, outcome = outcome }
		end,
		write = function(count, outcome)
			assert(math.type(count) == "integer" and count > 0 and known[outcome], "Invalid install journal record")
			return FileSystem.prepare_parent_for_create(path) == true
				and FileSystem.write(path, string.format("%d|%s\n", count, outcome)) == true
		end,
		clear = function()
			if FileSystem.exists(path) ~= true then return true end
			return FileSystem.delete(path) == true
		end,
	}
end

--- Tells the user that the app closed their Karabiner and when it comes back.
local function announce_closed()
	local i18n = require("core.i18n.engine.i18n")
	require("core.ui.engine.notifications").notify(i18n.get("notify.karabiner.user_closed"), nil, "info")
end

--- Builds the owner's state observer: the first block of a launch the user can
--- act on (runtime_owner.lua USER_BLOCKS) raises one notice; the Tap-Holds menu
--- says which one. Without it an owned boot with the runtime missing
--- or a user Karabiner left running had the tap-holds off silently, since the
--- official-application wizard no longer runs and the explanation sits in a submenu.
--- @param notify function fn(text) showing a notice.
--- @return function observer fn(state, reason).
function M.block_notice(notify)
	assert(type(notify) == "function", "Missing notifier")
	local shown = false
	local blocks = require("keyboard.adapters.runtime.owner").USER_BLOCKS
	return function(state, reason)
		if shown or (state ~= "unavailable" and state ~= "failed") or not blocks[reason] then return end
		shown = true
		notify(require("core.i18n.engine.i18n").get("notify.karabiner.owned_blocked"))
	end
end

--- Whether a component of a build before the application was renamed is on disk.
--- @return boolean present
local function former_component_present()
	for _, folder in ipairs(require("keyboard.adapters.karabiner.ke_paths").OWNED.FORMER_DIRS) do
		if FileSystem.exists(folder) then return true end
	end
	return false
end

--- Whether an earlier version left a component this start's update message may
--- be about, so no other notice explains the same change of the app first.
--- @return boolean present
function M.earlier_component_present()
	return former_component_present()
		or FileSystem.exists(require("keyboard.adapters.karabiner.ke_paths").OWNED.RUNTIME_DIR) == true
end

--- The offer to update the component an earlier version installed
--- (keyboard/engine/runtime/component_update.lua), bound to this Mac.
--- @return function observe fn(reason) -> boolean covered.
local function component_update()
	local Storage = require("core.fs.adapters.storage")
	-- Holds the pinned version whose update the user postponed.
	local postponed_setting = "component_update_postponed"
	return require("keyboard.engine.runtime.component_update").new({
		former_present = former_component_present,
		version = function()
			local manifest = load_manifest()
			return manifest and manifest.runtime and manifest.runtime.version or nil
		end,
		postponed = {
			get = function() return Storage.get(postponed_setting) end,
			set = function(version) return Storage.set(postponed_setting, version) end,
		},
		show = function(_, on_postponed)
			-- Off the owner's own callback, where no modal dialog may run.
			return require("core.timing.engine.deferred_work").after(0, function()
				local trusted = require("onboarding.adapters.accessibility_permission").is_trusted()
				local _, postponed = require("ai.ui.owned_runtime_install").open_update(
					require("keyboard.engine"), trusted == false)
				if postponed then on_postponed() end
			end, "component_update.offer") == true
		end,
	})
end

local approval_watch

--- The one approval watch of this launch (keyboard/adapters/runtime/approval_watch.lua).
--- @return table watch
local function approval()
	approval_watch = approval_watch or require("keyboard.adapters.runtime.approval_watch").new({
		listing = function(callback)
			FieldCheckPorts.exec("/usr/bin/systemextensionsctl", { "list" }, COMMAND_TIMEOUT, function(code, output)
				callback(code == 0 and output or nil)
			end)
		end,
		now = function() return hs.timer.absoluteTime() / 1e9 end,
		after = function(seconds, fn) return require("core.events.timer_scheduler").after(seconds, fn) end,
		cancel = function(handle) return require("core.events.timer_scheduler").cancel(handle) end,
		open_settings = function(url) return hs.urlevent.openURL(url) end,
		reload = function() hs.reload() end,
		version = M.virtual_hid_extension_version,
		progress = reporter(Origin.APPROVAL, true),
	})
	return approval_watch
end

--- Builds the owner's state observer with the automatic steps of an install
--- the user started: a driver waiting for approval opens its System Settings
--- pane and reloads once it is allowed, and a working runtime closes the
--- attempt journal. A component an earlier version installed and this one
--- refuses is told at once, with its update (component_update above). A first
--- install is never offered by a launch: the Tap-Holds menu stays greyed with its « Installer » row until the runtime
--- works (maintainer, 2026-12-19: an employee without administrator rights met
--- the administrator prompt at the first start). Every block keeps the one
--- notice of M.block_notice but a runtime that was never installed: someone who
--- does not want it is not told at every launch; the greyed menu says it.
--- @param notify function fn(text) showing a notice.
--- @return function observer fn(state, reason).
function M.automatic_observer(notify)
	local notice = M.block_notice(notify)
	local update = component_update()
	local never_installed = {
		[require("keyboard.adapters.runtime.owner").REASON.NOT_INSTALLED] = true,
		[require("keyboard.adapters.runtime.vhid").REASON_ABSENT] = true,
	}
	-- A field run drives the install itself (diagnostics/engine/field_check/owned_activation.lua
	-- install), and the approval watch's reload would cut it.
	local field_run = os.getenv(require("core.text._generated.identifiers").field_report.environment) ~= nil
		or require("core.lifecycle.engine.dev_source").is_active()
	return function(state, reason)
		if field_run then return notice(state, reason) end
		if state == "admitted" or state == "ready" then
			-- The runtime works: an earlier attempt needs no explanation any more.
			if M.install_journal().clear() ~= true then
				Logger.error(LOG, "The owned runtime install journal could not be cleared after admission.")
			end
			return
		end
		if state == "unavailable" and reason == require("keyboard.adapters.runtime.vhid").REASON_NOT_ACTIVE then
			approval().start()
		end
		if update(reason) or never_installed[reason] then return end
		notice(state, reason)
	end
end

--- The ports of the activation rule (keyboard/adapters/runtime/activation.lua).
--- @param owner table The bound runtime owner module.
--- @param close_other_instances function fn() -> boolean, the user's consent.
--- @param reload function fn() asking for a driver reload.
--- @return table ports
function M.activation(owner, close_other_instances, reload)
	return {
		owner = owner,
		close_other_instances = close_other_instances,
		restore = require("keyboard.adapters.karabiner.coexistence").new().restore,
		marker = M.marker(),
		reload = reload,
	}
end

--- The ports of the real Mac.
--- @return table ports For platform.remap.runtime_owner.init.
function M.new()
	local exec = FieldCheckPorts.exec
	local Coexistence = require("keyboard.adapters.karabiner.coexistence").new()
	return {
		fs = {
			exists = FileSystem.exists,
			expand = FileSystem.expand_path,
		},
		launchd = {
			loaded = function(label, callback)
				exec("/bin/launchctl", { "print", "system/" .. label }, COMMAND_TIMEOUT, function(code, output)
					if code == 0 then return callback(true, job_running(output)) end
					if code == UNKNOWN_SERVICE_STATUS then return callback(false) end
					callback(nil)
				end)
			end,
		},
		system_extensions = {
			listing = function(callback)
				exec("/usr/bin/systemextensionsctl", { "list" }, COMMAND_TIMEOUT, function(code, output)
					callback(code == 0 and output or nil)
				end)
			end,
		},
		coexistence = {
			detect = Coexistence.detect,
			close = require("keyboard.adapters.runtime.activation").remembering_close(Coexistence.close, M.marker(),
				announce_closed),
		},
		artifact = {
			pinned = pinned_artifact,
			fetch = M.fetch_artifact,
			installed_matches = function(payload, callback)
				require("keyboard.adapters.runtime.artifact_fetch").installed_matches(payload, exec, callback)
			end,
		},
		capture = require("diagnostics.adapters.runtime_capture_port").new(),
		timer = require("core.events.timer_scheduler"),
		observer = M.automatic_observer(function(text)
			require("core.ui.engine.notifications").notify(text, nil, "warning")
		end),
	}
end

return M
