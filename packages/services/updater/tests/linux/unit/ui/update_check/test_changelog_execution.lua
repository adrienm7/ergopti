--- tests/unit/updater/ui/update_check/test_changelog_execution.lua

--- ==============================================================================
--- MODULE: Versions Window Accepted Installation Tests
--- DESCRIPTION:
--- The ports the release-notes bridge gives the shared install sequence: who may
--- start an installation, and how the accepted release, its asset, download,
--- installation and restart stay bound to that one consent.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local CHUNK = '{"tag_name":"v1.0.0"}'

local function record(extra)
	local out = { tag = "v1.0.0", download_url = "u", checksum_url = "c", signature_url = "s", notes = "n",
		published_at = "p", prerelease = true, size = 1000, secret = "not copied" }
	for key, value in pairs(extra or {}) do out[key] = value end
	return out
end

--- A page showing a list, with the install ports captured and the native ports.
local function with_ports(body, feed)
	World.with(function(world)
		world.send("ready")
		if feed then
			world.respond(403, "")
			world.respond(200, World.feed("v1.0.0"))
		else
			world.respond(200, World.list("v1.0.0"))
		end
		world.send({ action = "install_release", tag = "v1.0.0", channel = "dev" })
		local manager = world.manager
		world.resolved = {}
		manager.release_record = function(chunk) world.resolved[#world.resolved + 1] = chunk; return world.record end
		manager.feed_release_record = function(tag) world.resolved[#world.resolved + 1] = tag; return world.record end
		manager.download_release = function(asset, done, current, received)
			world.download = { asset = asset, done = done, current = current, received = received }
			return true
		end
		manager.install_release_archive = function(path, tag)
			world.archive = { path = path, tag = tag }
			return world.install_answer
		end
		manager.install_release_archive_async = function(path, tag, done, current)
			world.archive = { path = path, tag = tag, done = done, current = current }
			return true
		end
		world.record = record()
		body(world, world.ports)
	end)
end

--- An accepted execution, its asset resolved.
local function accepted(body, feed)
	with_ports(function(world, ports)
		local owner = ports.acceptance_owner()
		helpers.assert_eq(ports.accept_execution(owner, CHUNK), true)
		if feed then world.record = record({ signature_required = true }) end
		body(world, ports, owner, ports.resolve_asset(CHUNK, owner))
	end, feed)
end

helpers.describe("versions window consent", function()
	helpers.it("captures the page and its list", function()
		with_ports(function(world, ports)
			local owner = ports.acceptance_owner()
			helpers.assert_eq(owner.document, world.document)
			helpers.assert_eq(owner.epoch, 3)
			helpers.assert_eq(owner.state, world.daemon)
			helpers.assert_eq(owner.host, world.host)
			helpers.assert_eq(ports.failure_owner().document, world.document)
			helpers.assert_eq(ports.acceptance_current(owner), true)
			helpers.assert_eq(ports.failure_current(owner), true)
		end)
	end)

	helpers.it("is withdrawn by any change of the page or daemon", function()
		local changes = {
			function(world) world.daemon = {} end,
			function(world) world.epoch = 4 end,
			function(world) world.visible = "yes" end,
			function(world) package.loaded["core.ui.ui.webview_manager"] = {} end,
			function(world)
				world.document = world.document_owner()
				world.send({ action = "complete_install_restart" })
			end,
			function(world) world.send("refresh") end,
			function(world, owner) owner.generation = owner.generation - 1 end,
			function(world, owner) owner.list = nil end,
			function(world) world.document.current = false end,
			function(world) world.document.retained = false end,
			function(world, owner) owner.document = nil end,
			function(world, owner) owner.epoch = nil end,
			function(world, owner) owner.host = nil end,
			function(world, owner) owner.state = nil end,
		}
		for _, name in ipairs({ "get_daemon_state", "document_owner_current", "document_owner_retained",
			"current_epoch", "is_visible" }) do
			changes[#changes + 1] = function(world) world.host[name] = nil end
		end
		for index, change in ipairs(changes) do
			with_ports(function(world, ports)
				local owner = ports.acceptance_owner()
				change(world, owner)
				helpers.assert_eq(ports.acceptance_current(owner), false, "change " .. index)
			end)
		end
		with_ports(function(_, ports) helpers.assert_eq(ports.acceptance_current("owner"), false) end)
	end)

	helpers.it("is withdrawn while the document is read", function()
		for _, change in ipairs({ function(world) world.epoch = 4 end,
			function(world) world.document.retained = false end }) do
			with_ports(function(world, ports)
				local owner, real = ports.acceptance_owner(), world.host.document_owner_current
				world.host.document_owner_current = function(document)
					change(world)
					return real(document)
				end
				helpers.assert_eq(ports.acceptance_current(owner), false)
			end)
		end
		with_ports(function(world, ports)
			local owner, real = ports.acceptance_owner(), world.host.document_owner_retained
			world.host.document_owner_retained = function(document)
				world.epoch = 4
				return real(document)
			end
			helpers.assert_eq(ports.acceptance_current(owner), false)
		end)
	end)

	helpers.it("holds through a pause, whatever its probe answers", function()
		for _, pause in ipairs({ function(world) world.paused = true end, function(world) world.paused = nil end,
			function(world) world.daemon.is_paused = nil end,
			function(world) world.daemon.is_paused = function() error("gone") end end }) do
			with_ports(function(world, ports)
				local owner = ports.acceptance_owner()
				pause(world)
				helpers.assert_eq(ports.acceptance_current(owner), true)
				helpers.assert_eq(ports.accept_execution(owner, CHUNK), true)
			end)
		end
	end)
end)

helpers.describe("versions window consent, part 2", function()
	helpers.it("has no owner without a daemon state or a webview manager", function()
		World.with(function(world)
			world.bridge.on_message({ action = "restore_backup" }, "none", world.context())
			helpers.assert_nil(world.ports.acceptance_owner())
		end)
		with_ports(function(_, ports)
			package.loaded["core.ui.ui.webview_manager"] = nil
			local preload = package.preload["core.ui.ui.webview_manager"]
			package.preload["core.ui.ui.webview_manager"] = function() error("no window") end
			local owner = ports.acceptance_owner()
			package.preload["core.ui.ui.webview_manager"] = preload
			helpers.assert_nil(owner)
		end)
	end)
end)

helpers.describe("versions window execution admission", function()
	helpers.it("admits one execution per owner, only with its native ports", function()
		with_ports(function(_, ports)
			local owner = ports.acceptance_owner()
			helpers.assert_eq(ports.accept_execution(owner, CHUNK), true)
			helpers.assert_eq(ports.accept_execution(owner, CHUNK), false)
		end)
		local refusals = {
			function(world) world.manager.release_record = nil end,
			function(world) world.daemon.restart_after_update = nil end,
			function() return '{"name":"untagged"}' end,
		}
		for index, refuse in ipairs(refusals) do
			with_ports(function(world, ports)
				local owner = ports.acceptance_owner()
				local chunk = refuse(world) or CHUNK
				helpers.assert_eq(ports.accept_execution(owner, chunk), false, "refusal " .. index)
				helpers.assert_nil(ports.resolve_asset(chunk, owner))
			end)
		end
	end)

	helpers.it("needs the feed record port for a feed list", function()
		with_ports(function(world, ports)
			world.manager.feed_release_record = nil
			helpers.assert_eq(ports.accept_execution(ports.acceptance_owner(), CHUNK), false)
		end, true)
	end)

	helpers.it("resolves the asset once, copying only its release fields", function()
		accepted(function(world, ports, owner, asset)
			helpers.assert_eq(world.resolved, { CHUNK })
			local expected = record()
			expected.secret = nil
			helpers.assert_eq(asset, expected)
			helpers.assert_nil(ports.resolve_asset(CHUNK, owner))
			helpers.assert_eq(#world.resolved, 1)
			helpers.assert_nil(ports.resolve_asset(CHUNK, {}))
		end)
	end)

	helpers.it("resolves a feed release by its tag and requires its signature", function()
		accepted(function(world, _, _, asset)
			helpers.assert_eq(world.resolved, { "v1.0.0" })
			helpers.assert_eq(asset.signature_required, true)
		end, true)
		with_ports(function(world, ports)
			local owner = ports.acceptance_owner()
			ports.accept_execution(owner, CHUNK)
			world.record = record({ signature_required = "yes" })
			helpers.assert_nil(ports.resolve_asset(CHUNK, owner))
		end, true)
	end)

	helpers.it("refuses an unusable or foreign record", function()
		local records = { "text", record({ tag = "v9" }), record({ download_url = 4 }),
			record({ checksum_url = false }) }
		for _, bad in ipairs(records) do
			with_ports(function(world, ports)
				local owner = ports.acceptance_owner()
				ports.accept_execution(owner, CHUNK)
				world.record = bad
				helpers.assert_nil(ports.resolve_asset(CHUNK, owner))
			end)
		end
		with_ports(function(world, ports)
			local owner = ports.acceptance_owner()
			world.manager.release_record = function() error("catalog") end
			ports.accept_execution(owner, CHUNK)
			helpers.assert_nil(ports.resolve_asset(CHUNK, owner))
		end)
	end)
end)

helpers.describe("versions window execution admission, part 2", function()
	helpers.it("resolves nothing once the execution lineage changed", function()
		local changes = {
			function(world) world.daemon.restart_after_update = function() return true end end,
			function(world) world.manager.release_record = function() return record() end end,
			function() return '{"tag_name":"v1.0.0","other":1}' end,
		}
		for index, change in ipairs(changes) do
			for _, during in ipairs({ false, true }) do
				with_ports(function(world, ports)
					local owner = ports.acceptance_owner()
					local chunk = CHUNK
					if during then
						world.manager.release_record = function()
							chunk = change(world) or chunk
							return record()
						end
						ports.accept_execution(owner, CHUNK)
						local asset = ports.resolve_asset(CHUNK, owner)
						-- The chunk argument cannot change inside the resolver.
						helpers.assert_eq(asset == nil, index < 3, "change " .. index)
					else
						ports.accept_execution(owner, CHUNK)
						chunk = change(world) or chunk
						helpers.assert_nil(ports.resolve_asset(chunk, owner), "change " .. index)
						helpers.assert_eq(#world.resolved, 0)
					end
				end)
			end
		end
	end)
end)

helpers.describe("versions window accepted download", function()
	helpers.it("downloads the selected record while it stays selected", function()
		accepted(function(world, ports, owner, asset)
			local done = {}
			helpers.assert_eq(ports.download(asset, CHUNK, function(...) done = { ... } end, owner), true)
			helpers.assert_eq(world.download.asset, asset)
			helpers.assert_eq(world.download.current(), true)
			world.download.done("/tmp/a", nil, "download", { stage = "connect" })
			helpers.assert_eq(done, { "/tmp/a", "changelog_window.install_error_download", nil, { stage = "connect" } })
			world.download.done(nil, "boom", "signature")
			helpers.assert_eq(done[2], "changelog_window.install_error_signature")
			helpers.assert_eq(done[3], "boom")
			world.manager.download_release = function() return "yes" end
			helpers.assert_eq(world.download.current(), false)
		end)
		accepted(function(world, ports, owner, asset)
			local reason
			ports.download(asset, CHUNK, function(_, key) reason = key end, owner)
			world.download.done(nil, "boom", "verify")
			helpers.assert_eq(reason, "changelog_window.install_error_feed_signature")
		end, true)
	end)

	helpers.it("refuses another record, release or owner", function()
		for _, key in ipairs({ "tag", "download_url", "checksum_url" }) do
			accepted(function(world, ports, owner, asset)
				asset[key] = "changed"
				helpers.assert_eq(ports.download(asset, CHUNK, function() end, owner), false, key)
				helpers.assert_nil(world.download)
			end)
		end
		accepted(function(world, ports, owner, asset)
			helpers.assert_eq(ports.download("asset", CHUNK, function() end, owner), false)
			helpers.assert_eq(ports.download(asset, "other", function() end, owner), false)
			helpers.assert_eq(ports.download(asset, CHUNK, function() end, {}), false)
			world.manager.download_release = nil
			helpers.assert_eq(ports.download(asset, CHUNK, function() end, owner), false)
		end)
		with_ports(function(world, ports)
			local owner = ports.acceptance_owner()
			ports.accept_execution(owner, CHUNK)
			helpers.assert_eq(ports.download(record(), CHUNK, function() end, owner), false, "nothing resolved")
			helpers.assert_nil(world.download)
		end)
		accepted(function(world, ports, owner, asset)
			world.manager.download_release = function() return "yes" end
			helpers.assert_eq(ports.download(asset, CHUNK, function() end, owner), false)
		end)
	end)

	helpers.it("reports received bytes once per frame, against a positive size", function()
		for _, case in ipairs({ { "1000", 1000 }, { 1, 1 }, { 0 }, { "?" } }) do
			accepted(function(world, ports, owner, asset)
				local seen = {}
				asset.size = case[1]
				ports.download(asset, CHUNK, function() end, owner, function(bytes, total)
					seen[#seen + 1] = { bytes, total }
				end)
				local received = world.download.received
				received("x")
				received(10)
				world.now = 1249
				received(20)
				world.now = 1250
				received(30)
				world.now = 1499
				received(40)
				helpers.assert_eq(seen, { { 10, case[2] }, { 30, case[2] } })
				helpers.assert_true(world.timing_asked[#world.timing_asked] == "ui.download_progress_frame_ms")
			end)
		end
		accepted(function(world, ports, owner, asset)
			ports.download(asset, CHUNK, function() end, owner)
			world.download.received(10)
		end)
	end)
end)

helpers.describe("versions window accepted installation", function()
	helpers.it("installs the archive under the accepted tag", function()
		accepted(function(world, ports, owner, asset)
			world.install_answer = true
			helpers.assert_eq(ports.install("/tmp/a", CHUNK, asset), true)
			helpers.assert_eq(world.archive, { path = "/tmp/a", tag = "v1.0.0" })
			world.install_answer = "yes"
			local ok, reason, detail = ports.install("/tmp/a", CHUNK, asset)
			helpers.assert_eq({ ok, reason, detail }, { false, "changelog_window.install_error_install",
				"the installer refused the archive" })
			package.loaded["updater.engine.manager"] = "none"
			helpers.assert_eq(ports.install("/tmp/a", CHUNK, asset), false)
		end)
	end)

	helpers.it("keeps the accepted script intent through a native installation", function()
		accepted(function(world, ports, owner, asset)
			local answer
			helpers.assert_eq(ports.install_async("/tmp/a", CHUNK, asset, function(...) answer = { ... } end, owner),
				true)
			helpers.assert_eq(world.archive.tag, "v1.0.0")
			helpers.assert_eq(world.archive.current(), true)
			world.archive.done("yes", "detail", { stage = "file_write" })
			helpers.assert_eq(answer, { false, "changelog_window.install_error_install", "detail",
				{ stage = "file_write" } })
			world.archive.done(true)
			helpers.assert_eq(answer[1], true)
			world.epoch, world.paused = 9, true
			helpers.assert_eq(world.archive.current(), true)
			world.manager.install_release_archive_async = function() return "yes" end
			helpers.assert_eq(world.archive.current(), false)
		end)
	end)

	helpers.it("starts no native installation without its selection and port", function()
		accepted(function(world, ports, owner, asset)
			helpers.assert_eq(ports.install_async("/a", CHUNK, asset, function() end, {}), false)
			world.manager.install_release_archive_async = function() return 1 end
			helpers.assert_eq(ports.install_async("/a", CHUNK, asset, function() end, owner), false)
			world.manager.install_release_archive_async = nil
			helpers.assert_eq(ports.install_async("/a", CHUNK, asset, function() end, owner), false)
			asset.tag = "v9"
			helpers.assert_eq(ports.install_async("/a", CHUNK, asset, function() end, owner), false)
		end)
	end)

	helpers.it("restarts through the accepted hook with the accepted tag", function()
		accepted(function(world, ports, owner)
			helpers.assert_eq(ports.restart(CHUNK, owner), true)
			helpers.assert_eq(world.daemon_restarts, { "v1.0.0" })
			helpers.assert_eq(ports.restart("other", owner), false)
			helpers.assert_eq(ports.restart(CHUNK, {}), false)
			world.daemon.restart_after_update = function() return true end
			helpers.assert_eq(ports.restart(CHUNK, owner), false)
			helpers.assert_eq(#world.daemon_restarts, 1)
		end)
	end)

	helpers.it("restarts a release without a retained owner through the daemon", function()
		with_ports(function(world, ports)
			helpers.assert_eq(ports.restart(CHUNK), true)
			helpers.assert_eq(world.daemon_restarts, { "v1.0.0" })
			world.daemon.restart_after_update = function() return "yes" end
			helpers.assert_eq(ports.restart(CHUNK), false)
			world.daemon.restart_after_update = nil
			helpers.assert_eq(ports.restart(CHUNK), false)
			helpers.assert_true(world.logged("error",
				"No daemon restart hook: the installed release starts at the next launch.") ~= nil)
		end)
		World.with(function(world)
			world.bridge.on_message({ action = "restore_backup" }, "none", world.context())
			helpers.assert_eq(world.ports.restart(CHUNK), false)
		end)
	end)
end)

helpers.describe("versions window install ports", function()
	helpers.it("reports to the accepting document, or to none", function()
		with_ports(function(world, ports)
			local message = { phase = "downloading", tag = "v1" }
			local owner = { document = {} }
			helpers.assert_eq(ports.report(message, owner), true)
			helpers.assert_eq(world.last().payload, { action = "install_progress", phase = "downloading", tag = "v1" })
			helpers.assert_eq(world.last().document, owner.document)
			helpers.assert_eq(ports.report(message), true)
			helpers.assert_nil(world.last().document)
			local sent = #world.pushes
			helpers.assert_eq(ports.report(message, {}), false)
			helpers.assert_eq(ports.report(message, "owner"), false)
			helpers.assert_eq(#world.pushes, sent)
		end)
	end)

	helpers.it("backs the configuration up under the release it installs", function()
		with_ports(function(world, ports)
			world.backup = { create = function(kind, details) world.made = { kind, details }; return { path = "/b" } end }
			helpers.assert_eq(ports.backup(CHUNK), { path = "/b" })
			local Version = require("updater.engine.version")
			helpers.assert_eq(world.made, { "pre_install", { tag = "v1.0.0", from_version = Version.VERSION } })
			world.backup, world.backup_error = nil, "no folder"
			local made, err = ports.backup(CHUNK)
			helpers.assert_nil(made)
			helpers.assert_eq(err, "no folder")
		end)
	end)

	helpers.it("blocks what this build cannot install and knows the network contract", function()
		with_ports(function(world, ports)
			helpers.assert_nil(ports.blocked())
			world.source_run = true
			helpers.assert_eq(ports.blocked(), "changelog_window.install_blocked_source")
			helpers.assert_eq(ports.failure_contract().classify({}, {}).cause, "unknown")
		end)
	end)
end)
