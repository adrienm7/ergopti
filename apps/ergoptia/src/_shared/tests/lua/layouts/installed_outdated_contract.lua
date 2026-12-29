--- _shared/tests/lua/layouts/installed_outdated_contract.lua

--- Replays the installed-layouts record an older build left behind, which the
--- Windows catalogue replays too: the entries this build cannot use are left out,
--- each with its reason, the usable neighbor stays, and a write keeps them all.
--- @param helpers table The driver's test helpers.
--- @param Catalogue table The layout catalogue.
--- @param Json table The shared JSON codec.
return function(helpers, Catalogue, Json)
	local path = helpers.driver_root() .. "/../_shared/tests/corpus/layouts/installed_record_outdated.json"
	local file = assert(io.open(path, "rb"))
	local corpus = assert(Json.decode_lossless(file:read("*a")))
	file:close()

	--- The record's text: the usable entry, then every outdated one.
	local function source(valid_member)
		local rows = { valid_member }
		for _, vector in ipairs(corpus.outdated) do rows[#rows + 1] = vector.member end
		return '{"schema_version":1,' .. corpus.top_member .. ',"layouts":{' .. table.concat(rows, ",") .. "}}"
	end

	--- Every member kept by a write, compared as decoded values.
	local function assert_kept(record, label)
		local written = assert(Json.decode_lossless(assert(Json.encode(record))))
		local original = assert(Json.decode_lossless(source(corpus.valid_member)))
		for _, vector in ipairs(corpus.outdated) do
			helpers.assert_eq(Json.encode(written.layouts[vector.id]), Json.encode(original.layouts[vector.id]),
				label .. ": " .. vector.id)
		end
		for key, value in pairs(original) do
			if key ~= "layouts" then
				helpers.assert_eq(Json.encode(written[key]), Json.encode(value), label .. ": " .. key)
			end
		end
	end

	helpers.describe("installed record of an older build", function()
		helpers.it("leaves out each outdated entry with its reason (config-outdated-installed)", function()
			helpers.assert_true(#corpus.outdated > 0, "the corpus holds outdated entries")
			local record = assert(Catalogue.decode_installed(source(corpus.valid_member), Json.decode_lossless))
			local usable = Catalogue.installed_list(record)
			helpers.assert_eq(#usable, 1, "the usable neighbor alone is installed")
			helpers.assert_eq(usable[1].id, corpus.valid_id)
			for _, vector in ipairs(corpus.outdated) do
				helpers.assert_nil(record.layouts[vector.id], vector.id .. " is not installed")
				helpers.assert_eq(record.outdated[vector.id].detail, vector.detail, vector.id)
			end
		end)

		helpers.it("keeps the outdated entries through an install and a removal (config-outdated-installed)", function()
			local record = assert(Catalogue.decode_installed(source(corpus.valid_member), Json.decode_lossless))
			local added = Catalogue.with_installed(record, { id = "new", sha256 = "x", version = "2" })
			assert_kept(added, "install")
			assert_kept(Catalogue.without_installed(added, corpus.valid_id), "removal")
		end)
	end)
end
