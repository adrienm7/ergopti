--- tests/unit/updater/engine/installer/test_install_listing.lua

--- ==============================================================================
--- MODULE: Release Archive Listing
--- DESCRIPTION:
--- What a downloaded archive may contain: an entry that could escape the staging
--- folder, a link, an unknown root or a missing part refuses the whole update.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.install_world")

local NAMES = { "linux/", "_shared/", "bin/", "install.sh" }
local VERBOSE = "drwxr-xr-x linux/\n-rwxr-xr-x install.sh\n"

--- Runs the owned install over one listing.
local function listed(names, verbose)
	local w = World.new({ hooks = {
		names = function() return { ok = true, stdout = names } end,
		verbose = function() if verbose == false then return { ok = true } end; return { ok = true, stdout = verbose or VERBOSE } end,
	} })
	return w.owned(), w
end

local function with(extra)
	local all = {}
	for _, name in ipairs(NAMES) do all[#all + 1] = name end
	all[#all + 1] = extra
	return table.concat(all, "\n") .. "\n"
end

local function refused(names, verbose, detail)
	local outcome, w = listed(names, verbose)
	helpers.assert_eq({ outcome.ok, outcome.detail }, { false, detail }, detail)
	helpers.assert_eq(w.counts.make_work_dir, nil, "nothing is staged: " .. detail)
end

helpers.describe("release archive listing", function()
	helpers.it("(install-listing) admits the release roots and names that only contain dots", function()
		local outcome = listed(with("linux/notes..toml\r\nlinux/a..b/c\n_shared/.hidden"))
		helpers.assert_eq({ outcome.ok, outcome.detail }, { true })
	end)

	helpers.it("(install-listing) refuses an entry that could leave the staging folder", function()
		for _, entry in ipairs({ "/etc/passwd", "linux\\evil", "linux/../evil", "linux/..", "./linux/a" }) do
			refused(with(entry), nil, "archive contains an unsafe path: " .. entry)
		end
	end)

	helpers.it("(install-listing) refuses an unknown root or a missing one", function()
		for entry, top in pairs({ ["etc/passwd"] = "etc", ["linuxx/a"] = "linuxx", ["install.sh.bak"] = "install.sh.bak" }) do
			refused(with(entry), nil, "archive contains an unexpected root: " .. top)
		end
		for index, root in ipairs({ "linux", "_shared", "bin", "install.sh" }) do
			local kept = {}
			for at, name in ipairs(NAMES) do
				if at ~= index then kept[#kept + 1] = name end
			end
			refused(table.concat(kept, "\n"), nil, "archive root is missing " .. root)
		end
	end)

	helpers.it("(install-listing) refuses links, special files and a listing without text", function()
		for _, line in ipairs({ "lrwxrwxrwx linux/a -> /etc", "hrw-r--r-- linux/b link to c", "prw-r--r-- linux/f",
			"crw-r--r-- linux/d" }) do
			refused(with(), VERBOSE .. line .. "\n", "archive links and special files are not accepted")
		end
		refused(nil, nil, "archive listing failed")
		refused(with(), false, "archive listing failed")
	end)
end)
