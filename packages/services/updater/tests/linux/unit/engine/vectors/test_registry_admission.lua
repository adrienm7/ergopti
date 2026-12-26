--- tests/unit/updater/engine/vectors/test_registry_admission.lua

--- ==============================================================================
--- MODULE: Update Channel Registry Admission
--- DESCRIPTION:
--- The shared channel registry decides which releases a build may be offered,
--- so a malformed one is refused whole and names what is wrong. Each case breaks
--- one field of a valid registry and reads the exact reason, and the tag rules
--- it admits are exercised with rules the shipped file does not use.
--- ==============================================================================

local helpers = require("tests.helpers")

local Channels = helpers.load_module("updater.engine.channels")

local function channel(id, overrides)
	local entry = {
		id = id,
		label_key = "updater.channel." .. id,
		menu_label_key = "updater.channel." .. id .. "_menu",
		aliases = {},
		github_prerelease = false,
		sparkle_feed = "appcast-" .. id .. ".xml",
		tag = { core = "semver", prerelease = false },
	}
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return entry
end

local function prerelease(label, counter, core)
	return { core = core or "semver", prerelease = { label = label, counter = counter } }
end

local function registry(channels, overrides)
	local decoded = {
		schema_version = 1,
		unreleased_build_channel = channels[1] and channels[1].id,
		channels = channels,
	}
	for key, value in pairs(overrides or {}) do decoded[key] = value end
	return decoded
end

local function refusal(decoded)
	local loaded, reason = Channels.load(decoded)
	helpers.assert_nil(loaded)
	return reason
end

local function admitted(channels)
	local loaded, reason = Channels.load(registry(channels))
	helpers.assert_true(loaded ~= nil, tostring(reason))
	return loaded
end

helpers.describe("update channel registry admission", function()
	helpers.it("(channel-registry) a registry that is not one is refused whole", function()
		helpers.assert_eq(refusal(nil), "the update channel registry is not a table")
		helpers.assert_eq(refusal("channels"), "the update channel registry is not a table")
		helpers.assert_eq(refusal(registry({ channel("main") }, { schema_version = 2 })),
			"the update channel registry has an unsupported schema_version")
		helpers.assert_eq(refusal({ schema_version = 1 }), "the update channel registry declares no channel")
		helpers.assert_eq(refusal(registry({}, { unreleased_build_channel = "main" })),
			"the update channel registry declares no channel")
		helpers.assert_eq(refusal(registry({ "main" }, { unreleased_build_channel = "main" })),
			"channel #1 is not an object")
	end)

	helpers.it("(channel-registry) each field of a channel is required in its own shape", function()
		local cases = {
			{ { id = "Main" }, "channel #1 has an invalid id" },
			{ { id = 7 }, "channel #1 has an invalid id" },
			{ { id = "main channel" }, "channel #1 has an invalid id" },
			{ { label_key = "nodot" }, "channel main has an invalid label_key" },
			{ { label_key = 7 }, "channel main has an invalid label_key" },
			{ { label_key = "updater.Channel" }, "channel main has an invalid label_key" },
			{ { label_key = "updater..main" }, "channel main has an invalid label_key" },
			{ { label_key = "updater.main." }, "channel main has an invalid label_key" },
			{ { menu_label_key = "Menu.main" }, "channel main has an invalid menu_label_key" },
			{ { github_prerelease = "false" }, "channel main has no github_prerelease flag" },
			{ { sparkle_feed = 1 }, "channel main has an invalid sparkle_feed" },
			{ { sparkle_feed = "feed.xml" }, "channel main has an invalid sparkle_feed" },
			{ { sparkle_feed = "appcast-main.xml.bak" }, "channel main has an invalid sparkle_feed" },
			{ { aliases = "stable" }, "channel main has no aliases list" },
			{ { tag = false }, "channel main has no tag rule" },
			{ { tag = { core = "1.2", prerelease = false } }, "channel main has an invalid tag core" },
			{ { tag = { core = "01.2.3", prerelease = false } }, "channel main has an invalid tag core" },
			{ { tag = { core = "1.02.3", prerelease = false } }, "channel main has an invalid tag core" },
			{ { tag = { core = "1.2.03", prerelease = false } }, "channel main has an invalid tag core" },
			{ { tag = { core = 3, prerelease = false } }, "channel main has an invalid tag core" },
			{ { tag = { core = "semver" } }, "channel main has an invalid prerelease label" },
			{ { tag = { core = "semver", prerelease = "dev" } }, "channel main has an invalid prerelease label" },
			{ { tag = prerelease(5, true) }, "channel main has an invalid prerelease label" },
			{ { tag = prerelease("Dev", true) }, "channel main has an invalid prerelease label" },
			{ { tag = prerelease("dev.x", true) }, "channel main has an invalid prerelease label" },
			{ { tag = prerelease("dev", nil) }, "channel main has no prerelease counter flag" },
			{ { tag = prerelease("dev", 1) }, "channel main has no prerelease counter flag" },
		}
		for _, case in ipairs(cases) do
			local entry = channel("main", case[1])
			if case[1].id ~= nil then entry.id = case[1].id end
			helpers.assert_eq(refusal(registry({ entry }, { unreleased_build_channel = "main" })), case[2])
		end
	end)

	helpers.it("(channel-registry) ids, aliases and tag families are each claimed once", function()
		local dev = function(overrides)
			local entry = channel("dev", { tag = prerelease("dev", true) })
			for key, value in pairs(overrides or {}) do entry[key] = value end
			return entry
		end
		helpers.assert_eq(refusal(registry({ channel("main"), dev({ id = "main" }) })),
			"channel id main is declared twice")
		helpers.assert_eq(refusal(registry({ channel("main", { aliases = { "Stable" } }) })),
			"channel main has an invalid alias")
		helpers.assert_eq(refusal(registry({ channel("main", { aliases = { "stable" } }),
			dev({ aliases = { "stable" } }) })), "alias stable is declared twice")
		helpers.assert_eq(refusal(registry({ channel("main"), dev({ aliases = { "main" } }) })),
			"alias main is declared twice")
		for _, unreleased in ipairs({ "beta", "", 1 }) do
			helpers.assert_eq(refusal(registry({ channel("main") }, { unreleased_build_channel = unreleased })),
				"unreleased_build_channel names no channel")
		end
		helpers.assert_eq(refusal(registry({ channel("main") }, { unreleased_build_channel = false })),
			"unreleased_build_channel names no channel")
	end)
end)

