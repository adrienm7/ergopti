--- tests/unit/updater/engine/check/test_manager_path_install.lua

--- ==============================================================================
--- MODULE: Downloaded Archive Install by Path (Linux)
--- DESCRIPTION:
--- Only the archive this updater verified replaces a standalone install, and a
--- refusal or a failure keeps the offer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

--- A standalone installation over an installer the test answers.
local function run(outcome, body)
	outcome = outcome or {}
	local Installer = require("updater.engine.installer")
	local real = Installer.install
	local path = os.tmpname()
	local absent = {}
	local h = Transport.boot({ absent = absent })
	h.absent = absent
	local m = h.manager
	h.path, h.requests_made = path, {}
	Installer.install = function(request)
		h.requests_made[#h.requests_made + 1] = request
		return outcome.installed ~= false, outcome.detail
	end
	h.context = { kind = "standalone", wrapper = "/owned/bin", install_root = "/owned/lib" }
	m._resolve_installation = function() return h.context end
	local ok, err = pcall(body, h, m, path)
	Installer.install = real
	os.remove(path)
	if not ok then error(err, 0) end
end

local function refused_as(h, m, path)
	helpers.assert_eq(m.install_update(path), false)
	helpers.assert_eq(#h.requests_made, 0)
end

helpers.describe("install by path", function()
	helpers.it("(path-archive) refuses a file it did not verify", function()
		run({}, function(h, m, path)
			refused_as(h, m, path)
			m._test_set_verified_archive(path)
			refused_as(h, m, path .. ".other")
			refused_as(h, m, nil)
			h.absent[path] = true
			refused_as(h, m, path)
			helpers.assert_true(h.said("error Refusing an archive not authenticated by this updater: "))
		end)
	end)

	helpers.it("(path-kind) refuses to replace a packaged or unknown installation", function()
		run({}, function(h, m, path)
			m._test_set_verified_archive(path)
			h.context = { kind = "package", reason = "owned by apt" }
			refused_as(h, m, path)
			helpers.assert_true(h.said("error Automatic replacement refused for package installation: owned by apt."))
			h.context = nil
			refused_as(h, m, path)
			helpers.assert_true(h.said("refused for unknown installation: installation ownership is unknown."))
			helpers.assert_eq(m.get_state(), "available")
		end)
	end)

	helpers.it("(path-success) installs the offered version and remembers the launcher", function()
		run({ detail = "backup kept" }, function(h, m, path)
			m._test_set_cached_release({ tag = "v2.0.0" })
			m._test_set_verified_archive(path)
			helpers.assert_eq(m.install_update(path), true)
			local request = h.requests_made[1]
			helpers.assert_eq({ request.archive_path, request.expected_version, request.context },
				{ path, "v2.0.0", h.context })
			helpers.assert_eq({ m.get_state(), m.installed_launcher(), m.installed_root() },
				{ "idle", "/owned/bin", "/owned/lib" })
			helpers.assert_true(h.said("warn backup kept."))
			helpers.assert_eq(m.install_update(path), false, "the archive is spent")
		end)
	end)

	helpers.it("(path-failure) keeps the offer after a failed install", function()
		run({ installed = false, detail = "disk full" }, function(h, m, path)
			m._test_set_verified_archive(path)
			helpers.assert_eq(m.install_update(path), false)
			helpers.assert_true(h.said("error Update installation failed: disk full."))
			helpers.assert_eq({ m.get_state(), m.installed_launcher() }, { "available" })
		end)
	end)

	helpers.it("(path-release) installs only the archive verified for that tag", function()
		run({}, function(h, m, path)
			m._test_set_verified_archive(path)
			for _, tag in ipairs({ "v2.0.0", 7 }) do
				helpers.assert_eq(m.install_release_archive(path, tag), false)
			end
			helpers.assert_true(h.said("error Refusing to install v2.0.0: its archive was not verified for that release."))
			helpers.assert_eq(#h.requests_made, 0)
		end)
	end)
end)
