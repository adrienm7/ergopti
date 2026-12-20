--- _shared/updater/engine/boot_ready_token.lua

--- ==============================================================================
--- MODULE: Boot Ready Token
--- DESCRIPTION:
--- The one-shot token through which a freshly updated macOS app or Linux
--- daemon tells the process that installed it how its start went: ready (its
--- pid) or quit by the user (`quit`). The installer names the token file in
--- ERGOPTI_UPDATER_BOOT_READY; it keeps the update once the token is written
--- and rolls back otherwise.
---
--- FEATURES & RATIONALE:
--- 1. One protocol on both Lua drivers: the token's shape, its atomic write
---    (temporary file, then rename) and the at-most-once rules were spelled
---    twice. Each driver keeps what differs: where its pid comes from and the
---    words its log uses for the installer (release swap or update watcher).
--- 2. Only a token of the installer's shape is written, so an inherited
---    variable cannot make the driver create a file anywhere else.
--- 3. OS access is injected: the driver passes its file and environment
---    functions, and a test passes doubles per call.
--- ==============================================================================

local M = {}

M.ENVIRONMENT = "ERGOPTI_UPDATER_BOOT_READY"

-- The installer's token content for a Quit.
M.QUIT_REPORT = "quit"

-- The installer's token: <tmp>/ergopti-boot-ready.<random>/ready.
local TOKEN_PATTERN = "^/.+/ergopti%-boot%-ready%.[%w]+/ready$"

-- The log lines a driver must word for its own installer.
local WORDS = { "foreign", "absent", "no_pid", "ready", "quit" }





-- ===================================
-- ===================================
-- ======= 1/ Token primitives =======
-- ===================================
-- ===================================

--- Writes one report to the token through a temporary file.
--- @param path string Admitted token path.
--- @param content string The pid or the Quit report.
--- @param fs table { open, rename, remove } file functions.
--- @return boolean written
--- @return string|nil detail Exact failure when written is false.
function M.publish(path, content, fs)
	local temporary = path .. ".tmp"
	local file, open_err = fs.open(temporary, "wb")
	if not file then return false, tostring(open_err) end
	local wrote, write_err = file:write(content, "\n")
	local closed, close_err = file:close()
	if not wrote or not closed then
		fs.remove(temporary)
		return false, tostring(write_err or close_err)
	end
	local renamed, rename_err = fs.rename(temporary, path)
	if not renamed then
		fs.remove(temporary)
		return false, tostring(rename_err)
	end
	return true
end

--- The installer's token named by the environment, when it has its shape.
--- @param getenv function Environment reader.
--- @return string|nil path
--- @return boolean|nil foreign True when a token is set but outside the installer's folder.
function M.admitted(getenv)
	local path = getenv(M.ENVIRONMENT)
	if type(path) ~= "string" or path == "" then return nil end
	if not path:match(TOKEN_PATTERN) or path:find("/../", 1, true) or path:find("/./", 1, true) then
		return nil, true
	end
	return path
end





-- ===============================
-- ===============================
-- ======= 2/ Driver owner =======
-- ===============================
-- ===============================

--- Builds the reporter one driver owns.
--- @param opts table { logger, tag, words, pid, getenv, io_open, rename, remove }:
---   words holds the driver's log lines (foreign, absent, no_pid, ready, quit);
---   pid(getenv, deps) answers the pid text or nil; the OS functions are the
---   production ones, which a call's deps { getenv, io_open, rename } replace.
--- @return table reporter { report, report_quit, reset }
function M.new(opts)
	assert(type(opts) == "table" and type(opts.logger) == "table" and type(opts.tag) == "string",
		"the boot-ready token needs its logger and tag")
	assert(type(opts.pid) == "function", "the boot-ready token needs its pid reader")
	for _, word in ipairs(WORDS) do
		assert(type(opts.words) == "table" and type(opts.words[word]) == "string",
			"the boot-ready token needs its '" .. word .. "' log line")
	end
	local words, logger, tag = opts.words, opts.logger, opts.tag
	local reported, withdrawn = false, false

	local function getenv_of(deps) return deps and deps.getenv or opts.getenv end

	local function write(path, content, deps)
		local written, detail = M.publish(path, content, {
			open = deps and deps.io_open or opts.io_open,
			rename = deps and deps.rename or opts.rename,
			remove = opts.remove,
		})
		-- The installer removes its folder once it decided; a later restart
		-- inherits the same variable and lands here.
		if not written then logger.info(tag, words.absent, tostring(detail)) end
		return written
	end

	local reporter = {}

	--- Reports this start as ready, at most once.
	--- @param reason string What made the start ready, for the log.
	--- @param deps table|nil Test doubles.
	--- @return boolean reported True when the token was written by this call.
	function reporter.report(reason, deps)
		if reported then return false end
		local getenv = getenv_of(deps)
		local path, foreign = M.admitted(getenv)
		if not path and not foreign then return false end
		reported = true
		if not path then
			logger.warn(tag, words.foreign)
			return false
		end
		local pid = opts.pid(getenv, deps)
		if type(pid) ~= "string" then
			logger.error(tag, words.no_pid)
			return false
		end
		if not write(path, pid, deps) then return false end
		logger.success(tag, words.ready, tostring(reason))
		return true
	end

	--- Tells the installer that the user quit, at most once: it keeps the
	--- update and starts nothing.
	--- @param reason string What quit the driver, for the log.
	--- @param deps table|nil Test doubles.
	--- @return boolean reported True when the token was written by this call.
	function reporter.report_quit(reason, deps)
		if withdrawn then return false end
		local path, foreign = M.admitted(getenv_of(deps))
		if not path then
			if foreign then logger.warn(tag, words.foreign) end
			return false
		end
		withdrawn = true
		if not write(path, M.QUIT_REPORT, deps) then return false end
		logger.success(tag, words.quit, tostring(reason))
		return true
	end

	--- Forgets the reports (tests only).
	function reporter.reset()
		reported, withdrawn = false, false
	end

	return reporter
end

return M