helpers.describe("update channel registry admission", function()
	helpers.it("(channel-registry) two channels may not claim a common tag", function()
		local overlapping = {
			{ { core = "semver", prerelease = false }, { core = "1.2.3", prerelease = false } },
			{ { core = "1.2.3", prerelease = false }, { core = "semver", prerelease = false } },
			{ { core = "1.2.3", prerelease = false }, { core = "1.2.3", prerelease = false } },
			{ prerelease("dev", true), prerelease("dev", true, "1.2.3") },
			{ prerelease("rc", false), prerelease("rc", false) },
		}
		for index, pair in ipairs(overlapping) do
			local reason = refusal(registry({ channel("main", { tag = pair[1] }), channel("dev", { tag = pair[2] }) }))
			helpers.assert_eq(reason, "channels main and dev claim the same tags", "pair " .. index)
		end
		local disjoint = {
			{ { core = "1.2.3", prerelease = false }, { core = "1.2.4", prerelease = false } },
			{ { core = "semver", prerelease = false }, prerelease("dev", true) },
			{ prerelease("dev", true), { core = "semver", prerelease = false } },
			{ prerelease("dev", true), prerelease("rc", true) },
			{ prerelease("dev", true), prerelease("dev", false) },
		}
		for _, pair in ipairs(disjoint) do
			admitted({ channel("main", { tag = pair[1] }), channel("dev", { tag = pair[2] }) })
		end
	end)

	helpers.it("(channel-registry) a tag belongs to a rule only as a whole", function()
		local loaded = admitted({
			channel("pinned", { tag = { core = "1.2.3", prerelease = false } }),
			channel("rc", { tag = prerelease("rc", false) }),
			channel("dev", { tag = prerelease("dev", true) }),
		})
		local owners = {
			{ "v1.2.3", "pinned" }, { "1.2.4", nil }, { "0.0.0-rc", "rc" }, { "v10.0.1-rc", "rc" },
			{ "v1.0.0-rc.1", nil }, { "v1.0.0-dev.1", "dev" }, { "v1.0.0-dev.10", "dev" }, { "v1.0.0-dev", nil },
			{ "v1.0.0-dev.1.2", nil }, { "v1.0.0-dev.0", nil }, { "v1.0.0-dev.x", nil }, { "v1.0.0-dev.1x", nil },
			{ "v1.0.0-dev..1", nil }, { "v1.0.0-rc.", nil }, { "v1.0.0-", nil }, { "v1.2.3+build", nil },
			{ "v1.0.0-rc+build", nil }, { "v1.0.0-dev.1+2", nil }, { "1.0-dev.1", nil }, { "v01.0.0-dev.1", nil },
			{ "vv1.2.3", nil }, { "x1.2.3", nil }, { "\t v1.2.3\r\n", "pinned" },
		}
		for _, case in ipairs(owners) do
			helpers.assert_eq(loaded.channel_for_tag(case[1]), case[2], "tag " .. case[1])
		end
		for _, not_a_tag in ipairs({ 123, true, {} }) do
			helpers.assert_nil(loaded.channel_for_tag(not_a_tag))
			helpers.assert_eq(loaded.matches("pinned", not_a_tag), false)
		end
		helpers.assert_eq(loaded.matches("unknown", "v1.2.3"), false)
		helpers.assert_eq(loaded.matches(1, "v1.2.3"), false)
	end)

	helpers.it("(channel-registry) the interpreter hands out detached copies", function()
		local entry = channel("main", { aliases = { "stable" }, github_prerelease = true })
		local loaded = admitted({ entry, channel("dev", { tag = prerelease("dev", true) }) })
		entry.aliases[1] = "changed"
		helpers.assert_eq(loaded.resolve("stable"), "main")
		helpers.assert_eq(loaded.channel("main"), {
			id = "main", rank = 1, label_key = "updater.channel.main",
			menu_label_key = "updater.channel.main_menu", github_prerelease = true,
			sparkle_feed = "appcast-main.xml",
		})
		helpers.assert_eq(loaded.channel("dev").rank, 2)
		helpers.assert_nil(loaded.channel("beta"))
		helpers.assert_nil(loaded.channel(1))
		helpers.assert_nil(loaded.resolve(1))
		local ids = loaded.ids()
		ids[1] = "other"
		helpers.assert_eq(loaded.ids(), { "main", "dev" })
	end)
end)

