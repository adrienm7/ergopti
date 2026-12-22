--- updater/engine/init.lua

--- ==============================================================================
--- MODULE: Packaged Update Identity
--- DESCRIPTION:
--- Exposes the installed build's channel, the launcher version, the build
--- identity (kind, version and commit), the releases page, the shared
--- update-channel registry used by the About menu, and whether a release
--- carries the macOS archives (the update checks skip one that does not). The automatic checks are
--- updater/engine/auto_check.lua's; the outer launcher's Sparkle controller
--- owns download progress, signature verification, installation, and
--- relaunch. This identity facade performs no update I/O.
--- ==============================================================================

local M = {}

local hs         = hs
local Identifiers = require("core.text.engine.identifiers")
local Logger     = require("core.logger.engine.logger")
local Paths      = require("core.fs.engine.paths")
local FileSystem = require("core.fs.adapters.file_system")
local JsonCodec  = require("core.fs.adapters.json_codec")
local Channels   = require("updater.engine.channels")
local Archives   = require("updater.engine.release_assets")
local Parser     = require("updater.engine.release_parser")
local MinimumSystem = require("updater.engine.minimum_system")
local VersionLabel = require("updater.engine.version_label")
local Snapshot   = require("diagnostics.engine.snapshot")
local DevSource  = require("core.lifecycle.engine.dev_source")

local LOG = "updater"
local BUNDLED_ID = Identifiers.bundle_ids.hammerspoon
local DEFAULT_GITHUB = { owner = "adrienm7", repo = "ergopti" }

--- Reads the shared updater defaults once.
--- @return table|nil defaults The decoded defaults, or nil when unreadable.
local function load_defaults()
	local defaults_path = Paths.shared("updater/data/defaults.json")
	if type(defaults_path) ~= "string" or defaults_path == "" then return nil end
	local raw = FileSystem.read(defaults_path)
	if not raw then return nil end
	local ok, parsed = pcall(JsonCodec.decode, raw)
	return ok and type(parsed) == "table" and parsed or nil
end

--- Loads the shared repository identity without introducing a second update
--- engine. Missing or invalid generated data remains visible in the log.
--- @param defaults table|nil The decoded shared updater defaults.
--- @return table github Repository owner and name.
local function load_github_identity(defaults)
	if type(defaults) == "table" and type(defaults.github) == "table" then
		local owner = defaults.github.owner
		local repo = defaults.github.repo
		if type(owner) == "string" and owner ~= ""
			and type(repo) == "string" and repo ~= "" then
			return { owner = owner, repo = repo }
		end
	end
	Logger.warn(LOG, "Updater repository defaults unavailable; using the packaged identity.")
	return DEFAULT_GITHUB
end

--- Loads the shared update-channel registry. It has no fallback: a guessed
--- channel list could point the launcher at another channel's feed.
--- @return table registry updater.channels interpreter.
local function load_channel_registry()
	return Channels.load_shared(Paths.shared("updater/data/channels.json"), FileSystem.read, JsonCodec.decode)
end

local defaults = load_defaults()
local github = load_github_identity(defaults)
local channels = load_channel_registry()
local launcher_version = (function()
	local ok, value = pcall(os.getenv, "ERGOPTI_LAUNCHER_VERSION")
	if ok and type(value) == "string" and value ~= "" then return value end
	return nil
end)()

M.GH_OWNER = github.owner
M.GH_REPO = github.repo

--- Reports whether Lua is running outside the packaged nested Hammerspoon app.
--- A developer app (core/lifecycle/engine/dev_source.lua) runs in that app but from a clone: it
--- is a source run, so its update checks, installs and uninstall stay off.
--- Raises when the developer root does not name the running driver.
--- @return boolean local_source
function M.is_local_source()
	if DevSource.is_active() then return true end
	local info = hs.processInfo
	if not info then return true end
	return (info.bundleID or "") ~= BUNDLED_ID
end

--- Returns the outer launcher version injected into the nested process.
--- The launcher sends "<CFBundleShortVersionString>+<CFBundleVersion>", and the
--- second part is the CI run number Sparkle orders builds by. Shown to the user
--- it read as a second release id ("0.0.0-dev.131+543"), so it is dropped here.
--- @return string version
function M.current_version()
	if M.is_local_source() then return "local" end
	if not launcher_version then return "local" end
	return (launcher_version:gsub("%+.*$", ""))
end

--- Returns the shared update-channel registry (updater.channels interpreter).
--- @return table registry
function M.channels()
	return channels
end

-- The macOS archive names a release must carry, resolved on first use from the
-- shared archive policy (release_install.macos_archives).
local archive_names = nil

