--- tests/unit/updater/engine/vectors/test_release_decisions.lua

--- ==============================================================================
--- MODULE: Release Decisions
--- DESCRIPTION:
--- The three shared answers that decide whether a release may be installed: is
--- it newer (version order), can this system run it (the minimum its notes
--- state) and which archive of it is downloaded (the declared formats, bound to
--- their exact address and digest).
--- ==============================================================================

local helpers = require("tests.helpers")

local Version = helpers.load_module("updater.engine.version_core")
local MinimumSystem = helpers.load_module("updater.engine.minimum_system")
local ReleaseAssets = helpers.load_module("updater.engine.release_assets")
local Identifiers = require("core.text._generated.identifiers")
local Json = require("core.text.engine.json")

local function shared_json(relative)
	local handle = assert(io.open(helpers.driver_root() .. "/../common/" .. relative, "rb"))
	local raw = handle:read("*a")
	handle:close()
	return assert(Json.decode(raw), relative .. " must decode")
end

local DIGEST = string.rep("ab", 32)

local function download(owner, repo, tag, name)
	return "https://" .. Identifiers.hosts.github .. "/" .. owner .. "/" .. repo
		.. "/releases/download/" .. tag .. "/" .. name
end

local function identity(archives)
	return {
		owner = "owner", repo = "repo",
		archives = archives or { { name = "app.zip", format = "zip" }, { name = "app.tar.xz", format = "tar.xz" } },
	}
end

local function asset(name, overrides)
	local entry = { name = name, browser_download_url = download("owner", "repo", "v1.2.3", name),
		digest = "sha256:" .. DIGEST, size = 10 }
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return entry
end

local function release(assets, tag)
	return { tag_name = tag or "v1.2.3", assets = assets }
end

local function defaults()
	return {
		github = { owner = "owner", repo = "repo" },
		release_assets = { current = "app.zip", former = "app.tar.xz", other = "app.tar.xz" },
		release_install = { macos_archives = {
			{ asset_key = "current", format = "zip" }, { asset_key = "former", format = "tar.xz" },
		} },
	}
end

helpers.describe("version order", function()
	helpers.it("(version-order) a tag is read without its v and its blanks", function()
		helpers.assert_eq(Version.normalize_tag("  v1.2.3 "), "1.2.3")
		helpers.assert_eq(Version.normalize_tag("V1.2.3"), "1.2.3")
		helpers.assert_eq(Version.normalize_tag("1.2.3"), "1.2.3")
		for _, not_a_tag in ipairs({ 12, true, {} }) do
			helpers.assert_eq(Version.normalize_tag(not_a_tag), "")
			helpers.assert_eq(Version.compare_versions(not_a_tag, "1.0.0"), 0)
		end
	end)

	helpers.it("(version-order) numbers order by value, whatever their length or padding", function()
		local cases = {
			{ "10.0.0", "9.0.0", 1 }, { "1.10.0", "1.9.0", 1 }, { "1.0.10", "1.0.9", 1 },
			{ "1.0.0", "1.0.0", 0 }, { "01.002.0003", "1.2.3", 0 }, { "1.0.0", "2.0.0", -1 },
			{ "100000000000000000000.0.0", "99999999999999999999.0.0", 1 },
			{ "1.0.0-2", "1.0.0-10", -1 }, { "1.0.0-002", "1.0.0-2", 0 },
			{ "1.0.0-alpha", "1.0.0-beta", -1 }, { "1.0.0-beta", "1.0.0-alpha", 1 },
			{ "1.0.0-dev", "1.0.0-dev", 0 }, { "1.0.0-1", "1.0.0-a", -1 }, { "1.0.0-a", "1.0.0-1", 1 },
			{ "1.0.0-a1", "1.0.0-1a", 1 }, { "1.0.0-dev.1", "1.0.0-dev", 1 }, { "1.0.0-dev", "1.0.0-dev.1", -1 },
			{ "1.0.0-dev.2", "1.0.0-dev.10", -1 }, { "1.0.0-rc.1", "1.0.0-dev.9", 1 },
			{ "1.0.0", "1.0.0-rc.1", 1 }, { "1.0.0-rc.1", "1.0.0", -1 },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Version.compare_versions(case[1], case[2]), case[3], case[1] .. " vs " .. case[2])
		end
	end)

	helpers.it("(version-order) a malformed tag is never newer and never older", function()
		for _, tag in ipairs({
			"", "1", "1.2", "a.2.3", "1.2.3x", "1.2.3+4", "1.2.3-", "1.2.3-.a", "1.2.3-a.", "1.2.3-a..b",
			"1.2.3-a\nb", "1.2.3-a\rb", "1.2.3-a\226\128\168b", "1.2.3-a\226\128\169b",
		}) do
			helpers.assert_eq(Version.compare_versions(tag, "0.0.1"), 0, "tag " .. tag)
			helpers.assert_eq(Version.compare_versions("0.0.1", tag), 0, "tag " .. tag)
			helpers.assert_eq(Version.is_newer_version(tag, "0.0.1"), false)
		end
		helpers.assert_eq(Version.is_newer_version("1.2.3-a.b", "1.2.2"), true)
		helpers.assert_eq(Version.is_newer_version("1.2.3", "1.2.3"), false)
		helpers.assert_eq(Version.is_newer_version("1.2.2", "1.2.3"), false)
	end)
end)

