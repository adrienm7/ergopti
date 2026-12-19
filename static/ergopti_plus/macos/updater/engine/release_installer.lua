--- updater/engine/release_installer.lua

--- ==============================================================================
--- MODULE: Chosen Release Installer (macOS)
--- DESCRIPTION:
--- Installs a release the user chose in the Versions window, older or newer
--- than the running build. The launcher's Sparkle installer cannot do it:
--- Sparkle 2.9 refuses any bundle whose CFBundleVersion is lower than the
--- installed one (SUPlainInstaller.m, "updates that downgrade version of the
--- application are not allowed"), and every older release has a lower build
--- number. The update path itself is unchanged: new releases still arrive
--- through Sparkle.
---
--- FEATURES & RATIONALE:
--- 1. Every check, nothing skipped: the archive is the release's exact
---    repository asset, its SHA-256 must equal the digest GitHub's release API
---    publishes for it, the extracted app must carry the chosen version, and
---    its code signature must satisfy the designated requirement of the
---    running ErgoptiPlus (the same signing identity). Any failure stops the
---    install before anything is replaced.
--- 2. Staged off the hot path: download, digest, extraction and signature
---    checks run in one child shell through the ShellRunner adapter.
--- 3. Replaced only after the app quits: a detached child waits for the
---    launcher to exit, moves the installed app aside (kept as
---    Ergoptia.app.previous), moves the verified one in and opens it; when
---    the move fails the previous app is put back and opened. Once the new app
---    reports a healthy start the previous one is a superseded download and is
---    deleted, as the Windows swap deletes its backup. A build that does not
---    start is kept as Ergoptia.app.failed-<pid>, the latest one only.
--- 4. No shell interpolation of release data: every value reaches the scripts
---    as an argument, never inside the script text.
--- ==============================================================================

local M = {}

local Identifiers = require("core.text.engine.identifiers")
local Logger      = require("core.logger.engine.logger")
local Paths       = require("core.fs.engine.paths")
local NativePath  = require("core.fs.engine.native_path")
local FileSystem  = require("core.fs.adapters.file_system")
local JsonCodec   = require("core.fs.adapters.json_codec")
local ShellRunner = require("core.process.adapters.shell_runner")
local Archives    = require("updater.engine.release_assets")
local ProxyPolicy = require("core.network.engine.proxy_policy_core")
local WorkerProtocol = require("core.network.engine.managed_http_protocol")

local LOG = "updater.release_installer"
local ARMING_RECEIPT = "ARMED"
local RENAME_FLAG = "--release-rename"
-- Distinguish attempts started within one wall-clock second in this process.
local stage_sequence = 0

-- The executable inside the app bundle the launcher runs from.
local EXECUTABLE_SUFFIX = "/Contents/MacOS/Ergoptia"
-- The app folder name inside the release archive.
local APP_NAME = Identifiers.app.bundle

-- Test seams.
M._run = function(...) return ShellRunner.run(...) end
M._spawn = function(...) return ShellRunner.spawn(...) end
M._getenv = os.getenv
-- The archive's size, read while the staging script's curl writes it, is the
-- download's progress (curl reports no count to this process).
M._every = function(...) return require("core.events.timer_scheduler").every(...) end
M._cancel = function(...) return require("core.events.timer_scheduler").cancel(...) end
M._file_size = function(path)
	local status, attributes = FileSystem.path_status(path)
	if status ~= "present" or type(attributes) ~= "table" then return nil end
	return type(attributes.size) == "number" and attributes.size or nil
end





-- ================================
-- ================================
-- ======= 1/ Child Scripts =======
-- ================================
-- ================================

-- Exit codes of the staging script: 10 is the download, 20 and up a check,
-- 27 the code signature of the new app (codesign --verify, UPD-10).
M.EXIT_DOWNLOAD = 10
M.EXIT_VERIFY_FIRST = 20
M.EXIT_SIGNATURE = 27

--- The native extraction owner, captured once through the source-layout resolver.
local stage_path = Paths.shared("../macos/updater/adapters/release_stage.sh")
M.STAGE_SCRIPT = type(stage_path) == "string" and FileSystem.read(stage_path) or nil
assert(type(M.STAGE_SCRIPT) == "string" and M.STAGE_SCRIPT ~= "", "The native release staging script is unavailable")
assert(M.STAGE_SCRIPT:find("codesign %-%-verify[^\n]*|| exit " .. M.EXIT_SIGNATURE .. "\n"),
	"The native release staging script names no code-signature exit")

--- Replaces the installed app once the launcher has quit, then keeps it only
--- once its boot reports ready (the Windows swap's boot-ready and probation):
--- a build that never reports within the wait, or exits during the probation,
--- is stopped and moved aside, and the previous app is put back and opened.
--- The wait is the new build's boot, so a user's Quit lands there: the boot
--- writes `quit` to the token, and the swap keeps the build and opens nothing.
--- Arguments: launcher pid, installed app, verified app, previous-app path.
M.SWAP_SCRIPT = table.concat({
	"set -u",
	'pid=$1; app=$2; staged=$3; previous=$4',
	'# Stage/destination filesystem admission begins',
	'parent=${app%/*}; [ -n "$parent" ] || parent=/',
	'[ -d "$staged" ] && [ ! -L "$staged" ] || { echo "The verified app is not an owned directory."; exit 1; }',
	"staged_device=$(/usr/bin/stat -f '%d' \"$staged\") || exit 1",
	"parent_device=$(/usr/bin/stat -L -f '%d' \"$parent\") || exit 1",
	'for device in "$staged_device" "$parent_device"; do',
	'	case "$device" in ""|*[!0-9]*) echo "The replacement filesystem identity is invalid."; exit 1 ;; esac',
	'done',
	'[ "$staged_device" = "$parent_device" ] || { echo "The verified app is not on the installation filesystem: nothing was replaced."; exit 1; }',
	'if [ -e "$previous" ] || [ -L "$previous" ]; then echo "Move the existing backup at $previous before retrying."; exit 1; fi',
	'# Stage/destination filesystem admission ends',
	'rename_flag=' .. RENAME_FLAG,
	'launcher="$app' .. EXECUTABLE_SUFFIX .. '"',
	'receipt=$("$launcher" "$rename_flag" probe && printf .) || { echo "The native release rename role is unavailable."; exit 1; }',
	"[ \"$receipt\" = \"$(printf '%s\\n.' \"$rename_flag\")\" ] || { echo \"The native release rename receipt is invalid.\"; exit 1; }",
	"printf '" .. ARMING_RECEIPT .. "\\n' >&3 || exit 1",
	"exec 3>&- || exit 1",
	"waited=0",
	'while /bin/kill -0 "$pid" 2>/dev/null; do',
	'	waited=$((waited + 1))',
	'	if [ "$waited" -gt 1200 ]; then echo "ErgoptiPlus did not quit: nothing was replaced."; exit 3; fi',
	"	/bin/sleep 0.1",
	"done",
	'"$launcher" "$rename_flag" move "$app" "$previous" || { echo "The installed app could not be moved aside."; /usr/bin/open -- "$app"; exit 5; }',
	'launcher="$previous' .. EXECUTABLE_SUFFIX .. '"',
	'# Occupied destinations are retained rather than overwritten or nested into',
	'replacement_path_clear() {',
	'	if [ -e "$app" ] || [ -L "$app" ]; then',
	'		echo "The replacement path is occupied: the previous app remains at $previous."',
	'		return 1',
	'	fi',
	'	return 0',
	'}',
	'# Occupied destination admission ends',
	'replacement_path_clear || exit 8',
	'# Successor boot-ready receiving begins',
	'stop_successor() {',
	'	pids=$1',
	"	[ -n \"$pids\" ] || pids=$(/bin/ps -axo pid=,command= | /usr/bin/awk -v root=\"$app/Contents/\" '",
	"		{ pid = $1; $1 = \"\"; sub(/^ +/, \"\") }",
	"		index($0, root) == 1 && index($0, \" " .. RENAME_FLAG .. " \") == 0 { print pid }')",
	'	for p in $pids; do /bin/kill -TERM "$p" 2>/dev/null; done',
	'	stop_ticks=0',
	'	for p in $pids; do',
	'		while /bin/kill -0 "$p" 2>/dev/null && [ "$stop_ticks" -lt 50 ]; do stop_ticks=$((stop_ticks + 1)); /bin/sleep 0.1; done',
	'		/bin/kill -KILL "$p" 2>/dev/null',
	'	done',
	'	return 0',
	'}',
	'open_until_ready() {',
	'	ready_dir=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/ergopti-boot-ready.XXXXXX") || { failure="no ready folder"; return 1; }',
	'	if ! /usr/bin/open --env "ERGOPTI_UPDATER_BOOT_READY=$ready_dir/ready" -- "$app"; then',
	'		/bin/rm -rf "$ready_dir"',
	'		failure="the app could not be opened"',
	'		return 1',
	'	fi',
	'	ready_ticks=0',
	'	while [ ! -s "$ready_dir/ready" ]; do',
	'		ready_ticks=$((ready_ticks + 1))',
	'		if [ "$ready_ticks" -gt 600 ]; then /bin/rm -rf "$ready_dir"; failure="no boot report"; return 1; fi',
	'		/bin/sleep 0.1',
	'	done',
	'	successor=$(/bin/cat "$ready_dir/ready")',
	'	# A Quit is no failed start: the boot writes quit (updater/engine/boot_ready.lua)',
	'	if [ "$successor" = quit ]; then /bin/rm -rf "$ready_dir"; successor=; kept="before it reported ready"; return 1; fi',
	'	case "$successor" in ""|*[!0-9]*) /bin/rm -rf "$ready_dir"; successor=; failure="an invalid boot report"; return 1 ;; esac',
	'	/bin/sleep 0.75',
	'	if ! /bin/kill -0 "$successor" 2>/dev/null; then',
	'		[ "$(/bin/cat "$ready_dir/ready" 2>/dev/null)" = quit ] && kept="during its probation"',
	'		/bin/rm -rf "$ready_dir"',
	'		[ -n "$kept" ] && return 1',
	'		failure="it quit during the probation"; return 1',
	'	fi',
	'	/bin/rm -rf "$ready_dir"',
	'	return 0',
	'}',
	'# Successor boot-ready receiving ends',
	'if "$launcher" "$rename_flag" move "$staged" "$app"; then',
	'	echo "Installed."',
	'	# A build carrying its boot reporter (updater/engine/boot_ready.lua) is checked; an older one is only opened',
	'	if [ ! -f "$app/Contents/Resources/static/ergopti_plus/macos/updater/engine/boot_ready.lua" ]; then',
	'		/usr/bin/open -- "$app" || { echo "The installed app could not be opened."; exit 7; }',
	'		exit 0',
	'	fi',
	'	successor=; failure=; kept=',
	'	if open_until_ready; then',
	'		echo "The installed app reported a healthy start."',
	'		# The previous app is now a superseded download: keep no copy of it, as the',
	'		# Windows swap deletes its .bak, so the next install finds the backup path free.',
	'		if /bin/rm -rf -- "$previous"; then echo "The superseded app $previous is removed."',
	'		else echo "The superseded app $previous could not be removed."; fi',
	'		exit 0',
	'	fi',
	'	if [ -n "$kept" ]; then echo "The installed app was quit $kept: it stays installed and nothing is opened."; exit 0; fi',
	'	stop_successor "$successor"',
	'	failed_app="$app.failed-$$"',
	'	if [ -e "$failed_app" ] || [ -L "$failed_app" ]; then',
	'		echo "The installed app did not start ($failure) and $failed_app is occupied: the previous app remains at $previous."',
	'		exit 10',
	'	fi',
	'	if ! "$launcher" "$rename_flag" move "$app" "$failed_app"; then',
	'		echo "The installed app did not start ($failure) and could not be moved aside: the previous app remains at $previous."',
	'		exit 10',
	'	fi',
	'	replacement_path_clear || exit 8',
	'	if ! "$launcher" "$rename_flag" move "$previous" "$app"; then',
	'		echo "The previous app could not be restored: it remains at $previous, the new one at $failed_app."',
	'		exit 8',
	'	fi',
	'	# Only the latest build that did not start is kept for diagnosis; earlier ones are superseded downloads.',
	'	for older in "$app".failed-*; do',
	'		[ "$older" = "$failed_app" ] && continue',
	'		[ -e "$older" ] || [ -L "$older" ] || continue',
	'		if /bin/rm -rf -- "$older"; then echo "The earlier failed build $older is removed."',
	'		else echo "The earlier failed build $older could not be removed."; fi',
	'	done',
	'	echo "The installed app did not start ($failure): the previous one is back and the new one is at $failed_app."',
	'	/usr/bin/open -- "$app"',
	'	exit 9',
	"fi",
	'replacement_path_clear || exit 8',
	'if ! "$launcher" "$rename_flag" move "$previous" "$app"; then',
	'	echo "The previous app could not be restored: it remains at $previous."',
	"	exit 8",
	"fi",
	'echo "The verified app could not be moved in: the previous one is back."',
	'/usr/bin/open -- "$app"',
	"exit 6",
}, "\n")

-- Starts the swap script detached from this process, with its output in a log.
local DETACH_SCRIPT = table.concat({
	"set -u",
	"{",
	"\texec 3>&1",
	'\texec >>"$6" 2>&1 || exit 1',
	'\t/usr/bin/nohup "$3' .. EXECUTABLE_SUFFIX .. '" ' .. RENAME_FLAG .. ' lock "$3" "$1" "$2" "$4" "$5" </dev/null &',
	"} | {",
	"\tIFS= read -r receipt || exit 1",
	'\t[ "$receipt" = ' .. ARMING_RECEIPT .. ' ] || exit 1',
	"\textra=",
	"\tif IFS= read -r extra; then exit 1; fi",
	'\t[ -z "$extra" ] || exit 1',
	"\tprintf '" .. ARMING_RECEIPT .. "\\n'",
	"}",
}, "\n")





-- ====================================
-- ====================================
-- ======= 2/ The Release Asset =======
-- ====================================
-- ====================================

--- Resolves the ordered native archive bindings from the shared updater defaults.
--- @return table|nil identity Result of Archives.resolve().
local function identity()
	local path = Paths.shared("updater/data/defaults.json")
	local raw = type(path) == "string" and FileSystem.read(path) or nil
	local decoded = type(raw) == "string" and JsonCodec.decode(raw) or nil
	local resolved, reason = Archives.resolve(decoded)
	if not resolved then Logger.error(LOG, "The shared release archive policy refused: %s.", reason) end
	return resolved
end

--- Selects the first declared present archive without bypassing a failed integrity check.
--- @param release table One decoded GitHub release.
--- @param ids table|nil Archives.resolve() result; the actual defaults when omitted.
--- @return table|nil asset { tag, version, url, digest, format }
function M.find_asset(release, ids)
	local asset, reason = Archives.select(release, ids or identity())
	if not asset and reason ~= "absent-archive" then Logger.error(LOG, "The release archive selection refused: %s.", reason) end
	return asset
end





-- ====================================
-- ====================================
-- ======= 3/ The Installed App =======
-- ====================================
-- ====================================

--- The app bundle the launcher runs from, or nil outside a packaged launch.
--- @return string|nil path
function M.app_bundle()
	local executable = M._getenv("ERGOPTI_LAUNCHER_EXECUTABLE")
	if type(executable) ~= "string" or executable:sub(1, 1) ~= "/" then return nil end
	if executable:sub(-#EXECUTABLE_SUFFIX) ~= EXECUTABLE_SUFFIX then return nil end
	local app = executable:sub(1, -#EXECUTABLE_SUFFIX - 1)
	if not app:match("%.app$") then return nil end
	return app
end

--- Whether this account can replace the app bundle where it is, as the
--- launcher read it with Sparkle's rule (UserOwnedLocationRelocation.swift):
--- the chosen release is staged and swapped beside the bundle, which fails
--- with « Permission denied » in a folder such as a root-owned /Applications.
--- @return boolean|nil updatable Nil when the launcher did not say (a source
---   run, or a launcher older than this export).
function M.app_folder_updatable()
	local value = M._getenv("ERGOPTI_LAUNCHER_BUNDLE_UPDATABLE")
	if value == "1" then return true end
	if value == "0" then return false end
	return nil
end

--- The launcher's process id, or nil outside a packaged launch.
--- @return string|nil pid
function M.launcher_pid()
	local pid = M._getenv("ERGOPTI_LAUNCHER_PID")
	if type(pid) ~= "string" or not pid:match("^[1-9]%d*$") then return nil end
	return pid
end





-- =================================
-- =================================
-- ======= 4/ Stage and Swap =======
-- =================================
-- =================================

-- How long the armed swap waits for the launcher to quit, read from the script
-- itself (the physical probe runs its literal text): that many sleeps of 0.1 s,
-- so never less than SWAP_WAIT_SECONDS. The Versions session holds a release
-- whose restart was refused for that long, then reports it not installed: the
-- worker has given up and replaced nothing.
M.SWAP_WAIT_TICKS = tonumber(M.SWAP_SCRIPT:match('%[ "%$waited" %-gt (%d+) %]'))
assert(M.SWAP_WAIT_TICKS, "The release swap script names no launcher wait")
M.SWAP_WAIT_SECONDS = M.SWAP_WAIT_TICKS / 10
-- How long the swap waits for the opened build's boot report.
M.SWAP_READY_TICKS = tonumber(M.SWAP_SCRIPT:match('%[ "%$ready_ticks" %-gt (%d+) %]'))
assert(M.SWAP_READY_TICKS, "The release swap script names no boot-ready wait")
-- The file a build carries when it reports its boot, read from the script.
M.BOOT_READY_CAPABILITY = M.SWAP_SCRIPT:match('%[ ! %-f "%$app(/Contents/Resources/[^"]+)" %]')
assert(M.BOOT_READY_CAPABILITY, "The release swap script names no boot-ready capability")

-- The curl exit codes whose stage is proven (proxy name resolution, peer
-- certificate), as the Linux curl receipts read them.
local CURL_STAGES = { [5] = "proxy_resolve", [60] = "tls" }

--- The failure receipt of the staging script's output: the closed fact it
--- printed, or an empty receipt (an unknown cause) when it printed none.
--- @param stdout string|nil The script's standard output.
--- @return table receipt Fields of _shared/core/network/data/managed_network.json.
function M.failure_receipt(stdout)
	local fact = type(stdout) == "string" and stdout:match("^FAILED ([%w_:]+)\n$") or nil
	-- « FAILED native:<reason> » carries a ManagedBootstrapDownload reason; the
	-- worker protocol owns what each one proves, and an unnamed one proves nothing
	local reason = fact and fact:match("^native:([%w_]+)$")
	if reason then return WorkerProtocol.failure_receipt(reason) end
	local exit_code = fact and tonumber(fact:match("^curl:(%d+)$"))
	if exit_code then
		local stage = CURL_STAGES[exit_code]
		return { backend = "curl", stage = stage or "connect", failure_provenance = stage and "verified" or "unknown",
			curl_exit = exit_code, tls_verification = "enforced" }
	end
	return {}
end

--- Downloads and verifies one release into a fresh staging folder; the
--- staging script removes that folder on any failure.
--- @param asset table M.find_asset() result.
--- @param done function fn(staged_app|nil, stage "download"|"verify"|"signature", detail, failure_receipt|nil).
--- @param on_progress function|nil fn(bytes_done, bytes_total|nil) while the archive downloads.
--- @return boolean dispatched
function M.stage(asset, done, on_progress)
	local app = M.app_bundle()
	local parent = app and NativePath.dirname(app)
	if not app or type(parent) ~= "string" then
		Logger.error(LOG, "Cannot stage %s: this is not a packaged ErgoptiPlus.", tostring(asset and asset.tag))
		return false
	end
	if type(asset) ~= "table" or not Archives.supports(asset.format) then
		Logger.error(LOG, "Cannot stage a release without its declared native archive format.")
		return false
	end
	-- Publication must remain a rename: a failed cross-device mv can leave a
	-- partial destination that makes rollback nest the original app inside it.
	stage_sequence = stage_sequence + 1
	local stage_dir = (parent:gsub("/+$", "")) .. "/.ergopti-release-install-"
		.. os.date("!%Y%m%d-%H%M%S") .. "-" .. tostring(stage_sequence)
	-- The archive's absolute and idle bounds, declared once in the shared updater
	-- defaults (decided by the maintainer on 2026-11-12, aligned on Windows).
	local defaults_path = Paths.shared("updater/data/defaults.json")
	local defaults_raw = type(defaults_path) == "string" and FileSystem.read(defaults_path) or nil
	local limits = require("updater.engine.transfer_budget").archive_limits(
		type(defaults_raw) == "string" and JsonCodec.decode(defaults_raw) or nil)
	if not limits then
		Logger.error(LOG, "Cannot stage %s: the shared release archive budget is unavailable.", tostring(asset.tag))
		return false
	end
	-- Keep JSON release data out of shell source and bind the native request to
	-- this exact stage, using the existing per-child environment override.
	local request, request_err = JsonCodec.encode({ version = 1, url = asset.url, sha256 = asset.digest,
		output = stage_dir .. "/release." .. asset.format, timeout_ms = limits.absolute_ms,
		idle_timeout_ms = limits.idle_ms })
	if request_err ~= nil or type(request) ~= "string" or request == "" or #request >= 65536 then
		Logger.error(LOG, "Cannot encode the chosen release download request.")
		return false
	end
	-- Read the shared proxy policy instead of maintaining another precedence.
	-- Only the staging script's explicit-environment branch invokes curl.
	local policy_path = Paths.shared("core/network/data/proxy_policy.json")
	local raw = type(policy_path) == "string" and FileSystem.read(policy_path) or nil
	local decoded = type(raw) == "string" and JsonCodec.decode(raw) or nil
	local policy = ProxyPolicy.new(decoded)
	if not policy then Logger.error(LOG, "The release proxy policy is unavailable."); return false end
	local environment = {}
	for _, name in ipairs(policy.environment_names()) do environment[name] = M._getenv(name) or "" end
	local route = policy.route(asset.url, environment)
	if not route then Logger.error(LOG, "The release proxy route is invalid."); return false end
	if route.mode == "environment" and not require("core.network.adapters.system_curl").check("the release download") then return false end
	environment.ERGOPTI_RELEASE_STAGE_REQUEST = request
	environment.ERGOPTI_RELEASE_STAGE_TIMEOUT_MS = string.format("%d", limits.absolute_ms)
	environment.ERGOPTI_RELEASE_STAGE_IDLE_MS = string.format("%d", limits.idle_ms)
	Logger.start(LOG, "Downloading and verifying %s into %s…", asset.tag, stage_dir)
	local poll, finished = nil, false
	local function stop_poll()
		finished = true
		if poll then M._cancel(poll); poll = nil end
	end
	local handle = M._spawn("/bin/sh", { "-c", M.STAGE_SCRIPT, "stage", asset.url, asset.digest,
		stage_dir, asset.version, app, asset.format, APP_NAME }, function(exit_code, stdout, stderr)
		stop_poll()
		local expected = stage_dir .. "/app/" .. APP_NAME
		local staged = exit_code == 0 and type(stdout) == "string"
			and stdout == "READY " .. expected .. "\n" and expected or nil
		if staged then
			Logger.success(LOG, "Release %s downloaded and verified.", asset.tag)
			done(staged, nil, nil)
			return
		end
		local code = tonumber(exit_code)
		local stage = code == M.EXIT_SIGNATURE and "signature"
			or (code == 0 or (code and code >= M.EXIT_VERIFY_FIRST)) and "verify" or "download"
		local detail = string.format("exit %s: %s", tostring(exit_code), (tostring(stderr or ""):gsub("%s+$", "")))
		Logger.error(LOG, "Release %s refused at the %s; its stage %s is removed (%s).", asset.tag, stage, stage_dir, detail)
		-- The failure's own receipt names its cause (proxy, offline, certificate)
		-- in the Versions window, never an empty one (UPD-11)
		done(nil, stage, detail, stage == "download" and M.failure_receipt(stdout) or nil)
	end, nil, environment)
	local started = type(handle) == "table" and handle.start() == true
	if started and not finished and type(on_progress) == "function" then
		local archive = stage_dir .. "/release." .. asset.format
		local last = nil
		poll = M._every(require("core.timing.engine.timings").sec("ui", "download_progress_frame_ms"), function()
			local size = M._file_size(archive)
			if not size or size == last then return end
			last = size
			local told, err = pcall(on_progress, asset.size and math.min(size, asset.size) or size, asset.size)
			if not told then Logger.error(LOG, "The release download progress observer raised: %s.", tostring(err)) end
		end)
	end
	return started
end

--- Asynchronously arms replacement after the launcher quits. Dispatch alone is
--- never the detached worker's acknowledgement: only its exact receipt completes.
--- @param staged_app string Verified app path from M.stage().
--- @param done function fn(armed, detail) after an admitted arming request settles.
--- @return boolean admitted
--- @return string|nil error
function M.arm_swap(staged_app, done)
	if type(done) ~= "function" then return false, "an asynchronous arming observer is required" end
	local app, pid = M.app_bundle(), M.launcher_pid()
	if not app or not pid then return false, "not a packaged launch" end
	if type(staged_app) ~= "string" or not staged_app:match("/" .. APP_NAME:gsub("%.", "%%.") .. "$") then
		return false, "no verified app"
	end
	local log = staged_app:gsub("/app/" .. APP_NAME:gsub("%.", "%%.") .. "$", "") .. "/swap.log"
	local constructing, admitted, settled, early = true, false, false, nil
	local function completed(ok, stdout, stderr)
		if settled then return end
		if constructing then
			if early == nil then early = table.pack(ok, stdout, stderr) end
			return
		end
		if not admitted then return end
		settled = true
		if ok == true and stdout == ARMING_RECEIPT then
			Logger.success(LOG, "App replacement armed: %s replaces %s once ErgoptiPlus quits (log: %s).",
				staged_app, app, log)
			done(true)
		else
			Logger.error(LOG, "The detached installer refused its arming receipt (completion=%s; log: %s). If %s exists, move it aside before retrying.",
				tostring(ok), log, app .. ".previous")
			if type(FileSystem.classify_no_follow) == "function" then
				local checked, _, status = pcall(FileSystem.classify_no_follow, app .. ".previous")
				if checked and status == "ok" then
					done(false, "previous_backup_occupied")
					return
				end
			end
			done(false, "the detached installer did not acknowledge arming")
		end
	end
	Logger.start(LOG, "Arming the verified app replacement (log: %s)…", log)
	local called, started = pcall(M._run, "/bin/sh", { "-c", DETACH_SCRIPT, "detach", M.SWAP_SCRIPT,
		pid, app, staged_app, app .. ".previous", log }, completed)
	admitted = called and started == true
	constructing = false
	if not admitted then
		settled = true
		if not called then
			Logger.error(LOG, "The app replacement arming dispatch threw: %s.", tostring(started))
		else
			Logger.error(LOG, "The app replacement arming request could not start.")
		end
		return false, "the replacement could not start"
	end
	if early ~= nil then completed(table.unpack(early, 1, early.n)) end
	return true
end

M._identity = identity

return M
