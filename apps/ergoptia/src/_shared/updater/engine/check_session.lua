--- _shared/updater/engine/check_session.lua

--- ==============================================================================
--- MODULE: Update Check Window Session (Shared Lua)
--- DESCRIPTION:
--- Drives the shared update-check window (_shared/ui/update_check) for the
--- macOS and Linux hosts: it starts a check of the subscribed channel, shows
--- "checking" and then the answer, and serves the page's actions (install the
--- offered release, open the release notes, switch to another channel that has
--- a newer release, open a link of its notes, report or open the log of a failed
--- check, close).
---
--- FEATURES & RATIONALE:
--- 1. One controller for both Lua hosts: the host only creates the window,
---    delivers page messages and pushes the messages this session builds; the
---    check, the channel owner, the installer and the report are injected.
--- 2. Nothing installs without the user: Update acts only on the release the
---    last answer offered, and a switch only to a channel that answer listed.
--- 3. Generations: a new check (a switch, or the menu row clicked again) makes
---    the answer of an older one inert, so a late result never replaces the
---    window's current phase; a retired session (its window closed, or
---    replaced by a new one) shows and does nothing more.
--- 4. Release notes: an offered release carries its body, with the repository
---    identity the page's link policy needs. The window shows the changelog
---    section in place (the Windows prompt does the same with its own pane), and
---    the one link action the notes add is checked here against the repository
---    again before the host opens anything.
--- 5. PURE Lua (LuaJIT and 5.4): no driver imports, no io, no OS calls.
--- ==============================================================================

local CheckResult = require("updater.engine.check_result")
local Parser = require("updater.engine.release_parser")
local RepositoryUrl = require("updater.engine.repository_url")

local M = {}

-- The page's actions, and the phase each one needs (true: any phase)
local ACTIONS = {
	close          = true,
	update         = "available",
	whats_new      = "available",
	open_url       = "available",
	switch_channel = true,
	report         = "error",
	open_log       = "error",
}

-- Every port a session needs, with its kind
local PORTS = {
	push = "function", check = "function", channel = "function", current = "function",
	set_channel = "function", install = "function", open_changelog = "function",
	report = "function", open_log = "function", close = "function", log_path = "function",
	log = "function", repository = "function", open_url = "function",
}

