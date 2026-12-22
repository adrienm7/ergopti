--- core/ui/ui/webkit_host.lua
---
--- Pure logic for the WebKit2GTK host bridge — path resolution, HTML asset
--- inlining, i18n locale injection, and bridge handler registry.
---
--- The actual GTK/WebKit2 calls (gtk_init, webkit_web_view_new, etc.) are
--- NOT in this module — they live in the native entry point (ergopti.lua)
--- which calls these pure functions to resolve paths and build HTML.
---
--- This file was Item 23 of the Linux port (Palier 4).
---
--- BRIDGE HANDLER REGISTRY:
--- Each bridge name from host_bridge.js must be registered with
--- webkit_user_content_manager_register_script_message_handler() before
--- loading the webview. This module exports the canonical registry.

local M = {}

-- pcall, not a hard require: this module is read by tests and tooling that load
-- it before the driver's own package.path is set, and a missing logger must cost
-- a diagnostic rather than the whole webview layer.
local Logger
local ok_logger, logger_mod = pcall(require, "core.logger.engine.shim")
if ok_logger and type(logger_mod) == "table" then
	Logger = logger_mod
else
	local function noop() end
	Logger = { error = noop, warn = noop, info = noop, debug = noop }
end

local LOG = "core.ui.ui.webkit_host"

-- ============================================================================
-- 1. Bridge handler registry (mirrors host_bridge.js contract)
-- ============================================================================

--- The one native capability owned by each shared UI page.
---
--- WebKit exposes every registered script-message handler directly to page
--- JavaScript. Registering the global bridge catalogue on every window therefore
--- gave a metrics page the capabilities of the prompt editor, onboarding, and
--- every other privileged page. Keep ownership explicit and page-scoped.
M.APP_BRIDGES = {
	config_cleanup           = "config_cleanup_bridge",
	action_picker            = "action_picker_bridge",
	changelog                = "changelog_bridge",
	download_window          = "dl_bridge",
	emulation_picker         = "emulation_picker_bridge",
	ergotype                 = "ergotype_bridge",
	error_dialog             = "error_dialog",
	field_report             = "field_report", -- config-key-literal-ok: a bridge name
	healthcheck              = "healthcheck",
	hotstring_editor         = "hsEditor",
	hotstring_palette        = "hotstring_palette_bridge",
	hotstrings_config_window = "hotstrings_config_bridge",
	metrics_apps             = "metrics_apps_bridge",
	metrics_typing           = "metrics_typing_bridge",
	model_browser            = "model_browser_bridge",
	numeric_prompt           = "numeric_prompt_bridge",
	onboarding               = "hsOnboarding",
	layout_manager           = "layout_manager_bridge",
	layout_editor_window     = "layout_editor_window_bridge",
	paths_editor             = "hsPaths",
	personal_info_editor     = "hsPersonalInfo",
	prompt_editor            = "prompt_bridge",
	update_check             = "update_check_bridge",
	user_workflows           = "hsWorkflows",
	keep_awake_library       = "hsKeepAwake",
}

