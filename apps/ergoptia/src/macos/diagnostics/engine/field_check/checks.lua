--- diagnostics/engine/field_check/checks.lua

--- ==============================================================================
--- MODULE: Field Check Definitions
--- DESCRIPTION:
--- The four one-click Mac checks of the Debug menu, as step lists over the
--- ports of diagnostics/engine/field_check/field_check.lua:
--- 1. lease: is the Karabiner lease healthy right now (command line tool,
---    integration switch, lease phase, guardian, losses and swallowed keys this
---    session, lease failures per kind, free memory)?
--- 2. owned_runtime: is the Ergopti-owned Karabiner runtime (ADR 011, HS-274)
---    still dormant, and what of it is installed on this Mac?
--- 3. key_accounting: for a few seconds, how many key presses does the Quartz
---    event tap see and how many credits does the Karabiner ledger append, and
---    which source is allowed to credit?
--- 4. toolchain: do the timer service, the Apple Shortcuts tool, Homebrew and the
---    installed Karabiner-Elements package behave as the driver assumes?
--- 5. login_items: what starts the app or Hammerspoon at login (login item state,
---    background items, launch agents), and does each entry belong to the
---    running copy or to another one?
--- The checks only the developer field run asks for live in
--- diagnostics/engine/field_check/probes.lua and are registered in M.checks below.
---
--- FEATURES & RATIONALE:
--- 1. Read-only: no step starts, stops or reconfigures Karabiner, writes a file
---    or changes a setting. A check can be run at any time without effect.
--- 2. Counts, states and versions only: no key, character, path, URL or user
---    name is read into a step value (diagnostics/engine/field_check/field_check.lua enforces the
---    grammar again).
--- 3. Every external command is bounded by a timeout and settles the check
---    once, so a hung launchctl never leaves a window waiting.
--- ==============================================================================

local Identifiers = require("core.text._generated.identifiers")
local Logger = require("core.logger.engine.logger")
local MainThreadHold = require("core.lifecycle.engine.main_thread_hold")
local KePaths = require("keyboard.adapters.karabiner.ke_paths")
local LeaseMemorySnapshot = require("keyboard.adapters.karabiner.lease_memory_snapshot")
local RuntimeVhid = require("keyboard.adapters.runtime.vhid")
local Custody = require("keyboard.adapters.runtime.custody_diagnostic")
local TextUtils = require("core.text.engine.utils_core")

local M = {}

local LOG = "field_check"

local STATE = { pass = "pass", fail = "fail", info = "info", skip = "skip" }

local OWNED_RUNTIME_DIR = KePaths.OWNED.RUNTIME_DIR
local OWNED_JOB_FILE = "/Library/LaunchDaemons/" .. Identifiers.service_labels.macos_core .. ".plist"
local OWNED_JOB = "system/" .. Identifiers.service_labels.macos_core
local OWNED_VHID_JOB_FILE = "/Library/LaunchDaemons/" .. Identifiers.service_labels.macos_virtual_hid .. ".plist"
local OWNED_VHID_JOB = "system/" .. Identifiers.service_labels.macos_virtual_hid
local STOCK_APP = "/Applications/Karabiner-Elements.app"

--- Seconds the key accounting check watches the keyboard.
M.KEY_ACCOUNTING_SECONDS = 30

-- Seconds an external command may run before its step is a timeout.
local COMMAND_TIMEOUT = 5

local function yes_no(flag) return flag and "yes" or "no" end

