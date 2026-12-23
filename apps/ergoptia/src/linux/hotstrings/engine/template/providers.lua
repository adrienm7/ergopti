--- hotstrings/engine/template/providers.lua

--- ==============================================================================
--- MODULE: Template Providers (Linux)
--- DESCRIPTION:
--- Resolves the provider variables of a hotstring output template (clipboard,
--- selection, url, title, app, user, host, locale, lang, battery,
--- clipboard_history, pi, file) before the shared renderer runs, under one
--- deadline, as the contract of packages/features/hotstrings/docs/hotstring-templates.md asks.
--- Every value is UTF-8 text; a source the system cannot give is a reason, never
--- a guess.
---
--- FEATURES & RATIONALE:
--- 1. Values come from the existing owners: the clipboard adapter (wl-clipboard,
---    xclip or xsel), the window-info adapter, the AT-SPI browser reader, the
---    personal-information table and the configuration folder. Each source is an
---    injected function (`deps`), so the suite runs every refusal without a
---    desktop.
--- 2. `selection` reads the PRIMARY selection, which the application publishes
---    without a keystroke. Only a session with no PRIMARY reader at all (a
---    Wayland session without wl-clipboard's primary support) falls back to
---    copy-and-restore, and never in a terminal, where Ctrl+C would interrupt
---    the running program.
--- 3. `file` reads only below the configuration folder and only through the
---    real path: a link that leaves the folder is refused.
--- 4. Nothing here logs a value: a refusal names the variable and the reason.
--- ==============================================================================

local Logger = require("core.logger.engine.shim")
local Template = require("hotstrings.engine.template")
local Timings = require("core.timing.engine.timings")

local M = {}

local LOG = "hotstrings.engine.template.providers"

-- The system's battery sources: the power-supply class directory.
local POWER_SUPPLY_DIRECTORY = "/sys/class/power_supply"
local HOSTNAME_FILE = "/proc/sys/kernel/hostname"
-- Hostnames and capacity files are short; a bigger read is not one.
local SMALL_FILE_MAX_BYTES = Timings.count("hotstrings", "template_small_file_bytes")

--- The real sources, built lazily so requiring this module touches nothing.
--- @return table deps
local function default_deps()
	local Clipboard = require("clipboard.adapters.clipboard")
	local Loop = require("core.events.loop")
	return {
		clipboard = Clipboard,
		sleep_ms = Loop.sleep_ms,
		emit_combo = function(combo) return require("gestures.engine.combo_emitter").press(combo) end,
		focused = function() return require("platform.focus.window_info").getFocused() end,
		is_terminal = function(app_id) return require("hotstrings.engine.word_reset").is_terminal_app(app_id) end,
		browser_url = function(timeout_ms) return require("platform.focus.browser_url").read(timeout_ms) end,
		personal_field = function(field) return require("hotstrings.engine.dynamic.manager").template_field(field) end,
		config_dir = function() return require("settings.engine.paths").get_config_dir() end,
		language = function() return require("core.i18n.engine.locale").current_locale() end,
		getenv = os.getenv,
		read_small = function(path)
			local content = require("core.fs.adapters.file_system").read_bounded(path, SMALL_FILE_MAX_BYTES)
			return content
		end,
		read_file = function(path, max_bytes)
			return require("core.fs.adapters.file_system").read_bounded(path, max_bytes)
		end,
		realpath = function(path)
			local ok, luv = pcall(require, "luv")
			if not ok then return nil end
			return luv.fs_realpath(path)
		end,
		list_directory = function(path)
			local ok, luv = pcall(require, "luv")
			if not ok then return {} end
			local handle = luv.fs_scandir(path)
			local names = {}
			while handle do
				local name = luv.fs_scandir_next(handle)
				if not name then break end
				names[#names + 1] = name
			end
			return names
		end,
	}
end

--- The locale of the session as a BCP 47 tag (`fr_FR.UTF-8` -> `fr-FR`).
--- @param getenv function
--- @return string|nil tag
local function system_locale(getenv)
	for _, name in ipairs({ "LC_ALL", "LC_MESSAGES", "LANG" }) do
		local value = getenv(name)
		if type(value) == "string" and value ~= "" then
			local tag = value:gsub("[.@].*$", ""):gsub("_", "-")
			if tag == "C" or tag == "POSIX" then return nil end
			return tag
		end
	end
	return nil
end

--- The charge of the first battery, as an integer percent.
--- @param deps table
--- @return string|nil percent
local function battery_percent(deps)
	local names = deps.list_directory(POWER_SUPPLY_DIRECTORY)
	table.sort(names)
	for _, name in ipairs(names) do
		local directory = POWER_SUPPLY_DIRECTORY .. "/" .. name
		local kind = deps.read_small(directory .. "/type")
		if kind and kind:match("^Battery") then
			local capacity = tonumber((deps.read_small(directory .. "/capacity") or ""):match("^%s*(%d+)"))
			if capacity then return string.format("%d", capacity) end
		end
	end
	return nil
end

--- Reads a file below the configuration folder, by its real path.
--- @param deps table
--- @param relative string Relative path, already checked by the template parser.
--- @param max_bytes integer
--- @return string|nil text
--- @return string|nil reason
local function personal_file(deps, relative, max_bytes)
	local root = deps.realpath(deps.config_dir())
	if not root then return nil, "unavailable" end
	local real = deps.realpath(root .. "/" .. relative)
	if not real then return nil, "not_found" end
	-- The real path of a link must stay inside the folder: the parser refuses
	-- `..`, a link can still lead out.
	if real:sub(1, #root + 1) ~= root .. "/" then return nil, "unavailable" end
	local content, status = deps.read_file(real, max_bytes)
	if status == "absent" then return nil, "not_found" end
	if status ~= "ok" or type(content) ~= "string" then return nil, "unavailable" end
	if not require("core.lifecycle.engine.compat.utf8").len(content) then return nil, "unavailable" end
	return content
end

--- The selected text.
--- @param deps table
--- @return string|nil text
--- @return string|nil reason
local function selection(deps)
	local clipboard = deps.clipboard
	if clipboard.has_primary_reader() then
		-- An empty PRIMARY exits non-zero in every reader: that is "nothing selected".
		local ok, text = clipboard.read_primary()
		return ok and text or ""
	end
	local focused = deps.focused()
	if deps.is_terminal(focused.appId) then return nil, "not_supported" end
	local ok, text, reason = clipboard.read_selection(deps.emit_combo, deps.sleep_ms)
	if ok then return text end
	if reason == "no_selection" then return "" end
	return nil, "unavailable"
end

--- One provider call.
--- @param deps table
--- @param name string Provider name of the contract.
--- @param argument string|nil
--- @param limits table The registry limits.
--- @param remaining_ms number Time left on the deadline.
--- @return string|nil value
--- @return string|nil reason
local function resolve(deps, name, argument, limits, remaining_ms)
	if name == "clipboard" then
		local ok, text = deps.clipboard.read_checked()
		if not ok then return nil, "unavailable" end
		return text
	elseif name == "selection" then
		return selection(deps)
	elseif name == "url" then
		return deps.browser_url(remaining_ms)
	elseif name == "title" then
		return deps.focused().windowTitle
	elseif name == "app" then
		return deps.focused().appId
	elseif name == "user" then
		local user = deps.getenv("USER") or deps.getenv("LOGNAME")
		if not user or user == "" then return nil, "unavailable" end
		return user
	elseif name == "host" then
		local host = deps.read_small(HOSTNAME_FILE)
		if not host then return nil, "unavailable" end
		return (host:gsub("%s+$", ""))
	elseif name == "locale" then
		local tag = system_locale(deps.getenv)
		if not tag then return nil, "unavailable" end
		return tag
	elseif name == "lang" then
		local code = deps.language()
		if type(code) ~= "string" or code == "" then return nil, "unavailable" end
		return code
	elseif name == "battery" then
		local percent = battery_percent(deps)
		if not percent then return nil, "unavailable" end
		return percent
	elseif name == "clipboard_history" then
		-- No Linux clipboard keeps a history the driver can read (a clipboard
		-- manager's own store is private to it), so the answer is a reason.
		return nil, "not_supported"
	elseif name == "pi" then
		return deps.personal_field(argument)
	elseif name == "file" then
		return personal_file(deps, argument, limits.file_max_bytes)
	end
	error("template provider has no source for " .. tostring(name), 0)
end

--- Resolves every provider a template needs under one deadline.
--- @param requirements table `{ { name, argument }... }` of `engine.requirements`.
--- @param options table { limits, deadline_ms, now_ms = function, deps = table|nil }
--- @return table values `provider_key -> { value } | { reason }`, for `values_provider`.
function M.fetch(requirements, options)
	local deps = options.deps or default_deps()
	local values = {}
	local started = options.now_ms()
	for _, requirement in ipairs(requirements) do
		local key = Template.provider_key(requirement.name, requirement.argument)
		if values[key] == nil then
			local remaining = options.deadline_ms - (options.now_ms() - started)
			if remaining <= 0 then
				values[key] = { reason = "cancelled" }
				Logger.warn(LOG, "The template deadline passed before '%s' was read.", requirement.name)
			else
				local ok, value, reason = pcall(resolve, deps, requirement.name, requirement.argument,
					options.limits, remaining)
				if not ok then
					-- The error text could name a path or hold a value: the name only.
					Logger.error(LOG, "The source of '%s' raised.", requirement.name)
					values[key] = { reason = "unavailable" }
				elseif type(value) == "string" then
					values[key] = { value = value }
				else
					values[key] = { reason = reason or "unavailable" }
				end
			end
		end
	end
	return values
end

return M
