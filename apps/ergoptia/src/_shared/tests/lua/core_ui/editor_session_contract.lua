--- _shared/tests/lua/core_ui/editor_session_contract.lua

--- ==============================================================================
--- MODULE: Editor Session Contract
--- DESCRIPTION:
--- What a page and an editor see of the shared session life: which messages are
--- answered while a port runs or the window is gone, how a failed port is
--- reported, and how a badly built editor is refused. Run by both drivers.
--- ==============================================================================

local M = {}

local PREFIX = "editor_session_contract.lua:"

--- The line this function is called from.
local function here() return debug.getinfo(2, "l").currentline end

--- A ready session of a class whose handlers call the port the test gives them.
local function ready_session(EditorSession)
	local Session = {}
	Session.__index = Session
	function Session:state() return { token = self.token } end
	function Session:close() self.closed = true end
	EditorSession.extend(Session, {
		work = function(self, message) return self:run(message.port, self) end,
	})
	local session = setmetatable({ token = "t-1", closed = false, busy = false, ready = false }, Session)
	session:handle("ready")
	return session
end

--- Asserts that a message is neither answered nor closes the window.
local function ignored(helpers, session, payload, what)
	local reply, close = session:handle(payload)
	helpers.assert_nil(reply, what)
	helpers.assert_eq(close, false, what)
end

local function register_messages(helpers, EditorSession)
	helpers.describe("editor session messages", function()
		helpers.it("refuses every message while a port runs, then hears the next", function()
			local session = ready_session(EditorSession)
			local during = 0
			local reply = session:handle({ action = "work", session = "t-1", port = function(inner)
				ignored(helpers, inner, "ready", "ready during a port")
				ignored(helpers, inner, { action = "cancel", session = "t-1" }, "cancel during a port")
				during = during + 1
				return "done"
			end })
			helpers.assert_eq(during, 1)
			helpers.assert_eq(reply, "done")
			helpers.assert_eq(session.closed, false)
			helpers.assert_eq(session:handle("ready"), { token = "t-1" })
		end)

		helpers.it("reports a raised port as it was raised and stays usable", function()
			local session = ready_session(EditorSession)
			local ok, failure = pcall(session.handle, session,
				{ action = "work", session = "t-1", port = function() error("disk gone", 0) end })
			helpers.assert_eq(ok, false)
			helpers.assert_eq(failure, "disk gone")
			helpers.assert_eq(session:handle("ready"), { token = "t-1" })
		end)

		helpers.it("answers nothing to what is not a message of this page", function()
			local session = ready_session(EditorSession)
			ignored(helpers, session, nil, "nothing")
			ignored(helpers, session, 42, "a number")
			ignored(helpers, session, "hello", "another word")
			ignored(helpers, session, { action = "work", session = "t-0" }, "a replaced page")
			ignored(helpers, session, { action = "unknown", session = "t-1" }, "an unknown action")
			ignored(helpers, session, { action = "cancel", session = "t-0" }, "a replaced page's cancel")
			helpers.assert_eq(session.closed, false)
			session.closed = true
			ignored(helpers, session, "ready", "a closed session")
		end)

		helpers.it("closes on a cancel sent before the page had its token", function()
			local session = ready_session(EditorSession)
			local reply, close = session:handle({ action = "cancel", session = "" })
			helpers.assert_nil(reply)
			helpers.assert_eq(close, true)
			helpers.assert_eq(session.closed, true)
		end)
	end)
end

local function register_ports(helpers, EditorSession)
	helpers.describe("editor session required ports", function()
		--- Builds as an editor's M.new() does, so the error names its caller.
		local function new(opts)
			EditorSession.require_ports(opts, "sample editor", "driver", { "read" })
		end

		--- Asserts the whole report of a refused build, blamed on the caller of new.
		local function refused(opts, message)
			local line
			local ok, failure = pcall(function()
				line = here(); new(opts)
			end)
			helpers.assert_eq(ok, false, message)
			local position = PREFIX .. line .. ": " .. message
			helpers.assert_eq(failure:sub(-#position), position)
		end

		helpers.it("accepts a driver name and every port", function()
			helpers.assert_eq(pcall(new, { driver = "d", read = function() end }), true)
		end)

		helpers.it("names what is missing to whoever built the editor", function()
			local whole = "The sample editor needs its driver and its ports."
			refused(nil, whole)
			refused({ read = function() end }, whole)
			refused({ driver = 1, read = function() end }, whole)
			refused({ driver = "d" }, "The sample editor needs its read port.")
			refused({ driver = "d", read = true }, "The sample editor needs its read port.")
		end)
	end)
end

--- Registers the contract with one driver's test helpers.
--- @param helpers table
function M.register(helpers)
	local EditorSession = require("core.ui.engine.editor_session")
	register_messages(helpers, EditorSession)
	register_ports(helpers, EditorSession)
end

return M
