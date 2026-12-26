--- _shared/tests/lua/apps/secure_apps_mutation_contract.lua

--- ==============================================================================
--- MODULE: Secure Applications Rule Contract
--- DESCRIPTION:
--- Every refusal of the list validation, the matching rule of each identity
--- kind, and the generated data modules against the JSON they project.
--- ==============================================================================

local SecureApps = require("apps.engine.secure_apps")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

local function json_source(name)
	local handle = assert(io.open(Paths.shared("data/" .. name), "rb"))
	local raw = handle:read("*a")
	assert(handle:close())
	return assert(Json.decode(raw))
end

local function app(id, windows, macos, linux)
	return { id = id, windows = windows or {}, macos = macos or {}, linux = linux or {} }
end

local function document()
	return { apps = {
		app("one", { "Vault.EXE" }, { "Vault App" }, { "vault", "org.x-y" }),
		app("two", { "other.exe" }, { "Other" }, { "other" }),
	} }
end

local function matching_cases(helpers)
	helpers.it("declares the three identity kinds", function()
		helpers.assert_eq(SecureApps.PLATFORMS, { "windows", "macos", "linux" })
	end)

	helpers.it("matches Windows names whole and without case", function()
		local matches = SecureApps.matcher(document(), "windows")
		helpers.assert_eq(matches("vault.exe"), true)
		helpers.assert_eq(matches("VAULT.exe"), true)
		helpers.assert_eq(matches("Other.exe"), true)
		helpers.assert_eq(matches("myvault.exe"), false)
		helpers.assert_eq(matches("vault"), false)
		helpers.assert_eq(matches("Vault App"), false)
	end)

	helpers.it("matches macOS names exactly", function()
		local matches = SecureApps.matcher(document(), "macos")
		helpers.assert_eq(matches("Vault App"), true)
		helpers.assert_eq(matches("Other"), true)
		helpers.assert_eq(matches("vault app"), false)
		helpers.assert_eq(matches("Vault App 2"), false)
		helpers.assert_eq(matches("Vault.EXE"), false)
	end)

	helpers.it("matches Linux fragments literally, inside a lowercased identity", function()
		local matches = SecureApps.matcher(document(), "linux")
		helpers.assert_eq(matches("vault"), true)
		helpers.assert_eq(matches("org.KeePass.VAULT.desktop"), true)
		helpers.assert_eq(matches("another"), true, "the second application counts too")
		helpers.assert_eq(matches("org.x-y.Tool"), true)
		helpers.assert_eq(matches("orgax-y"), false, "a dot is a dot, not any byte")
		helpers.assert_eq(matches("org.y"), false, "a dash is a dash, not a repetition")
		helpers.assert_eq(matches("vaul"), false)
	end)

	helpers.it("matches a one-letter identity like any other", function()
		local matches = SecureApps.matcher({ apps = { app("z", nil, { "Z" }) } }, "macos")
		helpers.assert_eq(matches("Z"), true)
	end)

	helpers.it("never matches a missing identity", function()
		for _, platform in ipairs(SecureApps.PLATFORMS) do
			local matches = SecureApps.matcher(document(), platform)
			helpers.assert_eq(matches(nil), false)
			helpers.assert_eq(matches(""), false)
			helpers.assert_eq(matches(12), false)
			helpers.assert_eq(matches({}), false)
		end
	end)
end

