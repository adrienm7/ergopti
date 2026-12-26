--- tests/support/updater/native_owner_world.lua

--- ==============================================================================
--- MODULE: Held Native Updater Owners
--- DESCRIPTION:
--- The updater over an archive component, a transfer and an installer whose
--- physical ends the test decides. No file, process or network is involved.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local M = {}

local ARTIFACT_METHODS = { "retire_artifact", "artifact_settled", "on_artifact_settled", "begin_install",
	"install_current", "install_feed", "finish_install" }

local function operation(h, kind)
	local held = { kind = kind, settled = false, cancels = 0, retries = 0, listeners = {} }
	local object = {
		is_settled = function() if held.probe then held.probe() end; return held.settled end,
		on_settled = function(_, listener) held.listeners[#held.listeners + 1] = listener; return true end,
		cancel = function() held.cancels = held.cancels + 1; return true end,
	}
	held.object = object
	--- The physical end of the child.
	function held.ack()
		held.settled = true
		for _, listener in ipairs(held.listeners) do listener() end
	end
	h[kind] = held
	return held
end

local function component(h, options)
	local artifact = {
		retire_artifact = function(brand)
			h.retired = h.retired + 1
			if options.on_retire then options.on_retire(h) end
			return h.closed
		end,
		artifact_settled = function() return h.closed end,
		on_artifact_settled = function(_, listener)
			h.artifact_listeners[#h.artifact_listeners + 1] = listener
			if options.artifact_watch then return options.artifact_watch() end
			return true
		end,
		begin_install = function(_, _, _, admission, execution)
			h.reservations = h.reservations + 1
			h.execution = execution
			if options.begin then return options.begin(h, admission) end
			return admission() == true and {} or nil
		end,
		install_current = function() return true end,
		install_feed = function() error("no archive is read here") end,
		finish_install = function() error("no archive is finished here") end,
	}
	if options.without then artifact[options.without] = nil end
	return artifact
end

--- Runs body with one updater of the given installation kind. options may
--- change any port; every module replaced is restored.
function M.run(options, body)
	options = options or {}
	local h = { retired = 0, reservations = 0, installs = 0, dispatches = 0, closed = false,
		artifact_listeners = {}, answers = {}, installed = {}, persisted = 0 }
	h.brand, h.token = {}, {}
	local stubs = {
		["updater.engine.archive_output"] = { native_artifact = function()
			if options.component == false then return nil end
			return component(h, options)
		end },
		["updater.engine.archive_transfer"] = { new = function(ports)
			h.ports = ports
			if options.no_flow then return nil end
			return { start = function(_, release, terminal)
				h.dispatches, h.terminal, h.release_given = h.dispatches + 1, terminal, release
				h.source = function(token) return ports.current(token or h.token) end
				h.source()
				local held = operation(h, "transfer")
				held.object.started = true
				if options.start then return options.start(h, held) end
				return held.object
			end }
		end },
		["core.logger.engine.monotonic"] = options.clock or { has_hires = function() return true end,
			backend = function() return "luv.hrtime" end, now_ms = function() return 1 end },
		["core.lifecycle.engine.installation"] = { is_source_run = function() return true end },
		["updater.engine.installer"] = {
			resolve = function()
				return { kind = "standalone", install_root = "/owned/lib", parent = "/owned", wrapper = "/owned/bin",
					reason = nil }
			end,
			install_owned = function(request, done)
				h.installs, h.install_request, h.install_done = h.installs + 1, request, done
				local held = operation(h, "installer")
				if options.install then return options.install(h, held, done) end
				return held.object
			end,
		},
		["core.text.engine.toml_codec.writer"] = { batch_write = function()
			h.persisted = h.persisted + 1
			return options.persist ~= false
		end },
	}
	local held = {}
	for name, stub in pairs(stubs) do held[name] = package.loaded[name]; package.loaded[name] = stub end
	local ok, problem = xpcall(function()
		local booted = Transport.boot()
		h.manager, h.said, h.lines, h.http = booted.manager, booted.said, booted.lines, booted
		h.paused = false
		h.manager.init({ config_path = "/nonexistent/config.toml", is_paused = function() return h.paused end })
		h.manager.stop_background_checks()
		h.release = { tag = "v1.2.3", download_url = "https://release/archive",
			checksum_url = "https://release/checksum" }
		function h.download(release, execution)
			return h.manager.download_release(release or h.release, function(...)
				h.answers[#h.answers + 1] = { ... }
			end, execution)
		end
		--- A download that succeeds and is verified.
		function h.verify()
			helpers.assert_true(h.download() == true)
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			h.transfer.ack()
		end
		function h.install(path, tag, admission)
			return h.manager.install_release_archive_async(path or "/verified/archive", tag or "v1.2.3",
				function(...) h.installed[#h.installed + 1] = { ... } end, admission or function() return true end)
		end
		body(h)
	end, debug.traceback)
	for name in pairs(stubs) do package.loaded[name] = held[name] end
	if not ok then error(problem, 0) end
end

M.ARTIFACT_METHODS = ARTIFACT_METHODS

return M
