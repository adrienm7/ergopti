--- updater/adapters/update_launcher.lua

--- ==============================================================================
--- MODULE: Native Update Launcher
--- DESCRIPTION:
--- Sends the embedded Hammerspoon menu commands to the outer ErgoptiPlus app.
--- The launcher-owned Sparkle controller verifies, downloads and installs; it
--- schedules no check (the Lua driver owns the cadence, updater/engine/
--- auto_check.lua). These commands only tell it which channel's feed to read
--- and when to check.
---
--- FEATURES & RATIONALE:
--- 1. Exact commands under COMMAND_ROOT: check/<channel> (select the
---    channel, then check, and let Sparkle offer what it finds),
---    install/<channel>/<tag>/<token> (the same check, but the user already
---    chose that release: Sparkle installs it with no second prompt, and
---    offers any other release it finds instead) and channel/<channel>
---    (select it for the next check).
---    Any process may open the scheme, so the install carries this launch's
---    consent token, which the launcher gave only this process
---    (CONSENT_TOKEN_ENVIRONMENT); without it the launcher lets Sparkle ask.
---    The launcher accepts only channel ids of the shared registry and release
---    tags; this adapter refuses anything else.
--- 2. Visible failure: a refused check surfaces a dialog (or a notification
---    when the dialog itself fails), never silence.
--- ==============================================================================

local M = {}

local hs     = hs
local Logger = require("core.logger.engine.logger")
local dialog = require("core.ui.engine.dialog_util")
local i18n   = require("core.i18n.engine.i18n")
local Notifier = require("platform.focus.application_notifier")
local ErrorDescription = require("diagnostics.engine.reports.error_description")

local LOG = "update_launcher"
local COMMAND_ROOT = "ergoptiplus://updater/"
local CHANNEL_ID_PATTERN = "^[a-z][a-z0-9_]*$"
-- Mirrors UpdaterCommandRouter.isReleaseTag: "v", a digit, then only URL-safe
-- release characters, so the tag travels as one exact path component.
local RELEASE_TAG_PATTERN = "^v%d[%w%.%-]*$"
-- Set by the launcher for this process only (launcherChildEnvironment);
-- core/lifecycle/engine/launcher_environment.lua keeps it from helpers.
local CONSENT_TOKEN_ENVIRONMENT = require("core.text._generated.identifiers").macos_host.update_consent_token_env

--- Whether a value is a release tag the launcher's install command accepts.
--- @param tag any
--- @return boolean
local function is_release_tag(tag)
	-- [adapters] release_tag_characters, the bound the launcher applies too.
	local max_length = require("core.timing.engine.timings").count("adapters", "release_tag_characters")
	return type(tag) == "string" and #tag <= max_length and tag:match(RELEASE_TAG_PATTERN) ~= nil
end

--- Returns the launcher's update consent token, or nil when it is absent or malformed.
--- @return string|nil token
local function consent_token()
	-- [adapters] update_consent_token_characters, the length the launcher draws.
	local length = require("core.timing.engine.timings").count("adapters", "update_consent_token_characters")
	local token = os.getenv(CONSENT_TOKEN_ENVIRONMENT)
	if type(token) ~= "string" or #token ~= length or token:match("^[0-9a-f]+$") == nil then return nil end
	return token
end

--- Builds one exact command URL, or nil for a value that is no channel id.
--- @param verb string "check", "install" or "channel".
--- @param channel any Registry channel id.
--- @return string|nil url
local function command_url(verb, channel)
	if type(channel) ~= "string" or not channel:match(CHANNEL_ID_PATTERN) then return nil end
	local ok, entry = pcall(function() return require("updater.engine").channels().channel(channel) end)
	if not ok or type(entry) ~= "table" then return nil end
	return COMMAND_ROOT .. verb .. "/" .. channel
end

