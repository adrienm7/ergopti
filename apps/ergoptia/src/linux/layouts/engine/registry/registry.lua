--- layouts/engine/registry/registry.lua

--- ==============================================================================
--- MODULE: Layout Registry (Linux client)
--- DESCRIPTION:
--- The Linux side of the layout manager: refreshes the registry catalogue,
--- installs, updates and uninstalls registry layouts, and makes one the
--- session's input source. A registry layout reaches Linux as its .keylayout
--- only: it is converted on this machine to XKB symbols, types and an XCompose
--- file (keylayout_to_xkb.py), then installed in the user XKB tree that
--- libxkbcommon reads first (user_layout_installer.py), without sudo.
---
--- FEATURES & RATIONALE:
--- 1. The catalogue decisions are shared with macOS (common/layouts/engine/
---    catalogue.lua): conditional refresh with the cached ETag, cache and
---    shipped-index fallbacks with the exact error, the installed record, and
---    the offline installation of a layout shipped with the package.
--- 2. The conversion is Lua: the .keylayout is read by the parser shared with
---    macOS (common/layouts/engine/composer/keylayout.lua) and written as XKB and XCompose
---    by common/layouts/engine/composer/xkb_converter.lua, byte for byte what the Python
---    converter writes (tools/test/test-keylayout-canonical-parity.cjs). Python
---    3.8 or newer is still required by the user XKB installer that follows,
---    which edits the user tree and the desktop configuration; a missing or
---    older python3 fails there with a translated explanation.
--- 3. Every child runs asynchronously (adapters/process_runner): the daemon
---    owns the keyboard and never waits on an installation.
---    « Install for all users » runs the system XKB installer through pkexec
---    (layouts/engine/registry/system_install.lua) for the Ergopti layouts.
--- 4. The installed record is written last, so an interrupted installation
---    never claims a layout the session does not have. Every collaborator is
---    injectable, so tests replay operations without network, luv or python3.
--- ==============================================================================

local Logger        = require("core.logger.engine.shim")
local Paths         = require("core.fs.engine.paths")
local ConfigPaths   = require("settings.engine.paths")
local I18n          = require("core.i18n.engine.i18n")
local FileSystem    = require("core.fs.adapters.file_system")
local HttpClient    = require("core.network.adapters.http_client")
local FileDigest    = require("core.fs.adapters.file_digest")
local ShellRunner   = require("core.process.adapters.shell_runner")
local ProcessRunner = require("core.process.adapters.runner")
local Json          = require("core.text.engine.json")
local RepoPaths     = require("core.text._generated.repo_paths")
local TomlCodec     = require("core.text.engine.toml_codec")
local Keylayout     = require("layouts.engine.composer.keylayout")
local XkbConverter  = require("layouts.engine.composer.xkb_converter")
local ShutdownHelpers, HelpersSettled = ProcessRunner.shutdown, ProcessRunner.is_settled
local CancelHttp, CancelDigest = HttpClient.cancel, FileDigest.cancel
local Registry      = require("layouts.engine.registry.registry_core")
local Catalogue     = require("layouts.engine.composer.catalogue")
local Extension     = require("layouts.engine.composer.extension")
local Composer      = require("layouts.engine.composer.composer")
local RegistryStore = require("layouts.engine.registry.store")
local RegistryEntries = require("layouts.engine.registry.entries")
local SystemInstall = require("layouts.engine.registry.system_install")

local M = {}
local TextUtils = require("core.text.engine.utils_core")
local NativePath = require("core.fs.engine.native_path")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "layout_registry"

-- The canonical managed-network contract: an unanswered registry request's
-- curl receipt names its cause, so an offline PC is no fault in the log.
local NetworkFailure = require("core.network.engine.failure")
local network_contract = NetworkFailure.canonical_loader(
	function(rel) return Paths.shared(rel) end, function(path) return FileSystem.read(path) end)
local REQUEST_OWNER = "layout_registry"





-- ================================
-- ================================
-- ======= 1/ Constants ===========
-- ================================
-- ================================

-- The git a clone run asks for its registry changes, resolved through PATH.
local GIT = "git"

