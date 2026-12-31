--- diagnostics/adapters/field_probe_ports.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports (Hammerspoon)
--- DESCRIPTION:
--- The real Mac side of diagnostics/engine/field_check/probes.lua: the system facts the
--- field run's own checks read. diagnostics/adapters/field_check_ports.lua merges them
--- into the ports every field check receives.
---
--- FEATURES & RATIONALE:
--- 1. Read-only: each port reads a state the driver or macOS already holds; no
---    port prompts, grants, writes a setting or starts a feature.
--- 2. Paths stay here: a port may hand a path to a bounded command, and the
---    check reports only what the command answered.
--- ==============================================================================

local M = {}





-- ==============================
-- ==============================
-- ======= 1/ Permissions =======
-- ==============================
-- ==============================

--- Calls a native query that may be missing from this Hammerspoon build.
--- @param fn any The native function.
--- @param ... any Its arguments.
--- @return boolean|nil answer nil when absent or when it raised.
local function optional_query(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, answer = pcall(fn, ...)
	if not ok or type(answer) ~= "boolean" then return nil end
	return answer
end

--- The privacy grants of this process, read without prompting.
--- @return table facts { accessibility, screen_recording, input_monitoring, secure_input, bundle_id }
local function permission_facts()
	local eventtap = type(hs.eventtap) == "table" and hs.eventtap or {}
	return {
		accessibility = (require("onboarding.adapters.accessibility_permission").is_trusted()),
		screen_recording = (require("platform.system.screen_capture").permission_state()),
		-- Only some Hammerspoon builds can ask without prompting; nil otherwise
		input_monitoring = optional_query(eventtap.checkKeyboardEventAccess, false),
		secure_input = optional_query(eventtap.isSecureInputEnabled),
		bundle_id = (require("onboarding.adapters.accessibility_permission").bundle_id()),
	}
end

--- The running application bundle, the one macOS files the grants under.
--- @return string|nil path
local function running_bundle_path()
	return (require("onboarding.adapters.accessibility_permission").bundle_path())
end





-- ======================================
-- ======================================
-- ======= 2/ Event taps and loop =======
-- ======================================
-- ======================================

--- The keymap's tap states, or nil before the keymap is loaded.
--- @return table|nil states
local function tap_states()
	local keymap = package.loaded["hotstrings.engine.expander"]
	if type(keymap) ~= "table" or type(keymap.tap_states) ~= "function" then return nil end
	return keymap.tap_states()
end

--- The main-thread holds counted since the last phase summary.
--- @return table counts { over_250ms, over_1000ms }
local function hold_counts()
	local PhaseStats = require("metrics.engine.perf.phase_stats")
	return {
		over_250ms = PhaseStats.counter("runtime.timer_hold_over_250ms"),
		over_1000ms = PhaseStats.counter("runtime.timer_hold_over_1000ms"),
		worst = require("core.logger.engine.logger").worst_timer_hold(),
	}
end





-- ================================
-- ================================
-- ======= 3/ Input sources =======
-- ================================
-- ================================

-- The folders macOS reads keyboard layouts from, the user's first.
local LAYOUT_DIRS = { "/Library/Keyboard Layouts" }

--- The selected source and the enabled ones, as the text-input system holds them.
--- @return table facts { current = id|nil, enabled_ids = { id }|nil }
local function input_source_facts()
	local Probe = require("layouts.adapters.keyboard_source_probe")
	local layouts = Probe.enabled_layouts()
	return { current = Probe.current_source_id(), enabled_ids = layouts and layouts.ids or nil }
end

--- The Ergopti layout files installed for this user and for every user.
--- @return table files { keylayouts = { path }, plists = { path } }
local function layout_files()
	local FsDir = require("core.fs.engine.dir")
	local files = { keylayouts = {}, plists = {} }
	local dirs = {}
	local home = os.getenv("HOME")
	if home then dirs[#dirs + 1] = home .. "/Library/Keyboard Layouts" end
	for _, dir in ipairs(LAYOUT_DIRS) do dirs[#dirs + 1] = dir end
	for _, dir in ipairs(dirs) do
		for _, name in ipairs(FsDir.entries(dir)) do
			if name:lower():find("ergopti", 1, true) then
				local path = dir .. "/" .. name
				if name:match("%.keylayout$") then
					files.keylayouts[#files.keylayouts + 1] = path
				elseif name:match("%.bundle$") then
					files.plists[#files.plists + 1] = path .. "/Contents/Info.plist"
					local resources = path .. "/Contents/Resources"
					for _, inner in ipairs(FsDir.entries(resources)) do
						if inner:match("%.keylayout$") then files.keylayouts[#files.keylayouts + 1] = resources .. "/" .. inner end
					end
				end
			end
		end
	end
	table.sort(files.keylayouts)
	table.sort(files.plists)
	return files
end





-- ==========================
-- ==========================
-- ======= 4/ Storage =======
-- ==========================
-- ==========================

-- The configuration files the storage step parses, by config_paths key.
local CONFIG_FILES = {
	{ name = "config_toml", key = "ConfigTomlPath" },
	{ name = "tap_hold_toml", key = "TapHoldConfigPath" },
	{ name = "personal_toml", key = "PersonalTomlPath" },
	{ name = "personal_info_toml", key = "PersonalInfoTomlPath" },
}

--- The configuration files, with whether each one exists.
--- @return table files { { name, path, present } }
local function config_files()
	local ConfigPaths = require("settings.engine.paths")
	local FileSystem = require("core.fs.adapters.file_system")
	local files = {}
	for _, entry in ipairs(CONFIG_FILES) do
		local path = ConfigPaths.get(entry.key)
		local present = type(path) == "string" and path ~= "" and FileSystem.exists(path) == true
		files[#files + 1] = { name = entry.name, path = path, present = present }
	end
	return files
end

--- Parses one TOML file with the driver's reader, writing nothing.
--- @param path string Absolute path.
--- @return boolean parsed
local function parse_toml(path)
	local ok, document = pcall(require("core.text.engine.toml.reader").parse, path)
	if not ok then
		require("core.logger.engine.logger").warn("diagnostics.adapters.field_probe_ports", "A configuration file did not parse: %s.",
			tostring(document))
	end
	return ok and type(document) == "table"
end

--- The logs folder: today's log, a probe write, and the files it holds.
--- @return table facts { today_present, writable, files, bytes }
local function log_facts()
	local Logger = require("core.logger.engine.logger")
	local FileSystem = require("core.fs.adapters.file_system")
	local dir = Logger.logs_dir()
	local facts = { today_present = FileSystem.exists(Logger.today_log_path()) == true, writable = false,
		files = 0, bytes = 0 }
	if type(dir) ~= "string" or dir == "" then return facts end
	dir = dir:gsub("/+$", "")
	-- A plain write and remove: the file system adapter's atomic write keeps a
	-- lock file beside its target, which would stay in the user's logs folder.
	local probe = dir .. "/.ergopti-field-probe"
	local handle = io.open(probe, "wb")
	if handle then
		local written = handle:write("field run\n") ~= nil
		local closed = handle:close() == true
		facts.writable = written and closed and os.remove(probe) == true
	end
	for _, name in ipairs(require("core.fs.engine.dir").entries(dir)) do
		local attributes = hs.fs.attributes(dir .. "/" .. name)
		local size = type(attributes) == "table" and attributes.mode == "file" and attributes.size or nil
		if type(size) == "number" then
			facts.files = facts.files + 1
			facts.bytes = facts.bytes + size
		end
	end
	return facts
end

--- How many file watcher owners the boot published.
--- @return integer owners
local function watcher_owners()
	local roots = rawget(_G, "script_watchers")
	return type(roots) == "table" and #roots or 0
end

--- The keystats database, when the keystats module resolved it.
--- @return table database { path|nil, present }
local function keystats_database()
	local manager = package.loaded["metrics.engine.journal.log_manager"]
	local path = type(manager) == "table" and type(manager.get_sqlite_path) == "function"
		and manager.get_sqlite_path() or nil
	if type(path) ~= "string" or path == "" then return { path = nil, present = false } end
	local FileSystem = require("core.fs.adapters.file_system")
	-- The cache of earlier versions, <TMPDIR>/ergopti_metrics/<device>/db.sqlite,
	-- which the log manager adopts once (log_manager._adopt_legacy_cache).
	local device, tmp = path:match("([^/]+)/db%.sqlite$"), os.getenv("TMPDIR")
	local legacy = device and type(tmp) == "string" and tmp:sub(1, 1) == "/"
		and (tmp:gsub("/+$", "") .. "/ergopti_metrics/" .. device .. "/db.sqlite") or nil
	return { path = path, present = FileSystem.exists(path) == true,
		expected_root = require("settings.engine.paths").metrics_cache_dir(),
		legacy_present = legacy ~= nil and FileSystem.exists(legacy) == true }
end





-- =================================
-- =================================
-- ======= 5/ Launcher roles =======
-- =================================
-- =================================

-- Ports the loopback server tries, from the dynamic range, before giving up.
local LOOPBACK_PORT_ATTEMPTS = 5
local LOOPBACK_PORT_MIN, LOOPBACK_PORT_MAX = 49152, 65535

--- The launcher this runtime resolves, with the environment it is run with.
--- @return string|nil launcher, table|nil environment
local function launcher()
	local path, _, environment = require("keyboard.adapters.karabiner.lease_helper").resolve()
	return path, environment
end

--- Runs one executable with exact stdin bytes and settles once. The bytes are
--- queued with setInput BEFORE the task starts, on a task with no streaming
--- callback: hs.task then writes them at launch and closes stdin itself
--- (ai/engine/api/token_crypto.lua relies on the same contract), and
--- closeInput belongs to the streaming form only. Writing after the start lost
--- the request (the HTTP worker refused it with 64) and cut large layouts short
--- (xmllint refused 7 of 8 on the 2026-10-30 21:53 run).
--- @param executable string Absolute path.
--- @param args table Argument array.
--- @param input string Bytes written to stdin.
--- @param timeout_s number Seconds before the child is terminated.
--- @param callback function fn(exit_code|nil, stdout, stderr).
--- @param environment table|nil Explicit child environment.
local function exec_input(executable, args, input, timeout_s, callback, environment)
	local ShellRunner = M._shell_runner or require("core.process.adapters.shell_runner")
	local Timer = require("core.events.timer_scheduler")
	local settled, timer = false, nil
	local function settle(code, stdout, stderr)
		if settled then return end
		settled = true
		if timer then Timer.cancel(timer) end
		callback(code, stdout or "", stderr or "")
	end
	local handle = ShellRunner.spawn(executable, args, function(code, stdout, stderr)
		settle(code, stdout, stderr)
	end, nil, environment)
	if handle.isSettled() or not handle.set_input(input) then
		pcall(handle.terminate)
		return settle(nil, "")
	end
	if not handle.start() then return settle(nil, "") end
	timer = Timer.after(timeout_s, function()
		timer = nil
		pcall(handle.terminate)
		settle(nil, "")
	end)
end

--- Opens a loopback HTTP server that answers one path with 204 and counts the
--- requests it received; the caller stops it.
--- @param path string The path it answers.
--- @param callback function fn({ port, hits(), stop() } | nil).
local function loopback_server(path, callback)
	local hits = 0
	for _ = 1, LOOPBACK_PORT_ATTEMPTS do
		local port = math.random(LOOPBACK_PORT_MIN, LOOPBACK_PORT_MAX)
		local ok, server = pcall(function()
			local candidate = hs.httpserver.new(false, false)
			candidate:setInterface("loopback")
			candidate:setPort(port)
			candidate:setCallback(function(_, requested)
				if requested == path then hits = hits + 1 end
				return "", requested == path and 204 or 404, {}
			end)
			if candidate:start() ~= candidate or candidate:getPort() ~= port then
				pcall(function() candidate:stop() end)
				return nil
			end
			return candidate
		end)
		if ok and server then
			return callback({
				port = port,
				hits = function() return hits end,
				stop = function() pcall(function() server:stop() end) end,
			})
		end
	end
	require("core.logger.engine.logger").warn("diagnostics.adapters.field_probe_ports", "No loopback port could be bound for the HTTP worker check.")
	callback(nil)
end





-- =============================
-- =============================
-- ======= 6/ App health =======
-- =============================
-- =============================

-- Seconds a crash report stays "recent", and the processes that are this
-- app's or that it runs (its own launcher roles, Hammerspoon, the owned Ollama
-- and Python runtimes, Karabiner), by the lowercase start of the report name.
local CRASH_WINDOW_SECONDS = 24 * 3600
local ENGINE_PROCESS = require("core.text._generated.identifiers").app.engine_executable:lower()
local OWNED_CRASH_PROCESSES = {
	-- The embedded engine first: its executable's name can start with the launcher's.
	{ "^" .. ENGINE_PROCESS, ENGINE_PROCESS },
	-- The launcher executable is Ergoptia since the rename; reports of the builds
	-- before it keep their former name for the day they stay recent.
	{ "^ergoptiplus", "ergoptiplus" }, { "^ergoptia", "ergoptia" },
	{ "^hammerspoon", "hammerspoon" }, { "^ollama", "ollama" },
	{ "^python", "python" }, { "^karabiner", "karabiner" },
}

--- Bytes of a report read for its closed tokens (the header and the exception).
--- Read when a report is opened, not at load: the timing registry resolves the
--- shared folder through hs.fs, which a port loaded for another probe may lack.
--- @return number Bytes.
local function crash_read_bytes()
	return require("core.timing.engine.timings").count("limits", "crash_report_head_bytes")
end

--- The closed tokens of one crash report: its kind (hang or crash), the
--- exception type, the signal and the termination namespace macOS recorded.
--- Nothing else of the report is read into a value.
--- @param path string Report path.
--- @param name string Report file name.
--- @return string kind Tokens joined by ":".
local function crash_kind(path, name)
	local tokens = { name:lower():match("%.hang$") and "hang" or (name:lower():match("%.spin$") and "spin" or "crash") }
	local file = io.open(path, "rb")
	if file then
		local text = file:read(crash_read_bytes()) or ""
		file:close()
		for _, pattern in ipairs({ '"type"%s*:%s*"(EXC_[%u_]+)"', '"signal"%s*:%s*"(SIG%u+)"',
			'"namespace"%s*:%s*"(%u[%u_]+)"' }) do
			local token = text:match(pattern)
			if token then tokens[#tokens + 1] = token:lower() end
		end
	end
	return table.concat(tokens, ":")
end

--- The crash reports of the last day: the driver's own, and macOS's split into
--- this app's processes (each named, newest first) and every other one. The
--- driver's and this app's reports written before `since` are counted apart:
--- they belong to an earlier start of the app.
--- An absent folder holds no report: it is not listed, so no error is logged.
--- @param since number|nil Epoch seconds of the current app start; nil judges the whole day.
--- @return table counts { driver, driver_earlier, owned = { { process, kind } }, earlier = { process = n }, other }
local function crash_counts(since)
	local FileSystem = require("core.fs.adapters.file_system")
	local FsDir = require("core.fs.engine.dir")
	local now = os.time()
	local function recent(dir, visit)
		if FileSystem.exists(dir) ~= true then return end
		for _, name in ipairs(FsDir.entries(dir)) do
			local attributes = hs.fs.attributes(dir .. "/" .. name)
			local modified = type(attributes) == "table" and attributes.mode == "file" and attributes.modification or nil
			if type(modified) == "number" and now - modified <= CRASH_WINDOW_SECONDS then visit(name, modified) end
		end
	end
	local counts = { driver = 0, driver_earlier = 0, owned = {}, earlier = {}, other = 0 }
	local function current(modified) return since == nil or modified >= since end
	recent(require("core.logger.engine.logger").crash_reports_dir():gsub("/+$", ""), function(_, modified)
		if current(modified) then counts.driver = counts.driver + 1
		else counts.driver_earlier = counts.driver_earlier + 1 end
	end)
	local home = os.getenv("HOME")
	if home then
		local dir = home .. "/Library/Logs/DiagnosticReports"
		recent(dir, function(name, modified)
			local lower, process = name:lower(), nil
			for _, entry in ipairs(OWNED_CRASH_PROCESSES) do
				if lower:match(entry[1]) then process = entry[2] break end
			end
			if not process then counts.other = counts.other + 1 return end
			if not current(modified) then
				counts.earlier[process] = (counts.earlier[process] or 0) + 1
				return
			end
			counts.owned[#counts.owned + 1] = { process = process, kind = crash_kind(dir .. "/" .. name, name),
				modified = modified }
		end)
	end
	table.sort(counts.owned, function(a, b) return a.modified > b.modified end)
	return counts
end





-- ===========================
-- ===========================
-- ======= 7/ Local AI =======
-- ===========================
-- ===========================

-- Seconds the one-token prediction may take, a cold model load included.
local PREDICTION_TIMEOUT_SECONDS = 60

--- The catalogue's models for one backend, smallest download first.
--- @param backend string "ollama" or "mlx".
--- @return table models { { name, runtime_name, download_gb } }
local function catalogue_models(backend)
	local path = require("core.fs.engine.paths").shared_llm_path("models.json")
	local text = path and require("core.fs.adapters.file_system").read(path) or nil
	if type(text) ~= "string" then return {} end
	local ModelCatalogue = require("ai.engine.local_servers.model_catalogue")
	local models = {}
	for _, provider in ipairs(require("core.text.engine.json").decode(text)) do
		for _, family in ipairs(type(provider.families) == "table" and provider.families or {}) do
			for _, model in ipairs(type(family.models) == "table" and family.models or {}) do
				local runtime = ModelCatalogue.runtime_name(model, backend)
				local sizes = type(model.hardware_requirements) == "table" and model.hardware_requirements[backend] or nil
				local size = type(sizes) == "table" and tonumber(sizes.download_gb) or nil
				if runtime and size and type(model.name) == "string" then
					models[#models + 1] = { name = model.name, runtime_name = runtime, download_gb = size }
				end
			end
		end
	end
	table.sort(models, function(a, b) return a.download_gb < b.download_gb end)
	return models
end

--- The AI menu's models manager, or nil before the menu exists.
local function models_manager()
	local menu = package.loaded["ai.ui.menu"]
	return type(menu) == "table" and type(menu.active_models_manager) == "function"
		and menu.active_models_manager() or nil
end

--- The local AI facts read without starting anything.
--- @return table facts { ollama_path|nil, mlx_runtime|nil, mlx_installed|nil }
local function ai_facts()
	local facts = {}
	facts.ollama_path = (require("ai.engine.ollama.binary").resolve())
	local ok, installed = pcall(function() return require("ai.engine.local_servers.mlx_deps_checker").runtime_installed() end)
	if ok then facts.mlx_runtime = installed == true end
	local manager = models_manager()
	if manager and type(manager.mlx_model_installed) == "function" then
		local count = 0
		for _, model in ipairs(catalogue_models("mlx")) do
			if manager.mlx_model_installed(model.name) == true then count = count + 1 end
		end
		facts.mlx_installed = count
	end
	return facts
end

--- Lists the models of a running Ollama server, without starting it.
--- @param callback function fn(listed).
local function ollama_refresh(callback)
	local Api = require("ai.engine.api.ollama")
	Api.forget_local_models()
	Api.refresh_local_models(function(listed) callback(listed == true) end)
end

--- The smallest catalogue model the last listing holds.
--- @return string|nil runtime_name
local function ollama_installed_model()
	local Api = require("ai.engine.api.ollama")
	for _, model in ipairs(catalogue_models("ollama")) do
		if Api.local_model_installed(model.runtime_name) == true then return model.runtime_name end
	end
	return nil
end

--- Whether predictions can show with a model already on this Mac. Nothing is
--- started or downloaded: an Ollama server that is not running lists nothing,
--- and a remote backend never counts as installed.
--- @param callback function fn({ enabled, backend, installed }).
local function prediction_readiness(callback)
	local engine = package.loaded["ai.engine.prediction.engine"]
	if type(engine) ~= "table" or type(engine.get_llm_enabled) ~= "function" then
		return callback({ enabled = false, backend = "absent", installed = false })
	end
	local _, model = engine.get_llm_runtime_setting("llm_model")
	local facts = { enabled = engine.get_llm_enabled() == true, backend = require("ai.engine").get_backend(),
		installed = false }
	if not facts.enabled or type(model) ~= "string" or model == "" then return callback(facts) end
	if facts.backend == "ollama" then
		return ollama_refresh(function(listed)
			facts.installed = listed and require("ai.engine.api.ollama").local_model_installed(model) == true
			callback(facts)
		end)
	end
	if facts.backend == "mlx" then
		local manager = models_manager()
		local _, display = engine.get_llm_runtime_setting("llm_display_model_name")
		facts.installed = manager ~= nil and type(manager.mlx_model_installed) == "function"
			and manager.mlx_model_installed(display) == true
	end
	callback(facts)
end

--- Predicts one token through the driver's own Ollama request path.
--- @param model string Installed model.
--- @param text string The check's own text.
--- @param callback function fn(answered, failure_token|nil, elapsed_ms).
local function ollama_predict(model, text, callback)
	local Timer = require("core.events.timer_scheduler")
	local started, settled, timer = hs.timer.absoluteTime(), false, nil
	local function settle(answered, token)
		if settled then return end
		settled = true
		if timer then Timer.cancel(timer) end
		callback(answered, token, (hs.timer.absoluteTime() - started) / 1e6)
	end
	timer = Timer.after(PREDICTION_TIMEOUT_SECONDS, function()
		timer = nil
		settle(false, "timeout")
	end)
	require("ai.engine.api.ollama").request_raw(model, "", text, "", 0, 1,
		function() settle(true) end, function() settle(false, "request_failed") end)
end





-- ================================================
-- ================================================
-- ======= 8/ Menu and scratch typing field =======
-- ================================================
-- ================================================

-- Seconds the scratch window takes to come to the front, between two typed
-- keys, before the field is read, and at most in all.
local SCRATCH_SETTLE_SECONDS = 0.6
local SCRATCH_KEY_GAP_SECONDS = 0.08
local SCRATCH_READ_SECONDS = 0.4
local SCRATCH_BOUND_SECONDS = 5
-- Seconds between two reads of an awaited effect (expanded text, prediction).
local SCRATCH_POLL_SECONDS = 0.05
-- Polls the keymap must classify the published scratch window as typing with
-- one generation before the first key (its title replaces the placeholder once)
local SCRATCH_CLASSIFIED_POLLS = 3
-- Polls the scratch window may take to gain the focus before the run gives
-- up, asking for it again every SCRATCH_REFOCUS_POLLS: one look 0.6 s after
-- show failed every typing selftest of five field runs (2026-11-05 and
-- 2026-11-06), as "window_unfocused" while the window was still activating and
-- as "not_frontmost" after a stray trackpad touch handed the focus back.
local SCRATCH_FOCUS_POLLS = 40
local SCRATCH_REFOCUS_POLLS = 10

-- The scratch page's size. The page says what happens, counts its bound down
-- and offers a skip: an empty field with no word left the person wondering
-- what to type (field report 2026-12-09).
local SCRATCH_WIDTH, SCRATCH_HEIGHT = 420, 170

--- Escapes text for an HTML text node or attribute.
--- @param text string
--- @return string
local function html_escape(text)
	return (tostring(text):gsub("[&<>\"']", { ["&"] = "&amp;", ["<"] = "&lt;", [">"] = "&gt;",
		['"'] = "&quot;", ["'"] = "&#39;" }))
end

--- The scratch page: what the step does, a countdown to its bound, the field
--- that takes the focus itself and a button that skips the step. The button
--- takes no focus, so a typed Space can never press it.
--- @param seconds integer The step's bound.
--- @param translate function key -> localized text.
--- @param bridge string The channel the skip button posts to; the page posts
---   nothing else there, so any message on it is the skip.
--- @return string html
function M.scratch_html(seconds, translate, bridge)
	local countdown = html_escape(translate("field_check.scratch.countdown"))
	return table.concat({
		'<!doctype html><html><body style="margin:12px;font:13px -apple-system">',
		'<p id="instruction" style="margin:0 0 6px">', html_escape(translate("field_check.scratch.instruction")), '</p>',
		'<textarea id="field" rows="2" cols="40" autofocus></textarea>',
		'<p style="margin:6px 0 0;display:flex;justify-content:space-between;align-items:center">',
		'<span id="countdown" data-template="', countdown, '"></span>',
		'<button id="skip" type="button" tabindex="-1">', html_escape(translate("field_check.scratch.skip")), '</button></p>',
		'<script>(function(){var left=', tostring(math.floor(seconds)), ';',
		'var c=document.getElementById("countdown");',
		'function draw(){c.textContent=c.dataset.template.replace("{1}",String(Math.max(left,0)));}',
		'draw();setInterval(function(){left-=1;draw();},1000);',
		'var f=document.getElementById("field");f.focus();',
		'var b=document.getElementById("skip");b.addEventListener("mousedown",function(e){e.preventDefault();});',
		'b.addEventListener("click",function(){try{window.webkit.messageHandlers.', bridge,
		'.postMessage("skip");}catch(e){}});})();</script></body></html>',
	})
end

--- True while the prediction engine shows predictions, read without starting it.
--- @return boolean shown
local function prediction_shown()
	local engine = package.loaded["ai.engine.prediction.engine"]
	return type(engine) == "table" and type(engine.is_visible) == "function" and engine.is_visible() == true
end

--- The shipped hotstrings the hotstring round-trip may type, and how Space
--- ends one, or nil before the keymap registry is loaded.
--- @return table|nil facts { candidates = { { trigger, expansion } }, space_terminates, space_consumed }
local function hotstring_candidates()
	local registry = package.loaded["hotstrings.engine.expander.registry"]
	if type(registry) ~= "table" or type(registry.field_run_candidates) ~= "function" then return nil end
	return {
		candidates = registry.field_run_candidates(),
		space_terminates = registry.is_terminator(" ") == true,
		space_consumed = registry.terminator_is_consumed(" ") == true,
	}
end

--- The menu's timed rebuild, or nil before the menu exists.
--- @return table|nil outcome
local function menu_rebuild()
	local menu = package.loaded["menu.ui"]
	if type(menu) ~= "table" or type(menu.timed_rebuild) ~= "function" then return nil end
	-- The rebuild is synchronous, so each layout phase's total grows by what
	-- this rebuild spent in it: the slowest names the stage to fix.
	local PhaseStats = require("metrics.engine.perf.phase_stats")
	local layout = package.loaded["layouts.ui.menu.keyboard_layout"]
	local phases = type(layout) == "table" and type(layout.PHASES) == "table" and layout.PHASES or {}
	local function totals()
		local values = {}
		for _, name in ipairs(phases) do
			local figures = PhaseStats.figures(name)
			values[name] = figures and figures.total_ms or 0
		end
		return values
	end
	local before = totals()
	local outcome = menu.timed_rebuild()
	if type(outcome) ~= "table" then return outcome end
	local after, slowest = totals(), nil
	for _, name in ipairs(phases) do
		local spent = after[name] - before[name]
		-- A phase flush between the two reads restarts the totals.
		if spent < 0 then spent = after[name] end
		if spent > 0 and (slowest == nil or spent > slowest.ms) then slowest = { id = name, ms = spent } end
	end
	local result = {}
	for key, value in pairs(outcome) do result[key] = value end
	result.layout_slowest = slowest
	return result
end

--- The header pill's live centring on the open menu, nil before the menu exists.
--- @return table|nil observation As menu.ui.builder.badge_measure.observation() gives it.
local function menu_pill()
	local owner = package.loaded["menu.ui.builder.badge_measure"]
	if type(owner) ~= "table" or type(owner.observation) ~= "function" then return nil end
	return owner.observation()
end

--- The AXValueChanged watcher outcomes of this driver boot, or nil before the
--- context tracker is loaded.
--- @return table|nil counts { already_watched, failed }
local function ax_value_watch_counts()
	local tracker = package.loaded["metrics.engine.context_tracker"]
	if type(tracker) ~= "table" or type(tracker.ax_value_watch_counts) ~= "function" then return nil end
	return tracker.ax_value_watch_counts()
end

--- True when the keymap taps that decode a selftest key, and consume it
--- anywhere but the scratch window, are running.
--- @return boolean running
local function keymap_taps_enabled()
	local states = tap_states()
	if type(states) ~= "table" or states.started ~= true then return false end
	local enabled = {}
	for _, entry in ipairs(states.taps or {}) do enabled[entry.name] = entry.state == "enabled" end
	return enabled.keyDown == true and enabled.loopbackKeyUp == true
end

--- Types selftest keys into a scratch text field this process opens, and only
--- there. The keymap decodes them as typing only while that window is the
--- focused one and consumes them anywhere else (hotstrings/engine/expander/selftest_gate.lua);
--- this side also checks the focus and the keymap taps before each key, and
--- closes the window and brings the previous application back whatever happens.
--- A key is a single character or a key name such as "space".
--- @param keys table Keys, typed in order.
--- @param callback function fn({ focused, posted, aborted, text, latency_ms,
---        effect_ms, restored }).
--- @param options table|nil { bound_seconds, wait_seconds, until_text, until_prediction }:
---        after the last key, the field (until_text) or the prediction tooltip
---        (until_prediction) is polled for wait_seconds; effect_ms is the time
---        from the last key to the effect, nil when it never came.
local function scratch_typing(keys, callback, options)
	local Timer = require("core.events.timer_scheduler")
	local OwnWindow = require("core.ui.adapters.own_window")
	local Selftest = require("diagnostics.engine.field_run.selftest")
	options = options or {}
	local outcome = { focused = false, posted = 0 }
	local previous = hs.application.frontmostApplication()
	local view, settled, bound, started, publication, usercontent = nil, false, nil, nil, nil, nil
	local function settle(aborted)
		if settled then return end
		settled = true
		if bound then Timer.cancel(bound) end
		outcome.aborted = outcome.aborted or aborted
		-- Retracted before the window closes: no selftest key is decoded as
		-- typing once the scratch field is gone.
		if publication then
			-- The keymap gate's first refusal of this publication names why
			-- typed keys never reached the field
			local gate = package.loaded["hotstrings.engine.expander.selftest_gate"]
			if type(gate) == "table" and type(gate.refusal) == "function" then
				local read, refusal = pcall(gate.refusal, publication)
				if read then outcome.gate_refusal = refusal end
			end
			local retracted, err = pcall(Selftest.retract, publication)
			if not retracted then
				require("core.logger.engine.logger").error("diagnostics.adapters.field_probe_ports", "The selftest window was not retracted: %s.",
					tostring(err))
			end
			publication = nil
		end
		if view then pcall(function() view:delete() end) end
		if usercontent then pcall(usercontent.setCallback, usercontent, nil) end
		if previous then pcall(function() previous:activate() end) end
		Timer.after(SCRATCH_READ_SECONDS, function()
			local front = hs.application.frontmostApplication()
			outcome.restored = previous == nil or (front ~= nil and front:pid() == previous:pid())
			callback(outcome)
		end)
	end
	-- The scratch window's focus as macOS reports it to the window itself: nil
	-- until its first report. Read without Accessibility, unlike
	-- hs.window.focusedWindow, which asks this very process and once waited out
	-- the whole messaging timeout right after the preview tooltip showed, so
	-- the round trip stopped at its third key (field run 2026-10-31 14:13:39).
	local native_focus = nil
	-- The scratch window's id, proven through Accessibility at the first key
	local proven_window_id = nil
	--- True while the scratch field's window is the focused one of this process.
	--- The window's own focus report comes first: the Accessibility read is
	--- asked only once macOS told the window it has the focus, so a main-thread
	--- hold before that report cannot make the one read miss (field report
	--- 2026-11-05: a 523 ms hold). Each refusal has its own token.
	--- @return boolean focused, string|integer reason_or_window_id
	local function scratch_has_focus()
		local front = hs.application.frontmostApplication()
		if not front or front:pid() ~= hs.processInfo.processID then return false, "not_frontmost" end
		if native_focus == false then return false, "window_unfocused" end
		if native_focus == nil then return false, "focus_unreported" end
		if proven_window_id ~= nil then return true, proven_window_id end
		local focused, own = hs.window.focusedWindow(), OwnWindow.for_webview(view)
		if not focused or not own or focused:id() ~= own:id() then return false, "ax_window_mismatch" end
		proven_window_id = own:id()
		return true, proven_window_id
	end
	local ok, err = pcall(function()
		local screen = hs.screen.mainScreen():frame()
		-- The page's own channel: its skip button is the only thing posting there.
		local bridge = "field_scratch"
		usercontent = assert(require("core.ui.adapters.webview_channel").new(bridge))
		usercontent:setCallback(function(message)
			if type(message) == "table" then
				require("core.logger.engine.logger").info("diagnostics.adapters.field_probe_ports",
					"The person skipped the typing step.")
				settle("skipped_by_person")
			end
		end)
		view = hs.webview.new({ x = screen.x + screen.w / 2 - SCRATCH_WIDTH / 2, y = screen.y + 80,
			w = SCRATCH_WIDTH, h = SCRATCH_HEIGHT }, { developerExtrasEnabled = false }, usercontent)
		-- Bound before the window shows, so its first focus report is seen
		view:windowCallback(function(action, _, state)
			if action == "focusChange" then native_focus = state == true end
		end)
		-- The shared chrome keeps the normal level: the field is focused before
		-- each key and the run aborts when it loses the focus, so floating it
		-- would only leave it above the windows the user opens meanwhile
		local UiBuilder = require("core.ui.ui.builder")
		for _, step in ipairs(UiBuilder.window_chrome_steps(view)) do step.apply() end
		local I18n = require("core.i18n.engine.i18n")
		view:windowTitle(I18n.get("field_check.scratch.title")):allowTextEntry(true)
			:html(M.scratch_html(options.bound_seconds or SCRATCH_BOUND_SECONDS, I18n.get, bridge)):show()
		UiBuilder.force_focus(view, true)
	end)
	if not ok then
		require("core.logger.engine.logger").error("diagnostics.adapters.field_probe_ports", "The scratch field could not open: %s.", tostring(err))
		return settle("scratch_refused")
	end
	bound = Timer.after(options.bound_seconds or SCRATCH_BOUND_SECONDS, function()
		bound = nil
		settle("scratch_bound")
	end)
	local last_key_at = nil
	local function read_field(fn) view:evaluateJavaScript('document.getElementById("field").value', fn) end
	local function done(text)
		if settled then return end
		outcome.text = type(text) == "string" and text or nil
		outcome.latency_ms = (hs.timer.absoluteTime() - started) / 1e6
		settle(nil)
	end
	--- Polls for the awaited effect until it shows or wait_seconds run out.
	--- @param polls integer Polls left.
	local function poll(polls)
		if settled then return end
		local function observed(effect)
			if effect then outcome.effect_ms = (hs.timer.absoluteTime() - last_key_at) / 1e6 end
			if effect or polls <= 1 then return read_field(done) end
			Timer.after(SCRATCH_POLL_SECONDS, function() poll(polls - 1) end)
		end
		if options.until_prediction then return observed(prediction_shown()) end
		read_field(function(text) observed(text == options.until_text) end)
	end
	local function finish_typing()
		if settled then return end
		if options.until_text or options.until_prediction then
			return poll(math.max(1, math.floor((options.wait_seconds or SCRATCH_READ_SECONDS) / SCRATCH_POLL_SECONDS)))
		end
		Timer.after(SCRATCH_READ_SECONDS, function()
			if settled then return end
			read_field(done)
		end)
	end
	local function type_key(index)
		if settled then return end
		if index > #keys then return finish_typing() end
		local focused, reason = scratch_has_focus()
		if not focused then return settle(index == 1 and reason or ("focus_lost_" .. reason)) end
		-- A selftest key is consumed only by the keymap tap: with it off, the
		-- key would reach whatever has the focus when it is delivered.
		if not keymap_taps_enabled() then return settle(index == 1 and "keymap_tap_off" or "keymap_tap_lost") end
		if publication == nil then
			local published, generation = pcall(Selftest.publish, reason)
			if not published then
				require("core.logger.engine.logger").error("diagnostics.adapters.field_probe_ports", "The selftest window could not be published: %s.",
					tostring(generation))
				return settle("selftest_busy")
			end
			publication = generation
		end
		outcome.focused = true
		started = started or hs.timer.absoluteTime()
		-- The selftest class: the keymap decodes these keys as typing in this
		-- window only, keystats never counts them, the passive counter sees them
		local sent, emitted = pcall(require("platform.input.synthetic_input").emit_selftest_key_stroke, {}, keys[index])
		if not sent or emitted ~= true then return settle("injection_refused") end
		last_key_at = hs.timer.absoluteTime()
		outcome.posted = index
		Timer.after(SCRATCH_KEY_GAP_SECONDS, function() type_key(index + 1) end)
	end
	--- Publishes the scratch window, then types once the keymap classifies it as
	--- a typing window with a settled context generation: a window classified
	--- during the first keys lost the leading space and the trigger's word start.
	--- @param stable_polls integer Consecutive polls with the same classification.
	--- @param last_generation integer|nil Generation seen at the previous poll.
	local function await_classification(stable_polls, last_generation, focus_polls)
		if settled then return end
		focus_polls = focus_polls or 0
		local focused, reason = scratch_has_focus()
		if not focused then
			if focus_polls >= SCRATCH_FOCUS_POLLS then return settle(reason) end
			if focus_polls > 0 and focus_polls % SCRATCH_REFOCUS_POLLS == 0 then
				pcall(require("core.ui.ui.builder").force_focus, view, false)
			end
			return Timer.after(SCRATCH_POLL_SECONDS, function() await_classification(0, nil, focus_polls + 1) end)
		end
		if publication == nil then
			local published, generation = pcall(Selftest.publish, reason)
			if not published then
				require("core.logger.engine.logger").error("diagnostics.adapters.field_probe_ports", "The selftest window could not be published: %s.",
					tostring(generation))
				return settle("selftest_busy")
			end
			publication = generation
		end
		local utils = package.loaded["hotstrings.engine.expander.utils"]
		if type(utils) ~= "table" or type(utils.selftest_window_context) ~= "function" then return type_key(1) end
		local ignored, generation = utils.selftest_window_context()
		if ignored == true then return settle("scratch_ignored") end
		stable_polls = (ignored == false and generation == last_generation) and stable_polls + 1 or 0
		if stable_polls >= SCRATCH_CLASSIFIED_POLLS then return type_key(1) end
		Timer.after(SCRATCH_POLL_SECONDS, function() await_classification(stable_polls, generation, focus_polls) end)
	end
	Timer.after(SCRATCH_SETTLE_SECONDS, function() await_classification(0, nil) end)
end





-- =====================================
-- =====================================
-- ======= 9/ Layout rows builds =======
-- =====================================
-- =====================================

-- The shipped layout the check builds from, and its own name and files: Ergo-L
-- moves cells with the symbols first (Ergopti types digits on both levels).
local ROWS_SOURCE_ID = "ergol"
local ROWS_KEYBOARD_NAME = "Ergopti Field Rows"
local ROWS_FILE_PREFIX = "ErgoptiFieldRows-"

--- The boot that started this app (diagnostics/engine/field_check/session.lua).
--- @return table { complete_ms, cpu_ms, slowest }
local function boot_facts()
	local Boot = require("core.logger.engine.boot_profiler")
	return { complete_ms = Boot.boot_complete_ms(), cpu_ms = Boot.boot_cpu_ms(), slowest = Boot.slowest_stages(3) }
end

--- The file system calls the FIFO check drives, in a folder of its own. The
--- writers' refusals are the check's expected outcome: they reach it as a
--- category, never as an ERROR line of the session.
--- @return table { dir, mode, exists, append, write }
local function fifo()
	local FileSystem = require("core.fs.adapters.file_system")
	local tmp = (os.getenv("TMPDIR") or "/tmp"):gsub("/+$", "")
	local function expected_refusal() end
	return {
		dir = tmp .. "/ergopti-field-fifo-" .. tostring(hs.processInfo.processID),
		mode = FileSystem.followed_mode,
		exists = FileSystem.exists,
		append = function(path, content) return FileSystem.append_reporting(path, content, expected_refusal) end,
		write = function(path, content) return FileSystem.write_reporting(path, content, expected_refusal) end,
	}
end

--- The local server catalogue the driver loaded (diagnostics/engine/field_check/local_servers.lua).
--- @return table { order, discovery, published }
local function local_server_catalogue()
	local LocalServers = require("ai.engine.local_servers.local_servers")
	return { order = LocalServers.ORDER, discovery = LocalServers.DISCOVERY,
		published = LocalServers.config_catalogue_published() }
end

--- One detection sweep of every local server, as the AI menu runs it; read-only.
--- @param on_done function fn(views|nil), once.
local function local_servers_detect(on_done)
	local Api = require("ai.engine.api.remote")
	local answered = false
	local started = Api.detect_local_servers(function()
		if answered then return end
		answered = true
		on_done(Api.local_server_views())
	end)
	if started ~= true and not answered then
		answered = true
		on_done(nil)
	end
end

--- The layout rows check's environment (diagnostics/engine/field_check/layout_rows.lua).
--- @return table|nil env
--- @return string|nil error
local function layout_rows_env()
	local Build = require("layouts.engine.registry.rows_build")
	local InputSources = require("layouts.engine.input_sources")
	local shipped, shipped_err = require("layouts.engine.registry.registry").shipped_layout(ROWS_SOURCE_ID)
	if not shipped then return nil, shipped_err end
	local deps = Build.default_deps({
		file_prefix = ROWS_FILE_PREFIX,
		record_path = require("settings.engine.paths").get_config_dir() .. "layouts/field_rows_builds.json",
	})
	if type(deps.keycodes_table) ~= "table" then return nil, "the keycode table is unreadable" end
	return {
		source = { id = ROWS_SOURCE_ID, keyboard_name = ROWS_KEYBOARD_NAME, text = shipped.text,
			convention = shipped.entry.keycode_convention },
		replace = function(source, rows, on_done) return Build.replace(source, rows, on_done, deps) end,
		retire_all = function(on_done) return Build.retire_all(on_done, deps) end,
		exists = deps.exists,
		sources_state = InputSources.read_sources_state_async,
		-- A source id is no menu name: the native selector looks it up by id.
		select_id = function(id, on_done)
			return InputSources.set_input_source_async(nil, id, function(ok, _, reason) on_done(ok, reason) end)
		end,
	}, nil
end





-- ===========================
-- ===========================
-- ======= 10/ Factory =======
-- ===========================
-- ===========================

-- Test seam: the shell runner exec_input spawns through; nil in production.
M._shell_runner = nil

--- The probe ports, merged into diagnostics/adapters/field_check_ports.lua's table.
--- @return table ports
function M.new()
	return {
		permission_facts = permission_facts,
		running_bundle_path = running_bundle_path,
		tap_states = tap_states,
		hold_counts = hold_counts,
		lua_heap_kb = function() return collectgarbage("count") end,
		input_source_facts = input_source_facts,
		layout_files = layout_files,
		config_files = config_files,
		parse_toml = parse_toml,
		log_facts = log_facts,
		watcher_owners = watcher_owners,
		keystats_database = keystats_database,
		hold_keystats_writes = function(seconds)
			local manager = package.loaded["metrics.engine.journal.log_manager"]
			return type(manager) == "table" and manager.hold_recovery(seconds) == true
		end,
		keystats_recovering = function()
			local manager = package.loaded["metrics.engine.journal.log_manager"]
			return type(manager) == "table" and manager.is_recovering() == true
		end,
		launcher = launcher,
		exec_input = exec_input,
		read_text = function(path) return require("core.fs.adapters.file_system").read(path) end,
		loopback_server = loopback_server,
		crash_counts = crash_counts,
		ax_value_watch_counts = ax_value_watch_counts,
		pid = function() return hs.processInfo.processID end,
		-- The app started with its launcher, which outlives a driver reload;
		-- a driver run without one (a bare Hammerspoon) started with itself.
		app_start_pid = function()
			local launcher = tonumber((os.getenv("ERGOPTI_LAUNCHER_PID") or ""):match("^%d+$"))
			return launcher or hs.processInfo.processID
		end,
		now = os.time,
		ai_facts = ai_facts,
		ollama_refresh = ollama_refresh,
		ollama_installed_model = ollama_installed_model,
		ollama_predict = ollama_predict,
		menu_rebuild = menu_rebuild,
		menu_pill = menu_pill,
		scratch_typing = scratch_typing,
		keystats_start_ms = function()
			local MenuState = package.loaded["menu.ui.builder.state"]
			return type(MenuState) == "table" and MenuState.keystats_start_ms() or nil
		end,
		gesture_frame_counts = function() return require("gestures.engine.frame_evidence").counts() end,
		capslock_chord_facts = function()
			local Shortcuts = require("shortcuts.engine.keyboard_shortcuts")
			local counts = require("keyboard.engine.keys.capslock_chord_evidence").counts()
			return {
				action = Shortcuts.get_action("secondary_capslock"),
				bound = Shortcuts.is_slot_bound("secondary_capslock"),
				presses = counts.presses,
				deliveries = counts.deliveries,
			}
		end,
		-- The icon the running engine's bundle declares (engine dialogs show it)
		engine_icon_facts = function()
			local bundle = tostring(hs.processInfo.bundlePath or "")
			local Identifiers = require("core.text._generated.identifiers")
			local engine_suffix = "/Contents/Frameworks/" .. Identifiers.app.engine_bundle
			local suffix = "/" .. Identifiers.app.bundle .. engine_suffix
			if bundle:sub(-#suffix) ~= suffix then
				return { embedded = false }
			end
			local ok, info = pcall(hs.plist.read, bundle .. "/Contents/Info.plist")
			if not ok or type(info) ~= "table" then return { embedded = true, readable = false } end
			local icon_file = info.CFBundleIconFile
			local icns = type(icon_file) == "string" and icon_file ~= ""
				and hs.fs.attributes(bundle .. "/Contents/Resources/" .. icon_file:gsub("%.icns$", "") .. ".icns", "mode")
			-- The reference is the icon Ergoptia.app itself declares, so no name is typed twice
			local app = bundle:sub(1, #bundle - #engine_suffix)
			local app_ok, app_info = pcall(hs.plist.read, app .. "/Contents/Info.plist")
			local app_icon_file = app_ok and type(app_info) == "table" and app_info.CFBundleIconFile or nil
			return { embedded = true, readable = true, icon_file = icon_file, app_icon_file = app_icon_file,
				icon_name = info.CFBundleIconName, icns_present = icns == "file" }
		end,
		physical_shortcut_facts = function()
			local Shortcuts = require("shortcuts.engine.keyboard_shortcuts")
			local bound = 0
			for _, entry in ipairs(Shortcuts.physical_assignments()) do
				if entry.action ~= nil and entry.action ~= "none" then bound = bound + 1 end
			end
			-- The hook module holds the process counts even before its first owner starts
			local counts = require("shortcuts.adapters.physical_shortcut_hook").counts()
			return { available = Shortcuts.physical_delivery_available() == true, bound = bound,
				suppressed = counts.suppressed, delivered = counts.delivered,
				unacknowledged = counts.unacknowledged, dropped = counts.dropped }
		end,
		hotstring_candidates = hotstring_candidates,
		prediction_readiness = prediction_readiness,
		layout_rows_env = layout_rows_env,
		local_server_catalogue = local_server_catalogue,
		local_servers_detect = local_servers_detect,
		boot_facts = boot_facts,
		fifo = fifo,
		apple_shortcut_action = function() return require("gestures.engine.apple_shortcut_action") end,
		today_log_path = function() return require("core.logger.engine.logger").today_log_path() end,
		-- Process CPU and a monotonic clock, both in milliseconds
		cpu_ms = function() return os.clock() * 1000 end,
		-- The idle window starts from a collected heap and names its timers.
		collect_garbage = function() collectgarbage("collect") end,
		begin_callback_accounting = function() require("core.logger.engine.logger").begin_callback_accounting() end,
		end_callback_accounting = function() return require("core.logger.engine.logger").end_callback_accounting() end,
		-- Read only when the keymap loaded it: the idle check must not load it.
		window_activity = function()
			local utils = package.loaded["hotstrings.engine.expander.utils"]
			return type(utils) == "table" and type(utils.ignored_window_activity) == "function"
				and utils.ignored_window_activity() or nil
		end,
		now_ms = function() return hs.timer.absoluteTime() / 1000000 end,
	}
end

return M