--- Opens one command URL through Launch Services.
--- @param url string
--- @return boolean accepted
--- @return string|nil reason
local function open_command(url)
	local ok, accepted_or_error = pcall(function()
		return hs.urlevent.openURL(url)
	end)
	if ok and accepted_or_error == true then return true, nil end
	return false, ok and "Launch Services refused the URL" or ErrorDescription.describe(accepted_or_error)
end

--- Opens a page of the repository in the browser. A refusal is logged with the
--- address, so the user can still reach it.
--- @param url string
--- @return boolean opened
function M.open_page(url)
	local opened, reason = open_command(url)
	if not opened then Logger.error(LOG, "The page %s could not be opened: %s.", tostring(url), tostring(reason)) end
	return opened
end

--- Shows a refused update command: a dialog, or a notification when the
--- dialog itself fails, never silence.
--- @param reason string|nil
local function report_refused(reason)
	Logger.error(LOG, "Native Sparkle update command failed: %s.", tostring(reason))
	local title = i18n.get("common.error_title")
	-- Only the request failed: nothing was downloaded or installed yet.
	local message = i18n.get("updater.check_request_failed")
	local dialog_ok, button = pcall(dialog.block_alert, title, message, i18n.get("button.ok"))
	if not dialog_ok or type(button) ~= "string" or button == "" then
		local notified, accepted = pcall(Notifier.send, title, { body = message, kind = "error" })
		if not notified or accepted ~= true then
			Logger.error(LOG, "The update-check failure notification could not be delivered.")
		end
	end
end

--- Asks the running native launcher to check the channel's feed with Sparkle's UI.
--- Sparkle offers what it finds: the user decides in its prompt.
--- @param channel string Registry channel id the check reads.
--- @return boolean sent True only when Launch Services accepted the command.
function M.request_check(channel)
	Logger.start(LOG, "Requesting a native Sparkle update check (channel=%s).", tostring(channel))
	local url = command_url("check", channel)
	local sent, reason = false, "the channel is not a registry id"
	if url then sent, reason = open_command(url) end
	if sent then
		Logger.success(LOG, "Native Sparkle update check requested.")
		return true
	end
	report_refused(reason)
	return false
end

--- Asks the running native launcher to install one release the user chose.
--- The click that names the release is the decision: Sparkle installs that
--- exact version with no second prompt, showing only its progress. Should the
--- feed hold another version, Sparkle offers it with its usual prompt.
--- @param channel string Registry channel id the release belongs to.
--- @param tag string Release tag the user chose, e.g. "v1.2.1-dev.7".
--- @return boolean sent True only when Launch Services accepted the command.
function M.request_install(channel, tag)
	Logger.start(LOG, "Requesting a native Sparkle install of %s (channel=%s).", tostring(tag), tostring(channel))
	local url = command_url("install", channel)
	local sent, reason = false, "the channel is not a registry id"
	if url and not is_release_tag(tag) then
		url, reason = nil, "the tag is not a release tag"
	end
	local token = url and consent_token()
	if url and not token then
		url, reason = nil, "the launcher gave no update consent token"
	end
	-- The token is a credential: it travels in the URL only, never in a log line.
	if url then sent, reason = open_command(url .. "/" .. tag .. "/" .. token) end
	if sent then
		Logger.success(LOG, "Native Sparkle install of %s requested.", tag)
		return true
	end
	report_refused(reason)
	return false
end

--- Tells the native launcher which channel Sparkle's next check reads.
--- @param channel string Registry channel id.
--- @return boolean sent True only when Launch Services accepted the command.
function M.select_channel(channel)
	local url = command_url("channel", channel)
	if not url then
		Logger.error(LOG, "Refused to send a channel that is not a registry id to the launcher.")
		return false
	end
	local sent, reason = open_command(url)
	if not sent then
		Logger.error(LOG, "The launcher did not receive the update channel '%s': %s.", channel, tostring(reason))
		return false
	end
	Logger.info(LOG, "Launcher update channel set to '%s'.", channel)
	return true
end

return M