--- Whether one release object of the API list carries a macOS archive (the
--- tar.xz or zip bundle the installer and the appcast install from). A release
--- published by hand for another OS only carries none: the update checks skip
--- it and offer the newest release macOS can install. Raises when the shared
--- archive policy is refused: without it no release could be judged.
--- @param chunk string Raw release object JSON.
--- @return boolean
function M.release_carries_platform(chunk)
	if archive_names == nil then
		local identity, reason = Archives.resolve(defaults)
		if not identity then error("the shared release archive policy refused: " .. tostring(reason), 0) end
		local names = {}
		for index, archive in ipairs(identity.archives) do names[index] = archive.name end
		archive_names = names
	end
	if type(chunk) ~= "string" then return false end
	for _, name in ipairs(archive_names) do
		if Parser.parse_asset_url(chunk, name) ~= "" then return true end
	end
	return false
end

--- The running macOS version, or nil when the host does not tell it.
--- @return string|nil version E.g. "12.3.1".
function M.system_version()
	local ok, version = pcall(hs.host.operatingSystemVersion)
	if not ok or type(version) ~= "table" or type(version.major) ~= "number" then
		Logger.warn(LOG, "The macOS version is unreadable: no release is withheld for its minimum system.")
		return nil
	end
	return string.format("%d.%d.%d", version.major, version.minor or 0, version.patch or 0)
end

--- Why this Mac cannot run a release, from the minimum system its notes state.
--- @param notes any The release's notes.
--- @return table|nil refusal updater.engine.minimum_system refusal(), or nil.
function M.system_refusal(notes)
	return MinimumSystem.refusal(notes, MinimumSystem.MACOS, M.system_version())
end

--- Returns the channel of the running build: the registry channel that owns
--- the launcher version, or the unreleased-build channel for a source run.
--- @return string channel Registry channel id.
function M.installed_channel()
	if M.is_local_source() then return channels.unreleased_build_channel end
	return channels.channel_for_tag(M.current_version()) or channels.unreleased_build_channel
end

--- Returns the public releases page used by the About menu.
--- @return string url
function M.releases_page_url()
	return string.format("https://%s/%s/%s/releases", Identifiers.hosts.github, M.GH_OWNER, M.GH_REPO)
end

--- Resolves the build identity the About menu's version row names: a stamped
--- release (a launcher version) or a local build, and the commit it was built
--- from. The commit comes from the one resolver behind the diagnostics
--- (infra/diagnostic_snapshot.resolve_commit): the package build stamp, else
--- the checkout's .git read as files, never a spawned git. When neither tells,
--- that resolver logs a WARNING with the reason and the commit stays empty; a
--- resolver that raises is logged as an ERROR and read the same way, so the
--- About submenu it heads is still drawn.
--- @param commit_opts table|nil Forwarded to resolve_commit, for tests.
--- @return table identity { kind, version, commit }: commit is "" when unknown.
function M.resolve_build_identity(commit_opts)
	local version = M.current_version()
	local is_local = M.is_local_source() or version == "local"
	local kind = is_local and VersionLabel.KIND_LOCAL or VersionLabel.KIND_RELEASE
	local ok, commit, source = pcall(function()
		return require("diagnostics.engine.reports.snapshot").resolve_commit(commit_opts)
	end)
	if not ok then
		Logger.error(LOG, "Build commit resolution raised: %s.", tostring(commit))
		commit, source = "", Snapshot.COMMIT_SOURCE_UNKNOWN
	end
	if source == Snapshot.COMMIT_SOURCE_UNKNOWN then commit = "" end
	-- Names where the commit was read from: « (source build) » read as a
	-- developer build on a CI release (field report 2026-12-18).
	Logger.info(LOG, "Build identity: %s build %s, commit %s (commit read from: %s).", kind,
		is_local and "from source" or version, commit ~= "" and commit or Snapshot.UNKNOWN, source)
	return { kind = kind, version = is_local and "" or version, commit = commit }
end

-- Resolved once per Lua state: the commit a running driver was built from
-- cannot change under it, and the menu reads it on every rebuild.
local _build_identity = nil

--- The build identity, resolved on first use (the boot-time menu build).
--- @return table identity { kind, version, commit }
function M.build_identity()
	if _build_identity == nil then _build_identity = M.resolve_build_identity() end
	return _build_identity
end

--- The document that lists every host the application contacts.
--- @return string url As the installed version shipped it.
function M.network_document_url()
	local RepositoryUrl = require("updater.engine.repository_url")
	return RepositoryUrl.document_url(M.GH_OWNER, M.GH_REPO, M.build_identity(), RepositoryUrl.NETWORK_DOCUMENT)
end

return M
