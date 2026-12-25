--- tests/unit/ai/engine/ollama/test_install_policy_fields_mutation.lua

--- ==============================================================================
--- MODULE: Install Policy Fields
--- DESCRIPTION:
--- Every field of the release catalogue, the user directories and the asset
--- snapshot the policy refuses, and the exact address and paths it builds.
--- ==============================================================================

local helpers = require("tests.helpers")

local Policy = require("ai.engine.ollama.install_policy")

local DIGEST = ("a"):rep(64)

local function catalogue()
	return { schema_version = 1, version = "1.2.3", assets = { ["linux-amd64"] =
		{ filename = "ollama-linux-amd64.tar.zst", sha256 = DIGEST, bytes = 2, unpacked_bytes = 3 } } }
end

--- @return string|nil reason Why a spoiled catalogue gives no asset.
local function release_refusal(change)
	local spoilt = catalogue()
	change(spoilt, spoilt.assets["linux-amd64"])
	local asset, reason = Policy.asset(spoilt, "linux", "x86_64")
	helpers.assert_eq(asset, nil)
	return reason
end

local function snapshot()
	return { key = "linux-amd64", version = "1.2.3", sha256 = DIGEST }
end

local APP = { linux = { folder_name = "app" } }





-- ================================
-- ================================
-- ======= 1/ The Catalogue =======
-- ================================
-- ================================

helpers.describe("install policy release fields", function()
	local rows = {
		{ "a version that is no text", function(c) c.version = 5 end },
		{ "a short version", function(c) c.version = "1.2" end },
		{ "no asset for the key", function(c) c.assets = {} end },
		{ "assets that are no table", function(c) c.assets = "x" end },
		{ "a file name with a slash", function(_, a) a.filename = "ollama-a/b.tar" end },
		{ "a foreign file name", function(_, a) a.filename = "other.tar" end },
		{ "a digest that is no text", function(_, a) a.sha256 = 5 end },
		{ "a short digest", function(_, a) a.sha256 = ("a"):rep(63) end },
		{ "a digest that is no hexadecimal", function(_, a) a.sha256 = ("g"):rep(64) end },
		{ "a size that is no number", function(_, a) a.bytes = "2" end },
		{ "an empty archive", function(_, a) a.bytes = 0 end },
		{ "a fraction of a byte", function(_, a) a.bytes = 1.5 end },
		{ "an unpacked size that is no number", function(_, a) a.unpacked_bytes = "3" end },
		{ "an empty runtime", function(_, a) a.unpacked_bytes = 0 end },
		{ "a fraction of an unpacked byte", function(_, a) a.unpacked_bytes = 1.5 end },
	}
	for _, row in ipairs(rows) do
		helpers.it("refuses " .. row[1], function()
			helpers.assert_eq(release_refusal(row[2]), "ollama_release_unreadable")
		end)
	end

	helpers.it("accepts the smallest sizes and builds the official address", function()
		local smallest = catalogue()
		smallest.assets["linux-amd64"].bytes, smallest.assets["linux-amd64"].unpacked_bytes = 1, 1
		local asset = assert(Policy.asset(smallest, "linux", "x86_64"))
		helpers.assert_eq(asset.url,
			"https://github.com/ollama/ollama/releases/download/v1.2.3/ollama-linux-amd64.tar.zst")
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Directories =========
-- ================================
-- ================================

helpers.describe("install policy directories", function()
	helpers.it("says the user directories are unreadable", function()
		local root, reason = Policy.data_root("x")
		helpers.assert_eq(root, nil)
		helpers.assert_eq(reason, "user_directories_unreadable")
	end)

	helpers.it("takes an explicit data home, else the folder under home", function()
		helpers.assert_eq(Policy.data_root({ XDG_DATA_HOME = "/data", HOME = "/home/u" }), "/data")
		helpers.assert_eq(Policy.data_root({ XDG_DATA_HOME = "", HOME = "/home/u" }), "/home/u/.local/share")
		helpers.assert_eq(Policy.data_root({ HOME = "/" }), "/.local/share")
		local root, reason = Policy.data_root({ XDG_DATA_HOME = "relative", HOME = "/home/u" })
		helpers.assert_eq(root, nil)
		helpers.assert_eq(reason, "xdg_data_home_invalid")
		root, reason = Policy.data_root({ HOME = "relative" })
		helpers.assert_eq(root, nil)
		helpers.assert_eq(reason, "user_home_unavailable")
	end)

	helpers.it("answers one directory, without a count of replacements", function()
		helpers.assert_eq(select("#", Policy.data_root({ XDG_DATA_HOME = "/data" })), 1)
	end)

	helpers.it("plans the versioned runtime below the data root", function()
		for _, home in ipairs({ { XDG_DATA_HOME = "/" }, { XDG_DATA_HOME = "/data/" } }) do
			local plan = assert(Policy.posix_plan(home, APP, snapshot()))
			local root = home.XDG_DATA_HOME == "/" and "" or "/data"
			helpers.assert_eq(plan.application, root .. "/app")
			helpers.assert_eq(plan.executable,
				root .. "/app/runtimes/ollama/1.2.3-linux-amd64-" .. DIGEST .. "/ollama/bin/ollama")
		end
	end)

	helpers.it("passes on why the data root is unavailable", function()
		local plan, reason = Policy.posix_plan({ HOME = "relative" }, APP, snapshot())
		helpers.assert_eq(plan, nil)
		helpers.assert_eq(reason, "user_home_unavailable")
	end)

	local rows = {
		{ "no snapshot", "x" },
		{ "a key that is no segment", { key = "a/b", version = "1.2.3", sha256 = DIGEST } },
		{ "a version that is no text", { key = "k", version = 5, sha256 = DIGEST } },
		{ "a short version", { key = "k", version = "1.2", sha256 = DIGEST } },
		{ "a digest that is no text", { key = "k", version = "1.2.3", sha256 = 5 } },
		{ "a short digest", { key = "k", version = "1.2.3", sha256 = ("a"):rep(63) } },
		{ "a digest that is no hexadecimal", { key = "k", version = "1.2.3", sha256 = ("g"):rep(64) } },
	}
	for _, row in ipairs(rows) do
		helpers.it("plans nothing for " .. row[1], function()
			local plan, reason = Policy.posix_plan({ HOME = "/home/u" }, APP, row[2])
			helpers.assert_eq(plan, nil)
			helpers.assert_eq(reason, "ollama_release_unreadable")
		end)
	end
end)