--- The canonical bridge-name catalogue, derived from page ownership above.
M.BRIDGE_NAMES = {}
for _, bridge_name in pairs(M.APP_BRIDGES) do
	M.BRIDGE_NAMES[#M.BRIDGE_NAMES + 1] = bridge_name
end
table.sort(M.BRIDGE_NAMES)

--- Returns the full bridge name registry.
--- @return table Array of bridge handler names.
function M.get_bridge_names()
	return M.BRIDGE_NAMES
end

--- Returns the sole native bridge owned by a shared UI page.
--- @param app_name string Shared UI directory name.
--- @return string|nil
function M.bridge_for_app(app_name)
	return M.APP_BRIDGES[app_name]
end

--- Checks whether a bridge name is valid.
--- @param name string
--- @return boolean
function M.is_valid_bridge(name)
	for _, b in ipairs(M.BRIDGE_NAMES) do
		if b == name then return true end
	end
	return false
end

-- ============================================================================
-- 2. Path resolution
-- ============================================================================

--- Probes a pinned regular source and requires an acknowledged close.
--- @param path string Candidate asset path.
--- @return boolean readable
local function regular_file_exists(path)
	local called, stream = pcall(require("core.fs.engine.regular_file_reader").open_source, path)
	if not called or not stream then return false end
	local closed, acknowledged = pcall(function() return stream:close() end)
	return closed and acknowledged == true
end

--- Resolves the shared UI assets root directory relative to the driver root.
--- @param driver_root string Absolute path to the linux driver root.
--- @return string Absolute path to _shared/ui/, or empty string if not found.
function M.resolve_ui_root(driver_root)
	driver_root = driver_root or "."
	local candidates = {
		driver_root .. "/../_shared/ui",
		driver_root .. "/../../_shared/ui",
	}
	for _, p in ipairs(candidates) do
		if regular_file_exists(p .. "/host_bridge.js") then
			-- Native Linux filenames retain backslashes as ordinary bytes.
			return p
		end
	end
	return ""
end

--- Resolves the locale data directory for i18n.
--- @param driver_root string Absolute path to the linux driver root.
--- @return string Absolute path to _shared/core/i18n/data/locales/, or empty string.
function M.resolve_locales_dir(driver_root)
	driver_root = driver_root or "."
	local candidates = {
		driver_root .. "/../_shared/core/i18n/data/locales",
		driver_root .. "/../../_shared/core/i18n/data/locales",
	}
	for _, p in ipairs(candidates) do
		if regular_file_exists(p .. "/fr.json") then
			return p
		end
	end
	return ""
end

--- Resolves the path to a specific UI app's assets directory.
--- @param ui_root string Path returned by resolve_ui_root().
--- @param app_name string App directory name (e.g. "action_picker", "metrics_apps").
--- @return string Absolute path to the app directory, or empty string.
function M.resolve_app_dir(ui_root, app_name)
	if type(ui_root) ~= "string" or ui_root == "" then return "" end
	if type(app_name) ~= "string" or app_name == "" then return "" end
	local path = ui_root .. "/" .. app_name
	if regular_file_exists(path .. "/index.html") then
		return path
	end
	return ""
end

-- ============================================================================
-- 3. HTML asset inlining (mirrors ui_builder.lua)
-- ============================================================================

--- Reads a file from disk and returns its raw content.
--- Drops the cache-busting query from an asset reference.
---
--- `script.js?v=3` names the file `script.js`. The query means something to a
--- browser fetching over HTTP and nothing to `io.open`, so it has to come off
--- before the path is built — otherwise the read misses, the tag is replaced with
--- nothing, and the page loads with that asset silently absent.
--- @param reference string As written in the HTML.
--- @return string
local function strip_asset_query(reference)
	return (tostring(reference):gsub("[?#].*$", ""))
end

--- @param path string Full path to the file.
--- @return string The file content, or empty string if unreadable.
local function read_file(path)
	if type(path) ~= "string" or path == "" then return "" end
	return require("core.fs.engine.regular_file_reader").read_source(path) or ""
end

--- Builds a self-contained HTML string by inlining local <script src> and
--- <link rel="stylesheet"> tags. Remote executable assets fail the build.
--- @param assets_dir string Directory containing index.html and local assets.
--- @param html_name string|nil Name of the HTML file (default: "index.html").
--- @return string Self-contained HTML, or an error page on failure.
function M.build_injected_html(assets_dir, html_name)
	html_name = html_name or "index.html"
	if type(assets_dir) ~= "string" or assets_dir == "" then
		return "<html><body><h1>Build error: assets_dir empty</h1></body></html>"
	end

	local html_path = assets_dir .. "/" .. html_name
	local html = read_file(html_path)
	if html == "" then
		return "<html><body><h1>Build error: " .. html_name .. " not found</h1></body></html>"
	end

	local asset_error = nil
	local function reject_asset(kind, reference)
		asset_error = string.format("%s '%s' is remote or unreadable", kind, reference)
		Logger.error(LOG, "%s", asset_error)
		return ""
	end

	local function is_remote(reference)
		return reference:match("^%s*https?://") ~= nil
			or reference:match("^%s*//") ~= nil
	end

	-- Inline local stylesheets. Privileged webviews must not execute mutable
	-- network content, so remote references fail the complete page build.
	--
	-- Matched as a whole tag: attribute order, quote style and the
	-- self-closing slash are author spellings, not semantics. A stylesheet
	-- link in any other spelling used to survive silently, loading the page
	-- with its CSS absent and no diagnostic anywhere.
	html = html:gsub('<link([^>]-)>', function(attrs)
		local rel = attrs:match('[Rr][Ee][Ll]%s*=%s*"([^"]*)"')
			or attrs:match("[Rr][Ee][Ll]%s*=%s*'([^']*)'")
			or attrs:match('[Rr][Ee][Ll]%s*=%s*([^%s>]+)')
		if not rel or rel:lower() ~= "stylesheet" then
			return "<link" .. attrs .. ">"
		end
		local href = attrs:match('href%s*=%s*"([^"]+)"')
			or attrs:match("href%s*=%s*'([^']+)'")
		if not href then return reject_asset("Stylesheet", require("core.text.engine.utils_core").trim(attrs)) end
		if is_remote(href) then return reject_asset("Stylesheet", href) end
		local css = read_file(assets_dir .. "/" .. strip_asset_query(href))
		if css == "" then return reject_asset("Stylesheet", href) end
		return "<style>" .. css .. "</style>"
	end)

	-- Attribute-bearing tags (notably `defer`) are accepted because inlining
	-- preserves their source order in the self-contained document. Only
	-- empty-body tags carry src here; an inline script has no src and passes
	-- through untouched.
	html = html:gsub('<script([^>]-)%s*></script>', function(attrs)
		local src = attrs:match('[Ss][Rr][Cc]%s*=%s*"([^"]+)"')
			or attrs:match("[Ss][Rr][Cc]%s*=%s*'([^']+)'")
		if not src then
			return "<script" .. attrs .. "></script>"
		end
		if is_remote(src) then return reject_asset("Script", src) end
		local js = read_file(assets_dir .. "/" .. strip_asset_query(src))
		if js == "" then return reject_asset("Script", src) end
		return "<script>" .. js .. "</script>"
	end)

	if asset_error then
		return "<html><body><h1>Build error: required local asset unavailable</h1></body></html>"
	end
	return html
end

--- Injects the Linux webview's no-network content security policy.
---
--- Inline script/style remain temporarily necessary because the host builds one
--- self-contained document. Remote execution and connections are denied. The
--- policy itself is shared with macOS (_shared/core/ui/engine/webview/document_csp.lua);
--- the separate CSP hardening finding owns migration away from unsafe-inline.
--- @param html string
--- @param app_name string|nil Shared UI application name.
--- @return string
--- Returns one opaque native nonce using the existing CSP entropy source.
--- A short read or failed native close is unavailable, never a guessed token.
function M.native_nonce()
	local opened, handle = pcall(io.open, "/dev/urandom", "rb")
	if not opened or not handle then return nil end
	local read, random = pcall(handle.read, handle, 18)
	local closed, close_ack = pcall(handle.close, handle)
	if not read or type(random) ~= "string" or #random ~= 18 or not closed or close_ack ~= true then return nil end
	local ok, Base64 = pcall(require, "core.lifecycle.engine.compat.base64")
	if not ok or type(Base64.encode) ~= "function" then return nil end
	local encoded, nonce = pcall(Base64.encode, random)
	return encoded and type(nonce) == "string" and #nonce == 24 and nonce or nil
end

function M.inject_no_remote_csp(html, app_name)
	if type(html) ~= "string" then return html or "" end
	-- The shared policy replaces the page's browser-host CSP (which would block
	-- every inlined script) and denies network access: the changelog's release
	-- sources are fetched natively by its bridge (updater/ui/changelog/bridge.lua).
	local nonce = nil
	if app_name == "changelog" then
		nonce = M.native_nonce()
		if type(nonce) ~= "string" or nonce == "" then
			Logger.error(LOG, "Cannot build changelog: CSP nonce generation failed.")
			return "<html><body><h1>Build error: CSP nonce unavailable</h1></body></html>"
		end
	end
	-- Required here: tooling loads this module before _shared is on the path.
	local DocumentCsp = require("core.ui.engine.webview.document_csp")
	local secured, csp_err = DocumentCsp.apply(html, nonce)
	if not secured then
		Logger.error(LOG, "Cannot secure the generated document: %s.", tostring(csp_err))
		return "<html><body><h1>Build error: document policy unavailable</h1></body></html>"
	end
	return secured
