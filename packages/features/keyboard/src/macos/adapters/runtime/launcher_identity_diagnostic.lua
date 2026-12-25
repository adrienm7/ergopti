--- keyboard/adapters/runtime/launcher_identity_diagnostic.lua

--- ==============================================================================
--- MODULE: Launcher Identity Diagnostic
--- DESCRIPTION:
--- Collects, from the app itself, why the signed launcher may be refused as
--- the owned runtime's publisher, so nobody has to type codesign, xattr or ls
--- in a Terminal (field report 2026-12-20: a CI-signed app in ~/Applications
--- was refused, and the maintainer runs no manual diagnostics).
---
--- FEATURES & RATIONALE:
--- 1. Same Facts As The Proof: OwnedRuntimePublisherIdentity checks the bundle's
---    location (a translocated copy is refused), its strict signature, its
---    identifier and certificate leaf, the bundle's own custody (no group or
---    other write, no ACL) and, above it, folders whose ACL may only deny. This
---    module reads each of those with the system tools: `codesign --verify
---    --strict --deep`, `codesign -dr -`, `xattr -p com.apple.quarantine` and
---    `ls -lde` of every folder from / to the bundle.
--- 2. One Paired Block: the start line, one line per fact and the outcome line
---    share the central logger's `launcher_identity` tag; the field report
---    attaches the log, and its step value is the compact verdict.
--- 3. No User Path: the home folder reads `~`, an owner reads `self`, `root`
---    or `other`, and no certificate subject or account name is logged.
--- 4. Read-Only And Asynchronous: four commands through the field check
---    runner, never a change, never a wait on the main thread, once per launch
---    on a refusal and again on each field check.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")
local Timings = require("core.timing.engine.timings")
local Custody = require("keyboard.adapters.runtime.custody_diagnostic")

local LOG = "launcher_identity"

--- Seconds each command may take before it is retired.
M.TIMEOUT_S = Timings.sec("adapters", "launcher_identity_probe_timeout_ms")

local CODESIGN = "/usr/bin/codesign"
local XATTR = "/usr/bin/xattr"
local LS = "/bin/ls"
local QUARANTINE = require("core.text.engine.identifiers").macos_host.quarantine_attribute

local _ran = false

-- The field report's short spelling of each location.
local SHORT_LOCATION = { translocated = "trans", applications = "apps", user_applications = "user_apps", other = "other" }

local function exec(...) return require("diagnostics.adapters.field_check_ports").exec(...) end

--- The bundle of a launcher executable path.
--- @param executable any `<bundle>.app/Contents/MacOS/<name>`.
--- @return string|nil bundle
function M.bundle_of(executable)
	return type(executable) == "string" and executable:match("^(/.-%.app)/Contents/") or nil
end

