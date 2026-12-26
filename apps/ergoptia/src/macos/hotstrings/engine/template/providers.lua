--- hotstrings/engine/template/providers.lua

--- ==============================================================================
--- MODULE: Template Providers (macOS)
--- DESCRIPTION:
--- The values a hotstring output template reads from the desktop: the
--- clipboard, the selection, the address of the browser tab, the window title,
--- the application, the user, the machine, the locale, the battery, a personal
--- information field and a file of the personal folder. Each provider answers a
--- value (empty text is a value) or `nil` plus one reason of the closed
--- vocabulary of packages/features/hotstrings/docs/hotstring-templates.md (`unavailable`,
--- `permission_missing`, `no_browser_url`, `not_supported`, `cancelled`,
--- `not_found`), never a guess.
---
--- FEATURES & RATIONALE:
--- 1. Honest reasons: Automation refused (-1743) is `permission_missing`, a
---    browser without a readable address is `no_browser_url`, the clipboard
---    history macOS does not keep is `not_supported`.
--- 2. Two classes: the `immediate` providers answer inside the key callback
---    (an in-memory read), the `deferred` ones (an AppleScript, a copy, a file,
---    an Accessibility read) need a timer turn and are fetched after the trigger
---    stays typed, so nothing blocks the event tap.
--- 3. Injected desktop port: every operating system call lives in
---    `hotstrings/adapters/template_desktop.lua`; this module is pure and runs
---    in the unit suite with a fake desktop.
--- 4. Never logged: a value is never written to the log, the executor logs the
---    variable name and the length only.
--- ==============================================================================

local TextUtils = require("core.text.engine.utils")
local Timings = require("core.timing.engine.timings")

local M = {}

--- Providers that read memory only and answer inside the key callback.
M.IMMEDIATE = { clipboard = true, app = true, user = true, host = true, locale = true, lang = true,
	battery = true, pi = true, clipboard_history = true }

--- Providers that spawn a process, press a key, read a file or walk the
--- Accessibility tree; they run from a timer turn.
M.DEFERRED = { selection = true, url = true, title = true, file = true }

--- The browsers whose active tab address AppleScript reads, by bundle id. `tab`
--- is the AppleScript property naming the tab of the front window.
M.APPLESCRIPT_BROWSERS = {
	["com.apple.Safari"] = "current tab",
	["com.apple.SafariTechnologyPreview"] = "current tab",
	["com.google.Chrome"] = "active tab",
	["com.google.Chrome.beta"] = "active tab",
	["com.google.Chrome.canary"] = "active tab",
	["com.microsoft.edgemac"] = "active tab",
	["com.brave.Browser"] = "active tab",
	["com.vivaldi.Vivaldi"] = "active tab",
	["company.thebrowser.Browser"] = "active tab",
}

--- Firefox has no scripting dictionary: its address bar is read through Accessibility.
M.ACCESSIBILITY_BROWSERS = { ["org.mozilla.firefox"] = true, ["org.mozilla.firefoxdeveloperedition"] = true,
	["org.mozilla.nightly"] = true }

--- What the Accessibility walk of a browser window may visit.
M.AX_WALK_MAX_NODES = Timings.count("hotstrings", "ax_walk_max_nodes")
M.AX_WALK_MAX_DEPTH = Timings.count("hotstrings", "ax_walk_max_depth")

--- AppleEvent status codes `osascript` prints, as the reason they mean.
local APPLEEVENT_REASONS = {
	["-1743"] = "permission_missing", -- consent denied
	["-1744"] = "permission_missing", -- consent required
	["-1728"] = "no_browser_url", -- no such object: no tab
	["-1719"] = "no_browser_url", -- invalid index: no window
	["-1708"] = "not_supported", -- the application does not handle the event
}

--- Whether text is a whole address the browser reported. « localhost:8080 » is a
--- host and its port: no address has a digit right after its scheme.
--- @param text any
--- @return boolean
local function is_address(text)
	return type(text) == "string" and text:match("^%a[%w+.-]*:[^%s%d]%S*$") ~= nil
end

--- The address of a page the browser shows, not of its own interface.
local function is_page_address(text)
	return is_address(text) and (text:match("^https?:") or text:match("^file:")) ~= nil
end

