--- tests/unit/diagnostics/adapters/test_runtime_owner_ports_state.lua

--- ==============================================================================
--- MODULE: Owned Runtime Ports State (macOS)
--- DESCRIPTION:
--- The closed-Karabiner marker, the install journal, the state observers and the
--- assembled ports of diagnostics/adapters/runtime_owner_ports.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.diagnostics.runtime_owner_ports_fixture")

local Origin = require("keyboard.engine.runtime_install_names").ORIGIN
local with_module = Fixture.with_module
local manifest_fake = Fixture.manifest_fake





-- =====================================
-- =====================================
-- ======= 1/ Marker And Journal =======
-- =====================================
-- =====================================

helpers.describe("owned runtime ports: closed-Karabiner marker", function()
	local path = "/home/u/cfg/closed"

	helpers.it("reads, writes and clears the expanded marker file", function()
		with_module({}, function(module, world)
			local marker = module.marker()
			helpers.assert_eq(marker.get(), false)
			world.files[path] = "closed\n"
			helpers.assert_eq(marker.get(), true)
			helpers.assert_eq(marker.set(), true)
			helpers.assert_eq(world.prepared, { path })
			helpers.assert_eq(world.written, { { path, "closed\n" } })
			helpers.assert_eq(marker.clear(), true)
			helpers.assert_eq(world.deleted, { path })
		end)
	end)

	helpers.it("reports only literal success", function()
		with_module({}, function(module, world)
			local marker = module.marker()
			world.prepare_result = "yes"
			helpers.assert_eq(marker.set(), false)
			helpers.assert_eq(#world.written, 0)
			world.prepare_result, world.write_result = true, nil
			helpers.assert_eq(marker.set(), false)
			world.delete_result = "yes"
			helpers.assert_eq(marker.clear(), false)
		end)
	end)
end)

helpers.describe("owned runtime ports: install journal", function()
	local path = "/home/u/art/journal"

	-- Reading a valid record is pinned by test_runtime_owner_ports_journal_read.lua.
	helpers.it("answers nothing, silently, when there is no journal", function()
		with_module({}, function(module, world)
			helpers.assert_nil(module.install_journal().read())
			helpers.assert_eq(world.warnings, {})
		end)
	end)

	helpers.it("treats any other content as no attempt and warns", function()
		with_module({}, function(module, world)
			local journal = module.install_journal()
			for index, text in ipairs({ "x|failed", "1|unknown", "1|failed\nmore", "|failed", "1failed", true }) do
				world.files[path] = text
				helpers.assert_nil(journal.read(), tostring(text))
				helpers.assert_eq(#world.warnings, index)
			end
			helpers.assert_eq(world.warnings[1],
				"The owned runtime install journal is unreadable; it counts as no attempt.")
		end)
	end)

	helpers.it("writes the record and refuses an invalid one", function()
		with_module({}, function(module, world)
			local journal = module.install_journal()
			helpers.assert_eq(journal.write(2, "running"), true)
			helpers.assert_eq(world.prepared, { path })
			helpers.assert_eq(world.written, { { path, "2|running\n" } })
			helpers.assert_eq(journal.write(1, "running"), true)
			for _, bad in ipairs({ { 0, "running" }, { -1, "running" }, { 1.5, "running" }, { "1", "running" },
				{ 1, "nope" } }) do
				local ok, err = pcall(journal.write, bad[1], bad[2])
				helpers.assert_eq(ok, false)
				helpers.assert_contains(err, "Invalid install journal record")
			end
			world.write_result = false
			helpers.assert_eq(journal.write(1, "failed"), false)
			world.write_result, world.prepare_result = true, false
			helpers.assert_eq(journal.write(1, "failed"), false)
		end)
	end)

	helpers.it("clears only an existing journal", function()
		with_module({}, function(module, world)
			local journal = module.install_journal()
			helpers.assert_eq(journal.clear(), true)
			helpers.assert_eq(world.deleted, {})
			world.files[path] = "1|failed"
			helpers.assert_eq(journal.clear(), true)
			helpers.assert_eq(world.deleted, { path })
			world.delete_result = nil
			helpers.assert_eq(journal.clear(), false)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Observers =======
-- ============================
-- ============================

--- Fakes of the owner and driver reasons, an approval watch and an update offer.
local function observer_fakes()
	local log = { watches = {}, starts = 0, offers = {}, offered = {}, covered = {} }
	return {
		["keyboard.engine.runtime.component_update"] = { new = function(ports)
			log.offers[#log.offers + 1] = ports
			return function(reason)
				log.offered[#log.offered + 1] = reason
				return log.covered[reason] == true
			end
		end },
		["keyboard.adapters.runtime.owner"] = { USER_BLOCKS = { blocked = true, never = true, gone = true, asleep = true },
			REASON = { NOT_INSTALLED = "never" } },
		["keyboard.adapters.runtime.vhid"] = { REASON_ABSENT = "gone", REASON_NOT_ACTIVE = "asleep" },
		["keyboard.adapters.runtime.approval_watch"] = { new = function(ports)
			log.watches[#log.watches + 1] = ports
			return { start = function() log.starts = log.starts + 1 end }
		end },
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn) log.after = { seconds, fn }; return "handle" end,
			cancel = function(handle) log.cancelled = handle; return "cancelled" end },
	}, log
end

helpers.describe("owned runtime ports: block notice", function()
	helpers.it("requires a notifier and raises once, for a block of a failed or unavailable owner", function()
		local fakes = observer_fakes()
		with_module({ fakes = fakes }, function(module)
			local ok, err = pcall(module.block_notice, nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "Missing notifier")
			local shown = {}
			local observe = module.block_notice(function(text) shown[#shown + 1] = text end)
			observe("ready", "blocked")
			observe("unavailable", "not_a_block")
			helpers.assert_eq(shown, {})
			observe("failed", "blocked")
			observe("unavailable", "blocked")
			helpers.assert_eq(shown, { "text:notify.karabiner.owned_blocked" })
		end)
	end)
end)

local function observing(options, body)
	local fakes, log = observer_fakes()
	options.fakes = fakes
	with_module(options, function(module, world)
		local shown = {}
		local observe = module.automatic_observer(function(text) shown[#shown + 1] = text end)
		body(module, observe, shown, log, world)
	end)
end

helpers.describe("owned runtime ports: automatic observer", function()
	helpers.it("closes the journal on admission and logs a failed close", function()
		observing({}, function(module, observe, shown, _, world)
			world.files["/home/u/art/journal"] = "1|failed"
			observe("admitted", "blocked")
			helpers.assert_eq(world.deleted, { "/home/u/art/journal" })
			helpers.assert_eq(world.errors, {})
			world.delete_result = false
			observe("ready", "blocked")
			helpers.assert_eq(world.errors, { "The owned runtime install journal could not be cleared after admission." })
			helpers.assert_eq(shown, {})
		end)
	end)

	helpers.it("watches the approval of an inactive driver and keeps the notice", function()
		observing({}, function(_, observe, shown, log)
			observe("failed", "asleep")
			helpers.assert_eq(log.starts, 0, "only an unavailable owner waits for approval")
			observe("unavailable", "blocked")
			helpers.assert_eq(log.starts, 0)
			observe("unavailable", "asleep")
			observe("unavailable", "asleep")
			helpers.assert_eq(log.starts, 2)
			helpers.assert_eq(#log.watches, 1)
			helpers.assert_eq(#shown, 1)
		end)
	end)

	helpers.it("stays quiet about a runtime never installed", function()
		observing({}, function(_, observe, shown)
			observe("unavailable", "never")
			observe("unavailable", "gone")
			helpers.assert_eq(shown, {})
			observe("unavailable", "blocked")
			helpers.assert_eq(#shown, 1)
		end)
	end)

	helpers.it("leaves a block the update offer covers to that offer", function()
		observing({}, function(_, observe, shown, log)
			log.covered.blocked = true
			observe("unavailable", "blocked")
			helpers.assert_eq(shown, {})
			observe("ready", "blocked")
			helpers.assert_eq(log.offered, { "blocked" }, "a working runtime needs no update")
			log.covered.blocked = nil
			observe("unavailable", "blocked")
			helpers.assert_eq(#shown, 1)
		end)
	end)

	helpers.it("tells the update offer of a former component and of the pinned version", function()
		observing({}, function(module, _, _, log, world)
			helpers.assert_eq(#log.offers, 1)
			local ports = log.offers[1]
			helpers.assert_eq(ports.version(), Fixture.MANIFEST.runtime.version)
			helpers.assert_eq(ports.former_present(), false)
			helpers.assert_eq(module.earlier_component_present(), false)
			world.files["/lib/current"] = true
			helpers.assert_eq(ports.former_present(), false, "the current folder is no former one")
			helpers.assert_eq(module.earlier_component_present(), true)
			world.files["/lib/current"], world.files["/lib/older"] = nil, true
			helpers.assert_eq(ports.former_present(), true)
			helpers.assert_eq(module.earlier_component_present(), true)
		end)
	end)
end)

helpers.describe("owned runtime ports: field run observer", function()
	for _, case in ipairs({ { name = "environment", env = "1" }, { name = "development source", dev = true } }) do
		helpers.it("only notices during a field run named by the " .. case.name, function()
			observing({ env = case.env, dev = case.dev }, function(_, observe, shown, log, world)
				world.files["/home/u/art/journal"] = "1|failed"
				observe("ready", "blocked")
				observe("unavailable", "asleep")
				helpers.assert_eq(world.deleted, {})
				helpers.assert_eq(log.starts, 0)
				helpers.assert_eq(log.offered, {})
				helpers.assert_eq(shown, { "text:notify.karabiner.owned_blocked" })
			end)
		end)
	end

	helpers.it("offers no reload retry once either sign of a field run is there", function()
		for sign, value in pairs({ env = "1", dev = true }) do
			local options = {}
			observing(options, function(_, observe, _, log)
				options[sign] = value
				observe("unavailable", "asleep")
				helpers.assert_eq(log.watches[1].progress.origin, Origin.APPROVAL)
				helpers.assert_nil(log.watches[1].progress.retry, sign)
			end)
		end
	end)

	helpers.it("builds the approval watch with its real ports and a reload retry", function()
		observing({}, function(module, observe, _, log, world)
			observe("unavailable", "asleep")
			local ports = log.watches[1]
			helpers.assert_eq(ports.now(), 2.5)
			local fn = function() end
			helpers.assert_eq(ports.after(3, fn), "handle")
			helpers.assert_eq(log.after[1], 3)
			helpers.assert_true(rawequal(log.after[2], fn))
			helpers.assert_eq(ports.cancel("h"), "cancelled")
			helpers.assert_eq(log.cancelled, "h")
			helpers.assert_eq(ports.open_settings("url"), "opened")
			helpers.assert_eq(world.opened, { "url" })
			ports.reload()
			helpers.assert_eq(world.reloads, 1)
			helpers.assert_true(rawequal(ports.version, module.virtual_hid_extension_version))
			helpers.assert_eq(ports.progress.origin, Origin.APPROVAL)
			ports.progress.retry()
			helpers.assert_eq(world.reloads, 2)
			local answers = {}
			ports.listing(function(v) answers[#answers + 1] = { v = v } end)
			local call = world.execs[1]
			helpers.assert_eq({ call[1], call[2], call[3] }, { "/usr/bin/systemextensionsctl", { "list" }, 5 })
			call[4](0, "list")
			call[4](1, "list")
			helpers.assert_eq(answers, { { v = "list" }, {} })
		end)
	end)
end)





-- ========================
-- ========================
-- ======= 3/ Ports =======
-- ========================
-- ========================

local function port_fakes()
	local fakes, log = observer_fakes()
	local closer, restore, detect = function() end, function() end, function() end
	local capture = {}
	fakes["keyboard.adapters.karabiner.coexistence"] = { new = function()
		return { detect = detect, close = closer, restore = restore } end }
	fakes["keyboard.adapters.runtime.activation"] = { remembering_close = function(close, marker, announce)
		log.remember = { close = close, marker = marker, announce = announce }
		return "remembering"
	end }
	fakes["diagnostics.adapters.runtime_capture_port"] = { new = function() return capture end }
	fakes["keyboard.adapters.runtime.manifest"] = manifest_fake()
	fakes["keyboard.adapters.runtime.artifact_fetch"] = {
		installed_matches = function(...) log.matched = { ... } end }
	log.closer, log.restore, log.detect, log.capture = closer, restore, detect, capture
	return fakes, log
end

helpers.describe("owned runtime ports: assembled ports", function()
	helpers.it("assembles the activation ports around the given owner", function()
		local fakes, log = port_fakes()
		with_module({ fakes = fakes }, function(module)
			local owner, consent, reload = {}, function() end, function() end
			local ports = module.activation(owner, consent, reload)
			helpers.assert_true(rawequal(ports.owner, owner))
			helpers.assert_true(rawequal(ports.close_other_instances, consent))
			helpers.assert_true(rawequal(ports.reload, reload))
			helpers.assert_true(rawequal(ports.restore, log.restore))
			helpers.assert_type(ports.marker.clear, "function")
		end)
	end)

	helpers.it("binds the closer to the marker and announces the closing", function()
		local fakes, log = port_fakes()
		with_module({ fakes = fakes, manifest = { missing = {}, pinned = "facts" } }, function(module, world)
			local ports = module.new()
			helpers.assert_eq(ports.coexistence.close, "remembering")
			helpers.assert_true(rawequal(ports.coexistence.detect, log.detect))
			helpers.assert_true(rawequal(log.remember.close, log.closer))
			helpers.assert_eq(log.remember.marker.get(), false)
			log.remember.announce()
			helpers.assert_eq(#world.notices, 1)
			helpers.assert_eq(world.notices[1][1], "text:notify.karabiner.user_closed")
			helpers.assert_nil(world.notices[1][2])
			helpers.assert_eq(world.notices[1][3], "info")
			helpers.assert_true(rawequal(ports.capture, log.capture))
			helpers.assert_true(rawequal(ports.timer, package.loaded["core.events.timer_scheduler"]))
			helpers.assert_true(rawequal(ports.fs.exists, package.loaded["core.fs.adapters.file_system"].exists))
			helpers.assert_eq(ports.fs.expand("~/x"), "/home/u/x")
			helpers.assert_eq(ports.artifact.pinned(), "facts")
			helpers.assert_true(rawequal(ports.artifact.fetch, module.fetch_artifact))
			local cb = function() end
			ports.artifact.installed_matches("/payload", cb)
			helpers.assert_eq(log.matched[1], "/payload")
			helpers.assert_true(rawequal(log.matched[2], package.loaded["diagnostics.adapters.field_check_ports"].exec))
			helpers.assert_true(rawequal(log.matched[3], cb))
		end)
	end)

	helpers.it("names the unreadable manifest as the reason there is no pin", function()
		local fakes = port_fakes()
		with_module({ fakes = fakes, manifest = false }, function(module)
			local pinned, why = module.new().artifact.pinned()
			helpers.assert_nil(pinned)
			helpers.assert_eq(why, "the runtime manifest could not be read")
		end)
	end)
end)

helpers.describe("owned runtime ports: tools and notices", function()
	helpers.it("queries the extension tool and launchd under the command deadline", function()
		local fakes = port_fakes()
		with_module({ fakes = fakes }, function(module, world)
			local ports = module.new()
			ports.launchd.loaded("label", function() end)
			ports.system_extensions.listing(function() end)
			helpers.assert_eq(world.execs[1][3], 5)
			helpers.assert_eq(world.execs[2][3], 5)
			helpers.assert_eq(world.execs[2][1], "/usr/bin/systemextensionsctl")
		end)
	end)

	helpers.it("shows the owner observer's notice as a warning", function()
		local fakes = port_fakes()
		with_module({ fakes = fakes }, function(module, world)
			module.new().observer("failed", "blocked")
			helpers.assert_eq(world.notices[1][1], "text:notify.karabiner.owned_blocked")
			helpers.assert_eq(world.notices[1][3], "warning")
		end)
	end)
end)