--- Creates the session of one window.
--- @param opts table
---   push function(message): boolean Sends one message to the page.
---   check function(channel, on_result): boolean Starts one check; on_result
---     receives an updater.check_result table.
---   channel function(): string The subscribed channel.
---   current function(): string The installed version.
---   set_channel function(id): boolean The channel owner's set.
---   install function(result): boolean Hands the offered release to the installer.
---   open_changelog function(channel): boolean Opens the Versions window.
---   report function(result, complete, current): cancellable request|nil.
---     Complete(ok, missing) receives the report outcome; nil is valid after
---     inline completion. A return value never acknowledges the action.
---   open_log function(): boolean, boolean|nil Opens today's log (ok, missing).
---   repository function(): table The repository identity { owner, repo } the
---     notes' link policy needs.
---   open_url function(url): boolean Opens one URL this session already
---     checked against the repository.
---   close function() Closes the window.
---   log_path function(): string Today's log file.
---   log function(level, message, ...) The driver's logger.
--- @return table session { start, on_message, message, result }
function M.new(opts)
	if type(opts) ~= "table" then error("an update-check session needs its ports", 2) end
	for name, kind in pairs(PORTS) do
		if type(opts[name]) ~= kind then
			error("an update-check session needs its '" .. name .. "' port", 2)
		end
	end
	local session = {}
	local generation = 0
	local retired = false
	local report_request = nil
	local action_revision = 0
	local result = nil     -- the last answer, nil while checking
	local message = nil    -- the page's current state message

	--- Revokes the receipt before cancellation can reenter this session.
	local function cancel_report()
		action_revision = action_revision + 1
		local expected = action_revision
		local prior = report_request
		report_request = nil
		if prior and prior.handle then
			local ok, detail = pcall(prior.handle.cancel)
			if not ok then opts.log("error", "The report request could not be cancelled: %s.", tostring(detail)) end
		end
		return expected
	end

	--- Sends the current phase to the page.
	local function publish()
		if retired or message == nil then return false end
		local ok, sent = pcall(opts.push, message)
		if not ok or sent ~= true then
			opts.log("error", "The update-check window could not be updated: %s.", tostring(sent))
			return false
		end
		return true
	end

	--- Sends the outcome of one action to the page.
	local function acknowledge(action, ok, missing)
		if retired then return end
		local pushed_ok, pushed = pcall(opts.push, {
			type = "action", action = action, ok = ok == true, missing = missing == true,
		})
		if not pushed_ok or pushed ~= true then
			opts.log("error", "The update-check action result could not be shown: %s.", tostring(pushed))
		end
	end

	--- The page message of one answer.
	local function state_message(answer)
		local page = {
			type    = "state",
			state   = answer.state,
			channel = answer.channel,
			current = answer.current,
			latest  = answer.latest,
			others  = answer.others or {},
			-- A newer release this system cannot run, and what it needs
			withheld = answer.withheld,
		}
		-- An offer read from the Atom feed: the page shows no Update button for it
		if answer.state == "available" and answer.check_only == true then page.check_only = true end
		if answer.state == "available" and type(answer.release) == "string" then
			local ok, repository = pcall(opts.repository)
			if ok and type(repository) == "table" and type(repository.owner) == "string"
				and type(repository.repo) == "string" then
				page.notes = { body = Parser.parse_notes(answer.release), owner = repository.owner, repo = repository.repo }
			else
				-- The page then shows no notes pane; the log says why
				opts.log("error", "The repository identity is unavailable for the release notes: %s.", tostring(repository))
			end
		end
		if CheckResult.FAILURE_STATES[answer.state] then
			-- Only a reason or a classified network cause reaches the page (UPD-06)
			if CheckResult.admits_reason_key(answer.reason_key) then
				page.reason_key = answer.reason_key
			else
				opts.log("error", "Refused the update-check failure key '%s'.", tostring(answer.reason_key))
				page.reason_key = CheckResult.REASONS.unexpected
			end
		end
		-- A missing network or an unavailable service is no error: the page
		-- offers neither Report nor today's log for it
		if answer.state == "error" then
			local ok, path = pcall(opts.log_path)
			if ok and type(path) == "string" then
				page.log_path = path
			else
				-- The page then hides its log line and button; the log says why
				opts.log("error", "Today's log path is unavailable for the update-check window: %s.", tostring(path))
				page.log_path = ""
			end
		end
		return page
	end

	--- Receives the answer of one check.
	local function answer_of(expected)
		return function(answer)
			if retired or expected ~= generation then
				opts.log("debug", "Discarded the answer of a superseded update check.")
				return
			end
			if type(answer) ~= "table" or not CheckResult.STATES[answer.state] then
				opts.log("error", "The update check answered without a known phase.")
				answer = CheckResult.failure({ channel = message and message.channel, current = message and message.current },
					"unexpected", "the check answered without a known phase")
			end
			local revision = cancel_report()
			if retired or expected ~= generation or revision ~= action_revision then return end
			result = answer
			message = state_message(answer)
			opts.log("info", "Update check window: %s (channel %s).", answer.state, tostring(answer.channel))
			publish()
		end
	end

	--- Starts a check of the subscribed channel and shows "checking".
	--- @return boolean dispatched
	function session.start()
		if retired then
			opts.log("warn", "Refused to start a check in a retired update-check session.")
			return false
		end
		local revision = cancel_report()
		if retired or revision ~= action_revision then return false end
		generation = generation + 1
		local expected = generation
		result = nil
		local channel, current = opts.channel(), opts.current()
		message = { type = "state", state = "checking", channel = channel, current = current, others = {} }
		publish()
		local on_result = answer_of(expected)
		local ok, dispatched = pcall(opts.check, channel, on_result)
		if ok and dispatched == true then return true end
		if expected == generation and result == nil then
			on_result(CheckResult.failure({ channel = channel, current = current }, "unexpected",
				ok and "the check was not dispatched" or tostring(dispatched)))
		end
		return false
	end

	--- Whether a channel is one the current answer listed as newer.
	local function listed(id)
		for _, entry in ipairs(result and result.others or {}) do
			if entry.channel == id then return true end
		end
		return false
	end

	--- Performs one page action.
	local function perform(name, body)
		if name == "close" then
			opts.close()
		elseif name == "update" then
			if opts.install(result) == true then
				opts.close()
			else
				acknowledge(name, false)
			end
		elseif name == "whats_new" then
			acknowledge(name, opts.open_changelog(result.channel) == true)
		elseif name == "open_url" then
			local notes = message and message.notes
			if type(notes) ~= "table"
				or not RepositoryUrl.is_repository_url(body.url, notes.owner, notes.repo) then
				opts.log("warn", "Refused a release-notes link outside the repository.")
				acknowledge(name, false)
			else
				acknowledge(name, opts.open_url(body.url) == true)
			end
		elseif name == "switch_channel" then
			local id = body.channel
			if not listed(id) then
				opts.log("warn", "Refused a switch to '%s': the last answer did not list it.", tostring(id))
				acknowledge(name, false)
			elseif opts.set_channel(id) == true then
				session.start()
			else
				acknowledge(name, false)
			end
		elseif name == "report" then
			local token = { result = result, generation = generation, done = false }
			report_request = token
			local function current()
				return not retired and report_request == token and generation == token.generation and result == token.result
			end
			local function complete(ok, missing)
				if not current() or token.done then return end
				token.done = true
				acknowledge(name, ok, missing)
			end
			local called, handle, detail = pcall(opts.report, token.result, complete, current)
			if not called and token.done then opts.log("error", "The completed report port failed: %s.", tostring(handle)) end
			if current() and not token.done then
				if called and type(handle) == "table" and type(handle.cancel) == "function" then token.handle = handle
				else
					opts.log("error", "The report could not be dispatched: %s.", tostring(called and detail or handle))
					complete(false)
				end
			elseif called and type(handle) == "table" and type(handle.cancel) == "function" then
				handle.cancel()
			end
		elseif name == "open_log" then
			local ok, missing = opts.open_log()
			acknowledge(name, ok, missing)
		end
	end

	--- Handles one message of the page: "ready", or { action, channel? }.
	--- @param body any The message body the page posted.
	function session.on_message(body)
		if retired then
			opts.log("warn", "Refused a message for a retired update-check session.")
			return
		end
		if body == "ready" then
			publish()
			return
		end
		local name = type(body) == "table" and body.action or nil
		local needs = type(name) == "string" and ACTIONS[name] or nil
		if needs == nil then
			opts.log("warn", "Refused an update-check window message that is not one of its actions.")
			return
		end
		local revision = cancel_report()
		if retired or revision ~= action_revision then return end
		if needs ~= true and (result == nil or result.state ~= needs) then
			opts.log("warn", "Refused the update-check action '%s' outside the '%s' phase.", name, needs)
			acknowledge(name, false)
			return
		end
		opts.log("info", "Update check window action: %s.", name)
		local ok, err = pcall(perform, name, body)
		if not ok then
			opts.log("error", "The update-check action '%s' failed: %s.", name, tostring(err))
			acknowledge(name, false)
		end
	end

	--- Retires the session: its pending answer and its page are ignored from now.
	function session.retire()
		retired = true
		cancel_report()
		generation = generation + 1
	end

	--- The page's current state message (nil before start).
	function session.message() return message end

	--- The last answer (nil while checking).
	function session.result() return result end

	return session
end

return M
