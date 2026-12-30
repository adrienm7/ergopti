--- _shared/tests/lua/settings_scope/scope_script_authority_mutation_contract.lua

--- ==============================================================================
--- MODULE: Script Config Authority Boundary Contract
--- DESCRIPTION:
--- Replays the start adoption and the change rewrite of the `[script]` rows on an
--- in-memory disk and a small manifest: the exact store calls, log lines, receipts
--- and refusal texts, and the rollback of a rewrite another writer overtook.
--- ==============================================================================

local Authority = require("settings.engine.scope.script_config_authority")
local Outdated = require("settings.engine.migration.outdated")
local Writer = require("core.text.engine.toml_codec.writer")

local SOURCE = '[script]\nsize = "large"\n'

--- Runs body with one module field replaced, then restores it.
local function with_field(owner, field, value, body)
	local original = owner[field]
	owner[field] = value
	local called, failure = pcall(body)
	owner[field] = original
	if not called then error(failure, 0) end
end

--- Builds an in-memory configuration disk, manifest, store and logger.
--- @param content string|nil Current configuration bytes.
--- @return table world
local function build(content)
	local world = { disk = { config = content }, calls = {}, logs = {}, stored = {}, refuse = {}, reports = {} }
	local function log(...)
		local parts = { ... }
		for index, part in ipairs(parts) do parts[index] = tostring(part) end
		world.calls[#world.calls + 1] = table.concat(parts, " ")
	end
	world.files = {
		read_with_status = function(path)
			if world.unreadable then return nil, "error", "device lost" end
			return world.disk[path], world.disk[path] and "ok" or "absent"
		end,
		write = function() error("a rewrite is conditional") end,
		write_if_unchanged = function(path, bytes, expected)
			log("write", path, expected.status)
			local step = world.write
			if step == nil then world.disk[path] = bytes; return true end
			world.write = nil
			if step.lands then world.disk[path] = step.bytes or bytes end
			return step.answer, step.detail, step.cleanup
		end,
		delete = function(path)
			log("delete", path)
			if world.refuse.removal then
				if world.refuse.removal == "landed" then world.disk[path] = nil end
				return false, "held"
			end
			if not world.refuse.unlink then world.disk[path] = nil end
			return true
		end,
	}
	world.entries = {
		["script.locale"] = { path = "script.locale", type = "string", platforms = { "mac", "tux" } },
		["script.size"] = { path = "script.size", type = "enum", enum_values = { "standard", "large" }, platforms = { "mac", "tux" } },
		["script.switch"] = { path = "script.switch", type = "boolean", platforms = { "mac", "tux" } },
		["script.elsewhere"] = { path = "script.elsewhere", type = "boolean", platforms = { "win" } },
		["script.nowhere"] = { path = "script.nowhere", type = "boolean" },
	}
	world.manifest = {
		find_declared_entry_by_path = function(path) return world.entries[path] end,
		sparse_operation = function(path, value)
			log("sparse", path, value)
			local key = path:match("^script%.(.+)$")
			if value == "standard" then return { section = "script", key = key, delete = true } end
			return { section = "script", key = key, value = value }
		end,
	}
	world.storage = {
		get = function(alias) log("get", alias); return world.stored[alias] end,
		set = function(alias, value)
			log("set", alias, value)
			if world.refuse.set ~= nil then return world.refuse.set end
			world.stored[alias] = value
			return true
		end,
		delete = function(alias)
			log("clear", alias)
			if world.refuse.clear ~= nil then return world.refuse.clear end
			world.stored[alias] = nil
			return true
		end,
	}
	world.logger = {}
	for _, level in ipairs({ "debug", "error", "warn" }) do
		world.logger[level] = function(tag, format, ...)
			world.logs[#world.logs + 1] = level .. " " .. tag .. ": " .. string.format(format, ...)
		end
	end
	function world.take()
		local seen = { world.calls, world.logs }
		world.calls, world.logs = {}, {}
		return seen
	end
	return world
end

--- The refusal text without the source position the runtime puts before it.
local function reason(failure) return (tostring(failure):gsub("^.-%.lua:%d+: ", "", 1)) end

--- The refusal assertion of one suite.
--- @param helpers table Driver test API.
--- @return function refuses
local function asserter(helpers)
	local eq = helpers.assert_eq
	local function refuses(message, call, label)
		eq(reason(helpers.assert_throws(call, label)), message, label)
	end
	return refuses
end

--- Adopts the named rows at start and returns the three answers.
local function adopt(world, names, extra)
	local aliases = {}
	for _, name in ipairs(names) do aliases["script." .. name] = { alias = name .. "_alias" } end
	local options = { path = "config", file_adapter = world.files, manifest = world.manifest, platform = "tux", aliases = aliases,
		storage = world.storage, logger = world.logger, log = "start" }
	for key, value in pairs(extra or {}) do options[key] = value end
	local adopted, detail, cleared
	with_field(Outdated, "report", function(segments, why, sink)
		world.reports[#world.reports + 1] = { segments, why, rawequal(sink, world.logger) }
		return true
	end, function() adopted, detail, cleared = Authority.adopt(options) end)
	return { adopted = adopted, detail = detail, cleared = cleared }
end

--- The rewrite options of one row, `script.size` unless named.
local function options(world, value, key)
	return { path = "config", file_adapter = world.files, manifest = world.manifest, key = key or "script.size", value = value }
end

--- Runs one call against each of the two rewrite entries.
local function both(call)
	for _, name in ipairs({ "rewrite", "rewrite_owned" }) do call(Authority[name], name) end
end

local AFTER = '[script]\nsize = "huge"\n'

--- A receipt of one completed rewrite, with fields overridden.
local function receipt(world, fields)
	local built = { path = "config", file_adapter = world.files, before = SOURCE, after = AFTER }
	for key, value in pairs(fields or {}) do built[key] = value end
	return built
end

--- What the aliases receive, lose and keep.
local function adoption_stores(helpers)
	local eq = helpers.assert_eq
	local refuses = asserter(helpers)
	helpers.it("requires its stores and logger", function()
		local message = "script authority needs its aliases, storage (get, set, delete) and logger"
		local world = build("")
		refuses(message, function() Authority.adopt("options") end)
		refuses(message, function() Authority.adopt({ storage = world.storage, logger = world.logger }) end)
		refuses(message, function() Authority.adopt({ aliases = {}, logger = world.logger }) end)
		refuses(message, function() Authority.adopt({ aliases = {}, storage = world.storage }) end)
		refuses(message, function() Authority.adopt({ aliases = {}, storage = { get = 1, set = 1 }, logger = world.logger }) end)
		refuses("not a script row: gestures.enabled", function() Authority.file_owns_absence("gestures.enabled") end)
		refuses("not a script row: nil", function() Authority.file_owns_absence(nil) end)
		refuses("not a script row: scripts", function() Authority.file_owns_absence("scripts") end)
		eq(Authority.file_owns_absence("script.locale"), true)
	end)

	helpers.it("writes each configured row into its alias, in path order", function()
		local world = build('[script]\nswitch = false\nsize = "LARGE"\nlocale = "fr"\n')
		world.stored.locale_alias = "fr"
		eq(adopt(world, { "switch", "size", "locale" }), { cleared = {},
			adopted = { ["script.locale"] = "fr", ["script.size"] = "large", ["script.switch"] = false } })
		eq(world.stored, { locale_alias = "fr", size_alias = "large", switch_alias = false })
		eq(world.take(), {
			{ "get locale_alias", "get size_alias", "set size_alias large", "get switch_alias", "set switch_alias false" },
			{ "debug start: config.toml script.locale = fr wins at start.", "debug start: config.toml script.size = large wins at start.",
				"debug start: config.toml script.switch = false wins at start." } })
		eq(world.reports, {})
	end)

	helpers.it("clears the alias of an absent or empty row", function()
		local world = build('[script]\nlocale = ""\n')
		world.stored = { locale_alias = "fr", switch_alias = false }
		eq(adopt(world, { "switch", "size", "locale" }),
			{ adopted = {}, cleared = { ["script.locale"] = true, ["script.switch"] = true } })
		eq(world.stored, {})
		eq(world.take(), { { "get locale_alias", "clear locale_alias", "get size_alias", "get switch_alias", "clear switch_alias" },
			{ "debug start: config.toml lacks script.locale: its native setting is cleared to the default.",
				"debug start: config.toml lacks script.switch: its native setting is cleared to the default." } })
		for _, content in ipairs({ false, "script = 3\n", "" }) do
			world = build(content or nil)
			world.stored.size_alias = "large"
			eq(adopt(world, { "size" }).cleared, { ["script.size"] = true }, tostring(content))
		end
	end)

	helpers.it("logs a refused store and does not count its row", function()
		for _, refusal in ipairs({ false, 1 }) do
			local world = build('[script]\nsize = "large"\n')
			world.stored.switch_alias, world.refuse.clear, world.refuse.set = true, refusal, refusal
			eq(adopt(world, { "size", "switch" }, { log = false }), { adopted = {}, cleared = {} })
			eq(world.logs, {
				"error script_config_authority: config.toml script.size could not be written into its native setting.",
				"error script_config_authority: config.toml lacks script.switch, but its native setting could not be cleared.",
			})
		end
	end)

	helpers.it("leaves a row the file does not own, and a value another start owner wrote", function()
		local world = build(SOURCE)
		world.stored = { size_alias = "standard", switch_alias = true }
		local owned = { ["script.size"] = true, ["script.switch"] = true }
		eq(adopt(world, { "size", "switch" }, { present_owned = owned }), { adopted = {}, cleared = { ["script.switch"] = true } })
		eq(world.stored, { size_alias = "standard" })
		eq(adopt(world, { "size" }, { present_owned = { ["script.size"] = 1 } }).adopted, { ["script.size"] = "large" })
		world = build("")
		world.stored.switch_alias = true
		with_field(Authority, "file_owns_absence", function() return false end, function()
			eq(adopt(world, { "switch" }), { adopted = {}, cleared = {} })
		end)
		eq(world.take(), { {}, {} })
	end)
end

--- Which values and files are adopted at all.
local function adoption_values(helpers)
	local eq = helpers.assert_eq
	local refuses = asserter(helpers)
	helpers.it("adopts no value this platform does not declare", function()
		local world = build('[script]\nlocale = "xx"\nsize = "huge"\nswitch = "yes"\nelsewhere = true\nnowhere = true\n')
		eq(adopt(world, { "locale", "size", "switch", "elsewhere", "nowhere" }), { adopted = {}, cleared = {} })
		eq(world.take(), { {}, {} })
		eq(world.reports, {
			{ { "script", "locale" }, "'xx' is not a shipped locale", true },
			{ { "script", "size" }, "'huge' is no longer one of its values", true },
			{ { "script", "switch" }, "the value is not a boolean", true },
		})
		world = build("[script]\nlocale = 3\n")
		adopt(world, { "locale" })
		eq(world.reports, { { { "script", "locale" }, "the value is not a string", true } })
	end)

	helpers.it("reads the declaration through the reader's declared lookup, else its entry lookup", function()
		local world = build(SOURCE)
		world.manifest.find_entry_by_path = function() error("the declared lookup wins") end
		eq(adopt(world, { "size" }).adopted, { ["script.size"] = "large" })
		world.manifest.find_entry_by_path = world.manifest.find_declared_entry_by_path
		world.manifest.find_declared_entry_by_path = nil
		eq(adopt(world, { "size" }).adopted, { ["script.size"] = "large" })
		world.manifest.find_entry_by_path = nil
		refuses("script authority needs declaration metadata", function() adopt(world, { "size" }) end)
		world = build("[script]\nunknown = 1\n")
		refuses("script authority row has no declaration: script.unknown", function() adopt(world, { "unknown" }) end)
		world = build("")
		eq(adopt(world, { "unknown" }).adopted, {}, "an absent row asks for no declaration")
		eq({ rawget(_G, "entry"), rawget(_G, "available") }, {}, "the adoption leaks no global")
	end)

	helpers.it("trusts no reading without its bytes", function()
		local world = build(SOURCE)
		world.files.read_with_status = function() return nil, "ok" end
		local answer = adopt(world, { "size" })
		eq(answer.adopted, nil)
		eq(answer.detail:sub(1, #"config.toml is unreadable: "), "config.toml is unreadable: ")
	end)

	helpers.it("adopts nothing from an unreadable or malformed file", function()
		for _, case in ipairs({ { "config.toml is not valid TOML", "[script\n" }, { "config.toml is unreadable: device lost", SOURCE, true } }) do
			local world = build(case[2])
			world.unreadable = case[3]
			world.stored.size_alias = "standard"
			eq(adopt(world, { "size" }), { detail = case[1] })
			eq(world.take(), { {}, { "error start: config.toml [script] rows were not adopted at start: " .. case[1] .. "." } })
		end
	end)
end

--- Which rows a rewrite writes and how it refuses.
local function rewrite_rows(helpers)
	local eq = helpers.assert_eq
	local refuses = asserter(helpers)
	helpers.it("requires a key and a readable file", function()
		both(function(rewrite, name)
			local world = build(SOURCE)
			refuses("script authority rewrite needs its key", function() rewrite("options") end, name)
			refuses("script authority rewrite needs its key", function() rewrite({ key = 3 }) end, name)
			world.unreadable = true
			eq({ rewrite(options(world, "standard")) }, { false, "config.toml is unreadable: device lost" }, name)
			eq(world.calls, {}, name)
		end)
	end)

	helpers.it("writes a changed, deleted or absent row and nothing else", function()
		both(function(rewrite, name)
			local world = build(SOURCE)
			eq(rewrite(options(world, "huge")), true, name)
			eq(world.disk.config, '[script]\nsize = "huge"\n', name)
			eq(rewrite(options(world, "standard")), true, name)
			eq(world.disk.config, "[script]\n", name)
			eq(world.take()[1], { "sparse script.size huge", "write config ok", "sparse script.size standard", "write config ok" }, name)
			eq(rewrite(options(world, "standard")), true, name)
			eq(world.take()[1], { "sparse script.size standard" }, "an absent neutral row is written by nobody")
			eq(rewrite(options(world, "large")), true, name)
			eq(rewrite(options(world, "large")), true, name)
			eq({ world.disk.config, world.take()[1] }, { SOURCE, { "sparse script.size large", "write config ok" } }, name)
			world = build(nil)
			eq(rewrite(options(world, "large")), true, name)
			eq(world.take()[1], { "sparse script.size large", "write config absent" }, name)
		end)
	end)

	helpers.it("leaves an absent row alone when the file does not own its absence", function()
		with_field(Authority, "file_owns_absence", function() return false end, function()
			both(function(rewrite, name)
				local world = build("[script]\n")
				eq(rewrite(options(world, "large")), true, name)
				eq(world.take()[1], {}, name)
				world = build(SOURCE)
				eq(rewrite(options(world, "huge")), true, name)
				eq(world.disk.config, '[script]\nsize = "huge"\n', "a held row is still rewritten")
			end)
		end)
	end)

	helpers.it("names a refused write and logs it for the menu", function()
		both(function(rewrite, name)
			local world = build(SOURCE)
			world.write = { answer = false, detail = "disk full" }
			eq({ rewrite(options(world, "huge")) }, { false, "config.toml was not rewritten: disk full" }, name)
			eq(world.disk.config, SOURCE, name)
		end)
		local world = build(SOURCE)
		world.write = { answer = false, detail = "disk full" }
		eq(Authority.rewrite_logged(options(world, "huge"), world.logger, "menu"), false)
		eq(world.logs, { "error menu: script.size was not changed: config.toml was not rewritten: disk full." })
		eq(Authority.rewrite_logged(options(world, "huge"), world.logger, "menu"), true)
		eq(#world.logs, 1)
	end)
end

--- The receipt of exactly what a rewrite replaced.
local function rewrite_receipts(helpers)
	local eq = helpers.assert_eq
	helpers.it("hands out a receipt of exactly what it replaced", function()
		local world = build(SOURCE)
		local _, detail, receipt = Authority.rewrite_owned(options(world, "huge"))
		eq({ detail == nil, receipt }, { true, { path = "config", file_adapter = world.files, before = SOURCE, after = '[script]\nsize = "huge"\n' } })
		_, detail, receipt = Authority.rewrite_owned(options(world, "huge"))
		eq({ detail == nil, receipt }, { true, { path = "config", file_adapter = world.files, status = "ok", noop = true,
			before = '[script]\nsize = "huge"\n', after = '[script]\nsize = "huge"\n' } })
		world = build(nil)
		_, _, receipt = Authority.rewrite_owned(options(world, "large"))
		eq(receipt, { path = "config", file_adapter = world.files, before_absent = true, after = world.disk.config })
		world = build(nil)
		_, _, receipt = Authority.rewrite_owned(options(world, "standard"))
		eq({ receipt.status, receipt.noop, receipt.before, receipt.after }, { "absent", true })
	end)

	helpers.it("keeps the native cleanup of a refused write in its receipt", function()
		local world = build(SOURCE)
		local function cleanup() return true, nil, true end
		world.write = { answer = false, detail = "lease held", cleanup = cleanup, lands = true }
		local committed, detail, receipt = Authority.rewrite_owned(options(world, "huge"))
		eq({ committed, detail }, { false, "config.toml was not rewritten: lease held" })
		eq(receipt, { path = "config", file_adapter = world.files, before = SOURCE, after = '[script]\nsize = "huge"\n', publication_cleanup = cleanup })
		eq(Authority.restore_rewrite(receipt), true)
		eq(world.disk.config, SOURCE)
	end)

	helpers.it("refuses a write that does not read back or returns no bytes", function()
		local world = build(SOURCE)
		world.write = { answer = true, lands = true, bytes = "torn" }
		local committed, detail, receipt = Authority.rewrite_owned(options(world, "huge"))
		eq({ committed, detail, receipt.before, receipt.after },
			{ false, "config.toml rewrite readback did not match", SOURCE, '[script]\nsize = "huge"\n' })
		world = build(SOURCE)
		with_field(Writer, "batch_write", function() return true, nil, nil end, function()
			eq({ Authority.rewrite_owned(options(world, "huge")) }, { false, "config.toml rewrite receipt is unavailable" })
		end)
		with_field(Writer, "batch_write", function() return false, "held", nil, function() end, nil end, function()
			eq({ Authority.rewrite_owned(options(world, "huge")) }, { false, "config.toml was not rewritten: held" })
		end)
	end)
end

--- Restoring only over its own bytes, around native leases.
local function rollback_restores(helpers)
	local eq = helpers.assert_eq
	helpers.it("restores nothing for a receipt without a write, and refuses a malformed one", function()
		local world = build(AFTER)
		eq({ Authority.restore_rewrite(nil), Authority.restore_rewrite({ noop = true }) }, { true, true })
		eq({ Authority.restore_rewrite("receipt"), Authority.restore_rewrite({ before = "x" }), Authority.restore_rewrite({ after = AFTER }),
			Authority.restore_rewrite(receipt(world, { before = 3 })), Authority.restore_rewrite(3) }, { false, false, false, false, false })
		local incomplete = receipt(world, { before = AFTER })
		incomplete.after = nil
		eq(Authority.restore_rewrite(incomplete), false, "a receipt without its published bytes proves nothing")
		incomplete.before, incomplete.before_absent, world.disk.config = nil, true, nil
		eq(Authority.restore_rewrite(incomplete), false)
		eq(Authority.restore_rewrite(receipt(world, { before = 3, publication_cleanup = function() world.calls[1] = "settled" end })), false)
		eq(world.calls, {})
	end)

	helpers.it("puts the replaced bytes back only over its own", function()
		local world = build(AFTER)
		eq({ Authority.restore_rewrite(receipt(world)), world.disk.config }, { true, SOURCE })
		eq({ Authority.restore_rewrite(receipt(world)), world.take()[1] }, { true, { "write config ok" } }, "restored bytes are not written again")
		local looked, read = 0, world.files.read_with_status
		world.files.read_with_status = function(path) looked = looked + 1; return read(path) end
		eq({ Authority.restore_rewrite(receipt(world)), looked }, { true, 1 }, "one look at a restored file is enough")
		world.disk.config = "[later]\n"
		eq({ Authority.restore_rewrite(receipt(world)), world.disk.config }, { false, "[later]\n" })
		world.disk.config = nil
		eq(Authority.restore_rewrite(receipt(world)), false)
		world.disk.config, world.unreadable = AFTER, true
		eq(Authority.restore_rewrite(receipt(world)), false)
		eq(world.calls, {})
		world.unreadable = nil
		world.write = { answer = false, detail = "disk full" }
		eq(Authority.restore_rewrite(receipt(world)), false)
		world.write = { answer = true, lands = true, bytes = "torn" }
		eq(Authority.restore_rewrite(receipt(world)), false)
	end)

	helpers.it("settles a held native lease before and after its own write", function()
		local world, release = build(AFTER), false
		local settled = 0
		local function lease() settled = settled + 1; return release, "held", true end
		local owed = receipt(world, { publication_cleanup = lease })
		eq({ Authority.restore_rewrite(owed), settled, world.calls }, { false, 1, {} })
		release = true
		world.write = { answer = false, detail = "held", lands = true, cleanup = lease }
		eq(Authority.restore_rewrite(owed), false, "the inverse's own lease is owed")
		eq({ settled, rawequal(owed.publication_cleanup, lease), world.disk.config }, { 2, true, SOURCE })
		eq({ Authority.restore_rewrite(owed), settled, owed.publication_cleanup == nil }, { true, 3, true })
		eq(world.take()[1], { "write config ok" })
	end)
end

--- Removing a created file and verifying a receipt.
local function rollback_removal(helpers)
	local eq = helpers.assert_eq
	helpers.it("removes a file it created only while it holds its own bytes", function()
		local world = build(AFTER)
		local function receipt_of(owner) return { path = "config", file_adapter = owner.files, before_absent = true, after = AFTER } end
		eq({ Authority.restore_rewrite(receipt_of(world)), world.disk.config == nil, world.take()[1] }, { true, true, { "delete config" } })
		eq({ Authority.restore_rewrite(receipt_of(world)), world.calls }, { true, {} }, "an absent file is already restored")
		world.disk.config = "[later]\n"
		eq({ Authority.restore_rewrite(receipt_of(world)), world.disk.config, world.calls }, { false, "[later]\n", {} })
		world.unreadable = true
		eq({ Authority.restore_rewrite(receipt_of(world)), world.calls }, { false, {} })
		world = build(AFTER)
		world.refuse.removal = true
		eq({ Authority.restore_rewrite(receipt_of(world)), world.disk.config }, { false, AFTER })
		world.refuse.removal = "landed"
		eq(Authority.restore_rewrite(receipt_of(world)), false, "an unacknowledged removal is not a restoration yet")
		world = build(AFTER)
		world.refuse = { unlink = true }
		eq(Authority.restore_rewrite(receipt_of(world)), false, "a removal that left the file is refused")
	end)

	helpers.it("verifies the file against its receipt", function()
		local world = build(AFTER)
		eq({ Authority.verify_rewrite(nil), Authority.verify_rewrite("receipt"), Authority.verify_rewrite(3), Authority.verify_rewrite(receipt(world)) },
			{ true, false, false, true })
		eq(Authority.verify_rewrite(receipt(world, { after = SOURCE })), false)
		eq(Authority.verify_rewrite(receipt(world, { after = 3 })), false)
		eq(Authority.verify_rewrite(receipt(world, { noop = true, status = "ok" })), true)
		eq(Authority.verify_rewrite(receipt(world, { noop = true, status = "ok", after = SOURCE })), false)
		eq(Authority.verify_rewrite(receipt(world, { noop = true, status = "absent" })), false)
		world.disk.config = nil
		eq(Authority.verify_rewrite(receipt(world)), false)
		eq(Authority.verify_rewrite(receipt(world, { noop = true, status = "absent" })), true)
		eq(Authority.verify_rewrite(receipt(world, { noop = true, status = "ok" })), false)
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("script rows adopted at start (boundaries)", function()
		adoption_stores(helpers)
		adoption_values(helpers)
	end)

	helpers.describe("script row rewrite (boundaries)", function()
		rewrite_rows(helpers)
		rewrite_receipts(helpers)
	end)

	helpers.describe("script row rollback (boundaries)", function()
		rollback_restores(helpers)
		rollback_removal(helpers)
	end)
end