-- Oldest Python the installer supports (the installers' floor).
local MIN_PYTHON = { 3, 8 }

-- Exit code of the version probe when the interpreter is too old.
local PYTHON_TOO_OLD_EXIT = 3

--- Where a source checkout keeps a file of one of the layout's Linux folders,
--- relative to the driver root: back over the driver folder's own depth to the
--- repository root, then into that folder, both named by the paths manifest.
--- @param id string Paths manifest id of the folder.
--- @param suffix string Path below that folder.
--- @return string
local function checkout_candidate(id, suffix)
	local driver, folder = RepoPaths.ids["ergoptia.linux"], RepoPaths.ids[id]
	assert(type(driver) == "string" and type(folder) == "string",
		"the paths manifest names no Linux driver or " .. id .. " folder")
	local _, depth = driver:gsub("[^/]+", "")
	return string.rep("..", depth, "/") .. "/" .. folder .. "/" .. suffix
end

-- The conversion data and the user installer, relative to the driver root: where
-- the package ships them, then where they live in a source checkout.
local CONVERTER_DATA_CANDIDATES = {
	"xkb_generation/data",
	checkout_candidate("ergopti.linux.xkb_generation", "data"),
}
local INSTALLER_CANDIDATES = {
	"xkb_installation/user_layout_installer.py",
	checkout_candidate("ergopti.linux.xkb_installation", "user_layout_installer.py"),
}

-- A conversion or an installation reads one layout; a second of work is
-- typical, a minute means it is stuck.
local CHILD_TIMEOUT_MS = 60000

-- The platform name registry entries list when Linux can install them.
local PLATFORM = "linux"

-- Stable failure codes the layout manager translates: M.FAILURE_<NAME> is
-- registry.failures.<name> of common/layouts/data/defaults.json, read on first
-- use (section 3). Among them: helpers_missing, the conversion data or the user
-- XKB installer missing from this installation (an install.sh run from a
-- checkout before install/xkb_helpers.sh), where reinstalling is the fix;
-- no_source, session and live for the live number-row options (apply_rows);
-- pkexec_missing, auth_cancelled and system_install for « Install for all
-- users » (M.install_system).





-- ===========================
-- ===========================
-- ======= 2/ State ==========
-- ===========================
-- ===========================

-- The one operation in flight ({ id, action }), nil when idle.
local _busy = nil
-- The layout this session last made the input source, "" when none: the
-- desktop owns the real answer and offers no cheap way to ask it.
local _active = ""
local _epoch = 0
local _stopping = false
local _checking_shutdown = false
local _transports_cancelled = false
-- The installation kind (updater/engine/installer.lua), resolved once: a
-- daemon never changes how it was installed.
local _install_kind = nil

-- Catalogue, shipped index, installed record and refresh, shared with macOS.
local Store = RegistryStore.new({
	logger = Logger,
	log = LOG,
	shipped_noun = "driver",
	missing_bundle_notice = "No layout registry is shipped with this driver; offline installation is unavailable.",
	prepare_parent = function(deps, path)
		local parent = assert(NativePath.dirname(path), "layout write requires an absolute parent")
		if deps.ensure_dir(parent) then return true, nil end
		return false, "cannot create " .. parent
	end,
})
local write_file, bundled_index = Store.write_file, Store.bundled_index
local read_installed, write_installed = Store.read_installed, Store.write_installed

--- Tests the original registry lifetime without borrowing a later request.
--- @param epoch number Captured lifetime generation.
--- @return boolean
local function current(epoch) return not _stopping and epoch == _epoch end

--- Fences async stages and disk mutations even for injected collaborators.
--- Read-only metadata remains available while native shutdown owns its debt.
--- @param source table Original collaborators.
--- @return table
local function scoped_deps(source)
	local epoch, scoped = _epoch, {}
	for key, value in pairs(source) do scoped[key] = value end
	for _, name in ipairs({ "write", "delete", "ensure_dir" }) do
		local operation = source[name]
		if type(operation) == "function" then
			scoped[name] = function(...)
				if not current(epoch) then return false, "layout registry stopped" end
				local ok, detail = operation(...)
				if not current(epoch) then return false, "layout registry stopped" end
				return ok, detail
			end
		end
	end
	if type(source.run) == "function" then
		scoped.run = function(program, args, options, callback)
			if not current(epoch) then return false end
			return source.run(program, args, options, function(...)
				if current(epoch) then return callback(...) end
			end)
		end
	end
	if type(source.python) == "function" then
		scoped.python = function(callback)
			if not current(epoch) then return false end
			return source.python(function(...)
				if current(epoch) then return callback(...) end
			end)
		end
	end
	if type(source.transport) == "table" then
		scoped.transport = {}
		for key, value in pairs(source.transport) do scoped.transport[key] = value end
		local get, sha256 = source.transport.get, source.transport.sha256
		if type(get) == "function" then
			scoped.transport.get = function(url, headers, timeout_ms, callback)
				if not current(epoch) then return false end
				return get(url, headers, timeout_ms, function(...)
					if current(epoch) then return callback(...) end
				end)
			end
		end
		if type(sha256) == "function" then
			scoped.transport.sha256 = function(text, callback)
				if not current(epoch) then return false end
				return sha256(text, function(...)
					if current(epoch) then return callback(...) end
				end)
			end
		end
	end
	return scoped
end





-- ================================
-- ================================
-- ======= 3/ Settings ============
-- ================================
-- ================================

-- The last decode of each shared JSON file, with the exact text it came from:
-- the settings are resolved for every registry call (twice per keyboard-layout
-- menu rebuild), and identical bytes decode to the identical, read-only value.
local read_shared_json = require("core.fs.engine.shared_json").revalidating(
	function(rel) return Paths.shared(rel) end, function(path) return FileSystem.read(path) end)

-- M.FAILURE_<NAME> resolves registry.failures.<name>; a name the defaults do
-- not declare raises, so a typo is a crash at its first use, never a nil code.
setmetatable(M, { __index = function(_, key)
	local name = type(key) == "string" and key:match("^FAILURE_([%u_]+)$") or nil
	if name == nil then return nil end
	local layouts, layouts_err = read_shared_json("layouts/data/defaults.json")
	local failures = type(layouts) == "table" and type(layouts.registry) == "table" and layouts.registry.failures or nil
	local code = type(failures) == "table" and failures[name:lower()] or nil
	if type(code) ~= "string" or not code:match("^[a-z_]+$") then
		error("common/layouts/data/defaults.json declares no registry.failures." .. name:lower()
			.. (layouts_err and (": " .. layouts_err) or ""), 2)
	end
	return code
end })

--- The registry settings, resolved from the shared defaults.
--- @return table|nil settings
--- @return string|nil error
function M.settings()
	local layouts, layouts_err = read_shared_json("layouts/data/defaults.json")
	if not layouts then return nil, layouts_err end
	local updater, updater_err = read_shared_json("updater/data/defaults.json")
	if not updater then return nil, updater_err end
	-- The daemon runs without the updater (Main loads it optionally), so its
	-- absence is this function's refusal, not a raise that ends the daemon.
	local loaded, Updater = pcall(require, "updater.engine.manager")
	if not loaded or type(Updater) ~= "table" or type(Updater.installed_channel) ~= "function" then
		return nil, "the updater cannot name the installed channel: " .. tostring(loaded and "no installed_channel" or Updater)
	end
	return Registry.resolve(layouts, updater, Updater.installed_channel())
end

--- The first candidate path that exists under the driver root.
--- @param driver_root string Driver root, without a trailing slash.
--- @param candidates table Relative paths.
--- @param exists function exists(path) -> boolean
--- @return string|nil path
local function first_existing(driver_root, candidates, exists)
	for _, relative in ipairs(candidates) do
		local candidate = driver_root .. "/" .. relative
		if exists(candidate) then return candidate end
	end
	return nil
end

--- The folder of the conversion data (keysym table, symbols template, key types)
--- shipped with this driver.
--- @param driver_root string Driver root, without a trailing slash.
--- @param exists function exists(path) -> boolean
--- @return string|nil path
function M.converter_data_path(driver_root, exists)
	return first_existing(driver_root, CONVERTER_DATA_CANDIDATES, function(path) return exists(path .. "/key_sym.json") end)
end

--- The user XKB installer shipped with this driver.
--- @param driver_root string Driver root, without a trailing slash.
--- @param exists function exists(path) -> boolean
--- @return string|nil path
function M.installer_path(driver_root, exists)
	return first_existing(driver_root, INSTALLER_CANDIDATES, exists)
end

--- The registry folder shipped with the driver: under the driver root in the
--- package (tools/build/linux/build-linux-driver.sh), at its repository path in a
--- checkout.
--- @param driver_root string
--- @param settings table
--- @param exists function
--- @return string|nil Folder with a trailing slash.
function M.bundled_dir(driver_root, settings, exists)
	for _, candidate in ipairs({
		driver_root .. "/" .. settings.folder,
		driver_root .. "/" .. require("core.text.engine.repo_root").from_tree(settings.folder),
	}) do
		if exists(candidate .. "/" .. settings.index_file) then return candidate .. "/" end
	end
	return nil
end

--- Creates a folder and its parents.
--- @param dir string
--- @return boolean
local function ensure_dir(dir)
	return ShellRunner.run(SystemCommands.path("mkdir") .. " -p " .. ShellRunner.quote(dir) .. " 2>/dev/null")
end

--- Digests text through a temporary file (the digest runs in a child).
--- @param dir string Folder of the temporary file, created when missing.
--- @param timeout_ms number
--- @return function sha256(text, callback)
local function file_sha256(dir, timeout_ms)
	local path = dir .. ".digest.tmp"
	return function(text, callback)
		if not ensure_dir(dir) or not FileSystem.write(path, text) then
			callback(nil, "cannot stage " .. path)
			return
		end
		FileDigest.sha256(path, { timeout_ms = timeout_ms, owner = REQUEST_OWNER }, function(digest, err)
			FileSystem.delete(path)
			callback(digest, err)
		end)
	end
end

--- Asks before the one download of the app's own Python, through the menu's
--- yes/no question (the owned dialog, under the modal keyboard release).
--- @param bytes number The archive's size.
--- @return boolean accepted
local function confirm_python_download(bytes)
	local Dialogs = require("menu.ui.builder.dialogs")
	local megabytes = string.format("%d", math.ceil(bytes / 1048576))
	local text = I18n.get("layouts.managed_python_offer"):gsub("{1}", function() return megabytes end)
	return Dialogs.ask_yes_no(I18n.get("layouts.managed_python_title"), Dialogs.plain_markup(text),
		I18n.get("menu.llm.btn_download"), I18n.get("common.cancel")) == true
end

-- The translated cause of each managed Python failure the install window shows.
local PYTHON_FAILURE_KEYS = {
	python_download_failed = "layouts.managed_python_error_download",
	python_checksum_mismatch = "layouts.managed_python_error_checksum",
	python_unpack_failed = "layouts.managed_python_error_unpack",
	python_publish_failed = "layouts.managed_python_error_publish",
}

--- Opens the install window of the app's Python (the shared download page's
--- python_install kind): the bytes received, each step, then the outcome
--- with its cause. A refused window leaves the install running unseen.
--- @return table|nil port { transfer, step, finished } of ../managed_python.lua.
local function python_install_window()
	local Pin = require("_generated.native_runtime").managed_python
	local window = require("updater.ui.download_window.install_progress").open("python_install",
		"Python " .. tostring(Pin.version), "menu.about.update_downloading")
	if not window then return nil end
	local steps = { download = "menu.about.update_downloading", verify = "download_window.preparing",
		unpack = "download_window.preparing" }
	return {
		transfer = window.transfer,
		step = function(name) window.step(assert(steps[name], "unknown Python install step")) end,
		finished = function(ok, code)
			window.finished(ok, I18n.get(ok and "download_window.done_success"
				or PYTHON_FAILURE_KEYS[code] or "layouts.linux_needs_python"))
		end,
	}
end

--- The app's own Python: the installed interpreter, or one downloaded on
--- consent (layouts/engine/managed_python.lua, pinned in the runtime manifest).
--- @param confirm function|nil The consent; the owned dialog by default.
--- @return function python(callback) -> callback(ok, interpreter_or_code, detail)
local function managed_python(confirm)
	local timeout_ms = require("core.timing.engine.timings").ms("adapters", "managed_python_download_timeout_ms")
	local native = require("luv")
	local function managed_process(program, args, callback)
		local delivered, constructing, pending = false, true, nil
		local function deliver(result)
			if delivered then return end
			if constructing then pending = pending or result; return end
			delivered = true
			callback(result)
		end
		local started = ProcessRunner.run(program, args, { timeout_ms = timeout_ms }, deliver)
		constructing = false
		if pending ~= nil then
			if started == true then deliver(pending)
			else deliver({ exit_code = -1, error = "process was not admitted" }) end
		elseif started ~= true and not delivered then
			-- A false start may still retain native debt. Only a globally settled
			-- runner proves that no process can still touch the staging tree.
			local observed, settled = pcall(ProcessRunner.is_settled)
			if observed and settled == true and not delivered then
				deliver({ exit_code = -1, error = "process was not admitted" })
			end
		end
	end
	local deps = {
		pin = require("_generated.native_runtime").managed_python,
		data_dir = ConfigPaths.data(),
		machine = function() return native.os_uname().machine end,
		exists = FileSystem.exists,
		confirm = confirm or confirm_python_download,
		download = function(url, path, bytes, callback)
			return HttpClient.download(url, {}, path, { timeout_ms = timeout_ms, max_download_bytes = bytes,
				owner = REQUEST_OWNER, https_only = true }, callback)
		end,
		size = function(path)
			local stat = native.fs_stat(path)
			return stat and stat.type == "file" and stat.size or nil
		end,
		sha256 = function(path, callback)
			FileDigest.sha256(path, { timeout_ms = timeout_ms, owner = REQUEST_OWNER }, callback)
		end,
		unpack = function(archive, into, callback)
			if not ShellRunner.has_command("tar") then callback(false, "tar is not installed") return end
			managed_process("tar", { "-xzf", archive, "-C", into, "--no-same-owner" },
				function(result) callback(result.exit_code == 0 and result.error == nil, result.error or result.stderr) end)
		end,
		create_stage = function(root)
			local parent = NativePath.dirname(root)
			if not parent or not ensure_dir(parent) or type(native.fs_mkdtemp) ~= "function"
				or type(native.fs_lstat) ~= "function" then return nil end
			local stage = native.fs_mkdtemp(root .. ".staging.XXXXXX")
			if type(stage) ~= "string" then return nil end
			local identity = native.fs_lstat(stage)
			local function exact_integer(value)
				return type(value) == "number" and value >= 0 and value < 2 ^ 53 and value % 1 == 0
			end
			if type(identity) ~= "table" or identity.type ~= "directory"
				or not exact_integer(identity.dev) or not exact_integer(identity.ino) then return nil end
			local dev, ino = identity.dev, identity.ino
			return stage, function()
				local now = native.fs_lstat(stage)
				return type(now) == "table" and now.type == "directory" and now.dev == dev and now.ino == ino
			end
		end,
		remove_tree = function(path, callback)
			managed_process("rm", { "-rf", "--", path },
				function(result) callback(result.exit_code == 0 and result.error == nil) end)
		end,
		delete = FileSystem.delete,
		rename = require("core.fs.engine.no_replace_move").move,
		list = require("core.fs.engine.native_directory").entries,
		progress = python_install_window,
		-- curl writes the archive itself and reports no count: its size, read
		-- each ui.download_progress_frame_ms while it grows, is the progress.
		watch_size = function(path, on_bytes)
			local Timer = require("core.events.timer_scheduler")
			local handle = assert(Timer.every(require("core.timing.engine.timings").sec("ui", "download_progress_frame_ms"),
				function()
					local stat = native.fs_stat(path)
					if stat and stat.type == "file" then on_bytes(stat.size) end
				end), "the Python download size timer did not start")
			return function() Timer.cancel(handle) end
		end,
	}
	return function(callback) require("layouts.engine.managed_python").ensure(deps, callback) end