end

-- ============================================================================
-- 4. i18n injection (mirrors ui_builder.lua i18n_boot)
-- ============================================================================

-- The last encoded seed and a private copy of the strings it was made from.
local _seed = nil

--- Whether two flat string maps hold exactly the same entries.
--- @param a table
--- @param b table
--- @return boolean
local function same_entries(a, b)
	for key, value in pairs(a) do
		if b[key] ~= value then return false end
	end
	for key in pairs(b) do
		if a[key] == nil then return false end
	end
	return true
end

--- The statement seeding these strings, encoded again only when one of them
--- differs from the last window's. Encoding every interface string took half of
--- the time a window opening holds the input loop, for the same bytes each time.
--- The entries themselves are compared, so no locale change can be missed.
--- @param strings table Flat key → string catalogue.
--- @return string|nil statement
--- @return string|nil error Exact reason when the catalogue cannot be seeded.
local function seed_statement(strings)
	if type(strings) == "table" and _seed and same_entries(strings, _seed.strings) then
		return _seed.statement
	end
	-- Required here, like the CSP module: tooling loads this module before
	-- _shared is on the path, and never seeds strings
	local statement, seed_err = require("core.ui.engine.webview.i18n_seed").statement(strings)
	if not statement then return nil, seed_err end
	local copy = {}
	for key, value in pairs(strings) do copy[key] = value end
	_seed = { strings = copy, statement = statement }
	return statement
end