--- Finds the address bar value in an Accessibility tree, breadth first.
--- @param root any The window node.
--- @param tree table { children = fn(node), role = fn(node), value = fn(node), url = fn(node) }
--- @return string|nil address The first text field whose value is a whole address,
---   else the page's own when the bar hides its scheme.
function M.find_address(root, tree)
	local queue, head, visited = { { node = root, depth = 0 } }, 1, 0
	local page = nil
	while head <= #queue do
		local item = queue[head]
		head = head + 1
		visited = visited + 1
		if visited > M.AX_WALK_MAX_NODES then return page end
		local role, shown = tree.role(item.node), false
		if role == "AXTextField" then
			local value = tree.value(item.node)
			if is_address(value) then return value end
		elseif role == "AXWebArea" then
			-- What a page holds is never its address bar: its fields are not read.
			local url = tree.url(item.node)
			if is_page_address(url) then page, shown = page or url, true end
		end
		if not shown and item.depth < M.AX_WALK_MAX_DEPTH then
			for _, child in ipairs(tree.children(item.node) or {}) do
				queue[#queue + 1] = { node = child, depth = item.depth + 1 }
			end
		end
	end
	return page
end

--- Normalizes a system locale (`fr_FR@rg=...`) to a BCP 47 tag (`fr-FR`).
--- @param identifier string
--- @return string
function M.bcp47(identifier)
	return (identifier:gsub("@.*$", ""):gsub("%..*$", ""):gsub("_", "-"))
end

--- Whether a resolved path stays inside a folder.
--- @param folder string Real path of the folder, no trailing slash.
--- @param path string Real path of the candidate.
--- @return boolean
function M.is_inside(folder, path)
	return path:sub(1, #folder + 1) == folder .. "/"
end

--- Builds the providers over a desktop port.
--- @param desktop table See hotstrings/adapters/template_desktop.lua.
--- @param limits table The registry limits (`file_max_bytes`).
--- @return table providers { fetch, is_deferred }
function M.new(desktop, limits)
	local providers = {}
	local fetchers = {}

	--- A browser address through AppleScript.
	local function applescript_url(front, tab, done)
		local script = TextUtils.applescript_format('tell application id "%s" to return URL of %s of front window',
			front.bundle_id, tab)
		return desktop.run_osascript(script, function(ok, stdout, stderr)
			if ok then
				if is_address(stdout) then return done(stdout) end
				return done(nil, "no_browser_url")
			end
			local code = type(stderr) == "string" and stderr:match("%((%-?%d+)%)%s*$")
			done(nil, APPLEEVENT_REASONS[code] or "unavailable")
		end)
	end

	function fetchers.clipboard(_, done)
		if desktop.clipboard_holder() then return done(nil, "unavailable") end
		return done(desktop.clipboard_text() or "")
	end

	function fetchers.selection(_, done)
		local direct = desktop.selection_ax()
		if direct ~= nil and direct ~= "" then return done(direct) end
		if not desktop.selection_copy(function(text) done(text or "") end) then return done(nil, "unavailable") end
	end

	function fetchers.url(_, done)
		local front = desktop.frontmost(false)
		if not front or not front.bundle_id then return done(nil, "unavailable") end
		local tab = M.APPLESCRIPT_BROWSERS[front.bundle_id]
		if tab then return applescript_url(front, tab, done) end
		if M.ACCESSIBILITY_BROWSERS[front.bundle_id] then
			local address = desktop.address_bar(M.find_address)
			if address then return done(address) end
			return done(nil, "no_browser_url")
		end
		return done(nil, "no_browser_url")
	end

	function fetchers.title(_, done)
		local front = desktop.frontmost(true)
		if not front then return done(nil, "unavailable") end
		return done(front.title or "")
	end

	function fetchers.app(_, done)
		local front = desktop.frontmost(false)
		if not front or not front.name then return done(nil, "unavailable") end
		return done(front.name)
	end

	function fetchers.user(_, done)
		local user = desktop.user()
		if not user or user == "" then return done(nil, "unavailable") end
		return done(user)
	end

	function fetchers.host(_, done)
		local host = desktop.host()
		if not host or host == "" then return done(nil, "unavailable") end
		return done(host)
	end

	function fetchers.locale(_, done)
		local identifier = desktop.locale()
		if not identifier or identifier == "" then return done(nil, "unavailable") end
		return done(M.bcp47(identifier))
	end

	function fetchers.lang(_, done)
		local code = desktop.lang()
		if not code or code == "" then return done(nil, "unavailable") end
		return done(code)
	end

	function fetchers.battery(_, done)
		local percent = desktop.battery_percent()
		if type(percent) ~= "number" then return done(nil, "unavailable") end
		return done(string.format("%d", math.floor(percent + 0.5)))
	end

	function fetchers.clipboard_history(_, done)
		return done(nil, "not_supported")
	end

	function fetchers.pi(field, done)
		local value, reason = desktop.personal_info(field)
		if value == nil then return done(nil, reason or "unavailable") end
		return done(value)
	end

	function fetchers.file(relative, done)
		local folder = desktop.personal_folder()
		if not folder then return done(nil, "unavailable") end
		local real_folder = desktop.real_path(folder)
		local real_file = real_folder and desktop.real_path(real_folder .. "/" .. relative)
		if not real_file then return done(nil, "not_found") end
		if not M.is_inside(real_folder, real_file) then return done(nil, "unavailable") end
		local text, status = desktop.read_file(real_file, limits.file_max_bytes)
		if status == "absent" then return done(nil, "not_found") end
		if status ~= "ok" or utf8.len(text) == nil then return done(nil, "unavailable") end
		return done(text)
	end

	--- Whether a provider needs a timer turn.
	--- @param name string
	--- @return boolean
	function providers.is_deferred(name)
		assert(M.IMMEDIATE[name] or M.DEFERRED[name], "no macOS provider is named " .. tostring(name))
		return M.DEFERRED[name] == true
	end

	--- Fetches one value. `done(value)` or `done(nil, reason)` is called exactly once, and
	--- before `fetch` returns for an immediate provider.
	--- @param name string
	--- @param argument string|nil
	--- @param done function
	--- @return function|nil cancel Stops a pending process, when there is one.
	function providers.fetch(name, argument, done)
		local fetcher = assert(fetchers[name], "no macOS provider is named " .. tostring(name))
		return fetcher(argument, done)
	end

	return providers
end

return M
