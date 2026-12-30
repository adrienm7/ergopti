--- _shared/tests/lua/settings_scope/scope_file_mutation_contract.lua

--- ==============================================================================
--- MODULE: Scope Secondary File Boundary Contract
--- DESCRIPTION:
--- Replays the second file of a scope against a scripted conditional writer: the
--- exact calls of each step, the refusal text of each failing one, and the native
--- cleanup receipts that keep the participant pending until they settle.
--- ==============================================================================

local ScopeFile = require("settings.engine.scope.file")

local SOURCE = "[rolls]\ndelay = 0.3\n"
local DELETE = { { section = "rolls", key = "delay", delete = true } }
local CREATE = { { section = "rolls", key = "delay", value = 0.5 } }

--- A disk whose next conditional writes can be scripted. Each scripted step is
--- `{ committed, effect, detail, cleanup }`; without one the write succeeds.
--- @param content string|nil Current bytes of the second file.
--- @return table world { disk, calls, script, files }.
local function build(content)
	local world = { disk = { second = content }, calls = {}, script = {} }
	local function log(...) world.calls[#world.calls + 1] = table.concat({ ... }, " ") end
	world.files = {
		read_with_status = function(path)
			if world.unreadable == path then return nil, "error", "device lost" end
			return world.disk[path], world.disk[path] and "ok" or "absent"
		end,
		write = function() error("a scope file is only written conditionally") end,
		write_if_unchanged = function(path, bytes, expected)
			log("write", path, expected.status)
			local step = table.remove(world.script, 1)
			if step == nil then
				local bytes_expected = expected.status == "ok" and expected.content or nil
				if world.disk[path] ~= bytes_expected then return false, "source changed" end
				step = { true, true }
			end
			if step[2] then world.disk[path] = step[5] or bytes end
			return step[1], step[3], step[4]
		end,
	}
	world.participant = ScopeFile.new({ path = "second", backup_path = "second.backup", files = world.files,
		remove = function(path)
			log("remove", path)
			if world.refuse_removal then return false end
			world.disk[path] = nil
			return true
		end })
	--- Builds a native cleanup receipt that stays refused until world.release.
	function world.receipt(published, name)
		return function()
			log("settle", name)
			if not world.release then return false, "lease held" end
			return true, nil, published
		end
	end
	function world.take()
		local calls = world.calls
		world.calls = {}
		return calls
	end
	return world
end

--- Builds the two assertions every section shares.
--- @param helpers table Driver test API.
--- @return function eq
--- @return function refuses Asserts the refusal text without the source position.
local function assertions(helpers)
	local eq = helpers.assert_eq
	--- The refusal text without the source position the runtime puts before it.
	local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return eq, refuses
end

local function register_lifecycle(helpers, eq, refuses)
		helpers.it("refuses an incomplete participant", function()
			local message = "scope file participant ports are incomplete"
			local function remove() return true end
			refuses(message, function() ScopeFile.new("second") end)
			for label, options in pairs({
				pathless = { backup_path = "b", remove = remove }, blank = { path = "", backup_path = "b", remove = remove },
				numbered = { path = 1, backup_path = "b", remove = remove }, backupless = { path = "a", remove = remove },
				numbered_backup = { path = "a", backup_path = 1, remove = remove }, shared = { path = "a", backup_path = "a", remove = remove },
				keeping = { path = "a", backup_path = "b" }, named_remover = { path = "a", backup_path = "b", remove = "rm" },
			}) do refuses(message, function() ScopeFile.new(options) end, label) end
			refuses("scope file adapter must be a table",
				function() ScopeFile.new({ path = "a", backup_path = "b", remove = remove, files = "disk" }) end)
			eq(ScopeFile.new({ path = "a", backup_path = "b", remove = remove }).pending(), false, "the adapter is optional")
		end)

		helpers.it("owes nothing and knows nothing before its preparation", function()
			local participant = build(SOURCE).participant
			eq({ participant.candidate() == nil, participant.source() == nil, participant.pending() }, { true, true, false })
			eq(participant.restore(), true)
			refuses("a scope file must be prepared before its target is known", participant.target)
			refuses("a scope file must be prepared before its backup", participant.backup)
			refuses("a scope file must be prepared before its publication", participant.publish)
		end)

		helpers.it("prepares once, and again only after a refused reading", function()
			local world = build(SOURCE)
			world.unreadable = "second"
			local prepared, detail = world.participant.prepare(DELETE)
			eq(prepared, false)
			helpers.assert_contains(tostring(detail), "device lost")
			eq(world.participant.candidate(), nil)
			world.unreadable = nil
			eq(world.participant.prepare(DELETE), true)
			eq(world.participant.candidate(), "[rolls]\n")
			eq(world.participant.source(), { status = "ok", content = SOURCE })
			eq(world.participant.target(), { status = "ok", content = "[rolls]\n" })
			refuses("a scope file is prepared once", function() world.participant.prepare(DELETE) end)
			eq(world.calls, {}, "a preparation writes nothing")
		end)

		helpers.it("runs backup, publication and restoration once each", function()
			local world = build(SOURCE)
			local participant = world.participant
			participant.prepare(DELETE)
			eq({ participant.backup() }, { true })
			eq(world.disk["second.backup"], SOURCE)
			eq({ participant.publish() }, { true })
			eq({ world.disk.second, participant.pending() }, { "[rolls]\n", false })
			eq(participant.restore(), true)
			eq({ world.disk.second, participant.pending() }, { SOURCE, false })
			eq(world.take(), { "write second.backup absent", "write second ok", "write second ok" })
			eq(participant.restore(), true)
			eq(world.take(), {}, "a settled inverse is never replayed")
		end)

		helpers.it("keeps the inverse of each participant apart", function()
			local first, second = build(SOURCE), build("[rolls]\ndelay = 9\n")
			first.participant.prepare(DELETE)
			second.participant.prepare(DELETE)
			eq({ first.participant.publish(), second.participant.publish() }, { true, true })
			eq({ first.participant.restore(), second.participant.restore() }, { true, true })
			eq({ first.disk.second, second.disk.second }, { SOURCE, "[rolls]\ndelay = 9\n" })
		end)
end

local function register_files(helpers, eq, refuses)
		helpers.it("leaves an unchanged file alone, present or absent", function()
			local world = build("[other]\nkey = 1\n")
			eq(world.participant.prepare(DELETE), true)
			eq({ world.participant.backup(), world.participant.publish(), world.participant.restore() }, { true, true, true })
			eq(world.participant.target(), { status = "ok", content = "[other]\nkey = 1\n" })
			eq(world.calls, {})
			world = build(nil)
			eq(world.participant.prepare({}), true)
			eq(world.participant.candidate(), "")
			eq({ world.participant.backup(), world.participant.publish(), world.participant.restore() }, { true, true, true })
			eq({ world.participant.source(), world.participant.target() }, { { status = "absent" }, { status = "absent" } })
			eq({ world.calls, world.disk }, { {}, {} })
		end)

		helpers.it("creates an absent file without a backup and removes it again", function()
			local world = build(nil)
			local participant = world.participant
			participant.prepare(CREATE)
			eq({ participant.backup(), participant.publish() }, { true, true })
			eq(participant.source(), { status = "absent" })
			eq(participant.target(), { status = "ok", content = participant.candidate() })
			eq(world.disk, { second = participant.candidate() })
			world.refuse_removal = true
			eq({ participant.restore(), participant.pending() }, { false, true })
			world.refuse_removal = false
			eq({ participant.restore(), participant.pending() }, { true, false })
			eq(world.disk, {})
			eq(world.calls, { "write second absent", "remove second", "remove second" })
		end)

		helpers.it("names a refused backup and a backup that does not read back", function()
			local world = build(SOURCE)
			world.participant.prepare(DELETE)
			world.script = { { false, false, "disk full" } }
			eq({ world.participant.backup() }, { false, "backup refused: disk full" })
			world.script = { { true, true, nil, nil, "torn" } }
			eq({ world.participant.backup() }, { false, "backup verification failed" })
			world.disk["second.backup"] = nil
			world.script = { { true, false } }
			eq({ world.participant.backup() }, { false, "backup verification failed" })
			eq({ world.disk.second, world.participant.pending() }, { SOURCE, false })
		end)
end

local function register_receipts(helpers, eq, refuses)
		helpers.it("names a refused publication and owes nothing for it", function()
			local world = build(SOURCE)
			world.participant.prepare(DELETE)
			world.script = { { false, false, "disk full" } }
			eq({ world.participant.publish() }, { false, "disk full" })
			eq({ world.participant.pending(), world.participant.restore() }, { false, true })
			eq(world.take(), { "write second ok" }, "nothing was published, so nothing is written back")
		end)

		helpers.it("keeps the backup's native receipt until it settles", function()
			local world = build(SOURCE)
			local participant = world.participant
			participant.prepare(DELETE)
			world.script = { { false, true, "lease held", world.receipt(true, "backup") } }
			eq({ participant.backup() }, { false, "backup refused: lease held" })
			eq(participant.pending(), true)
			eq({ participant.restore(), participant.pending() }, { false, true })
			world.release = true
			eq({ participant.restore(), participant.pending() }, { true, false })
			eq(participant.restore(), true)
			eq(world.take(), { "write second.backup absent", "settle backup", "settle backup" })
		end)

		helpers.it("settles a refused publication's receipt before it restores", function()
			for _, effect in ipairs({ true, false }) do
				local world = build(SOURCE)
				local participant = world.participant
				participant.prepare(DELETE)
				world.script = { { false, effect, "lease held", world.receipt(effect, "publication") } }
				eq({ participant.publish() }, { false, "lease held" })
				eq(participant.pending(), true)
				eq({ participant.restore(), participant.pending() }, { false, true })
				world.release = true
				eq({ participant.restore(), participant.pending() }, { true, false })
				eq(world.disk.second, SOURCE)
				local expected = { "write second ok", "settle publication", "settle publication" }
				if effect then expected[4] = "write second ok" end
				eq(world.take(), expected)
			end
		end)

		helpers.it("stays pending while the inverse's own receipt is held", function()
			local world = build(SOURCE)
			local participant = world.participant
			participant.prepare(DELETE)
			eq(participant.publish(), true)
			world.script = { { false, true, "lease held", world.receipt(true, "inverse") } }
			eq({ participant.restore(), participant.pending() }, { false, true })
			eq({ participant.restore(), participant.pending() }, { false, true })
			world.release = true
			eq({ participant.restore(), participant.pending() }, { true, false })
			eq(world.disk.second, SOURCE)
			eq(world.take(), { "write second ok", "write second ok", "settle inverse", "settle inverse" },
				"an inverse that already wrote is verified, never written twice")
		end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	local eq, refuses = assertions(helpers)
	helpers.describe("scope secondary file (boundaries)", function()
		register_lifecycle(helpers, eq, refuses)
		register_files(helpers, eq, refuses)
		register_receipts(helpers, eq, refuses)
	end)
end
