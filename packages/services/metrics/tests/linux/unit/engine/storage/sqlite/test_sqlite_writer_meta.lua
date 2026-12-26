--- tests/unit/metrics/engine/storage/sqlite/test_sqlite_writer_meta.lua

--- ==============================================================================
--- MODULE: Device Registry, Metadata And The Writer's Own Queries
--- DESCRIPTION:
--- The registration of this device, the key/value records the daemon keeps,
--- the open-walk record, the dashboard revision, the category scores removal
--- and the script and query ports other modules use, on a real database.
--- ==============================================================================

local helpers = require("tests.helpers")
local Store = require("tests.support.metrics.engine.storage.real_store")

local DEVICE = Store.DEVICE

local function with_writer(body)
	Store.with({ mode = Store.MODES[#Store.MODES] }, body)
end

local function device(db, column)
	return Store.value(db, "SELECT " .. column .. " FROM devices;")
end

helpers.describe("metrics writer: registering the device", function()
	helpers.it("stores the given identity with its creation instant", function()
		with_writer(function(writer, db)
			local before = os.date("!%Y-%m-%dT%H:%M:%SZ")
			helpers.assert_eq(writer.register_device(DEVICE, "Ada's desk", "linux", "6.8", "sig-1"), true)
			helpers.assert_eq(device(db, "device_id || '|' || name || '|' || os || '|' || os_version || '|' || host_signature"),
				DEVICE .. "|Ada's desk|linux|6.8|sig-1")
			local created = device(db, "created_at")
			helpers.assert_true(created >= before and created <= os.date("!%Y-%m-%dT%H:%M:%SZ"), created)
			helpers.assert_eq(device(db, "updated_at"), created)
		end)
	end)

	helpers.it("names an unnamed device by its id, on Linux", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.register_device(DEVICE), true)
			helpers.assert_eq(device(db, "name || '|' || os || '|' || coalesce(os_version,'') || '|' || host_signature"),
				DEVICE .. "|linux||" .. DEVICE)
		end)
	end)

	helpers.it("refreshes the host's metadata and keeps its creation and import marks", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.register_device(DEVICE, "old", "linux", "1", "a"), true)
			Store.sql(db, "UPDATE devices SET created_at='2020-01-01T00:00:00Z', updated_at='2020-01-01T00:00:00Z',"
				.. " imported_data_sql_size=42, imported_data_sql_sha256='abc';")
			helpers.assert_eq(writer.register_device(DEVICE, "new", "linux", "2", "b"), true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM devices;"), "1")
			helpers.assert_eq(device(db, "name || os_version || host_signature || created_at || imported_data_sql_size"
				.. " || imported_data_sql_sha256"), "new2b2020-01-01T00:00:00Z42abc")
			helpers.assert_true(device(db, "updated_at") > "2020-01-01T00:00:00Z")
		end)
	end)

	helpers.it("answers false once the store is closed", function()
		with_writer(function(writer)
			writer.close_db()
			helpers.assert_eq(writer.register_device(DEVICE), false)
		end)
	end)
end)

helpers.describe("metrics writer: metadata", function()
	helpers.it("gives back every byte of a value and tells an empty one from an absent one", function()
		with_writer(function(writer)
			local value = "l'été\nline\r\nnul\0end"
			helpers.assert_eq(writer.set_meta("probe", value), true)
			helpers.assert_eq(writer.get_meta("probe"), value)
			helpers.assert_eq(writer.set_meta("probe", ""), true)
			helpers.assert_eq(writer.get_meta("probe"), "")
			helpers.assert_eq(writer.set_meta("count", 12), true)
			helpers.assert_eq(writer.get_meta("count"), "12")
			helpers.assert_nil(writer.get_meta("absent"))
			helpers.assert_nil(writer.get_meta("probe' OR '1'='1"))
		end)
	end)

	helpers.it("refuses a key that is not a text, and everything once closed", function()
		with_writer(function(writer)
			helpers.assert_eq(writer.set_meta("kept", "v"), true)
			helpers.assert_eq(writer.set_meta("", "v"), false)
			helpers.assert_eq(writer.set_meta(5, "v"), false)
			helpers.assert_eq(writer.set_meta(nil, "v"), false)
			helpers.assert_nil(writer.get_meta(""))
			helpers.assert_nil(writer.get_meta(5))
			helpers.assert_nil(writer.get_meta(nil))
			writer.close_db()
			helpers.assert_eq(writer.set_meta("kept", "w"), false)
			helpers.assert_nil(writer.get_meta("kept"))
		end)
	end)

	helpers.it("reads no record under an empty key, even one something else wrote", function()
		with_writer(function(writer)
			assert(writer.exec_sql("INSERT INTO meta(key, value) VALUES ('', 'stray');"))
			helpers.assert_nil(writer.get_meta(""))
		end)
	end)

	helpers.it("counts the dashboard revision up", function()
		with_writer(function(writer)
			local start = writer.get_revision()
			helpers.assert_eq(type(start), "number")
			helpers.assert_eq(writer.bump_rev(), true)
			helpers.assert_eq(writer.bump_rev(), true)
			helpers.assert_eq(writer.get_revision(), start + 2)
			writer.close_db()
			helpers.assert_nil(writer.get_revision())
			helpers.assert_nil(writer.bump_rev())
		end)
	end)

end)