helpers.describe("minimum system of a release", function()
	local vectors = shared_json("updater/data/minimum_system_vectors.json")

	helpers.it("(minimum-system) replays the shared parse and refusal vectors", function()
		helpers.assert_true(#vectors.parse >= 8 and #vectors.refuse >= 6, "the vectors must be present")
		for _, v in ipairs(vectors.parse) do
			helpers.assert_eq(MinimumSystem.parse(v.text), v.floors, "parse " .. v.id)
		end
		for _, v in ipairs(vectors.refuse) do
			local refusal = MinimumSystem.refusal("Minimum system: " .. v.name .. " " .. v.minimum, v.name, v.current)
			helpers.assert_eq(refusal ~= nil, v.refused, v.name .. " " .. v.current .. " under " .. v.minimum)
			if refusal then
				helpers.assert_eq(refusal, { name = v.name, minimum = v.minimum, current = v.current })
			end
		end
	end)

	helpers.it("(minimum-system) only a line of its own states a floor", function()
		local stated = { macOS = "12.3" }
		for _, text in ipairs({
			"Minimum system: macOS 12.3", "\nMinimum system: macOS 12.3", "x\rMinimum system: macOS 12.3",
			"<p>Minimum system: macOS 12.3</p>", "&lt;p&gt;Minimum system: macOS 12.3&lt;/p&gt;",
			"We quote « Minimum system: » here.\nMinimum system: macOS 12.3",
			"Minimum system: macOS 12\\.3", "Minimum system:  macOS 12.3 , bogus, Other x1\nrest",
		}) do
			helpers.assert_eq(MinimumSystem.parse(text), stated, text)
		end
		for _, text in ipairs({
			"See the Minimum system: macOS 12.3", "gt;Minimum system: macOS 12.3", "Minimum system: macOS",
			"Minimum system: macOS .12", "Minimum system: macOS 12.x", "Minimum system:\nmacOS 12.3",
			"xMinimum system: macOS 12.3",
		}) do
			helpers.assert_eq(MinimumSystem.parse(text), {}, text)
		end
		helpers.assert_eq(MinimumSystem.parse(nil), {})
		helpers.assert_eq(MinimumSystem.parse(12), {})
	end)

	helpers.it("(minimum-system) a system whose version cannot be read is not withheld from", function()
		local text = "Minimum system: macOS 12.3"
		for _, current in ipairs({ "", "abc", "v11", 11, false }) do
			helpers.assert_nil(MinimumSystem.refusal(text, "macOS", current))
		end
		helpers.assert_nil(MinimumSystem.refusal(text, "macOS", nil))
		helpers.assert_nil(MinimumSystem.refusal(text, "WebKitGTK", "1.0"))
		helpers.assert_nil(MinimumSystem.refusal("no line", "macOS", "1.0"))
		-- A shorter version is the same system with zeroes, not an older one to skip.
		helpers.assert_true(MinimumSystem.refusal(text, "macOS", "12") ~= nil)
		helpers.assert_nil(MinimumSystem.refusal("Minimum system: macOS 12", "macOS", "12.3"))
	end)

	helpers.it("(minimum-system) a list copy keeps the floors in one stable line", function()
		helpers.assert_nil(MinimumSystem.line({}))
		local floors = { WebKitGTK = "2.36", macOS = "12.3" }
		local line = MinimumSystem.line(floors)
		helpers.assert_eq(line, "Minimum system: WebKitGTK 2.36, macOS 12.3")
		helpers.assert_eq(MinimumSystem.parse(line), floors)
	end)
end)

helpers.describe("release archive selection", function()
	helpers.it("(release-archive) the declaration binds each archive to its format", function()
		helpers.assert_eq(ReleaseAssets.resolve(defaults()), identity())
		helpers.assert_eq(ReleaseAssets.supports("zip"), true)
		helpers.assert_eq(ReleaseAssets.supports("tar.xz"), true)
		for _, format in ipairs({ "dmg", "", 1, false }) do
			helpers.assert_eq(ReleaseAssets.supports(format), false)
		end
		local function refused(change, reason)
			local declared = defaults()
			change(declared)
			local resolved, why = ReleaseAssets.resolve(declared)
			helpers.assert_nil(resolved)
			helpers.assert_eq(why, reason)
		end
		helpers.assert_eq({ ReleaseAssets.resolve("x") }, { nil, "missing-defaults" })
		for _, change in ipairs({
			function(d) d.github = "owner" end, function(d) d.github.owner = nil end,
			function(d) d.github.owner = "a/b" end, function(d) d.github.repo = 4 end,
			function(d) d.github.repo = "" end, function(d) d.release_assets = nil end,
			function(d) d.release_install = nil end, function(d) d.release_install.macos_archives = nil end,
			function(d) d.release_install.macos_archives = {} end,
			function(d) d.release_install.macos_archives.extra = true end,
			function(d) d.release_install.macos_archives = { [2] = { asset_key = "current", format = "zip" } } end,
			-- As many keys as its length says, one of them not a position.
			function(d) d.release_install.macos_archives = { nil, d.release_install.macos_archives[1], extra = true } end,
		}) do
			refused(change, "invalid-archive-declaration")
		end
		local function bindings(d) return d.release_install.macos_archives end
		for _, change in ipairs({
			function(d) bindings(d)[1] = "current" end, function(d) bindings(d)[1].asset_key = "absent" end,
			function(d) bindings(d)[1].asset_key = 2 end, function(d) bindings(d)[1].format = "dmg" end,
			function(d) d.release_assets.current = "a b.zip" end, function(d) d.release_assets.current = 3 end,
			function(d) d.release_assets.current = "app.tar.xz" end,
			function(d) bindings(d)[2].asset_key = "current"; bindings(d)[2].format = "zip" end,
			function(d) d.release_assets.former = "other.zip"; bindings(d)[2].format = "zip" end,
		}) do
			refused(change, "invalid-archive-binding")
		end
	end)

	helpers.it("(release-archive) the first present archive is chosen with its address and digest", function()
		local chosen = ReleaseAssets.select(release({ asset("app.tar.xz"), asset("notes.txt"),
			asset("app.zip", { digest = "sha256:" .. DIGEST:upper() }) }), identity())
		helpers.assert_eq(chosen, { tag = "v1.2.3", version = "1.2.3", url = download("owner", "repo", "v1.2.3", "app.zip"),
			digest = DIGEST, format = "zip", size = 10 })
		chosen = ReleaseAssets.select(release({ asset("app.tar.xz") }), identity())
		helpers.assert_eq(chosen.format, "tar.xz")
		for _, size in ipairs({ 0, -1, 1.5, 2 ^ 53, "10" }) do
			chosen = ReleaseAssets.select(release({ asset("app.zip", { size = size }) }), identity())
			helpers.assert_nil(chosen.size, "size " .. tostring(size))
			helpers.assert_eq(chosen.format, "zip")
		end
		helpers.assert_eq(ReleaseAssets.select(release({ asset("app.zip", { size = 1 }) }), identity()).size, 1)
		helpers.assert_eq({ ReleaseAssets.select(release({ asset("other.zip") }), identity()) },
			{ nil, "absent-archive" })
	end)
end)

helpers.describe("release archive selection", function()
	helpers.it("(release-archive) a present archive that is not exactly bound refuses the release", function()
		local function refusal(assets, declared, tag)
			local chosen, reason = ReleaseAssets.select(release(assets, tag), declared or identity())
			helpers.assert_nil(chosen)
			return reason
		end
		local good = asset("app.tar.xz")
		helpers.assert_eq(refusal({ asset("app.zip"), asset("app.zip"), good }), "ambiguous-archive")
		for _, broken in ipairs({
			{ browser_download_url = download("other", "repo", "v1.2.3", "app.zip") },
			{ browser_download_url = download("owner", "repo", "v1.2.2", "app.zip") },
			{ digest = "sha256:" .. DIGEST:sub(2) }, { digest = "sha256:" .. DIGEST .. "0" },
			{ digest = DIGEST }, { digest = "md5:" .. DIGEST }, { digest = 4 },
		}) do
			helpers.assert_eq(refusal({ asset("app.zip", broken), good }), "invalid-archive-integrity")
		end
		helpers.assert_eq(refusal({ "app.zip" }), "invalid-release-assets")
		helpers.assert_eq(refusal({ { name = 3 } }), "invalid-release-assets")
		helpers.assert_eq(refusal(nil), "invalid-release")
		helpers.assert_eq(refusal({ named = true }), "invalid-release")
		for _, tag in ipairs({ "v1.2.3 ", "v1/../2", "", "v1_2" }) do
			helpers.assert_eq(refusal({ asset("app.zip") }, nil, tag), "invalid-release")
		end
		helpers.assert_eq({ ReleaseAssets.select({ tag_name = 4, assets = {} }, identity()) }, { nil, "invalid-release" })
		helpers.assert_eq({ ReleaseAssets.select("r", identity()) }, { nil, "invalid-release" })
		helpers.assert_eq({ ReleaseAssets.select(nil, identity()) }, { nil, "invalid-release" })
		helpers.assert_eq({ ReleaseAssets.select(release({}), nil) }, { nil, "invalid-release" })
		helpers.assert_eq({ ReleaseAssets.select(release({}), "identity") }, { nil, "invalid-release" })
		for _, declared in ipairs({
			{ owner = "owner", repo = "repo" }, { owner = "owner", repo = "repo", archives = {} },
			{ repo = "repo", archives = identity().archives },
			{ owner = "o/w", repo = "repo", archives = identity().archives },
			{ owner = "owner", archives = identity().archives },
			{ owner = "owner", repo = "r?", archives = identity().archives },
		}) do
			helpers.assert_eq(refusal({ asset("app.zip") }, declared), "invalid-release")
		end
		for _, candidate in ipairs({
			"app.zip", { name = "app.zip", format = "dmg" }, { name = 5, format = "zip" },
			{ name = "a p.zip", format = "zip" }, { name = "app.zip", format = "tar.xz" },
		}) do
			helpers.assert_eq(refusal({ asset("app.zip") }, identity({ candidate })), "invalid-archive-binding")
		end
	end)
end)

helpers.describe("release decision edges", function()
	helpers.it("(minimum-system) many floors are written in name order", function()
		local floors = {}
		for _, name in ipairs({ "h", "c", "a", "g", "e", "b", "f", "d" }) do floors[name] = "1" end
		helpers.assert_eq(MinimumSystem.line(floors),
			MinimumSystem.LABEL .. " a 1, b 1, c 1, d 1, e 1, f 1, g 1, h 1")
	end)

	helpers.it("(release-assets) an asset list with a named entry is refused, not an error", function()
		local assets = { asset("app.zip") }
		assets.extra = asset("app.tar.xz")
		local ok, chosen = pcall(ReleaseAssets.select, release(assets), identity())
		helpers.assert_eq(ok, true)
		helpers.assert_nil(chosen)
	end)

	helpers.it("(release-assets) a list numbered from zero with a hole is not a list", function()
		-- Two entries and a length of two, yet neither is the first.
		local assets = { nil, asset("app.zip") }
		assets[0] = asset("app.tar.xz")
		helpers.assert_eq({ ReleaseAssets.select(release(assets), identity()) }, { nil, "invalid-release" })
	end)
end)