--- Where the bundle runs from: the same classes the launcher tells apart.
--- @param bundle string Absolute bundle path.
--- @param home string|nil The account's home folder.
--- @return string location translocated, applications, user_applications or other.
function M.location(bundle, home)
	if bundle:find("/AppTranslocation/", 1, true) then return "translocated" end
	if bundle:match("^/Applications/[^/]+%.app$") then return "applications" end
	if type(home) == "string" and home ~= "" and bundle:sub(1, #home + 14) == home .. "/Applications/"
		and not bundle:sub(#home + 15):find("/", 1, true) then
		return "user_applications"
	end
	return "other"
end

--- The bundle path as the log shows it: the home folder reads `~`.
--- @param bundle string
--- @param home string|nil
--- @return string
function M.shown(bundle, home)
	if type(home) == "string" and home ~= "" and bundle:sub(1, #home + 1) == home .. "/" then
		return "~" .. bundle:sub(#home + 1)
	end
	return bundle
end

--- The first line of a command's error output, without the bundle path.
--- @param text any
--- @param bundle string
--- @return string|nil
local function first_line(text, bundle)
	local line = tostring(text or ""):match("[^\n]+")
	if not line then return nil end
	local start, stop = line:find(bundle, 1, true)
	if start then line = line:sub(1, start - 1) .. "<bundle>" .. line:sub(stop + 1) end
	return line
end

--- Reads `codesign -dr - --verbose=2`: the identifier, an ad hoc signature and the
--- certificate hash the designated requirement names.
--- @param text string Its stdout and stderr together.
--- @return table signing { identifier, adhoc, leaf, anchor } (anchor: leaf or root).
function M.parse_signing(text)
	text = tostring(text or "")
	local anchor, hash = text:match("certificate (%a+) = H\"(%x+)\"")
	return {
		identifier = text:match("Identifier=(%S+)"),
		adhoc = text:find("Signature=adhoc", 1, true) ~= nil or text:find("flags=0x2%(adhoc%)") ~= nil,
		leaf = hash and hash:lower() or nil,
		anchor = anchor,
	}
end

--- The custody of each listed folder, by the launcher's own rules: the bundle needs
--- no group or other write and no ACL; a folder above it may carry only deny entries.
--- @param listing string `ls -lde` of the anchors, the bundle last.
--- @param user string|nil The account name, to read its owner as `self`.
--- @return table custody { bundle = { mode, owner, acl }, refused_above = { names }, deny_only_above = count }
function M.custody(listing, user)
	local entries = Custody.parse_listing(listing)
	local result = { refused_above = {}, deny_only_above = 0 }
	for index, entry in ipairs(entries) do
		local owner = entry.owner == "root" and "root" or (entry.owner == user and "self" or "other")
		if index == #entries then
			result.bundle = { mode = entry.mode, owner = owner, acl = #entry.acl,
				writable = entry.mode:sub(6, 6) == "w" or entry.mode:sub(9, 9) == "w" }
		elseif #entry.acl > 0 then
			local allows = false
			for _, rule in ipairs(entry.acl) do
				if rule:find(" allow ", 1, true) then allows = true end
			end
			if allows then result.refused_above[#result.refused_above + 1] = entry.name
			else result.deny_only_above = result.deny_only_above + 1 end
		end
	end
	return result
end

--- The compact field report value of a collected result: at most 48 characters of
--- `[%w_.:+-]` (diagnostics/engine/field_check/report.lua), e.g.
--- `user_apps:v0:leaf:q0:bundle_ok:acl_deny`.
--- @param result table collect's result.
--- @return string value
function M.verdict(result)
	local bundle = result.custody.bundle
	local custody = bundle == nil and "unlisted" or ((bundle.writable or bundle.acl > 0) and "ko" or "ok")
	local above = #result.custody.refused_above > 0 and "allow" or (result.custody.deny_only_above > 0 and "deny" or "none")
	return table.concat({
		SHORT_LOCATION[result.location],
		"v" .. tostring(result.verify_code),
		result.signing.adhoc and "adhoc" or (result.signing.leaf and "leaf" or "none"),
		"q" .. (result.quarantine and "1" or "0"),
		"bundle_" .. custody,
		"acl_" .. above,
	}, ":")
end

--- Runs the four read-only commands.
--- @param exec_fn function fn(executable, args, timeout_s, callback(code, stdout, stderr)).
--- @param bundle string Absolute bundle path.
--- @param facts table { home, user }.
--- @param callback function fn(result).
function M.collect(exec_fn, bundle, facts, callback)
	assert(type(bundle) == "string" and bundle:sub(1, 1) == "/", "bundle must be absolute")
	exec_fn(CODESIGN, { "--verify", "--strict", "--deep", bundle }, M.TIMEOUT_S, function(verify_code, verify_out, verify_err)
		exec_fn(CODESIGN, { "-dr", "-", "--verbose=2", bundle }, M.TIMEOUT_S, function(_, sign_out, sign_err)
			exec_fn(XATTR, { "-p", QUARANTINE, bundle }, M.TIMEOUT_S, function(xattr_code)
				local args = { "-lde" }
				for _, path in ipairs(Custody.anchors(bundle)) do args[#args + 1] = path end
				exec_fn(LS, args, M.TIMEOUT_S, function(_, listing)
					callback({
						bundle = M.shown(bundle, facts.home),
						location = M.location(bundle, facts.home),
						verify_code = verify_code == nil and "timeout" or verify_code,
						verify_error = first_line(tostring(verify_err or "") .. tostring(verify_out or ""), bundle),
						signing = M.parse_signing(tostring(sign_out or "") .. "\n" .. tostring(sign_err or "")),
						quarantine = xattr_code == 0,
						custody = M.custody(listing, facts.user),
					})
				end)
			end)
		end)
	end)
end

--- Writes a collected result as one paired block.
--- @param result table collect's result.
--- @param guard string|nil The launcher's refusal token, when one is known.
function M.log_result(result, guard)
	local bundle = result.custody.bundle
	Logger.info(LOG, "Bundle: %s (%s).", result.bundle, result.location)
	Logger.info(LOG, "Strict deep verification: status %s%s.", tostring(result.verify_code),
		result.verify_error and (", " .. result.verify_error) or "")
	Logger.info(LOG, "Signing: identifier %s, %s, certificate %s %s.", tostring(result.signing.identifier),
		result.signing.adhoc and "ad hoc" or "not ad hoc", tostring(result.signing.anchor), tostring(result.signing.leaf))
	Logger.info(LOG, "Quarantine attribute: %s.", result.quarantine and "present" or "absent")
	if bundle then
		Logger.info(LOG, "Bundle custody: %s, owner %s, %d ACL entr%s.", bundle.mode, bundle.owner, bundle.acl,
			bundle.acl == 1 and "y" or "ies")
	else
		Logger.warn(LOG, "Bundle custody: the folder listing named no bundle.")
	end
	Logger.info(LOG, "Folders above: %d with a deny-only ACL, %d with an allow entry%s.", result.custody.deny_only_above,
		#result.custody.refused_above,
		#result.custody.refused_above > 0 and (" (" .. table.concat(result.custody.refused_above, ", ") .. ")") or "")
	Logger.success(LOG, "Launcher identity facts collected (guard %s): %s.", tostring(guard or "not refused"), M.verdict(result))
end

--- Collects and logs the facts, start and outcome paired.
--- @param exec_fn function The command runner (collect's exec).
--- @param bundle string Absolute bundle path.
--- @param facts table { home, user }.
--- @param guard string|nil The launcher's refusal token.
--- @param on_done function|nil fn(result).
function M.diagnose(exec_fn, bundle, facts, guard, on_done)
	Logger.start(LOG, "Collecting the launcher identity facts (guard %s)…", tostring(guard or "not refused"))
	M.collect(exec_fn, bundle, facts, function(result)
		M.log_result(result, guard)
		if on_done then on_done(result) end
	end)
end

--- The running account's facts the classification needs.
--- @return table facts { home, user }
function M.account()
	return { home = os.getenv("HOME"), user = os.getenv("USER") }
end

--- Logs the launcher identity facts once per launch, after a refusal.
--- @param guard string|nil The launcher's refusal token (nil for a capture refusal, which names none).
--- @return boolean started False when it already ran this launch or no launcher resolves.
function M.run_once(guard)
	if _ran then return false end
	local bundle = M.bundle_of((require("keyboard.adapters.karabiner.lease_helper").resolve()))
	if not bundle then
		Logger.warn(LOG, "Launcher identity facts not collected: no launcher bundle resolves.")
		return false
	end
	_ran = true
	M.diagnose(exec, bundle, M.account(), guard)
	return true
end

--- Clears the once-per-launch guard (tests only).
function M._reset() _ran = false end

return M