helpers.describe("metrics writer: the records other modules keep in it", function()
	helpers.it("keeps one open-walk record per device", function()
		with_writer(function(writer)
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { nil, true })
			helpers.assert_eq(writer.upsert_open_walk(DEVICE, '["a"]'), true)
			helpers.assert_eq(writer.upsert_open_walk(DEVICE, '["b"]'), true)
			helpers.assert_eq(writer.upsert_open_walk("other", "[]"), true)
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { '["b"]', true })
			helpers.assert_eq({ writer.read_open_walk("other") }, { "[]", true })
			-- The stored key is what the next release reads back.
			helpers.assert_eq(writer.get_meta("open_walk:" .. DEVICE), '["b"]')
			helpers.assert_eq({ writer.read_open_walk("") }, { nil, false })
			helpers.assert_eq({ writer.read_open_walk(nil) }, { nil, false })
			helpers.assert_throws(function() writer.upsert_open_walk(DEVICE, "a\nb") end)
			helpers.assert_throws(function() writer.upsert_open_walk(DEVICE, "a\0b") end)
			helpers.assert_throws(function() writer.upsert_open_walk(DEVICE, 4) end)
			writer.close_db()
			helpers.assert_eq({ writer.read_open_walk(DEVICE) }, { nil, false })
			helpers.assert_nil(writer.upsert_open_walk(DEVICE, "[]"))
		end)
	end)

	helpers.it("drops the previous category store's scores and nothing else", function()
		with_writer(function(writer, db)
			local prefix = require("metrics.engine.apps.category_store").LEGACY_SCORE_PREFIX
			assert(writer.set_meta(prefix .. "kate", "3"))
			assert(writer.set_meta(prefix .. "vlc", "1"))
			assert(writer.set_meta("x" .. prefix, "kept"))
			assert(writer.set_meta("other", "kept"))
			helpers.assert_eq(writer.drop_legacy_category_scores(), true)
			helpers.assert_eq(Store.value(db, "SELECT count(*) FROM meta WHERE instr(key, '" .. prefix .. "') = 1;"), "0")
			helpers.assert_eq(writer.get_meta("x" .. prefix), "kept")
			helpers.assert_eq(writer.get_meta("other"), "kept")
			helpers.assert_true(writer.get_revision() ~= nil, "the schema's own records stay")
			writer.close_db()
			helpers.assert_eq(writer.drop_legacy_category_scores(), false)
		end)
	end)
end)

helpers.describe("metrics writer: the script and query ports", function()
	helpers.it("answers one entry per output line", function()
		with_writer(function(writer)
			helpers.assert_eq(writer.query_rows("SELECT 1 UNION ALL SELECT 2;"), { "1", "2" })
			helpers.assert_eq(writer.query_rows("SELECT '' UNION ALL SELECT '';"), { "", "" })
			helpers.assert_eq(writer.query_rows("SELECT 1 WHERE 0;"), {})
			helpers.assert_eq(writer.query_rows("SELECT 'a|b', 3;"), { "a|b|3" })
		end)
	end)

	helpers.it("runs a script and refuses what is not one", function()
		with_writer(function(writer, db)
			helpers.assert_eq(writer.exec_sql("CREATE TABLE made(x); INSERT INTO made VALUES(1); SELECT * FROM made;"), true)
			helpers.assert_eq(Store.value(db, "SELECT x FROM made;"), "1")
			helpers.assert_eq(writer.exec_sql(""), false)
			helpers.assert_eq(writer.exec_sql(nil), false)
			helpers.assert_eq(writer.exec_sql(3), false)
			helpers.assert_nil(writer.query_rows(""))
			helpers.assert_nil(writer.query_rows(nil))
			helpers.assert_nil(writer.query_rows(3))
			writer.close_db()
			helpers.assert_eq(writer.exec_sql("DELETE FROM made;"), false)
			helpers.assert_nil(writer.query_rows("SELECT 1;"))
			helpers.assert_eq(Store.value(db, "SELECT x FROM made;"), "1")
		end)
	end)
end)
