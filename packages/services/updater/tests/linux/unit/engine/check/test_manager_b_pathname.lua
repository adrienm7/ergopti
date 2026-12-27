--- tests/unit/updater/engine/check/test_manager_b_pathname.lua

--- ==============================================================================
--- MODULE: Install of a Verified Path (Linux)
--- DESCRIPTION:
--- The chosen release's archive installs only for its own tag, shows the
--- installing state while it does, and is spent afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

--- Verifies a real temporary file as the archive of v1.2.3, then runs body with
--- the path installer answering installed.
local function chosen(body)
	local path = os.tmpname()
	World.run({}, function(h)
		h.download()
		h.terminal(path)
		h.transfer.ack()
		local seen = {}
		require("updater.engine.installer").install = function()
			seen[#seen + 1] = h.manager.get_state()
			return true
		end
		body(h, path, seen)
	end)
	os.remove(path)
end

helpers.describe("chosen release by path", function()
	helpers.it("(pathname-tag) installs only the release it verified", function()
		chosen(function(h, path, seen)
			for _, tag in ipairs({ "v9", 5 }) do
				helpers.assert_eq(h.manager.install_release_archive(path, tag), false)
			end
			helpers.assert_eq(#seen, 0)
			helpers.assert_eq(h.manager.install_release_archive(path, "v1.2.3"), true)
			helpers.assert_eq(seen, { "installing" })
		end)
	end)

	helpers.it("(pathname-spent) reports success and forgets the release", function()
		chosen(function(h, path)
			h.manager.install_release_archive(path, "v1.2.3")
			helpers.assert_true(h.said("success Update installed with a verified rollback backup."))
			helpers.assert_true(not h.said("warn nil."))
			helpers.assert_eq(h.manager.install_release_archive(path, "v1.2.3"), false)
			helpers.assert_true(h.said("its archive was not verified for that release"))
		end)
	end)

	helpers.it("(pathname-installer) refuses before reserving when no owned installer exists", function()
		World.run({}, function(h)
			h.verify()
			require("updater.engine.installer").install_owned = nil
			helpers.assert_eq(h.install(), false)
			helpers.assert_eq({ h.reservations, h.manager.get_state() }, { 0, "available" })
		end)
	end)
end)