helpers.describe("update channel registry admission", function()
	helpers.it("(channel-registry) an unknown channel or a missing list picks nothing", function()
		local loaded = admitted({ channel("main") })
		for _, id in ipairs({ "beta", 1, false }) do
			helpers.assert_nil(loaded.pick_latest({ "v1.0.0" }, id))
			helpers.assert_eq({ loaded.pick_latest_with({ "v1.0.0" }, id, function() return true end) }, { nil, {} })
			helpers.assert_eq(loaded.newer_elsewhere({}, id, "v1.0.0"), {})
		end
		helpers.assert_nil(loaded.pick_latest(nil, "main"))
		helpers.assert_nil(loaded.pick_latest("v1.0.0", "main"))
		helpers.assert_eq({ loaded.pick_latest_with(nil, "main", function() return true end) }, { nil, {} })
		helpers.assert_eq(loaded.newer_elsewhere(nil, "main", "v1.0.0"), {})
		local called, reason = pcall(function()
			loaded.pick_latest_with({ "v1.0.0" }, "main", "carries")
		end)
		helpers.assert_eq(called, false)
		helpers.assert_true(reason:find("test_registry_admission%.lua:%d+: pick_latest_with needs a carries predicate") ~= nil,
			"the error points at the caller: " .. reason)
		called, reason = pcall(function() loaded.newer_elsewhere({}, "main", "v1.0.0", "carries") end)
		helpers.assert_eq(called, false)
		helpers.assert_true(reason:find(
			"test_registry_admission%.lua:%d+: newer_elsewhere's carries must be a predicate") ~= nil, reason)
	end)

	helpers.it("(channel-registry) loading the shared file names why it failed", function()
		local valid = registry({ channel("main") })
		local function load(path, raw, decoded, decode_err)
			return pcall(Channels.load_shared, path,
				function(asked) return asked ~= "missing.json" and raw or nil end,
				function(text)
					helpers.assert_eq(text, raw)
					return decoded, decode_err
				end)
		end
		local ok, loaded = load("registry.json", "{}", valid)
		helpers.assert_true(ok, tostring(loaded))
		helpers.assert_eq(loaded.ids(), { "main" })
		for _, path in ipairs({ "", 7, "missing.json" }) do
			local refused, reason = load(path, "{}", valid)
			helpers.assert_eq(refused, false)
			helpers.assert_eq(reason, "the shared update channel registry is unreadable")
		end
		local refused, reason = load("registry.json", "{", nil, "bad token")
		helpers.assert_eq(refused, false)
		helpers.assert_eq(reason, "the shared update channel registry is not JSON: bad token")
		refused, reason = load("registry.json", "{}", {})
		helpers.assert_eq(refused, false)
		helpers.assert_eq(reason, "the shared update channel registry is invalid: "
			.. "the update channel registry has an unsupported schema_version")
	end)
end)