--- Names lease failure counts per kind in the step grammar ("pong:2+ready:1").
--- @param kinds table|nil Kind → count.
--- @return string names "none" when no lease failed.
function M.format_lease_kinds(kinds)
	local names = {}
	for kind, count in pairs(kinds or {}) do
		if count > 0 then names[#names + 1] = kind end
	end
	if #names == 0 then return "none" end
	table.sort(names)
	local parts = {}
	for _, kind in ipairs(names) do parts[#parts + 1] = kind .. ":" .. tostring(kinds[kind]) end
	return table.concat(parts, "+")
end

--- Counts the non-empty lines of a command output.
--- @param text any Command output.
--- @return integer
local function count_lines(text)
	local count = 0
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		if line:match("%S") then count = count + 1 end
	end
	return count
end

--- The driver as the owned runtime owner reads it (keyboard/adapters/runtime/vhid.lua):
--- the active copy when macOS still lists an older one, and the owner's verdict
--- against the driver version the runtime manifest pins. One parser, so the field
--- report shows exactly what the owner's admission would decide.
--- @param code integer|nil Exit status of `systemextensionsctl list`.
--- @param output any Its output.
--- @return table report runtime_vhid.parse report.
--- @return string state Token such as activated_enabled, absent or unreadable.
function M.read_driver(code, output)
	local report = RuntimeVhid.parse(code == 0 and output or nil)
	return report, report.state == "present" and report.activation or report.state
end

--- Names the owner's verdict on the installed driver.
--- @param report table runtime_vhid.parse report.
--- @param code integer|nil Exit status of the listing.
--- @param pinned any Driver version the runtime manifest pins, nil when unpinned.
--- @return string verdict compatible, unreadable, unpinned or a runtime_vhid reason.
function M.driver_verdict(report, code, pinned)
	if code ~= 0 then return "unreadable" end
	if type(pinned) ~= "string" or pinned == "" then return "unpinned" end
	local verdict = RuntimeVhid.assess(report, pinned)
	return verdict.ok and "compatible" or verdict.reason
end

--- Extracts a dotted version number from a command line tool's output.
--- @param output any Command output.
--- @return string|nil version
function M.parse_version(output)
	return tostring(output or ""):match("(%d+%.%d+[%.%d]*)")
end

-- The skip reason of the lease steps that need an admitted owned runtime
local NOT_ADMITTED = "owned_runtime_not_admitted"

--- Phases in which the lease is not usable.
local BAD_PHASES = { failed = true, fencing = true, recovering = true, uninitialized = true }

--- Seconds the lease check waits for this lifecycle's first guardian answer.
--- The driver registers the guardian when the Karabiner integration starts,
--- and a developer build took 6.5 s (field run 2026-10-27 22:32: the check ran
--- 1.5 s after boot and read "unknown" while the answer was "ready"). It stays
--- below the field run's 45 s step deadline.
M.GUARDIAN_SETTLE_SECONDS = 30

-- Seconds between two reads of the remap facts while the guardian is unknown.
local GUARDIAN_SETTLE_POLL_SECONDS = 0.5

--- Calls back with the remap facts once the guardian state is observed, or
--- with the last read after M.GUARDIAN_SETTLE_SECONDS. Unknown means "not yet
--- observed in this lifecycle", so reading it at once judged a registration
--- still in flight instead of the guardian.
--- @param ports table Check ports (remap_facts, after).
--- @param callback function fn(remap, waited_seconds).
local function settled_remap_facts(ports, callback)
	local waited = 0
	local function poll()
		local remap = ports.remap_facts()
		-- An owned runtime its owner has not admitted registers no guardian:
		-- waiting for one only spent the whole bound (field report 2026-11-05)
		if remap.enabled ~= true or remap.owned_admitted == false or remap.guardian ~= "unknown"
			or waited >= M.GUARDIAN_SETTLE_SECONDS then
			return callback(remap, waited)
		end
		if type(ports.after) ~= "function" then
			error("field check lease: the after port is required to wait for the guardian", 0)
		end
		waited = waited + GUARDIAN_SETTLE_POLL_SECONDS
		ports.after(GUARDIAN_SETTLE_POLL_SECONDS, poll)
	end
	poll()
end

--- Karabiner lease health.
function M.lease(ports, report, finish)
	settled_remap_facts(ports, function(remap, waited)
		M.lease_with_facts(ports, report, finish, remap, waited)
	end)
end

--- Karabiner lease health over remap facts already read.
--- @param ports table Check ports.
--- @param report table Step reporter.
--- @param finish function Settles the check.
--- @param remap table Remap facts { enabled, phase, guardian, owned_admitted }, owned_admitted
--- nil for the shared runtime.
--- @param waited number Seconds spent waiting for the guardian answer.
function M.lease_with_facts(ports, report, finish, remap, waited)
	local enabled = remap.enabled == true
	-- The selected owned runtime before its owner admitted it: its tool, its
	-- guardian and its version do not exist yet, and the owned_* steps report
	-- why. Failing them repeated that cause three times (field report 2026-11-05).
	local not_admitted = remap.owned_admitted == false
	local cli = ports.path_exists(KePaths.CLI)
	if not_admitted then
		report.step("cli_present", STATE.skip, NOT_ADMITTED)
	else
		report.step("cli_present", (cli or not enabled) and STATE.pass or STATE.fail, yes_no(cli))
	end
	report.step("integration_enabled", STATE.info, yes_no(enabled))
	if enabled then
		report.step("lease_phase", BAD_PHASES[remap.phase] and STATE.fail or STATE.pass, remap.phase)
		if not_admitted then
			report.step("guardian_state", STATE.skip, NOT_ADMITTED)
		else
			report.step("guardian_state", remap.guardian == "ready" and STATE.pass or STATE.fail, remap.guardian)
		end
		if waited > 0 then report.step("guardian_wait", STATE.info, string.format("%.1fs", waited)) end
	else
		report.step("lease_phase", STATE.skip, remap.phase)
		report.step("guardian_state", STATE.skip, remap.guardian)
	end
	-- The selected runtime's own configuration: the owned runtime never reads
	-- the user's ~/.config/karabiner/karabiner.json
	local config = KePaths.config_file_for(KePaths.selected_runtime())
	local home = ports.home()
	if config:sub(1, 2) == "~/" and not home then
		report.step("config_present", STATE.skip, "no_home")
	else
		if config:sub(1, 2) == "~/" then config = home .. config:sub(2) end
		report.step("config_present", STATE.info, yes_no(ports.path_exists(config)))
	end
	local counts = ports.health_counts()
	local lease_total = 0
	for _, value in pairs(counts.lease or {}) do lease_total = lease_total + value end
	report.step("lease_failures", lease_total == 0 and STATE.pass or STATE.fail, lease_total)
	local losses = (counts.ups_without_down or 0) + (counts.downs_without_up or 0) + (counts.stuck or 0)
	report.step("key_losses", losses == 0 and STATE.pass or STATE.fail, losses)
	-- A key the driver consumed and never delivered: the dropped-letter owner
	-- this driver can see (core/logger/engine/keystroke_integrity.lua).
	local swallowed = ports.swallowed_keys()
	report.step("swallowed_keys", swallowed == 0 and STATE.pass or STATE.fail, swallowed)
	-- PONG and READY timeouts are the Apple silicon lease failures (117/140).
	report.step("lease_failure_kinds", STATE.info, M.format_lease_kinds(counts.lease))
	-- Every rule change rewrites karabiner.json on the main thread: a long write
	-- is the stall that decides whether the file must shrink.
	local deploy = ports.deploy_facts()
	report.step("deploy_write_ms", STATE.info, deploy and math.floor(deploy.write_ms + 0.5) or "none")
	report.step("deploy_kb", STATE.info, deploy and math.floor(deploy.bytes / 1024 + 0.5) or "none")
	-- The share of the write spent in the atomic writer's forks: what an
	-- asynchronous publication could take off the main thread.
	report.step("deploy_fork_ms", STATE.info, deploy and deploy.fork_ms and math.floor(deploy.fork_ms + 0.5) or "none")
	-- The swallowed-keys item's open decision: a write that is itself a key-delaying
	-- hold means karabiner.json must shrink; a shorter one is kept as is.
	if deploy == nil then
		report.step("deploy_write_verdict", STATE.info, "none")
	elseif deploy.write_ms < MainThreadHold.COUNT_MS then
		report.step("deploy_write_verdict", STATE.pass, "keep")
	else
		report.step("deploy_write_verdict", STATE.fail, "shrink")
	end
	-- Starvation is their open explanation: the free memory names it.
	local function memory_then_finish()
		ports.exec(LeaseMemorySnapshot.TOOL, {}, COMMAND_TIMEOUT, function(code, output)
			local percent = code == 0 and LeaseMemorySnapshot.parse_free_percent(output) or nil
			report.step("memory_free_percent", STATE.info,
				percent or (code == nil and "timeout" or (code == 0 and "unparsed" or "exit_" .. tostring(code))))
			finish()
		end)
	end
	if not_admitted then
		report.step("cli_version", STATE.skip, NOT_ADMITTED)
		memory_then_finish()
		return
	end
	if not cli then
		report.step("cli_version", STATE.skip, "no_cli")
		memory_then_finish()
		return
	end
	ports.exec(KePaths.CLI, { "--version" }, COMMAND_TIMEOUT, function(code, output)
		local version = code == 0 and M.parse_version(output) or nil
		report.step("cli_version", version and STATE.pass or STATE.fail, version or (code == nil and "timeout" or "exit_" .. tostring(code)))
		memory_then_finish()
	end)
end

--- Dormancy of the owned runtime and what is installed.
function M.owned_runtime(ports, report, finish)
	local facts = ports.keystats_facts()
	report.step("dormant_source", facts.credit_source == "legacy" and STATE.pass or STATE.fail, facts.credit_source)
	-- Information only: the owned runtime is the default and its owner builds
	-- the capture port, which loads the raw stream owner, on every owned boot
	-- (field report 2026-11-05: this step failed every such run).
	report.step("capture_unloaded", STATE.info, yes_no(not facts.capture_loaded))
	report.step("runtime_installed", STATE.info, yes_no(ports.path_exists(OWNED_RUNTIME_DIR)))
	report.step("job_file", STATE.info, yes_no(ports.path_exists(OWNED_JOB_FILE)))
	report.step("stock_app", STATE.info, yes_no(ports.path_exists(STOCK_APP)))
	report.step("vhid_job_file", STATE.info, yes_no(ports.path_exists(OWNED_VHID_JOB_FILE)))
	local function loaded(code) return code == 0 and "loaded" or (code == nil and "timeout" or "not_loaded") end
	ports.exec("/bin/launchctl", { "print", OWNED_JOB }, COMMAND_TIMEOUT, function(code)
		report.step("job_loaded", STATE.info, loaded(code))
		ports.exec("/bin/launchctl", { "print", OWNED_VHID_JOB }, COMMAND_TIMEOUT, function(vhid_code)
		report.step("vhid_job_loaded", STATE.info, loaded(vhid_code))
		ports.exec("/usr/bin/systemextensionsctl", { "list" }, COMMAND_TIMEOUT, function(ext_code, ext_out)
			local driver, driver_state = M.read_driver(ext_code, ext_out)
			report.step("driver_state", STATE.info, driver_state)
			ports.exec("/usr/bin/pgrep", { "-f", "org.pqrs/Karabiner" }, COMMAND_TIMEOUT, function(stock_code, stock_out)
				report.step("stock_running", STATE.info, stock_code == nil and "timeout" or count_lines(stock_out))
				ports.exec("/usr/bin/pgrep", { "-f", require("core.fs._generated.app_dirs").owned_runtime.macos_system_folder_name .. "/Runtime" }, COMMAND_TIMEOUT, function(own_code, own_out)
					report.step("owned_running", STATE.info, own_code == nil and "timeout" or count_lines(own_out))
					-- The capture refuses a runtime tree that breaks custody (root owner, no group or other write, no ACL)
					-- without naming the node: list it here, so the report says which (field report 2026-12-19).
					local function with_custody(next_step)
						if not ports.path_exists(OWNED_RUNTIME_DIR) then return next_step(nil) end
						Custody.diagnose(ports.exec, OWNED_RUNTIME_DIR, function(result) next_step(Custody.verdict(result)) end)
					end
					with_custody(function(custody)
					ports.owned_readiness(function(facts)
						local unpinned = facts.unpinned
						report.step("artifact_pin", STATE.info,
							unpinned == nil and "unreadable" or (unpinned == 0 and "pinned" or ("unpinned_" .. unpinned)))
						report.step("driver_verdict", STATE.info, M.driver_verdict(driver, ext_code, facts.virtual_hid_version))
						report.step("installed_source", STATE.info, facts.source and "reachable" or "unavailable")
						report.step("runtime_custody", STATE.info, custody or "not_installed")
						report.step("other_karabiner_helper", STATE.info, yes_no(facts.helper_present))
						report.step("other_karabiner_active", STATE.info, facts.active == nil and "unknown" or facts.active)
						report.step("artifact_receipt", STATE.info, facts.artifact or "unknown")
						report.step("install_launcher", STATE.info, M.install_launcher(facts.launcher_identity))
						report.step("launcher_probe", STATE.info, facts.launcher_probe or "no_launcher")
						finish()
					end)
					end)
				end)
			end)
		end)
		end)
	end)
end

--- Whether the install role can vouch for the downloaded helper: it refuses an
--- ad hoc or unsigned launcher (OwnedRuntimeInstallMainOperation.swift).
--- @param identity string|nil Signing identity of the running launcher.
--- @return string value `possible:<identity>` or `refused:<identity>`.
function M.install_launcher(identity)
	identity = identity or "unknown"
	local signed = identity == "certificate" or identity:match("^team:") ~= nil
	return (signed and "possible:" or "refused:") .. identity
end

--- Key presses seen by Quartz against credits appended by the ledger.
function M.key_accounting(ports, report, finish)
	local before = ports.keystats_facts()
	ports.count_keys(M.KEY_ACCOUNTING_SECONDS, function(observed)
		local after = ports.keystats_facts()
		local presses = observed.presses or 0
		local ledger = math.max(0, (after.ledger_drained or 0) - (before.ledger_drained or 0))
		report.step("tap_running", observed.tap_running and STATE.pass or STATE.fail, yes_no(observed.tap_running))
		report.step("presses_seen", presses > 0 and STATE.pass or STATE.fail, presses)
		report.step("ledger_credits", STATE.info, ledger)
		report.step("source", STATE.info, after.credit_source)
		local verdict = "none"
		if after.credit_source ~= "legacy" then
			verdict = "stream_only"
		elseif ledger > 0 then
			verdict = "suspected"
		end
		report.step("double_count", STATE.info, verdict)
		finish()
	end)
end

local SCUTIL = "/usr/sbin/scutil"

--- Names the kinds of system proxy configured, from `scutil --proxy` text.
--- @param text any Command output.
--- @return string kinds Tokens joined by "+" (pac, discovery, fixed), or "none".
function M.parse_proxy_kinds(text)
	text = tostring(text or "")
	local kinds = {}
	if text:find("ProxyAutoConfigEnable%s*:%s*1") then kinds[#kinds + 1] = "pac" end
	if text:find("ProxyAutoDiscoveryEnable%s*:%s*1") then kinds[#kinds + 1] = "discovery" end
	if text:find("HTTPSEnable%s*:%s*1") or text:find("HTTPEnable%s*:%s*1") then kinds[#kinds + 1] = "fixed" end
	return #kinds > 0 and table.concat(kinds, "+") or "none"
end

--- Reads the `step <id> <state> <value>` lines of the native network helper.
--- The grammar is shared with the Linux and Windows checks.
--- @param output any Helper stdout.
--- @return table steps id → { state, value }
M.parse_network_helper = require("core.network.engine.field_check_network").parse_chain_lines

--- The managed download chain end to end: system proxy settings, the PAC
--- download and verdict, then one HEAD request through the native transport.
--- The PAC address is only handed to the port that fetches it; no step carries it.
--- The steps are the shared ones (network.field_check_network); this function
--- binds them to scutil, the PAC fetch and the native helper.
function M.network(ports, report, finish)
	local PacCheck = require("core.network.engine.pac_check")
	require("core.network.engine.field_check_network").run({
		proxy_settings = function(callback)
			ports.exec(SCUTIL, { "--proxy" }, COMMAND_TIMEOUT, function(code, output)
				if code ~= 0 then
					callback({ failure = code == nil and "timeout" or "unreadable" })
				else
					callback({ kinds = M.parse_proxy_kinds(output), pac_url = PacCheck.url_from_scutil(output) })
				end
			end)
		end,
		fetch_pac = ports.fetch_pac,
		chain = function(callback)
			ports.network_chain(function(helper_code, helper_output)
				callback(helper_code, helper_code == 0 and M.parse_network_helper(helper_output) or {})
			end)
		end,
		route_plan = ports.route_plan,
		relay_probe = ports.relay_probe,
		relay = assert(ports.relay_policy(), "the shared relay contract is unreadable"),
		-- The shared policy, not a platform call: a lookup the PAC fallback covers goes direct.
		pac_fallback = function(stage)
			return require("ai.engine.api.opaque_network_admission").is_pac_fallback_stage(stage)
		end,
	}, report, finish)
end

local SHORTCUTS = "/usr/bin/shortcuts"
local CODESIGN = "/usr/bin/codesign"
local SPCTL = "/usr/sbin/spctl"
local BREW_PATHS = { "/opt/homebrew/bin/brew", "/usr/local/bin/brew" }

-- A shortcut name no Mac can hold: running it must be refused at once, which
-- proves the real command line tool starts, answers and exits within its bound.
M.ABSENT_SHORTCUT = "ergopti-field-check-absent-shortcut"

-- Seconds a timer probe waits, and the lateness above which it is a failure.
M.TIMER_PROBE_SECONDS = 0.25
M.TIMER_LATE_MS = 250

-- Homebrew may need to update its index before answering.
local BREW_TIMEOUT = 20
-- The Homebrew cask that installs Karabiner-Elements.
local KARABINER_CASK = "karabiner-elements"

--- Describes why a bounded command did not succeed, as a closed token.
--- @param code any Exit code, nil when it timed out.
--- @return string token "timeout" or "exit_<code>".
local function failure_token(code)
	return code == nil and "timeout" or "exit_" .. tostring(code)
end

-- codesign and spctl messages, in the order a cause is looked for on a line,
-- with the closed token a step value carries for each (Security framework
-- error strings, stable across macOS releases).
local SIGNATURE_CAUSES = {
	{ "resource fork, Finder information, or similar detritus not allowed", "finder_detritus" },
	{ "Disallowed xattr com.apple.FinderInfo", "finder_detritus" },
	{ "a sealed resource is missing or invalid", "sealed_resource_invalid" },
	{ "nested code is modified or invalid", "nested_code_invalid" },
	{ "code object is not signed at all", "not_signed" },
	{ "code or signature have been modified", "signature_modified" },
	{ "no resources but signature indicates they must be present", "resources_missing" },
	{ "resource envelope is obsolete", "envelope_obsolete" },
	{ "unsealed contents present in the bundle root", "unsealed_root_contents" },
	{ "invalid Info.plist", "info_plist_invalid" },
	{ "main executable or Info.plist must be a regular file", "main_not_regular" },
	{ "invalid resource directory", "resource_dir_invalid" },
	{ "failed to satisfy specified code requirement", "requirement_unsatisfied" },
	{ "unsupported format for signature", "unsupported_format" },
	{ "CSSMERR_TP_CERT_REVOKED", "certificate_revoked" },
	{ "CSSMERR_TP_CERT_EXPIRED", "certificate_expired" },
	{ "CSSMERR_TP_NOT_TRUSTED", "certificate_not_trusted" },
	{ "No such file or directory", "no_such_file" },
}

-- Lines and characters per line of a tool's diagnostic copied into the log.
M.DIAGNOSTIC_MAX_LINES = 12
M.DIAGNOSTIC_MAX_LINE_CHARS = 200

--- Names the first known cause in a codesign or spctl diagnostic.
--- @param text any The tool's stderr.
--- @return string|nil token A closed token from SIGNATURE_CAUSES.
function M.signature_cause(text)
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		for _, cause in ipairs(SIGNATURE_CAUSES) do
			if line:find(cause[1], 1, true) then return cause[2] end
		end
	end
	return nil
end

-- The strict-only cause a notarized app may carry without being altered: a
-- Finder extended attribute on the bundle (Mac of 2026-10-27 22:55, Karabiner
-- 16.0.0 from the pqrs package). --strict refuses it, Gatekeeper does not.
local BENIGN_STRICT_CAUSE = "finder_detritus"

--- Reports whether a failed strict verification names only the Finder
--- detritus, and no other known cause, on any line.
--- @param text any The tool's stderr.
--- @return boolean benign
function M.only_finder_detritus(text)
	local found = false
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		for _, cause in ipairs(SIGNATURE_CAUSES) do
			if line:find(cause[1], 1, true) then
				if cause[2] ~= BENIGN_STRICT_CAUSE then return false end
				found = true
			end
		end
	end
	return found
end

--- Reads Gatekeeper's answer from `spctl --assess -vv` output.
--- @param text any The tool's stderr.
--- @return boolean accepted, string|nil source Closed token of its source= line,
---   string|nil team The Developer ID team of its origin= line.
function M.parse_assessment(text)
	text = tostring(text or "")
	local accepted = text:match(": accepted%s*\n") ~= nil or text:match(": accepted%s*$") ~= nil
	local source = text:match("source=([^\r\n]+)")
	if source then
		source = source:lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", ""):sub(1, 30)
		if source == "" then source = nil end
	end
	local team = text:match("origin=[^\r\n]*%((%w+)%)")
	return accepted, source, team
end

--- Bounds a tool's diagnostic for the log: a few lines, each cut short, with
--- the checked app's path shortened to <app>.
--- @param text any The tool's stderr.
--- @param app string The path the tool was given.
--- @return string excerpt Lines joined by " | ", or "none".
function M.diagnostic_excerpt(text, app)
	local lines = {}
	for line in tostring(text or ""):gmatch("[^\r\n]+") do
		if line:match("%S") then
			if #lines == M.DIAGNOSTIC_MAX_LINES then
				lines[#lines + 1] = "…"
				break
			end
			local start = line:find(app, 1, true)
			while start do
				line = line:sub(1, start - 1) .. "<app>" .. line:sub(start + #app)
				start = line:find(app, start + 5, true)
			end
			if #line > M.DIAGNOSTIC_MAX_LINE_CHARS then line = line:sub(1, M.DIAGNOSTIC_MAX_LINE_CHARS) .. "…" end
			lines[#lines + 1] = line
		end
	end
	return #lines > 0 and table.concat(lines, " | ") or "none"
end

--- The Apple Shortcuts command line tool, the Homebrew install of Karabiner and
--- the timer service, each isolated so that one failure names itself:
--- a timer that fires late, the Shortcuts tool listing, and refusing a missing
--- shortcut inside a bound (the same bound a cancelled invocation relies on),
--- then Homebrew itself, the Karabiner-Elements cask, the code signature of
--- the installed app (package provenance) and Gatekeeper's assessment of it.
--- The strict deep verification and the assessment each log their bounded
--- diagnostic and carry its first known cause in the step value. Gatekeeper
--- decides: the app passes when it accepts it from the pqrs Developer ID team.
--- A strict failure whose only cause is Finder detritus is then information;
--- any other strict failure stays a failure with its cause. Read-only:
--- nothing is installed, run or changed.
function M.toolchain(ports, report, finish)
	local function brew_stage()
		local brew
		for _, candidate in ipairs(BREW_PATHS) do
			if ports.path_exists(candidate) then
				brew = candidate
				break
			end
		end
		report.step("brew_present", STATE.info, yes_no(brew ~= nil))
		local function signature_stage()
			if not ports.path_exists(STOCK_APP) then
				report.step("karabiner_signature", STATE.skip, "not_installed")
				finish()
				return
			end
			local function record(code, text, gatekeeper_code, gatekeeper_text)
				local accepted, source, team = M.parse_assessment(gatekeeper_text)
				local trusted = gatekeeper_code == 0 and accepted and team == RuntimeVhid.TEAM_ID
				if code == 0 then
					report.step("karabiner_signature", STATE.pass, "valid")
				elseif code ~= nil and trusted and M.only_finder_detritus(text) then
					report.step("karabiner_signature", STATE.info, "strict_only:" .. BENIGN_STRICT_CAUSE)
				else
					report.step("karabiner_signature", STATE.fail, code == nil and "timeout"
						or failure_token(code) .. ":" .. (M.signature_cause(text) or "unclassified"))
				end
				local value
				if trusted then
					value = "accepted" .. (source and ":" .. source or "")
				elseif gatekeeper_code == nil then
					value = "timeout"
				elseif gatekeeper_code == 0 and accepted then
					value = "accepted:other_team"
				else
					value = "rejected:" .. (M.signature_cause(gatekeeper_text) or source or failure_token(gatekeeper_code))
				end
				report.step("karabiner_gatekeeper", trusted and STATE.pass or STATE.fail, value)
				finish()
			end
			ports.exec(CODESIGN, { "--verify", "--deep", "--strict", "--verbose=4", STOCK_APP }, COMMAND_TIMEOUT,
				function(code, output, errors)
					local text = tostring(output or "") .. "\n" .. tostring(errors or "")
					Logger.evidence(LOG, "Karabiner-Elements strict signature verification: exit=%s, %s", tostring(code),
						M.diagnostic_excerpt(text, STOCK_APP))
					ports.exec(SPCTL, { "--assess", "-vv", STOCK_APP }, COMMAND_TIMEOUT,
						function(gatekeeper_code, gatekeeper_output, gatekeeper_errors)
							local gatekeeper_text = tostring(gatekeeper_output or "") .. "\n" .. tostring(gatekeeper_errors or "")
							Logger.evidence(LOG, "Karabiner-Elements Gatekeeper assessment: exit=%s, %s",
								tostring(gatekeeper_code), M.diagnostic_excerpt(gatekeeper_text, STOCK_APP))
							record(code, text, gatekeeper_code, gatekeeper_text)
						end)
				end)
		end
		if not brew then
			report.step("brew_version", STATE.skip, "no_brew")
			report.step("karabiner_cask", STATE.skip, "no_brew")
			signature_stage()
			return
		end
		ports.exec(brew, { "--version" }, BREW_TIMEOUT, function(code, output)
			local version = code == 0 and M.parse_version(output) or nil
			report.step("brew_version", version and STATE.pass or STATE.fail, version or failure_token(code))
			-- Homebrew keeps each installed cask in its Caskroom folder. Reading it
			-- answers at once where `brew list --cask` outlived its bound on a Mac
			-- whose security agents slow every brew start (field run 2026-10-30
			-- 16:28, karabiner_cask fail:timeout); an absent cask is information.
			local caskroom = brew:match("^(.*)/bin/brew$") .. "/Caskroom/" .. KARABINER_CASK
			report.step("karabiner_cask", STATE.info, ports.path_exists(caskroom) and "installed" or "absent")
			signature_stage()
		end)
	end

	local function shortcuts_stage()
		if not ports.path_exists(SHORTCUTS) then
			report.step("shortcuts_cli", STATE.fail, "no")
			report.step("shortcuts_list", STATE.skip, "no_cli")
			report.step("shortcuts_refusal", STATE.skip, "no_cli")
			brew_stage()
			return
		end
		report.step("shortcuts_cli", STATE.pass, "yes")
		ports.exec(SHORTCUTS, { "list" }, COMMAND_TIMEOUT, function(code, output)
			report.step("shortcuts_list", code == 0 and STATE.pass or STATE.fail,
				code == 0 and count_lines(output) or failure_token(code))
			ports.exec(SHORTCUTS, { "run", M.ABSENT_SHORTCUT }, COMMAND_TIMEOUT, function(run_code)
				local refused = run_code ~= nil and run_code ~= 0
				report.step("shortcuts_refusal", refused and STATE.pass or STATE.fail,
					refused and "refused" or (run_code == nil and "timeout" or "unexpected_success"))
				brew_stage()
			end)
		end)
	end

	ports.timer_probe(M.TIMER_PROBE_SECONDS, function(late_ms)
		report.step("timer_late_ms", late_ms <= M.TIMER_LATE_MS and STATE.pass or STATE.fail, math.max(0, math.floor(late_ms)))
		shortcuts_stage()
	end)
end





-- ===================================
-- ===================================
-- ======= 5/ Login items scan =======
-- ===================================
-- ===================================

local SFLTOOL = "/usr/bin/sfltool"
local GREP = "/usr/bin/grep"
local PLUTIL = "/usr/bin/plutil"
local ID_TOOL = "/usr/bin/id"

--- Entries a family lists one by one; the counts above them cover all.
M.LOGIN_ITEMS_LISTED = 3

-- The dump can be long on a Mac with many apps.
local BTM_TIMEOUT = 20

-- Longest identifier a listed entry carries, so that "<id>:other:off" fits the report grammar.
local LISTED_ID_LENGTH = 36

--- True when text names the app or Hammerspoon.
--- @param text any Text.
--- @return boolean
local function mentions_ours(text)
	local lower = tostring(text or ""):lower()
	return lower:find("ergopti", 1, true) ~= nil or lower:find("hammerspoon", 1, true) ~= nil
end

--- Turns a `file://` address or a plain path into a path, undoing percent escapes.
--- @param value any Address or path.
--- @return string|nil path Absolute path, nil when there is none.
function M.decode_location(value)
	if type(value) ~= "string" then return nil end
	local path = value:gsub("^file://[^/]*", "")
	path = path:gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
	if path:sub(1, 1) ~= "/" then return nil end
	return path
end

--- Says whether a location belongs to the running application bundle.
--- @param location any Address or path of an entry.
--- @param app_path string|nil Path of the running application bundle.
--- @return string verdict "this", "other", or "unknown" when either side is not known.
function M.classify_copy(location, app_path)
	local path = M.decode_location(location)
	if not path or type(app_path) ~= "string" or app_path == "" then return "unknown" end
	local root = app_path:gsub("/+$", "")
	-- A trailing separator on the location still starts with the root
	if path == root or path:sub(1, #root + 1) == root .. "/" then return "this" end
	return "other"
end

--- Reads the entries of `sfltool dumpbtm` that concern the app or Hammerspoon.
---
--- Assumptions about the format (macOS 13 and later; written from knowledge of the
--- tool, not from a Mac in this session, and to be confirmed by the first real run):
--- * each user has a section headed `Records for UID <n>`;
--- * each entry starts with a line `#<n>:` and continues with `Key: value` lines;
--- * the keys used are `Name`, `Identifier` (often prefixed `<digit>.`), `URL`,
---   `Executable Path` and `Disposition`, a bracketed list that contains the word
---   `enabled` for an enabled entry.
--- An entry that does not match the assumptions is simply not listed; the check
--- then reports a count of zero rather than a guess.
--- @param output any Command output.
--- @param uid string|nil Current user id; other users' sections are ignored when given.
--- @return table entries { identifier, enabled (true, false or nil), location (string|nil) }.
function M.parse_btm(output, uid)
	local entries, current, section_ok = {}, nil, uid == nil
	local function close()
		if not current then return end
		local fields = current
		current = nil
		local text = (fields.name or "") .. " " .. (fields.identifier or "") .. " "
			.. (fields.url or "") .. " " .. (fields["executable path"] or "")
		if not mentions_ours(text) then return end
		local identifier = (fields.identifier or ""):gsub("^%d+%.", "")
		if identifier == "" then identifier = "unnamed" end
		local enabled
		if fields.disposition then
			enabled = fields.disposition:find("%f[%a]enabled%f[%A]") ~= nil
		end
		entries[#entries + 1] = {
			identifier = identifier,
			enabled = enabled,
			location = fields.url or fields["executable path"],
		}
	end
	for line in tostring(output or ""):gmatch("[^\r\n]+") do
		local section = line:match("Records for UID (%d+)")
		if section then
			close()
			section_ok = uid == nil or section == tostring(uid)
		elseif line:match("^%s*#%d+:%s*$") then
			close()
			if section_ok then current = {} end
		elseif current then
			local key, value = line:match("^%s*([%a ]+):%s*(.-)%s*$")
			if key then current[key:lower()] = value end
		end
	end
	close()
	return entries
end

--- Compacts one entry for a report value: `<identifier>:<this|other|unk>:<on|off|unk>`.
--- @param identifier string Bundle identifier or label.
--- @param verdict string Copy verdict.
--- @param enabled boolean|nil Whether the entry is enabled, nil when not known.
--- @return string value
local function listed_value(identifier, verdict, enabled)
	local state = enabled == nil and "unk" or (enabled and "on" or "off")
	local copy = verdict == "unknown" and "unk" or verdict
	return identifier:sub(1, LISTED_ID_LENGTH) .. ":" .. copy .. ":" .. state
end

--- Reports the counts of one family and lists its first entries.
--- @param report table Report.
--- @param prefix string Step prefix of the listed entries ("btm" or "agent").
--- @param counts string Step prefix of the counts ("btm" or "agents").
--- @param rows table Rows { identifier, verdict, enabled }.
local function report_family(report, prefix, counts, rows)
	local this_count, other_count = 0, 0
	for _, row in ipairs(rows) do
		if row.verdict == "this" then this_count = this_count + 1 end
		if row.verdict == "other" then other_count = other_count + 1 end
	end
	report.step(counts .. "_this_copy", STATE.info, this_count)
	report.step(counts .. "_other_copy", STATE.info, other_count)
	for index = 1, M.LOGIN_ITEMS_LISTED do
		local row = rows[index]
		if row then
			report.step(prefix .. "_item_" .. index, STATE.info, listed_value(row.identifier, row.verdict, row.enabled))
		end
	end
end

--- Applies `step` to each item in order, then `done`.
--- @param items table Array.
--- @param step function fn(item, next).
--- @param done function fn().
local function each_in_turn(items, step, done)
	local function run(index)
		if index > #items then return done() end
		step(items[index], function() run(index + 1) end)
	end
	run(1)
end

--- Trims a command output to one value.
--- @param text any Output.
--- @return string value
local function trimmed(text)
	return TextUtils.trim(tostring(text or ""))
end

--- Reads a launch agent's label and program with plutil.
--- @param ports table Ports.
--- @param file string Property list path (never reported).
--- @param callback function fn(label|nil, program|nil).
local function read_agent(ports, file, callback)
	ports.exec(PLUTIL, { "-extract", "Label", "raw", "-o", "-", "--", file }, COMMAND_TIMEOUT, function(code, label)
		local text = code == 0 and trimmed(label) or nil
		ports.exec(PLUTIL, { "-extract", "ProgramArguments.0", "raw", "-o", "-", "--", file }, COMMAND_TIMEOUT,
			function(args_code, program)
				if args_code == 0 then return callback(text, trimmed(program)) end
				ports.exec(PLUTIL, { "-extract", "Program", "raw", "-o", "-", "--", file }, COMMAND_TIMEOUT,
					function(program_code, plain)
						callback(text, program_code == 0 and trimmed(plain) or nil)
					end)
			end)
	end)
end

--- Finds the launch agent files that mention the app or Hammerspoon.
--- @param ports table Ports.
--- @param callback function fn(files) with the paths found; never reported.
local function find_agent_files(ports, callback)
	local home = ports.home()
	local directories = { "/Library/LaunchAgents" }
	if home then table.insert(directories, 1, home .. "/Library/LaunchAgents") end
	local files = {}
	each_in_turn(directories, function(directory, next_directory)
		if not ports.path_exists(directory) then return next_directory() end
		ports.exec(GREP, { "-rlisaE", "--", "ergopti|hammerspoon", directory }, COMMAND_TIMEOUT, function(code, output)
			if code == 0 then
				for file in tostring(output):gmatch("[^\r\n]+") do files[#files + 1] = file end
			end
			next_directory()
		end)
	end, function() callback(files) end)
end

--- What starts the app or Hammerspoon at login. Read-only: nothing is removed,
--- written or unregistered. It names states, bundle identifiers and labels, and
--- counts entries as belonging to the running copy or to another one.
function M.login_items(ports, report, finish)
	local app_path = ports.app_path()
	report.step("this_copy_known", STATE.info, yes_no(app_path ~= nil))
	-- What an ad hoc build did with its guardian registrations in this
	-- lifecycle (RemapGuardianRegistrationNote), with that registration's own
	-- answer. A refused removal leaves a Background Items record whose spawn
	-- macOS kills (field runs 2026-10-30 and 2026-10-31); a legacy-only
	-- registration that is not ready leaves remapping without a guardian.
	local note, status = ports.guardian_registration_note()
	local failed = note == "developer_adhoc_reset_refused"
		or (note == "developer_adhoc_legacy_only" and status ~= "ready")
	report.step("guardian_registration", failed and STATE.fail or STATE.info,
		(note or "no_reset") .. ":" .. (status or "unknown"))

	local function agents_stage()
		find_agent_files(ports, function(files)
			local rows = {}
			each_in_turn(files, function(file, next_file)
				read_agent(ports, file, function(label, program)
					rows[#rows + 1] = {
						identifier = (label and label ~= "") and label or "unnamed",
						verdict = M.classify_copy(program, app_path),
					}
					next_file()
				end)
			end, function()
				report_family(report, "agent", "agents", rows)
				finish()
			end)
		end)
	end

	local function btm_stage()
		if not ports.path_exists(SFLTOOL) then
			report.step("btm_state", STATE.skip, "no_tool")
			return agents_stage()
		end
		ports.exec(ID_TOOL, { "-u" }, COMMAND_TIMEOUT, function(id_code, id_output)
			local uid = id_code == 0 and tostring(id_output):match("^%s*(%d+)%s*$") or nil
			ports.exec(SFLTOOL, { "dumpbtm" }, BTM_TIMEOUT, function(code, output)
				if code ~= 0 then
					report.step("btm_state", STATE.info, code == nil and "timeout" or "unreadable")
					return agents_stage()
				end
				local rows = {}
				for _, entry in ipairs(M.parse_btm(output, uid)) do
					rows[#rows + 1] = {
						identifier = entry.identifier,
						enabled = entry.enabled,
						verdict = M.classify_copy(entry.location, app_path),
					}
				end
				report.step("btm_state", STATE.info, uid and "readable" or "readable_all_users")
				report_family(report, "btm", "btm", rows)
				agents_stage()
			end)
		end)
	end

	ports.login_startup_status(function(state)
		report.step("main_app_login_item", STATE.info, state or "unreadable")
		btm_stage()
	end)
end

--- The composed layout: installs the shipped check composition through the
--- composer's real path, verifies it, asks the system whether it is enabled and
--- removes it again (a user's own composition is only read). The steps are the
--- shared ones (common/layouts/engine/composer/check_core.lua).
function M.composer(ports, report, finish)
	local env = ports.composer_env()
	if not env then
		report.step("composer_fixture", STATE.fail, "unusable")
		finish()
		return
	end
	require("layouts.engine.composer.check_core").run(env, report, finish)
end

-- The checks only the developer field run asks for (diagnostics/data/field_run.json)
local Probes = require("diagnostics.engine.field_check.probes")
local LayoutRows = require("diagnostics.engine.field_check.layout_rows")
local LocalServerProbe = require("diagnostics.engine.field_check.local_servers")
local Session = require("diagnostics.engine.field_check.session")
local PacFallback = require("diagnostics.engine.field_check.pac_fallback")

--- Check identity → definition(ports, report, finish), as run by infra.field_check.
M.checks = {
	network = M.network,
	lease = M.lease,
	owned_runtime = M.owned_runtime,
	owned_install = require("diagnostics.engine.field_check.owned_activation").install,
	owned_start = require("diagnostics.engine.field_check.owned_activation").start,
	owned_pause = require("diagnostics.engine.field_check.owned_activation").pause,
	key_accounting = M.key_accounting,
	toolchain = M.toolchain,
	login_items = M.login_items,
	composer = M.composer,
	permissions = Probes.permissions,
	event_taps = Probes.event_taps,
	input_sources = Probes.input_sources,
	storage = Probes.storage,
	launcher_roles = Probes.launcher_roles,
	network_hosts = Probes.network_hosts,
	ollama_blob_host = Probes.ollama_blob_host,
	app_health = Probes.app_health,
	ai_local = Probes.ai_local,
	menu_build = Probes.menu_build,
	typing_selftest = Probes.typing_selftest,
	capslock_chord = Probes.capslock_chord,
	gesture_frames = Probes.gesture_frames,
	hotstring_roundtrip = Probes.hotstring_roundtrip,
	prediction_tooltip = Probes.prediction_tooltip,
	layout_rows = LayoutRows.layout_rows,
	local_servers = LocalServerProbe.local_servers,
	boot_cost = Session.boot_cost,
	idle_cost = Session.idle_cost,
	fifo_safety = Session.fifo_safety,
	slow_lines = Session.slow_lines,
	log_signals = require("diagnostics.engine.field_check.log_signals").log_signals,
	pac_fallback = PacFallback.pac_fallback,
	apple_shortcuts = require("diagnostics.engine.field_check.apple_shortcuts").apple_shortcuts,
	tap_hold_thresholds = require("diagnostics.engine.field_check.tap_hold_thresholds").tap_hold_thresholds,
	tap_copy = require("diagnostics.engine.field_check.tap_copy").tap_copy,
	raw_telemetry = require("diagnostics.engine.field_check.raw_telemetry").raw_telemetry,
	physical_shortcuts = require("diagnostics.engine.field_check.physical_shortcuts").physical_shortcuts,
	engine_icon = require("diagnostics.engine.field_check.engine_icon").engine_icon,
}

--- The Debug menu checks the field run does not ask for, each with the
--- automatic check it runs instead: the menu's key accounting waits for a
--- person to type, the field run's types into its own scratch field.
M.FIELD_RUN_SUBSTITUTES = { key_accounting = "typing_selftest" }

return M