--- Builds the i18n bootstrap <script> tag to inject before the closing </head>.
--- Injects window.__i18n_base and window._i18n_locale so the browser-side
--- i18n.js fetch() resolves locale JSON files correctly even when the HTML
--- is loaded inline (no file:// base URL), and seeds window._i18n_strings with
--- the page's strings when the host supplies them. The seed is what the page
--- shows: WebKitGTK refuses a file:// fetch from the page unless a setting this
--- driver never enables, and a page left to that fetch alone showed its keys.
--- @param locales_dir string Path returned by resolve_locales_dir().
--- @param active_locale string Locale code (e.g. "fr", "en").
--- @param strings table|nil Flat key → string catalogue to seed, or nil.
--- @return string Script tag to inject into <head>.
function M.build_i18n_boot_script(locales_dir, active_locale, strings)
	locales_dir = locales_dir or ""
	active_locale = active_locale or "fr"

	local seed = ""
	if strings ~= nil then
		local statement, seed_err = seed_statement(strings)
		if statement then
			seed = statement
		else
			Logger.error(LOG, "The page is built without its strings: %s.", tostring(seed_err))
		end
	end

	-- Native path bytes are URI data, then JavaScript data. Neither boundary
	-- may reinterpret a backslash, quote, fragment marker or script terminator.
	local base = locales_dir
	if base ~= "" then
		if not base:match("^/") then base = "/" .. base end
		if not base:match("/$") then base = base .. "/" end
		base = "file://" .. require("core.text.engine.utils_core").percent_encode(base):gsub("%%2F", "/")
	end

	local Json = require("core.text.engine.json")
	return string.format(
		'<script>window.__i18n_base=%s;window._i18n_locale=%s;%s</script>',
		Json.encode(base):gsub("<", "\\u003c"), Json.encode(active_locale):gsub("<", "\\u003c"), seed
	)
end

--- Injects the i18n boot script into the HTML <head> tag.
--- @param html string Full HTML string.
--- @param i18n_script string Script tag from build_i18n_boot_script().
--- @return string HTML with the script injected after <head>.
function M.inject_i18n_boot(html, i18n_script)
	if type(html) ~= "string" or type(i18n_script) ~= "string" then
		return html or ""
	end
	return html:gsub("(<head[^>]*>)", function(tag)
		return tag .. i18n_script
	end, 1)
end

-- ============================================================================
-- 5. Full build pipeline (convenience)
-- ============================================================================

--- Builds a complete, self-contained HTML string for a webview app.
--- This is the main entry point: resolves paths, inlines assets, injects i18n.
--- @param driver_root string Absolute path to the linux driver root.
--- @param app_name string App directory name under _shared/ui/.
--- @param active_locale string|nil Locale code (default: "fr").
--- @param strings table|nil Catalogue seeded into the page (see build_i18n_boot_script).
--- @return string Complete HTML string ready for webkit_web_view_load_html().
function M.build_app_html(driver_root, app_name, active_locale, strings)
	active_locale = active_locale or "fr"

	local ui_root    = M.resolve_ui_root(driver_root)
	if ui_root == "" then
		return "<html><body><h1>Error: _shared/ui/ not found</h1></body></html>"
	end

	local app_dir = M.resolve_app_dir(ui_root, app_name)
	if app_dir == "" then
		return "<html><body><h1>Error: app '" .. app_name .. "' not found</h1></body></html>"
	end

	local html = M.build_injected_html(app_dir, "index.html")

	local locales_dir = M.resolve_locales_dir(driver_root)
	local i18n_script = M.build_i18n_boot_script(locales_dir, active_locale, strings)
	html = M.inject_i18n_boot(html, i18n_script)
	-- The reader's font and spacing (Configuration menu), seeded for
	-- a11y_prefs.js; the page has no base URL, so the chosen font comes inline.
	local Reading = require("core.ui.engine.webview.reading_preferences")
	local reading = Reading.current()
	local function read_bytes(path) return require("core.fs.engine.regular_file_reader").read_source(path) end
	local reading_head, reading_err = Reading.head_fragment(reading, ui_root .. "/fonts", read_bytes)
	if reading_head == nil then
		Logger.error(LOG, "%s is built in the default font: %s.", app_name, tostring(reading_err))
		reading_head = Reading.head_fragment({ font = "default", spacing = reading.spacing }, ui_root .. "/fonts", read_bytes)
	end
	html = html:gsub("(<head[^>]*>)", function(tag) return tag .. reading_head end, 1)
	html = html:gsub("(<head[^>]*>)", function(tag)
		return tag .. '<script>window.__ergopti_host_capabilities={"document_bridge":true};</script>'
	end, 1)
	html = M.inject_no_remote_csp(html, app_name)

	return html
end

return M
