--- tests/unit/updater/engine/install/test_release_install_owners.lua

--- ==============================================================================
--- MODULE: Versions Window Install Ownership
--- DESCRIPTION:
--- A click starts an install only for the page and native owner that admitted
--- it, an installed release waits for its restart, and a failure offers actions
--- only while its operation is still the current one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Install = helpers.load_module("updater.engine.release_install")
local World = require("tests.support.updater.install_session")
local world = World.world

local function refuses(w, what)
	helpers.assert_eq(w.session.install("v2", "main"), false, what)
	helpers.assert_eq({ w.count("backup"), #w.reports }, { 0, 0 }, what)
end

helpers.describe("install admission", function()
	helpers.it("(versions-admission) a guarded host needs both its owner and its check", function()
		refuses(world({ acceptance_owner = function() return 1 end }), "no check")
		refuses(world({ acceptance_current = function() return true end }), "no owner")
		refuses(world({ acceptance_owner = function() error("gone") end,
			acceptance_current = function() return true end }), "owner raises")
		for _, current in ipairs({ function() return false end, function() return "yes" end, function() error("gone") end }) do
			refuses(world({ acceptance_owner = function() return 1 end, acceptance_current = current }), "check")
		end
		local asked
		local w = world({ acceptance_owner = function(tag, channel) return tag .. channel end,
			acceptance_current = function(owner) asked = owner; return true end })
		helpers.assert_eq({ w.session.install("v2", "main"), asked }, { true, "v2main" })
	end)

	helpers.it("(versions-admission) a click whose page closed while it was admitted starts nothing", function()
		for _, port in ipairs({ "acceptance_owner", "acceptance_current", "blocked", "find_release" }) do
			local w
			local overrides = { acceptance_owner = function() return 1 end, acceptance_current = function() return true end }
			local answer = { acceptance_owner = 1, acceptance_current = true, find_release = { tag = "v2" } }
			overrides[port] = function() w.session.retire(); return answer[port] end
			w = world(overrides)
			refuses(w, port)
		end
		for _, overrides in ipairs({ { blocked = function() return "source_run" end },
			{ find_release = function() return nil end } }) do
			local w = world(overrides)
			w.on_log = function() w.session.retire() end
			refuses(w, "retired by the log")
		end
	end)

	helpers.it("(versions-admission) a click overtaken by another install gives way to it", function()
		for _, finished in ipairs({ false, true }) do
			local w, nested
			w = world({ acceptance_owner = function() return 1 end, acceptance_current = function()
				if not nested then
					nested = true
					helpers.assert_eq(w.session.install("v3"), true)
					if finished then w.done(nil, Install.REASON.verify) end
				end
				return true
			end })
			helpers.assert_eq(w.session.install("v2"), false)
			helpers.assert_eq({ w.count("backup"), w.reports[1].tag }, { 1, "v3" })
		end
	end)

	helpers.it("(versions-admission) the native owner is asked again before anything is written", function()
		local function guarded(second, overrides)
			local calls = 0
			overrides = overrides or {}
			overrides.acceptance_owner = function() return 1 end
			overrides.acceptance_current = function()
				calls = calls + 1
				if calls > 3 then return second() end
				return true
			end
			return world(overrides)
		end
		local w = guarded(function() return true end)
		helpers.assert_eq(w.session.install("v2"), true)
		for _, second in ipairs({ function() return false end, function() error("gone") end }) do
			local refused = guarded(second)
			refuses(refused, "second check")
			helpers.assert_eq(refused.session.busy(), false)
		end
		local closing
		closing = guarded(function() return true end, { failure_owner = function() closing.session.retire() end })
		refuses(closing, "closed while the owner was read")
		helpers.assert_eq(closing.session.busy(), false)
	end)

end)

helpers.describe("install transaction admission", function()
	helpers.it("(versions-admission) a transaction the host refuses or a closed page starts nothing", function()
		for _, accept in ipairs({ function() return false end, function() error("gone") end }) do
			local w = world({ accept_execution = accept })
			refuses(w, "accept")
			helpers.assert_eq(w.session.busy(), false)
		end
		local closing
		closing = world({ accept_execution = function() closing.session.retire(); return true end })
		refuses(closing, "closed during acceptance")
		helpers.assert_eq(closing.session.busy(), false)
		local plain
		plain = world({ failure_owner = function() plain.session.retire() end })
		refuses(plain, "closed while the owner was read")
		helpers.assert_eq(plain.session.busy(), false)
		local seen
		local w = world({ failure_owner = function() return "own" end,
			accept_execution = function(owner, release) seen = { owner, release.tag }; return true end })
		helpers.assert_eq({ w.session.install("v2"), seen }, { true, { "own", "v2" } })
	end)

	helpers.it("(versions-admission) an unreadable native owner fails the install", function()
		local w = world({ failure_owner = function() error("gone") end })
		helpers.assert_eq(w.session.install("v2"), false)
		helpers.assert_eq({ w.last(), w.session.busy(), w.count("backup") },
			{ { tag = "v2", phase = "failed", reason_key = Install.REASON.unexpected }, false, 0 })
		helpers.assert_true(w.said("error tag The Versions native failure owner could not be inspected."))
		local closed
		closed = world({ failure_owner = function() closed.session.retire(); error("gone") end })
		refuses(closed, "closed page")
	end)

	helpers.it("(versions-retire) a closed page hears no more, and the install goes on", function()
		local w
		w = world({ backup = function() w.session.retire(); return { path = "/backup" } end })
		helpers.assert_eq(w.run(), true)
		helpers.assert_eq({ w.phases(), w.count("restart") }, { "backing_up", 1 })
	end)

	helpers.it("(versions-report) a page that cannot be told is logged and does not stop the install", function()
		local w = world({ report = function() error("page gone") end })
		w.run()
		helpers.assert_eq(w.count("restart"), 1)
		helpers.assert_true(w.said("error tag The Versions page could not be told the install phase:"))
		helpers.assert_true(w.said("page gone"))
	end)
end)

local function refused_restart(overrides)
	overrides = overrides or {}
	overrides.restart = overrides.restart or function() return false end
	local w = world(overrides)
	w.run()
	return w
end
local PENDING = { tag = "v2", phase = "restart_pending", backup_path = "/backup" }

helpers.describe("installed release waiting for its restart", function()
	helpers.it("(versions-pending) is held, not failed, and nothing else installs", function()
		local changes = 0
		local w = refused_restart({ pending_changed = function() changes = changes + 1 end })
		helpers.assert_eq({ w.last(), w.session.busy(), w.session.pending(), changes },
			{ PENDING, true, { tag = "v2", backup_path = "/backup" }, 1 })
		helpers.assert_true(w.said("warn tag Release v2 is installed and waits for a restart: the restart was refused (refused)."))
		helpers.assert_eq(w.session.install("v3"), false)
		helpers.assert_eq(w.last(), PENDING)
		helpers.assert_true(w.said("warn tag Refused to install v3: release v2 is installed and waits for a restart."))
		helpers.assert_eq(w.session.complete_restart(), false)
		helpers.assert_true(w.said("warn tag The restart that completes release v2 was refused again (refused); it still waits."))
		w.ports.restart = function() return true end
		helpers.assert_eq(w.session.complete_restart(), true)
		helpers.assert_eq({ w.last().phase, w.session.pending(), changes }, { "restarting", nil, 2 })
		helpers.assert_eq(w.said("could not be told"), false)
		helpers.assert_true(w.said("info tag Restarting on installed release v2."))
		helpers.assert_eq(w.session.complete_restart(), false)
		helpers.assert_true(w.said("warn tag Refused a restart request: no installed release waits for one."))
	end)

	helpers.it("(versions-pending) says why a restart raised", function()
		local w = refused_restart({ restart = function() error("no session bus") end })
		helpers.assert_true(w.said("the restart was refused ("))
		helpers.assert_true(w.said("no session bus"))
		w.logs = {}
		helpers.assert_eq(w.session.complete_restart(), false)
		helpers.assert_true(w.said("no session bus"))
	end)

end)

helpers.describe("bounded wait of an installed release", function()
	helpers.it("(versions-expiry) reports a lapsed wait once, as not installed", function()
		local expire
		local w = refused_restart({ restart_pending_expiry = function(_, _, lapse) expire = lapse; return true end })
		helpers.assert_eq(w.said("could not be bounded"), false)
		expire()
		helpers.assert_eq(w.last(), { tag = "v2", phase = "failed", reason_key = Install.REASON.restart_expired,
			backup_path = "/backup" })
		helpers.assert_eq(w.session.busy(), false)
		helpers.assert_true(w.said("warn tag Release v2 was not installed:"))
		local shown = #w.reports
		expire()
		helpers.assert_eq(#w.reports, shown)
	end)

	helpers.it("(versions-expiry) a wait that cannot be bounded is logged and still holds", function()
		for _, case in ipairs({ { function() return false end, "(refused)" }, { function() return "yes" end, "(refused)" },
			{ function() error("no timer") end, "no timer" } }) do
			local w = refused_restart({ restart_pending_expiry = case[1] })
			helpers.assert_true(w.said("error tag The wait of installed release v2 could not be bounded"))
			helpers.assert_true(w.said(case[2]), case[2])
			helpers.assert_eq(w.session.busy(), true)
		end
	end)

	helpers.it("(versions-pending) a release restarted by its own announcement is not held again", function()
		for _, port in ipairs({ "pending_changed", "report" }) do
			local w, armed, done_once
			local restarts = 0
			local overrides = { restart = function() restarts = restarts + 1; return restarts > 1 end,
				restart_pending_expiry = function() armed = true; return true end }
			overrides[port] = function(message)
				if done_once or (port == "report" and message.phase ~= "restart_pending") then return end
				done_once = true
				w.session.complete_restart()
			end
			if port == "report" then
				local tell = overrides.report
				overrides.report = function(message) w.reports[#w.reports + 1] = message; tell(message) end
			end
			w = world(overrides)
			w.run()
			helpers.assert_eq({ restarts, armed, w.session.pending(), w.last().phase }, { 2, nil, nil, "restarting" }, port)
		end
	end)

	helpers.it("(versions-pending) a restart asked again from inside the restart counts once", function()
		local w, inner
		local restarts = 0
		w = world({ restart = function()
			restarts = restarts + 1
			if restarts == 2 then inner = w.session.complete_restart() end
			return restarts > 1
		end })
		w.run()
		local shown = #w.reports
		helpers.assert_eq({ w.session.complete_restart(), inner, restarts, #w.reports - shown }, { false, true, 3, 1 })
	end)

	helpers.it("(versions-pending) a page that cannot be told of the held release is logged", function()
		local w = refused_restart({ pending_changed = function() end })
		helpers.assert_eq({ w.said("could not be told"), w.said("could not be announced") }, { false, false })
		w.ports.report = function() error("page gone") end
		w.session.install("v3")
		helpers.assert_true(w.said("error tag The Versions page could not be told the install phase:"))
	end)

	helpers.it("(versions-pending) a menu that cannot redraw is logged", function()
		local w = refused_restart({ pending_changed = function() error("no menu") end })
		helpers.assert_true(w.said("error tag The held install could not be announced:"))
		helpers.assert_true(w.said("no menu"))
	end)

	helpers.it("(versions-pending) a held release reaches whichever page is open now", function()
		local w = refused_restart({ failure_owner = function() return "old page" end })
		w.session.retire()
		w.session.install("v3")
		helpers.assert_eq({ w.last(), w.owners[#w.reports] }, { PENDING })
	end)
end)
