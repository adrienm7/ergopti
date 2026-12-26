--- tests/unit/updater/engine/installer/test_install_admission.lua

--- ==============================================================================
--- MODULE: Owned Install Admission
--- DESCRIPTION:
--- The install deadline can pass, or the user can cancel, between any two steps
--- of an update. Whatever the step, the previous version ends up live.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local ROOT, BACKUP = World.ROOT, World.BACKUP
local EXPIRED, LATE = "local install admission expired", "local install deadline expired"
local RETIRE = "previous backup could not be retired"
local RESTORED = "updated wrapper smoke failed; previous installation restored"

--- Runs the owned install with the admission expiring after one call.
local function expires(after, detail, backup)
	local w = World.new({ backup = backup, expire = after })
	local outcome = w.owned()
	helpers.assert_eq({ outcome.ok, outcome.detail, outcome.answers }, { false, detail, 1 }, after)
	helpers.assert_true(w.old_is_live(), "the previous installation is live after " .. after)
	helpers.assert_true(not w.staging_left(), "staging is removed after " .. after)
	helpers.assert_eq(w.counts.retire, 1, "the archive is kept for a retry after " .. after)
	return w
end

helpers.describe("owned install", function()
	helpers.it("(install-owned-swap) installs through the factory and consumes the archive", function()
		for _, backup in ipairs({ false, true }) do
			local w = World.new({ backup = backup })
			local outcome = w.owned()
			helpers.assert_eq({ outcome.ok, outcome.detail, outcome.answers, outcome.operation:is_settled() },
				{ true, nil, 1, true })
			helpers.assert_eq({ w.dirs[ROOT], w.dirs[BACKUP] }, { "new", "old" })
			helpers.assert_eq({ w.counts.consume, w.counts.retire, w.counts.owner, w.counts.smoke }, { 1, nil, 1, 1 })
		end
	end)

	helpers.it("(install-owned-deadline) writes nothing once the deadline passed before the staging", function()
		for _, after in ipairs({ "names:1", "verbose:1" }) do
			local w = expires(after, EXPIRED)
			helpers.assert_eq(w.counts.make_work_dir, nil, after)
		end
	end)

	helpers.it("(install-owned-deadline) stops the assembly at the step that outlived it", function()
		expires("make_work_dir:1", "archive extraction failed")
		helpers.assert_eq(expires("extract:1", LATE).counts.mkdir, nil)
		helpers.assert_eq(expires("read:1", "could not assemble the complete candidate root").counts.mkdir, nil)
		helpers.assert_eq(expires("move:3", "could not record the new installation's file ownership").counts.owner, nil)
		expires("owner:1", LATE)
		helpers.assert_eq(expires("backup_is_owned:1", LATE).counts.exists, nil)
	end)

	helpers.it("(install-owned-deadline) leaves or restores the older backup it was retiring", function()
		local moved = expires("backup_is_owned:2", RETIRE, true)
		helpers.assert_eq({ moved.counts.move, moved.dirs[BACKUP] }, { 3, "older" })
		local back = expires("backup_is_owned:3", RETIRE, true)
		helpers.assert_eq(back.dirs[BACKUP], "older")
		helpers.assert_eq(expires("remove_tree:1", "current installation could not be moved to backup", true).counts.move, 4)
	end)

	helpers.it("(install-owned-deadline) restores the previous version after the swap started", function()
		expires("move:4", "candidate activation failed; previous installation restored")
		helpers.assert_eq(expires("move:5", RESTORED).counts.smoke, nil)
		expires("smoke:1", RESTORED)
		expires("backup_is_owned:2", RESTORED)
	end)

end)

helpers.describe("owned install archive readers", function()
	helpers.it("(install-owned-listing) refuses a listing that did not come back whole", function()
		for _, failing in ipairs({ "names", "verbose" }) do
			for _, answer in ipairs({ false, { ok = false } }) do
				local w = World.new({ hooks = { [failing] = function() return answer end } })
				local outcome = w.owned()
				helpers.assert_eq({ outcome.ok, outcome.detail }, { false, "archive listing failed" })
				helpers.assert_eq(w.counts.make_work_dir, nil)
			end
		end
	end)

	helpers.it("(install-owned-archive) a reader that fails or a smoke that fails keeps the old version", function()
		local w = World.new({ hooks = { extract = function() return false end } })
		local outcome = w.owned()
		helpers.assert_eq({ outcome.ok, outcome.detail }, { false, "archive extraction failed" })
		local smoke = World.new({ hooks = { smoke = function() return 3 end } })
		helpers.assert_eq(smoke.owned().detail, RESTORED)
		helpers.assert_true(smoke.old_is_live())
		local owner = World.new({ hooks = { owner = function() return 1 end } })
		helpers.assert_eq(owner.owned().detail, "could not record the new installation's file ownership")
		helpers.assert_true(owner.old_is_live())
	end)

	helpers.it("(install-owned-archive) says so when the consumed archive was not removed", function()
		local w = World.new({ hooks = { consume = function() return { ok = false } end } })
		local outcome = w.owned()
		helpers.assert_eq({ outcome.ok, outcome.detail }, { true, "update installed but temporary cleanup was incomplete" })
		helpers.assert_eq(w.counts.retire, nil, "a consumed archive is not retired twice")
	end)

	helpers.it("(install-owned-retire) gives no reason when the readers did not retire", function()
		for _, answer in ipairs({ false, { ok = false } }) do
			local w = World.new({ hooks = { extract = function() return false end, retire = function() return answer end } })
			local outcome = w.owned()
			helpers.assert_eq({ outcome.answers, outcome.ok, outcome.detail }, { 1, false })
		end
	end)
end)