local function cache_cases(helpers)
	helpers.it("builds each platform's matcher once, for the focus path", function()
		local name = "apps.engine.secure_apps"
		local saved = package.loaded[name]
		package.loaded[name] = nil
		local fresh = require(name)
		package.loaded[name] = saved
		local matcher, built = fresh.matcher, {}
		fresh.matcher = function(document_read, platform)
			built[#built + 1] = platform
			return matcher(document_read, platform)
		end
		for _ = 1, 2 do
			fresh.is_secure_app("macos", "Bitwarden")
			fresh.is_secure_app("linux", "bitwarden")
		end
		helpers.assert_eq(built, { "macos", "linux" })
	end)
end

local function refusal_cases(helpers)
	local function refused(fn, fragment)
		local err = tostring(helpers.assert_throws(fn, fragment))
		helpers.assert_eq(err:sub(-#fragment), fragment, "the refusal ends with its reason")
	end

	helpers.it("refuses an unknown platform and an empty list", function()
		refused(function() SecureApps.matcher(document(), "bsd") end, "secure apps: unknown platform bsd")
		for _, bad in ipairs({ false, "list", {}, { apps = "x" }, { apps = {} } }) do
			refused(function() SecureApps.matcher(bad, "linux") end, "secure apps: the list declares no application")
		end
	end)

	helpers.it("refuses an application without a unique id", function()
		for _, apps in ipairs({ { "x" }, { app(nil) }, { app(5) }, { app("") }, { app("a"), app("a") } }) do
			refused(function() SecureApps.matcher({ apps = apps }, "linux") end,
				"secure apps: an application lacks a unique id")
		end
	end)

	helpers.it("requires every identity list, whichever platform is built", function()
		for _, missing in ipairs(SecureApps.PLATFORMS) do
			for _, platform in ipairs(SecureApps.PLATFORMS) do
				local broken = app("a")
				broken[missing] = nil
				refused(function() SecureApps.matcher({ apps = { broken } }, platform) end,
					"secure apps: a lacks its " .. missing .. " list")
			end
		end
	end)

	helpers.it("refuses an empty or non-textual identity and an uppercase Linux fragment", function()
		for _, identity in ipairs({ "", 4 }) do
			refused(function() SecureApps.matcher({ apps = { app("a", { identity }) } }, "windows") end,
				"secure apps: a holds an empty identity")
		end
		refused(function() SecureApps.matcher({ apps = { app("a", nil, nil, { "Vault" }) } }, "linux") end,
			"secure apps: Linux fragment Vault is not lowercase")
	end)

	helpers.it("lists the Linux fragments of a document in list order", function()
		helpers.assert_eq(SecureApps.linux_fragments(document()), { "vault", "org.x-y", "other" })
		refused(function() SecureApps.linux_fragments({ apps = { app("a", nil, nil, { "A" }) } }) end,
			"secure apps: Linux fragment A is not lowercase")
	end)

	helpers.it("answers each platform from the generated list, whatever was asked before", function()
		local fresh = helpers.fresh_module and helpers.fresh_module("apps.engine.secure_apps") or SecureApps
		for _ = 1, 2 do
			helpers.assert_eq(fresh.is_secure_app("linux", "org.keepassxc.KeePassXC"), true)
			helpers.assert_eq(fresh.is_secure_app("macos", "org.keepassxc.KeePassXC"), false)
			helpers.assert_eq(fresh.is_secure_app("macos", "1Password 7 - Password Manager"), true)
			helpers.assert_eq(fresh.is_secure_app("windows", "KEEPASSXC.EXE"), true)
			helpers.assert_eq(fresh.is_secure_app("linux", "firefox"), false)
			helpers.assert_eq(fresh.is_secure_app("linux", nil), false)
		end
		refused(function() fresh.is_secure_app("bsd", "bitwarden") end, "unknown platform bsd")
		local fragments = fresh.linux_fragments()
		helpers.assert_eq(fragments[1], "1password")
		helpers.assert_eq(fragments[2], "bitwarden")
	end)
end


local function generated_data_cases(helpers)
	helpers.it("projects the secure application list", function()
		local Data = require("apps.engine.secure_apps_data")
		helpers.assert_eq(Data, { apps = json_source("secure_apps.json").apps })
	end)

	helpers.it("projects the Linux identity migration table", function()
		local source = json_source("linux_app_identities.json")
		helpers.assert_eq(require("apps.engine.linux_app_identities_data"),
			{ marker = source.marker, aliases = source.aliases, same = source.same })
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("secure application rule", function()
		matching_cases(helpers)
		cache_cases(helpers)
		refusal_cases(helpers)
	end)

	helpers.describe("generated application identity data", function()
		generated_data_cases(helpers)
	end)
end