end

--- How this daemon was installed, resolved once; "unknown" when the updater
--- that names it is not part of this installation (said once in the log).
--- @param driver_root string
--- @return string kind
local function install_kind(driver_root)
	if _install_kind == nil then
		local loaded, Installer = pcall(require, "updater.engine.installer")
		if not loaded or type(Installer) ~= "table" or type(Installer.resolve) ~= "function" then
			Logger.error(LOG, "The installation kind is unknown: %s.", tostring(loaded and "no resolve" or Installer))
			_install_kind = "unknown"
		else
			_install_kind = tostring(Installer.resolve(driver_root .. "/updater/engine/manager.lua").kind)
		end
	end
	return _install_kind
end

--- The production collaborators.
--- @param settings table Result of M.settings().
--- @return table
local function default_deps(settings)
	local local_dir = ConfigPaths.config(settings.local_folder) .. "/"
	local driver_root = Paths.driver_root()
	local installed_path = local_dir .. settings.installed_file
	local function write(path, content)
		if path ~= installed_path then return FileSystem.write(path, content) end
		-- A refused buffered overwrite must not sacrifice every installed layout.
		local source, status, detail = FileSystem.read_with_status(path)
		if status ~= "ok" and status ~= "absent" then return false, detail or status end
		return FileSystem.write_if_unchanged(path, content, { status = status, content = source })
	end
	-- curl records the response ETag in this file (--etag-save); the transport
	-- reads it back so the shared refresh sees a header like on every driver.
	local etag_capture = local_dir .. ".index.etag.download"
	return {
		settings = settings,
		local_source = require("core.lifecycle.engine.installation").is_source_run(),
		-- Re-applies a layout loaded live on X11 when the desktop replaces it.
		keep_x11_layout = function(id) require("layouts.engine.emulation.x11_layout_reapply").arm(id) end,
		-- The asynchronous runner: the refresh shares the daemon's loop with the
		-- grabbed keyboard, so a blocking git would delay keys.
		registry_changes = function(dir, callback)
			ProcessRunner.run(GIT, Catalogue.registry_changes_args(dir), { timeout_ms = settings.timeout_ms },
				function(result)
					if result.exit_code == 0 and result.error == nil then
						callback(result.stdout or "", nil)
					elseif result.not_found then
						callback(nil, "git is not installed")
					else
						local stderr = TextUtils.trim(result.stderr or "")
						callback(nil, tostring(result.error) .. (stderr ~= "" and (": " .. stderr) or ""))
					end
				end)
		end,
		transport = {
			get = function(url, headers, timeout_ms, callback)
				local is_index = url:sub(-#settings.index_file) == settings.index_file
				local options = {
					timeout_ms = timeout_ms,
					max_body_bytes = settings.max_file_bytes,
					owner = REQUEST_OWNER,
					https_only = true,
					follow_redirects = true,
					-- The catalogue names a missing network from the report below
					failure_log_level = "info",
				}
				if is_index and ensure_dir(local_dir) then options.etag_save = etag_capture end
				HttpClient.get(url, headers, options, function(result)
					local response_headers = {}
					if options.etag_save then
						local etag = FileSystem.read(etag_capture)
						if type(etag) == "string" and etag:match("%S") then
							response_headers.etag = TextUtils.trim(etag)
						end
						FileSystem.delete(etag_capture)
					end
					callback(result.status, result.body, result.error, response_headers,
						result.ok ~= true and NetworkFailure.report(network_contract, result.failure_receipt, Logger, LOG, "registry") or nil)
				end)
			end,
			sha256 = file_sha256(local_dir, settings.timeout_ms),
		},
		decode_json = Json.decode,
		encode_json = Json.encode,
		read = FileSystem.read,
		read_bounded = FileSystem.read_bounded,
		write = write,
		delete = FileSystem.delete,
		exists = FileSystem.exists,
		-- The entry names of a folder (the saved layout sources), nil and no
		-- error when it does not exist yet, nil and why when it cannot be read.
		list_names = function(dir)
			local entries, message, code = require("core.fs.engine.native_directory").entries(dir)
			if entries == nil then
				if code == "ENOENT" then return nil, nil end
				return nil, tostring(message or code)
			end
			local names = {}
			for _, entry in ipairs(entries) do
				if entry.kind == "file" then names[#names + 1] = entry.name end
			end
			return names, nil
		end,
		ensure_dir = ensure_dir,
		run = ProcessRunner.run,
		python = managed_python(),
		local_dir = local_dir,
		bundled_dir = M.bundled_dir(driver_root, settings, FileSystem.exists),
		converter_data = M.converter_data_path(driver_root, FileSystem.exists),
		installer = M.installer_path(driver_root, FileSystem.exists),
		-- « Install for all users »: the system XKB installer and pkexec.
		system_installer = SystemInstall.script_path(driver_root, FileSystem.exists),
		has_program = function(name) return ShellRunner.has_command(name, true) end,
		install_kind = install_kind(driver_root),
		keycodes = Paths.shared("layouts/data/mac_keycodes.json"),
		translate = I18n.get,
		-- Ergopti Studio's built-in corpus texts, downloaded into the cache folder
		-- by the registry's own HTTP owner (layouts/engine/composer/studio_corpus_text.lua).
		studio_corpus_text = {
			cache_dir = function() return ConfigPaths.cache("") .. "/" end,
			size = function(path)
				local stat = require("luv").fs_stat(path)
				return stat and stat.type == "file" and stat.size or nil
			end,
			ensure_dir = function(dir)
				if ensure_dir(dir) then return true, nil end
				return false, "mkdir failed"
			end,
			rename = require("core.fs.engine.no_replace_move").move,
			download = function(url, path, max_bytes, done)
				-- A refused dispatch may also answer its callback: done runs once.
				local answered = false
				local function answer(ok, detail, report)
					if answered then return end
					answered = true
					done(ok, detail, report)
				end
				local dispatched = HttpClient.download(url, {}, path, { timeout_ms = settings.timeout_ms,
					max_download_bytes = max_bytes, owner = REQUEST_OWNER, https_only = true,
					-- The corpus reader names a missing network from the report below
					failure_log_level = "info" }, function(result)
					if type(result) == "table" and result.ok == true then
						answer(true, nil)
					else
						local answered_result = type(result) == "table" and result or { error = "the request failed" }
						answer(false, tostring(answered_result.error), NetworkFailure.report(network_contract,
							answered_result.failure_receipt, Logger, LOG, "corpus text"))
					end
				end)
				if dispatched ~= true then answer(false, "the download was not dispatched") end
			end,
		},
	}
end

--- The production managed Python for probes only: the live hardware probe
--- (tests/hardware/core/run_managed_python_live.lua) injects its consent; nil keeps
--- the owned consent dialog (the native caption inventory).
--- @param confirm function|nil confirm(bytes) -> boolean
--- @return function python(callback)
function M._managed_python_for_probe(confirm)
	assert(confirm == nil or type(confirm) == "function", "a probe consent is a function")
	return managed_python(confirm)
end

--- Installs the app's Python ahead of a layout install, for the field report
--- collector (tools/dev/field-report/machine/linux-field-run.sh): the maintainer who runs it gave the
--- consent, which the collector states in one line from confirm(bytes) before
--- the download. An installed interpreter answers without calling confirm.
--- @param confirm function confirm(bytes) -> boolean
--- @param on_done function on_done(ok, interpreter_or_code, detail)
function M.install_python(confirm, on_done)
	assert(type(confirm) == "function" and type(on_done) == "function", "install_python needs a consent and a callback")
	managed_python(confirm)(on_done)
end

-- Test seam: the production collaborators, with their native transport.
M._default_deps = default_deps

-- The entries shared with macOS; this module keeps its own install and select flows.
local _entries = RegistryEntries.install(M, {
	store = Store, read_shared_json = read_shared_json, logger = Logger, tag = LOG, platform = PLATFORM,
	settings = function() return M.settings() end,
	shared_root = function() return require("core.fs.engine.paths").shared_root() end,
	getenv = os.getenv,
	default_deps = default_deps,
	scope = scoped_deps,
	config_dir = function() return ConfigPaths.config("") .. "/" end,
	copies_dir = function(deps) return deps.local_dir end,
	composer = function()
		return {
			-- XKB has one level for every chord modifier: Ctrl, Alt and Win share it.
			shortcuts = "single",
			active_id = function() return _active end,
		}
	end,
})
local resolve_deps = _entries.resolve_deps





-- ==============================
-- ==============================
-- ======= 4/ Local files =======
-- ==============================
-- ==============================

--- The last JSON line a Python helper printed (its report), or nil.
--- @param stdout string|nil
--- @param decode function
--- @return table|nil
local function last_json_line(stdout, decode)
	local last = nil
	for line in tostring(stdout or ""):gmatch("[^\n]+") do
		if line:match("^%s*{") then last = line end
	end
	if not last then return nil end
	local ok, report = pcall(decode, last)
	return ok and type(report) == "table" and report or nil
end





-- ==================================
-- ==================================
-- ======= 5/ Python children =======
-- ==================================
-- ==================================

--- The version probe's argument vector.
--- @return table
local function version_probe_args()
	return {
		"-c",
		string.format("import sys; sys.exit(0 if sys.version_info >= (%d, %d) else %d)",
			MIN_PYTHON[1], MIN_PYTHON[2], PYTHON_TOO_OLD_EXIT),
	}
end

--- Runs a Python helper on the app's own interpreter (deps.python: installed,
--- or downloaded on consent, layouts/engine/managed_python.lua) after checking
--- that it runs: the host's python3 is never used.
--- on_done(ok, result_or_code, detail) is called exactly once.
--- @param deps table
--- @param args table Argument vector after the interpreter.
--- @param on_done function
local function run_python(deps, args, on_done)
	deps.python(function(available, interpreter, reason)
		if not available then
			on_done(false, M.FAILURE_PYTHON, tostring(interpreter) .. ": " .. tostring(reason))
			return
		end
		deps.run(interpreter, version_probe_args(), { timeout_ms = CHILD_TIMEOUT_MS }, function(probe)
			if probe.not_found or probe.exit_code == PYTHON_TOO_OLD_EXIT then
				on_done(false, M.FAILURE_PYTHON, interpreter .. " is not Python 3.8 or newer")
				return
			end
			if probe.error then
				on_done(false, M.FAILURE_PYTHON, interpreter .. " does not run: " .. tostring(probe.error))
				return
			end
			deps.run(interpreter, args, { timeout_ms = CHILD_TIMEOUT_MS }, function(result)
				on_done(true, result, nil)
			end)
		end)
	end)
end

--- Converts a verified layout to XKB files in <local folder>/<id>/.
---
--- The whole conversion runs in Lua (layouts.keylayout parses the file,
--- layouts.xkb_converter writes the XKB symbols and XCompose text): no child
--- process, so a machine without python3 still converts, and only the user XKB
--- installer that follows needs it. The composed layout of a layout source is
--- written from the converter target the page compiled straight from the
--- source (composer.lua check_target), which keeps the levels its .keylayout
--- cannot hold (XKB's fifth level); its .keylayout stays the record's file.
--- @param deps table
--- @param entry table
--- @param layout_path string
--- @param on_done function on_done(ok, code, detail, rows_report)
--- @param rows table|nil Number-row options { order, edges } applied while converting.
local function convert(deps, entry, layout_path, on_done, rows)
	local data_dir = deps.converter_data
	if not data_dir then
		on_done(false, M.FAILURE_HELPERS_MISSING, "the XKB conversion data is not shipped with this driver")
		return
	end
	local canonical, level5
	local composer_settings = entry.id ~= nil and M.composer_settings() or nil
	if composer_settings ~= nil and entry.id == composer_settings.id then
		local target, target_err = Composer.read_target(composer_settings,
			deps.config_dir or (ConfigPaths.config("") .. "/"), deps)
		if target_err ~= nil then
			on_done(false, M.FAILURE_CONVERSION, target_err)
			return
		end
		if target ~= nil then canonical, level5 = target.canonical, target.level5 end
	end
	if canonical == nil then
		local text = deps.read(layout_path)
		if type(text) ~= "string" then
			on_done(false, M.FAILURE_CONVERSION, "the downloaded .keylayout cannot be read: " .. layout_path)
			return
		end
		local parse_err
		canonical, parse_err = Keylayout.parse(text)
		if not canonical then
			on_done(false, M.FAILURE_CONVERSION, parse_err)
			return
		end
	end
	local function decode_file(path)
		local raw = deps.read(path)
		local decoded = type(raw) == "string" and deps.decode_json(raw) or nil
		if type(decoded) ~= "table" then return nil, "the conversion data " .. path .. " cannot be read" end
		return decoded
	end
	local keycode_table, keycode_err = decode_file(deps.keycodes)
	if not keycode_table then on_done(false, M.FAILURE_CONVERSION, keycode_err) return end
	local keysym_table, keysym_err = decode_file(data_dir .. "/key_sym.json")
	if not keysym_table then on_done(false, M.FAILURE_CONVERSION, keysym_err) return end
	local template = deps.read(data_dir .. "/xkb_symbols.txt")
	local types = deps.read(data_dir .. "/xkb_types.txt")
	if type(template) ~= "string" or type(types) ~= "string" then
		on_done(false, M.FAILURE_HELPERS_MISSING, "the XKB template or key types are not shipped with this driver")
		return
	end
	local keycodes, keycodes_err = XkbConverter.keycodes(keycode_table, entry.keycode_convention)
	if not keycodes then on_done(false, M.FAILURE_CONVERSION, keycodes_err) return end
	local result, convert_err = XkbConverter.convert(canonical, {
		keycodes = keycodes,
		keysyms = keysym_table.keysyms,
		locale_extended_prefixes = keysym_table.locale_extended_prefixes,
		template = template,
		layout_id = entry.id,
		display_name = entry.name,
		hints = entry.xkb,
		rows = rows,
		level5 = level5,
	})
	if not result then on_done(false, M.FAILURE_CONVERSION, convert_err) return end
	local types_ok, shipped_types = pcall(XkbConverter.types_text, types, level5)
	if not types_ok then
		on_done(false, M.FAILURE_CONVERSION, tostring(type(shipped_types) == "table" and shipped_types.keylayout_error
			or shipped_types))
		return
	end
	-- What the conversion could not carry is named, never silently lost.
	if #result.unplaced > 0 then
		Logger.warn(LOG, "Layout '%s': %d key(s) have no Linux key name and are left out (macOS codes %s).",
			entry.id, #result.unplaced, table.concat(result.unplaced, ", "))
	end
	if #result.conflicts > 0 then
		Logger.warn(LOG, "Layout '%s': %d dead-key sequence(s) collide; the first output of each is kept.",
			entry.id, #result.conflicts)
	end
	if #result.unheld_states > 0 then
		Logger.warn(LOG, "Layout '%s': %d dead key(s) type one character and do not hold their mode on Linux (%s).",
			entry.id, #result.unheld_states, table.concat(result.unheld_states, ", "))
	end
	local out_dir = deps.local_dir .. entry.id .. "/"
	for _, file in ipairs({
		{ entry.id .. ".xkb", result.symbols_text },
		{ entry.id .. ".XCompose", result.compose_text },
		{ "xkb_types.txt", shipped_types },
	}) do
		local written, write_err = write_file(deps, out_dir .. file[1], file[2])
		if not written then on_done(false, M.FAILURE_WRITE, write_err) return end
	end
	on_done(true, nil, nil, result.rows)
end

--- Runs one command of the user XKB installer and reads its report.
--- @param deps table
--- @param args table Installer arguments.
--- @param on_done function on_done(ok, report_or_code, detail)
local function run_installer(deps, args, on_done)
	if not deps.installer then
		on_done(false, M.FAILURE_HELPERS_MISSING, "the user XKB installer is not shipped with this driver")
		return
	end
	local argv = { deps.installer }
	for _, arg in ipairs(args) do argv[#argv + 1] = arg end
	run_python(deps, argv, function(started, result, detail)
		if not started then on_done(false, result, detail) return end
		local report = last_json_line(result.stdout, deps.decode_json)
		if result.error or not report or report.ok ~= true then
			local reason = report and report.detail or result.stderr ~= "" and result.stderr or result.error
			-- A file the user owns in the XKB tree is theirs: say so, never overwrite.
			local code = report and report.code == "conflict" and M.FAILURE_FOREIGN_FILE or M.FAILURE_INSTALLER
			-- A pure Xorg session never reads the user XKB tree: nothing was written,
			-- and the user is told what to do instead of seeing a layout that types nothing.
			if report and report.code == "xorg_session" then code = M.FAILURE_XORG_SESSION end
			on_done(false, code, tostring(reason), report and report.code or nil)
			return
		end
		on_done(true, report, nil)
	end)
end





-- ================================
-- ================================
-- ======= 6/ Catalogue ===========
-- ================================
-- ================================

--- Refreshes the catalogue from the registry (a conditional request).
--- on_done(outcome) runs once unless terminal shutdown cancels its delivery;
--- see Catalogue.resolve_index.
--- @param on_done function|nil
--- @param deps table|nil
--- @return boolean dispatched
function M.refresh(on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	return _entries.refresh(on_done, deps, function() return current(epoch) end)
end

--- What the layout manager offers beside install and select
--- (common/layouts/engine/manager_bridge.lua): « Install for all users » for
--- the Ergopti layouts the system XKB installer knows, unless this
--- installation cannot run it (SystemInstall.capability). « Use » (select)
--- already adds a layout to the desktop's input sources (the installer's
--- activate), so the separate add button is grayed with a reason that points
--- to it.
--- @param deps table|nil Resolved collaborators; nil when they are unusable.
--- @return table { install_system, add_source }
function M.capabilities(deps)
	return {
		install_system = SystemInstall.capability(type(deps) == "table" and deps.install_kind or nil),
		add_source = { scope = "none", reason = "layout_manager.reason_add_source_linux" },
	}
end

--- What the layout manager shows: the last catalogue, the installed layouts,
--- the operation in flight and the layout this session last activated.
--- @param deps table|nil
--- @return table { index, source, error, installed, busy, active, platform, record_error }
function M.snapshot(deps)
	local resolved = resolve_deps(deps)
	local snapshot = {
		index = Store.catalogue().index,
		source = Store.catalogue().source,
		error = Store.catalogue().error,
		installed = {},
		busy = _busy,
		active = _active,
		platform = PLATFORM,
		capabilities = M.capabilities(resolved),
	}
	if not resolved then return snapshot end
	deps = resolved
	if snapshot.index == nil then
		-- Before the first refresh the page lists the index shipped with the
		-- package, and says so rather than "no catalogue".
		snapshot.index = bundled_index(deps)
		if snapshot.index ~= nil then snapshot.source = Catalogue.SOURCE_BUNDLED end
	end
	local record, record_err = read_installed(deps)
	if not record then
		snapshot.record_error = record_err
		Logger.error(LOG, "The installed-layouts record is unusable: %s.", tostring(record_err))
		return snapshot
	end
	for _, entry in ipairs(Catalogue.installed_list(record)) do
		if deps.exists(deps.local_dir .. entry.id .. ".keylayout") then snapshot.installed[entry.id] = entry end
	end
	return snapshot
end





-- ======================================
-- ======================================
-- ======= 7/ Install / uninstall =======
-- ======================================
-- ======================================

--- Takes the one operation slot, or refuses.
--- @param id string
--- @param action string
--- @param on_done function
--- @return boolean acquired
local function acquire_slot(id, action, on_done)
	if _stopping then return false end
	if _busy then
		Logger.warn(LOG, "Refused to %s '%s': '%s' is still being %sed.", action, id, _busy.id, _busy.action)
		on_done(false, M.FAILURE_BUSY, "another layout operation is still running")
		return false
	end
	_busy = { id = id, action = action }
	return true
end

--- The failure's translated explanation when the user can act on its cause.
--- @param deps table
--- @param code string
--- @return string|nil
local function user_message(deps, code)
	if code == M.FAILURE_PYTHON then return deps.translate("layouts.linux_needs_python") end
	if code == M.FAILURE_XORG_SESSION then return deps.translate("layouts.linux_xorg_session") end
	return nil
end

--- The installer arguments with the X11 permission when this session is X11:
--- Xorg reads no user XKB tree, so the daemon loads the layout into the running
--- server itself (select and apply_rows run apply-x11 and keep it there), and
--- the installer refuses the tree to every other caller of an Xorg session.
--- @param deps table Resolved collaborators.
--- @param args table Installer arguments, extended in place.
--- @return table args
local function with_x11_permission(deps, args)
	if M.live_path(deps) == "x11" then args[#args + 1] = "--allow-xorg" end
	return args
end

--- Installs (or updates) one registry layout in the user XKB tree.
--- on_done(true, { entry, source, verified }) or
--- on_done(false, failure_code, detail, user_message) runs once unless terminal
--- shutdown cancels its delivery.
--- @param id string Registry id.
--- @param on_done function
--- @param deps table|nil
--- @return boolean dispatched
function M.install(id, on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		Logger.error(LOG, "The layout registry is unusable: %s.", tostring(deps_err))
		on_done(false, M.FAILURE_DOWNLOAD, deps_err, nil)
		return false
	end
	deps = resolved
	if not Registry.is_valid_id(id) then
		on_done(false, M.FAILURE_UNKNOWN_LAYOUT, "'" .. tostring(id) .. "' is not a registry layout id", nil)
		return false
	end
	if not acquire_slot(id, "install", on_done) then return false end
	local function finish(ok, code_or_detail, detail, network_kind)
		if not current(epoch) then return end
		_busy = nil
		RegistryEntries.log_install(Logger, LOG, id, ok, code_or_detail, detail, true, network_kind)
		if ok then on_done(true, code_or_detail) else on_done(false, code_or_detail, detail, user_message(deps, code_or_detail)) end
	end
	Logger.start(LOG, "Installing the '%s' layout…", id)
	-- The record is read before anything is written: a layout installed that
	-- it cannot record would be in the user XKB tree with nothing listing it.
	local _, record_problem = read_installed(deps)
	if record_problem ~= nil then
		finish(false, M.FAILURE_RECORD, record_problem)
		return false
	end
	M.refresh(function(outcome)
		if not current(epoch) then return end
		if not outcome.index then
			local problem = outcome.error or { detail = "no registry index" }
			finish(false, M.FAILURE_DOWNLOAD, problem.detail, problem.kind)
			return
		end
		local entry = Registry.find_entry(outcome.index, id)
		if not entry then
			finish(false, M.FAILURE_UNKNOWN_LAYOUT, "the layout '" .. id .. "' is not in the registry index")
			return
		end
		local supported = false
		for _, platform in ipairs(type(entry.platforms) == "table" and entry.platforms or {}) do
			if platform == PLATFORM then supported = true end
		end
		if not supported then
			finish(false, M.FAILURE_UNSUPPORTED, "the layout '" .. id .. "' is not published for Linux")
			return
		end
		Catalogue.acquire(deps.settings, entry, {
			bundled_index = bundled_index(deps),
			read_bundled = function(rel)
				return type(deps.bundled_dir) == "string" and deps.read(deps.bundled_dir .. rel) or nil
			end,
			transport = deps.transport,
		}, function(ok, detail, report)
			if not current(epoch) then return end
			if not ok then
				finish(false, M.FAILURE_DOWNLOAD, detail, type(report) == "table" and report.kind or nil)
				return
			end
			if entry.extension ~= nil then
				local staged, stage_err = Extension.stage(deps.local_dir, entry, detail.content, {
					read = deps.read, write = function(path, text) return write_file(deps, path, text) end,
				})
				if not staged then finish(false, M.FAILURE_WRITE, stage_err) return end
			end
			local layout_path = deps.local_dir .. id .. ".keylayout"
			local written, write_err = write_file(deps, layout_path, detail.text)
			if not written then
				finish(false, M.FAILURE_WRITE, write_err)
				return
			end
			convert(deps, entry, layout_path, function(converted, code, convert_err)
				if not current(epoch) then return end
				if not converted then
					finish(false, code, convert_err)
					return
				end
				local args = {
					"install", "--layout-id", id, "--display-name", entry.name,
					"--source-dir", deps.local_dir .. id,
				}
				for _, language in ipairs(type(entry.languages) == "table" and entry.languages or {}) do
					args[#args + 1] = "--language"
					args[#args + 1] = language
				end
				run_installer(deps, with_x11_permission(deps, args), function(installed, report, install_err)
					if not current(epoch) then return end
					if not installed then
						finish(false, report, install_err)
						return
					end
					local record, record_err = read_installed(deps)
					local saved, save_err = false, record_err
					if record then saved, save_err = write_installed(deps, Catalogue.with_installed(record, entry)) end
					if not saved then
						finish(false, M.FAILURE_RECORD, save_err)
						return
					end
					finish(true, { entry = entry, source = detail.source, verified = report.verified })
				end)
			end)
		end)
	end, deps)
	return true
end

--- Installs one Ergopti layout for all users through pkexec and the system
--- XKB installer, then activates it in this session
--- (layouts/engine/registry/system_install.lua). The per-user install is
--- untouched and nothing is recorded: the layout lives in the system XKB tree.
--- on_done(true, { method, version }) or on_done(false, failure_code, detail)
--- runs once unless terminal shutdown cancels its delivery.
--- @param id string Registry id, one of SystemInstall.LAYOUTS.
--- @param on_done function
--- @param deps table|nil
--- @return boolean dispatched
function M.install_system(id, on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		Logger.error(LOG, "The layout registry is unusable: %s.", tostring(deps_err))
		on_done(false, M.FAILURE_SYSTEM_INSTALL, deps_err)
		return false
	end
	deps = resolved
	local spec = type(id) == "string" and SystemInstall.LAYOUTS[id] or nil
	local capability = SystemInstall.capability(deps.install_kind)
	if not spec or capability.scope ~= "listed" then
		Logger.warn(LOG, "Refused to install '%s' for all users: this installation does not offer it.", tostring(id))
		on_done(false, M.FAILURE_UNSUPPORTED, "'" .. tostring(id) .. "' cannot be installed for all users here")
		return false
	end
	if not deps.system_installer then
		on_done(false, M.FAILURE_HELPERS_MISSING, "the system XKB installer is not shipped with this driver")
		return false
	end
	if not deps.has_program("pkexec") then
		Logger.error(LOG, "Cannot install '%s' for all users: pkexec is not installed.", id)
		on_done(false, M.FAILURE_PKEXEC_MISSING, "pkexec is not installed")
		return false
	end
	if not acquire_slot(id, "install_system", on_done) then return false end
	Logger.start(LOG, "Installing the '%s' layout for all users through pkexec…", id)
	SystemInstall.run(deps, spec, {
		python = M.FAILURE_PYTHON,
		pkexec_missing = M.FAILURE_PKEXEC_MISSING,
		auth_cancelled = M.FAILURE_AUTH_CANCELLED,
		system_install = M.FAILURE_SYSTEM_INSTALL,
	}, function(ok, report_or_code, detail)
		if not current(epoch) then return end
		_busy = nil
		if ok then
			Logger.success(LOG, "Installed the '%s' layout for all users (%s method, %s).", id,
				report_or_code.method, report_or_code.version)
			on_done(true, report_or_code)
		else
			Logger.error(LOG, "The '%s' layout was not installed for all users (%s): %s.", id,
				tostring(report_or_code), tostring(detail))
			on_done(false, report_or_code, detail)
		end
	end)
	return true
end

--- Whether this session forgets a selected layout when it ends: the X server
--- (apply-x11 lasts for one X session, Xorg reads no user XKB tree) and Hyprland
--- (its runtime kb_layout lasts until it reads its configuration file again).
--- GNOME and KDE keep the selection in their own setting.
--- @param deps table Resolved collaborators.
--- @return boolean
local function selection_is_transient(deps)
	local path = M.live_path(deps)
	if path == "x11" then return true end
	local desktop_is = deps.desktop_is or require("core.ui.engine.display_server").desktop_is
	return path == "wayland" and desktop_is("hyprland")
end

--- Records the layout this daemon just selected in a session that forgets it.
--- @param deps table Resolved collaborators.
--- @param id string
local function remember_session_selection(deps, id)
	local ok, err = deps.write(deps.local_dir .. deps.settings.session_selection_file, id .. "\n")
	if not ok then
		Logger.warn(LOG, "The layout '%s' is selected but not recorded for the next session: %s.", id, tostring(err))
	end
end

--- Forgets the recorded session layout when it is `id`.
--- @param deps table Resolved collaborators.
--- @param id string
local function forget_session_selection(deps, id)
	local path = deps.local_dir .. deps.settings.session_selection_file
	local text = deps.read(path)
	if type(text) == "string" and TextUtils.trim(text) == id and not deps.delete(path) then
		Logger.warn(LOG, "Cannot delete %s.", path)
	end
end

--- Uninstalls one registry layout: removes it from the user XKB tree and the
--- desktop's input sources, then deletes the local copy and its record.
--- on_done(true, { id }) or on_done(false, failure_code, detail, user_message)
--- is called exactly once unless terminal shutdown cancels its delivery.
--- @param id string
--- @param on_done function
--- @param deps table|nil
--- @return boolean dispatched
function M.uninstall(id, on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		on_done(false, M.FAILURE_RECORD, deps_err, nil)
		return false
	end
	deps = resolved
	local record, record_err = read_installed(deps)
	if not record then
		on_done(false, M.FAILURE_RECORD, record_err, nil)
		return false
	end
	if not (Registry.is_valid_id(id) and record.layouts[id]) then
		on_done(false, M.FAILURE_NOT_INSTALLED, "the layout '" .. tostring(id) .. "' was not installed here", nil)
		return false
	end
	if not acquire_slot(id, "uninstall", on_done) then return false end
	Logger.start(LOG, "Uninstalling the '%s' layout…", id)
	run_installer(deps, { "uninstall", "--layout-id", id }, function(removed, report, detail)
		if not current(epoch) then return end
		if not removed then
			_busy = nil
			Logger.error(LOG, "The '%s' layout was not uninstalled: %s.", id, tostring(detail))
			on_done(false, report, detail, user_message(deps, report))
			return
		end
		for _, path in ipairs({
			deps.local_dir .. id .. ".keylayout",
			deps.local_dir .. id .. "/" .. id .. ".xkb",
			deps.local_dir .. id .. "/" .. id .. ".XCompose",
			deps.local_dir .. id .. "/xkb_types.txt",
		}) do
			if not deps.delete(path) then Logger.warn(LOG, "Cannot delete %s.", path) end
		end
		local current, current_err = read_installed(deps)
		local ok, err = false, current_err
		if current then ok, err = write_installed(deps, Catalogue.without_installed(current, id)) end
		_busy = nil
		if not ok then
			Logger.error(LOG, "The '%s' layout is removed but its record is not: %s.", id, tostring(err))
			on_done(false, M.FAILURE_RECORD, err, nil)
			return
		end
		if _active == id then _active = "" end
		forget_session_selection(deps, id)
		Logger.success(LOG, "Uninstalled the '%s' layout.", id)
		on_done(true, { id = id })
	end)
	return true
end

--- Makes one installed registry layout the session's first input source.
--- on_done(true, { id }) or on_done(false, failure_code, detail, user_message)
--- is called exactly once unless terminal shutdown cancels its delivery.
--- @param id string
--- @param on_done function
--- @param deps table|nil
--- @return boolean dispatched
function M.select(id, on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		on_done(false, M.FAILURE_SELECT, deps_err, nil)
		return false
	end
	deps = resolved
	local record = read_installed(deps)
	if not (record and Registry.is_valid_id(id) and record.layouts[id]) then
		on_done(false, M.FAILURE_NOT_INSTALLED, "the layout '" .. tostring(id) .. "' is not installed", nil)
		return false
	end
	if not acquire_slot(id, "select", on_done) then return false end
	Logger.start(LOG, "Activating the '%s' layout…", id)
	-- No X11 desktop setting reads the user tree: the layout is compiled into
	-- the running server instead, and kept there when the desktop puts its own back.
	local x11 = M.live_path(deps) == "x11"
	local transient = selection_is_transient(deps)
	local args = x11 and { "apply-x11", "--layout-id", id } or { "activate", "--layout-id", id }
	run_installer(deps, args, function(ok, report, detail, live_code)
		if not current(epoch) then return end
		_busy = nil
		if not ok then
			Logger.error(LOG, "The '%s' layout could not be activated: %s.", id, tostring(detail))
			-- A compositor that selects its layout only in its own file (Sway,
			-- niri, river...) is named: the page says why, the layout stays installed.
			local code = live_code == M.FAILURE_SESSION and M.FAILURE_SESSION or M.FAILURE_SELECT
			on_done(false, code, detail, user_message(deps, report))
			return
		end
		_active = id
		if transient then remember_session_selection(deps, id) end
		if x11 and deps.keep_x11_layout then deps.keep_x11_layout(id) end
		Logger.success(LOG, "Activated the '%s' layout.", id)
		on_done(true, { id = id })
	end)
	return true
end





--- Selects again, at the daemon's start, the layout recorded by the last
--- selection in a session that forgets it (registry session_selection_file):
--- apply-x11 lasts for one X session, and Hyprland's runtime kb_layout until its
--- configuration file is read again. Nothing runs on GNOME, KDE or another
--- session, when nothing is recorded, or when the recorded layout is no longer
--- installed.
--- on_done(true, { id }) or on_done(false, failure_code, detail, user_message)
--- runs once when a selection was dispatched.
--- @param on_done function|nil
--- @param deps table|nil
--- @return boolean dispatched
function M.restore_session_selection(on_done, deps)
	if _stopping then return false end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		Logger.error(LOG, "The layout of the last session cannot be selected again: %s.", tostring(deps_err))
		return false
	end
	if not selection_is_transient(resolved) then return false end
	local path = resolved.local_dir .. resolved.settings.session_selection_file
	local text = resolved.read(path)
	if type(text) ~= "string" then return false end
	local id = TextUtils.trim(text)
	local record = read_installed(resolved)
	if not (Registry.is_valid_id(id) and record and record.layouts[id]) then
		Logger.warn(LOG, "The layout recorded for this session ('%s') is not installed: it is forgotten.", id)
		if not resolved.delete(path) then Logger.warn(LOG, "Cannot delete %s.", path) end
		return false
	end
	Logger.info(LOG, "Selecting again the '%s' layout chosen in an earlier session…", id)
	return M.select(id, on_done or function(ok, _, detail)
		if not ok then Logger.error(LOG, "The layout '%s' was not selected again: %s.", id, tostring(detail)) end
	end, deps)
end

--- Selects the recorded layout again after each Hyprland configuration reload:
--- reading hyprland.conf puts its own kb_layout back over the runtime one the
--- layout manager set. Started once at the daemon's start, only on Hyprland;
--- ended by M.shutdown.
--- @param deps table|nil
--- @return boolean watching False off Hyprland or when the socket is unreachable.
function M.watch_session_reloads(deps)
	if _stopping then return false end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		Logger.error(LOG, "Hyprland reloads cannot be watched: %s.", tostring(deps_err))
		return false
	end
	if M.live_path(resolved) ~= "wayland" then return false end
	local desktop_is = resolved.desktop_is or require("core.ui.engine.display_server").desktop_is
	if not desktop_is("hyprland") then return false end
	local watch = resolved.reload_watch or require("layouts.engine.hyprland_reload_watch")
	return watch.start(function() M.restore_session_selection(nil, deps) end)
end





-- ======================================
-- ======================================
-- ======= 7b/ Number-row options =======
-- ======================================
-- ======================================

--- The session type the desktop declares, lower case ("" when it declares none).
--- @return string
local function session_type()
	return (os.getenv("XDG_SESSION_TYPE") or ""):lower()
end

--- How this session loads a user layout live: "x11" (the server's keymap is
--- replaced), "wayland" (GNOME, KDE or Hyprland select it through their own
--- setting), or nil with the declared session type. Sway, niri, river and the
--- other compositors select a layout only in their own configuration file. The
--- installer decides again from the full desktop identity and refuses with
--- session_unsupported where it has no path.
--- @param deps table|nil { session_type, desktop_is } (tests replace them).
--- @return string|nil path
--- @return string session
function M.live_path(deps)
	deps = deps or {}
	local session = (deps.session_type or session_type)()
	if session == "x11" then return "x11", session end
	if session == "wayland" then
		local desktop_is = deps.desktop_is or require("core.ui.engine.display_server").desktop_is
		if desktop_is("gnome") or desktop_is("kde") or desktop_is("hyprland") then return "wayland", session end
	end
	return nil, session
end

--- The layout the options apply to: the one named, else the one this session made
--- the input source, else the only installed one.
--- @param id string|nil
--- @param record table
--- @return string|nil
local function rows_base(id, record)
	if id ~= nil then return id end
	if _active ~= "" and record.layouts[_active] then return _active end
	local only
	for installed_id in pairs(record.layouts) do
		if only ~= nil then return nil end
		only = installed_id
	end
	return only
end

--- Applies the number-row options to an installed layout and loads it into the
--- running session: the layout is converted again with the options, then on X11
--- installed in the user XKB tree and compiled into the running server (apply-x11),
--- and on GNOME, KDE or Hyprland Wayland installed under the live slot the desktop
--- does not use and selected through the desktop setting (apply-wayland). Either
--- succeeds only once the keymap read back from the session (the server, or XWayland which receives the
--- compositor's) holds the new cells. Nothing is written where the session has no live
--- path; the stored choice is kept by the caller.
--- on_done(true, { id, rows, slot }) or on_done(false, failure_code, detail,
--- user_message, live_code) runs once unless terminal shutdown cancels its delivery.
--- live_code is the installer's closed code (not_loaded, stale_keymap, select_refused,
--- gnome_extension_missing, ...) when the load failed.
--- @param id string|nil Installed layout id; nil takes the active or the only one.
--- @param rows table { order = "native"|"digits"|"symbols", edges = boolean }
--- @param on_done function
--- @param deps table|nil
--- @return boolean dispatched
function M.apply_rows(id, rows, on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		on_done(false, M.FAILURE_WRITE, deps_err, nil)
		return false
	end
	deps = resolved
	local path, session = M.live_path(deps)
	if path == nil then
		Logger.warn(LOG, "The number-row options were not applied: a '%s' session cannot load a user layout live.",
			session == "" and "unknown" or session)
		on_done(false, M.FAILURE_SESSION, session, nil)
		return false
	end
	local record, record_problem = read_installed(deps)
	if not record then
		on_done(false, M.FAILURE_RECORD, record_problem, nil)
		return false
	end
	local base = rows_base(id, record)
	local entry = base ~= nil and record.layouts[base] or nil
	if entry == nil then
		on_done(false, base == nil and M.FAILURE_NO_SOURCE or M.FAILURE_NOT_INSTALLED,
			base == nil and "no Ergopti layout is installed or selected" or ("the layout '" .. base .. "' is not installed"), nil)
		return false
	end
	if not acquire_slot(base, "apply_rows", on_done) then return false end
	local function finish(ok, code_or_detail, detail, live_code)
		if not current(epoch) then return end
		_busy = nil
		if ok then
			Logger.success(LOG, "Applied the number-row options to the '%s' layout (%s).", base, tostring(code_or_detail.rows.order))
			on_done(true, code_or_detail)
			return
		end
		Logger.error(LOG, "The number-row options were not applied to '%s' (%s): %s.", base, tostring(code_or_detail),
			tostring(detail))
		on_done(false, code_or_detail, detail, user_message(deps, code_or_detail), live_code)
	end
	Logger.start(LOG, "Applying the number-row options to the '%s' layout…", base)
	convert(deps, entry, deps.local_dir .. base .. ".keylayout", function(converted, code, convert_err, report)
		if not current(epoch) then return end
		if not converted then
			finish(false, code, convert_err)
			return
		end
		if path == "wayland" then
			local args = { "apply-wayland", "--layout-id", base, "--display-name", entry.name,
				"--source-dir", deps.local_dir .. base }
			for _, language in ipairs(type(entry.languages) == "table" and entry.languages or {}) do
				args[#args + 1] = "--language"
				args[#args + 1] = language
			end
			run_installer(deps, args, function(applied, applied_report, apply_err, live_code)
				if not current(epoch) then return end
				if not applied then
					local code = live_code == M.FAILURE_SESSION and M.FAILURE_SESSION or M.FAILURE_LIVE
					finish(false, applied_report == M.FAILURE_INSTALLER and code or applied_report, apply_err, live_code)
					return
				end
				_active = base
				if selection_is_transient(deps) then remember_session_selection(deps, base) end
				finish(true, { id = base, rows = report, slot = applied_report.slot })
			end)
			return
		end
		run_installer(deps, { "install", "--layout-id", base, "--display-name", entry.name,
			"--source-dir", deps.local_dir .. base, "--allow-xorg" }, function(installed, installed_report, install_err)
			if not current(epoch) then return end
			if not installed then
				finish(false, installed_report, install_err)
				return
			end
			run_installer(deps, { "apply-x11", "--layout-id", base }, function(applied, _, apply_err, live_code)
				if not current(epoch) then return end
				if not applied then
					finish(false, M.FAILURE_LIVE, apply_err, live_code)
					return
				end
				_active = base
				remember_session_selection(deps, base)
				-- GNOME and Plasma under X11 put their own layouts back on a new
				-- keyboard (W4): keep this one loaded from now on.
				if deps.keep_x11_layout then deps.keep_x11_layout(base) end
				finish(true, { id = base, rows = report })
			end)
		end)
	end, rows)
	return true
end





-- ====================================
-- ====================================
-- ======= 8/ Composed layout =========
-- ====================================
-- ====================================

--- Installs the layout the user composed (packages/layout/editor/docs/layout-composer.md) in the user
--- XKB tree: no catalogue and no download, the caller built the entry from the
--- compiled file. The converter reads the entry's hints from a one-layout
--- index written next to the copy.
--- on_done(true, { entry, source }) or on_done(false, failure_code, detail,
--- user_message) runs once unless terminal shutdown cancels its delivery.
--- @param entry table Record entry of the composition.
--- @param text string The compiled .keylayout.
--- @param on_done function
--- @param deps table|nil
--- @return boolean dispatched
function M.install_local(entry, text, on_done, deps)
	if _stopping then return false end
	local epoch, receive = _epoch, on_done
	on_done = function(...) if current(epoch) and receive then return receive(...) end end
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then
		on_done(false, M.FAILURE_WRITE, deps_err, nil)
		return false
	end
	deps = resolved
	local id = type(entry) == "table" and entry.id or nil
	if not Registry.is_valid_id(id) then
		on_done(false, M.FAILURE_UNKNOWN_LAYOUT, "'" .. tostring(id) .. "' is not a layout id", nil)
		return false
	end
	if not acquire_slot(id, "install", on_done) then return false end
	local function finish(ok, code_or_detail, detail)
		if not current(epoch) then return end
		_busy = nil
		RegistryEntries.log_composed_install(Logger, LOG, id, ok, code_or_detail, detail)
		if ok then on_done(true, code_or_detail) else on_done(false, code_or_detail, detail, user_message(deps, code_or_detail)) end
	end
	Logger.start(LOG, "Installing the composed '%s' layout…", id)
	local _, record_problem = read_installed(deps)
	if record_problem ~= nil then
		finish(false, M.FAILURE_RECORD, record_problem)
		return false
	end
	deps.transport.sha256(text, function(digest, digest_err)
		if not current(epoch) then return end
		local verified, reason = Registry.verify(entry, text, digest)
		if not verified then
			finish(false, M.FAILURE_INVALID, reason or digest_err)
			return
		end
		local layout_path = deps.local_dir .. id .. ".keylayout"
		local written, write_err = write_file(deps, layout_path, text)
		if not written then
			finish(false, M.FAILURE_WRITE, write_err)
			return
		end
		convert(deps, entry, layout_path, function(converted, code, convert_err)
			if not current(epoch) then return end
			if not converted then
				finish(false, code, convert_err)
				return
			end
			run_installer(deps, with_x11_permission(deps, { "install", "--layout-id", id, "--display-name", entry.name,
				"--source-dir", deps.local_dir .. id }), function(installed, report, install_err)
				if not current(epoch) then return end
				if not installed then
					finish(false, report, install_err)
					return
				end
				local record, record_err = read_installed(deps)
				local saved, save_err = false, record_err
				if record then saved, save_err = write_installed(deps, Catalogue.with_installed(record, entry)) end
				if not saved then
					finish(false, M.FAILURE_RECORD, save_err)
					return
				end
				finish(true, { entry = entry, source = "composer", verified = report.verified })
			end)
		end)
	end)
	return true
end

local composer_operations = _entries.composer_operations

--- Runs one composer operation over the resolved collaborators.
--- @param deps table|nil
--- @param run function run(operations)
--- @param refuse function refuse(detail)
--- @return boolean dispatched
local function with_composer(deps, run, refuse)
	if _stopping then return false end
	local resolved, deps_err = resolve_deps(deps)
	local operations, operations_err
	if resolved then operations, operations_err = composer_operations(resolved) end
	if not operations then
		Logger.error(LOG, "The layout composer is unusable: %s.", tostring(deps_err or operations_err))
		refuse(deps_err or operations_err)
		return false
	end
	run(operations)
	return true
end

--- The composer's own settings (the reserved id, its folder and bounds).
--- @return table|nil settings
--- @return string|nil error
function M.composer_settings()
	local layout_defaults, defaults_err = read_shared_json("layouts/data/defaults.json")
	if not layout_defaults then return nil, defaults_err end
	return Composer.settings(layout_defaults)
end

--- The composed layout stored for the emulation alone (composer_emulate), for
--- the layout emulation while the composed layout is not installed.
--- @param deps table|nil
--- @return table|nil composed { text, convention } nil when none is stored.
--- @return string|nil error
function M.composer_copy(deps)
	local resolved, deps_err = resolve_deps(deps)
	if not resolved then return nil, deps_err end
	return Composer.registry_copy((M.composer_settings()), resolved.config_dir or (ConfigPaths.config("") .. "/"), resolved, TomlCodec.decode)
end

--- Sends the composer page its sources and stored composition.
--- @param on_done function on_done(data)
--- @param deps table|nil
--- @return boolean dispatched
function M.composer_open(on_done, deps)
	return with_composer(deps, function(operations) operations.open(on_done) end, function() end)
end

--- Stores a composition and installs its layout.
--- @param payload table { declaration, keylayout, use }
--- @param on_done function on_done(ok, code, detail, used)
--- @param deps table|nil
--- @return boolean dispatched
function M.composer_save(payload, on_done, deps)
	return with_composer(deps, function(operations) operations.save(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail, false) end)
end

--- Stores a layout source for the layout emulation alone: nothing is installed
--- in the system (layouts/engine/composer/composer.lua store).
--- @param payload table { source, keylayout [, emulation] }
--- @param on_done function on_done(ok, code, detail, id)
--- @param deps table|nil
--- @return boolean dispatched
function M.composer_emulate(payload, on_done, deps)
	return with_composer(deps, function(operations) operations.store(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail) end)
end

--- Removes the composition.
--- @param on_done function on_done(ok, code, detail)
--- @param deps table|nil
--- @return boolean dispatched
function M.composer_remove(on_done, deps)
	return with_composer(deps, function(operations) operations.remove(on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail) end)
end

local with_source = _entries.with_source

--- Sends the layout editor the last source it saved.
--- @param on_done function on_done({ text, filename, folder })
--- @param deps table|nil
--- @return boolean dispatched
function M.source_open(on_done, deps)
	return with_source(deps, function(operations) operations.open(on_done) end,
		function() on_done({}) end)
end

--- Stores one file of the layout editor (its source or an export).
--- @param payload table { filename, text }
--- @param on_done function on_done(ok, code, detail, filename)
--- @param deps table|nil
--- @return boolean dispatched
function M.source_save(payload, on_done, deps)
	return with_source(deps, function(operations) operations.save(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail, nil) end)
end

--- Writes one download of the layout editor (XKB archive, KLC, DLL images,
--- macOS bundle) to the user's Downloads folder, never over a file there.
--- @param payload table { filename, data } with data the bytes as base64.
--- @param on_done function on_done(ok, code, detail, path)
--- @param deps table|nil
--- @return boolean dispatched
function M.source_export(payload, on_done, deps)
	return with_source(deps, function(operations) operations.export(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail, nil) end)
end

local with_studio = _entries.with_studio

--- Lists Ergopti Studio's personal layouts, as the JSON texts the page saved.
--- @param on_done function on_done(ok, texts_or_code, detail)
--- @param deps table|nil
--- @return boolean dispatched
function M.studio_list(on_done, deps)
	return with_studio(deps, function(operations) operations.list(on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail) end)
end

--- Stores one Ergopti Studio personal layout.
--- @param payload table { id, text }
--- @param on_done function on_done(ok, code, detail)
--- @param deps table|nil
--- @return boolean dispatched
function M.studio_save(payload, on_done, deps)
	return with_studio(deps, function(operations) operations.save(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail) end)
end

--- Removes one Ergopti Studio personal layout.
--- @param payload table { id }
--- @param on_done function on_done(ok, code, detail)
--- @param deps table|nil
--- @return boolean dispatched
function M.studio_remove(payload, on_done, deps)
	return with_studio(deps, function(operations) operations.remove(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail) end)
end

--- Reads one built-in corpus's generated tables for the Ergopti Studio page.
--- @param payload table { id }
--- @param on_done function on_done(ok, text_or_code, detail)
--- @param deps table|nil
--- @return boolean dispatched
function M.studio_corpus(payload, on_done, deps)
	return with_studio(deps, function(operations) operations.corpus(payload, on_done) end,
		function(detail) on_done(false, M.FAILURE_WRITE, detail) end)
end

--- The layout editor's XKB and KLC export step, built once for both Lua drivers
--- (layouts/engine/composer/export_step.lua), with this driver's Lua.
require("layouts.engine.composer.export_step").registry_entry(M,
	function() return read_shared_json("layouts/data/defaults.json") end, Logger, LOG, M.FAILURE_INVALID)

-- The Studio's documents the page keeps as given: studio_profile_load and
-- studio_profile_save (the fingering profile), studio_workspace_load and
-- studio_workspace_save (the editor's tabs), built once for both Lua drivers.
require("layouts.engine.composer.studio_store").document_entries(M, with_studio, M.FAILURE_WRITE)

--- Revokes every registry workflow before canceling its external transports.
--- HTTP and digest cancellation fence delivery only; this ACK covers the native
--- install/activation helpers owned by ProcessRunner, not network retirement.
--- Canceled workflows deliberately never invoke their business callbacks.
--- @return boolean acknowledged Every install/activation helper physically retired.
function M.shutdown()
	if not _stopping then _stopping = true; _epoch = _epoch + 1 end
	local Reapply = package.loaded["layouts.engine.emulation.x11_layout_reapply"]
	if Reapply then Reapply.shutdown() end
	local ReloadWatch = package.loaded["layouts.engine.hyprland_reload_watch"]
	if ReloadWatch then ReloadWatch.shutdown() end
	local KdeWatch = package.loaded["layouts.engine.kde_layout_watch"]
	if KdeWatch then KdeWatch.shutdown() end
	if _checking_shutdown then return false end
	_checking_shutdown = true
	if not _transports_cancelled then
		_transports_cancelled = true
		pcall(CancelHttp, REQUEST_OWNER)
		pcall(CancelDigest, REQUEST_OWNER)
	end
	local checked, settled = pcall(ShutdownHelpers)
	_checking_shutdown = false
	if checked and settled == true then _busy = nil; return true end
	return false
end

--- Test seam: forgets the catalogue, the operation slot and the shipped index.
function M._reset()
	if _stopping or HelpersSettled() ~= true then error("layout registry still owns terminal native lifetime", 2) end
	_epoch = _epoch + 1
	Store.reset()
	_busy = nil
	_active = ""
end

--- The extension root of the Ergopti family the driver ships, installed by shipping.
--- @param deps table|nil Optional filesystem collaborators.
--- @return table|nil { pack = dir } scanner root; nil when the registry is not shipped.
function M.shipped_extension_root(deps)
	local resolved = deps
	if resolved == nil then
		-- Offline shipped data belongs to the local registry. Its source path
		-- never needs the updater's initialized transport or installed channel.
		local layouts, layouts_error = read_shared_json("layouts/data/defaults.json")
		if not layouts then error(layouts_error, 0) end
		local updater, updater_error = read_shared_json("updater/data/defaults.json")
		if not updater then error(updater_error, 0) end
		local settings, settings_error = Registry.resolve(layouts, updater)
		if not settings then error(settings_error, 0) end
		resolved = { settings = settings, exists = FileSystem.exists,
			bundled_dir = M.bundled_dir(Paths.driver_root(), settings, FileSystem.exists) }
	end
	local root = Extension.shipped_root(resolved.bundled_dir, resolved.settings, resolved.exists)
	if root == nil then
		Logger.warn(LOG, "No shipped Ergopti extension: the driver ships no layout registry.")
	end
	return root
end

return M
