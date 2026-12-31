--- tests/support/changelog_probe.lua

--- ==============================================================================
--- MODULE: Changelog Controller Probe
--- DESCRIPTION:
--- Adds to the changelog fixture what a case reads back: the lines the window
--- logged, the calls its page received, a real JSON codec for release lists and
--- messages, and install owners that record every effect in order.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_changelog = require("tests.support.changelog_fixture").with_changelog

local APP = require("core.text._generated.repo_paths").products["app.file_stem"]

local M = {}

M.TAG = "v0.0.0-dev.139"
M.REPOSITORY_URL = "https://github.com/adrienm7/ergopti/releases/tag/" .. M.TAG

--- The API list a case fetches unless it names its own.
--- @return table releases
function M.releases()
	return { { tag_name = M.TAG, prerelease = true, assets = {} } }
end

--- A one-entry Atom feed of the given tag, on the repository of the defaults.
--- @param tag string
--- @return string
function M.feed(tag)
	return '<?xml version="1.0" encoding="UTF-8"?>\n<feed xmlns="http://www.w3.org/2005/Atom">\n'
		.. '<entry><updated>2026-10-01T10:00:00Z</updated>'
		.. '<link rel="alternate" type="text/html" href="https://github.com/adrienm7/ergopti/releases/tag/'
		.. tag .. '"/><title>' .. tag .. '</title></entry>\n</feed>\n'
end

local function record_logs(env)
	local logger = package.loaded["core.logger.engine.logger"]
	for _, level in ipairs({ "trace", "debug", "info", "done", "start", "success", "warn", "error" }) do
		logger[level] = function(tag, message, ...)
			local line = { level = level, tag = tag, text = string.format(tostring(message), ...) }
			env.lines[#env.lines + 1] = line
			local hook = env.on_log
			if hook then hook(line) end
		end
	end
end

local function add_log_readers(env)
	--- Lines of one level holding the given text.
	function env.count(level, text)
		local found = 0
		for _, line in ipairs(env.lines) do
			if line.level == level and line.text:find(text, 1, true) then found = found + 1 end
		end
		return found
	end
	--- Asserts that exactly `expected` lines of this level hold the text.
	function env.expect(level, text, expected)
		helpers.assert_eq(env.count(level, text), expected or 1, level .. ": " .. text)
	end
end

local function add_page_readers(env)
	local state = env.state
	--- The argument text of every call of one page function, in order.
	function env.calls(name)
		local out = {}
		for _, code in ipairs(state.evaluations) do
			local arguments = code:match("^" .. name .. "%((.*)%)$")
			if arguments then out[#out + 1] = arguments end
		end
		return out
	end
	--- The same calls decoded as the single JSON message they carry.
	function env.messages(name)
		local out = {}
		for index, raw in ipairs(env.calls(name)) do out[index] = env.json.decode(raw) end
		return out
	end
	--- The last message of one page function.
	function env.last(name)
		local all = env.messages(name)
		helpers.assert_true(#all > 0, "the page received no " .. name)
		return all[#all]
	end
	--- The script block the window injected before the page's own.
	function env.seed()
		return state.view.options.html_string:match("<script[^>]*>(.-)</script>")
	end
end

local function add_actions(env)
	local state, post = env.state, env.post
	--- Opens the window on a channel and marks its page ready.
	function env.ready(opts)
		helpers.assert_true(env.changelog.open(opts or { channel = "dev" }))
		post("ready")
	end
	--- Answers the most recent release request.
	function env.answer(status, body)
		state.callbacks[#state.callbacks](status, body, {})
	end
	--- Asks for one channel and answers it with an API list.
	function env.list(releases, channel)
		post({ action = "fetch", channel = channel or "dev" })
		env.answer(200, env.json.encode(releases or M.releases()))
	end
	--- Asks for one channel, fails the API and answers the feed.
	function env.list_feed(body, channel)
		post({ action = "fetch", channel = channel or "dev" })
		env.answer(403, "")
		env.answer(200, body or M.feed(M.TAG))
	end
	function env.install(tag)
		post({ action = "install_release", tag = tag or M.TAG, channel = "dev" })
	end
end

--- Runs a case with the real controller between recording boundaries.
--- @param callback function Receives the probe environment.
function M.with_probe(callback)
	with_changelog(function(changelog, state, post)
		local env = { changelog = changelog, state = state, post = post, lines = {} }
		env.json = require("core.text.engine.json")
		env.builder = package.loaded["core.ui.ui.builder"]
		hs.json.decode = env.json.decode
		hs.json.encode = env.json.encode
		record_logs(env)
		add_log_readers(env)
		add_page_readers(env)
		add_actions(env)
		-- The shared codec outlives the case: a fault injected into it must not.
		local encode, decode = env.json.encode, env.json.decode
		local ok, err = xpcall(callback, debug.traceback, env)
		env.json.encode, env.json.decode = encode, decode
		if not ok then error(err, 0) end
	end)
end

local function updater_port(opts)
	return {
		GH_OWNER = "adrienm7",
		GH_REPO = "ergopti",
		is_local_source = function() return opts.source == true end,
		current_version = function() return opts.current or "0.0.0-dev.140" end,
		installed_channel = function() return "dev" end,
		system_version = function()
			if opts.no_system_version then return nil end
			return "11.7.10"
		end,
		system_refusal = function() return opts.refusal end,
	}
end

local function backup_port(opts, event)
	return { owner = function()
		if opts.no_backup_owner then return nil, "backup folder refused" end
		return {
			latest = function() return opts.latest end,
			create = function(kind, meta)
				event("backup:" .. kind .. ":" .. meta.tag .. ":" .. meta.from_version)
				return { path = "/cfg/pre-install" }
			end,
			restore = function(id)
				event("restore:" .. id)
				local pre = not opts.no_pre and { path = "/cfg/pre-restore" } or nil
				if opts.restore then return false, opts.restore, pre end
				return true, nil, pre
			end,
		}
	end }
end

--- Install owners recording every effect.
--- @param opts table|nil Faults a case asks for.
--- @return table deps
--- @return table events Effects in order; also keeps the pending callbacks.
function M.owners(opts)
	opts = opts or {}
	local events = {}
	local function event(name) events[#events + 1] = name end
	local deps = {
		updater = updater_port(opts),
		backup = backup_port(opts, event),
		installer = {
			SWAP_WAIT_SECONDS = opts.wait == nil and 120 or opts.wait or nil,
			app_folder_updatable = function() return opts.updatable end,
			find_asset = function() event("asset"); return { url = "u", digest = "d", version = "v" } end,
			stage = function(_, done)
				event("stage")
				if opts.defer_stage then events.staged = done; return true end
				done("/tmp/stage/" .. APP .. ".app")
				return true
			end,
			arm_swap = function(_, done)
				event("arm")
				done(true)
				return true
			end,
		},
		coordinator = {
			request_user_exit = function(reason)
				event("exit:" .. reason)
				return opts.refuse_exit ~= true
			end,
			request_reload_owned = function(reason, aborted)
				event("reload:" .. reason)
				events.aborted = aborted
				return opts.refuse_reload ~= true
			end,
		},
		timer = { after = function(delay, expire)
			event("expiry:" .. tostring(delay))
			events.expire = expire
			return {}, opts.uncommitted ~= true
		end },
		handoff = {
			newest_offered = function(_, tags, channel, current, installed)
				events.offered = { tags = tags, channel = channel, current = current, installed = installed }
				return opts.newest or M.TAG
			end,
			is_newest = function(tag, newest) return tag == newest end,
			request = function(channel)
				event("handoff:" .. channel)
				if opts.handoff_raises then error("launcher gone") end
				return opts.handoff_refused ~= true
			end,
		},
	}
	return deps, events
end

return M
