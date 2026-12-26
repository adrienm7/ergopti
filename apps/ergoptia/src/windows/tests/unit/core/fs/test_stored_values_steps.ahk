; tests/unit/core/fs/test_stored_values_steps.ahk

; ==============================================================================
; MODULE: Stored Values
; DESCRIPTION:
; The values the driver keeps, in the registry then in the private file of a trial
; run (stored_values_body.ahk). A line is what a value gives back, then the calls in
; their order.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\core\report_child.ahk

; Texts several lines share.
class _SVSPiece {
	static Saved := "folder(T:\trial) save(T:\trial\storage_private.txt,ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n"
	static Read := "exists(T:\trial\storage_private.txt) load(T:\trial\storage_private.txt)"
	static Asked := "exists(T:\trial\storage_private.txt)"
	static File := "T:\trial\storage_private.txt"
	static Mark := "__ERGOPTI_STORAGE_V1__"
	static Twice := "try(BASE,k) try(BASE,k)"
	static Unread := "E<The private store could not be read for k: "
	static Unwritten := "E<The private stored value k could not be written: "
	static Undeleted := "E<The private stored value k could not be deleted: "
	static Unlisted := "E<The private store could not be enumerated: "
	static Partial := "E<The native registry value-name inventory could not be completely read.>"
}

; Each kind of value, put then read.
__SVS_Kinds() {
	P := _SVSPiece
	return ["put a cut text in a list", "'1 ['a<0>b'] 1' | write(BASE,k," . P.Mark . ':j:["a\u0000b"]) ' . P.Twice,
		"put a cut text in a list in private", "'1 ['a<0>b'] 1' | I<Isolated profile: the stored values go to the private store '" . P.File . "', never to the machine's registry.> " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:[\"a\\u0000b\"]"}\n) ' . P.Read . " " . P.Read,
		"encode a cut text in a list", "'" . P.Mark . ":j:[" . '"' . "a\u0000b" . '"' . "]' |",
		"put a cycle", "'0 'default' 0' | " . P.Twice,
		"put a cycle in private", "'0 'default' 0' | " . P.Asked . " " . P.Asked,
		"encode a cycle", "raised ValueError Storage values must not contain reference cycles. |",
		"put a key that is a number", "'0 'default' 0' | " . P.Twice,
		"put a key that is a number in private", "'0 'default' 0' | " . P.Asked . " " . P.Asked,
		"encode a key that is a number", "raised TypeError Storage object keys must be strings. |",
		"put a list", "'1 [Integer 1 'x' Float 2.5 ['y']] 1' | write(BASE,k," . P.Mark . ':j:[1,"x",2.5,["y"]]) ' . P.Twice,
		"put a list in private", "'1 [Integer 1 'x' Float 2.5 ['y']] 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:[1,\"x\",2.5,[\"y\"]]"}\n) ' . P.Read . " " . P.Read,
		"encode a list", "'" . P.Mark . ":j:[1," . '"' . "x" . '"' . ",2.5,[" . '"' . "y" . '"' . "]]' |",
		"put a list of objects", "'1 [{a=Integer 1} {b=Integer 2}] 1' | write(BASE,k," . P.Mark . ':j:[{"a":1},{"b":2}]) ' . P.Twice,
		"put a list of objects in private", "'1 [{a=Integer 1} {b=Integer 2}] 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:[{\"a\":1},{\"b\":2}]"}\n) ' . P.Read . " " . P.Read,
		"encode a list of objects", "'" . P.Mark . ":j:[{" . '"' . "a" . '"' . ":1},{" . '"' . "b" . '"' . ":2}]' |",
		"put a negative", "'1 Integer -5 1' | write(BASE,k," . P.Mark . ":i:-5) " . P.Twice,
		"put a negative in private", "'1 Integer -5 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':i:-5"}\n) ' . P.Read . " " . P.Read,
		"encode a negative", "'" . P.Mark . ":i:-5' |",
		"put a number", "'1 Integer 5 1' | write(BASE,k," . P.Mark . ":i:5) " . P.Twice,
		"put a number in private", "'1 Integer 5 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':i:5"}\n) ' . P.Read . " " . P.Read,
		"encode a number", "'" . P.Mark . ":i:5' |",
		"put a real", "'1 Float 1.5 1' | write(BASE,k," . P.Mark . ":f:1.5) " . P.Twice,
		"put a real in private", "'1 Float 1.5 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':f:1.5"}\n) ' . P.Read . " " . P.Read,
		"encode a real", "'" . P.Mark . ":f:1.5' |",
		"put a text", "'1 'é b' 1' | write(BASE,k," . P.Mark . ":s:é b) " . P.Twice,
		"put a text in private", "'1 'é b' 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':s:é b"}\n) ' . P.Read . " " . P.Read,
		"encode a text", "'" . P.Mark . ":s:é b' |",
		"put a text cut", "'1 'a<0>b' 1' | write(BASE,k," . P.Mark . ':q:"a\u0000b") ' . P.Twice,
		"put a text cut in private", "'1 'a<0>b' 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':q:\"a\\u0000b\""}\n) ' . P.Read . " " . P.Read,
		"encode a text cut", "'" . P.Mark . ":q:" . '"' . "a\u0000b" . '"' . "' |",
		"put a thing", "'0 'default' 0' | " . P.Twice,
		"put a thing in private", "'0 'default' 0' | " . P.Asked . " " . P.Asked,
		"encode a thing", "raised TypeError Storage values must be strings, numbers, Maps, or Arrays. |",
		"put a thing in a list", "'0 'default' 0' | " . P.Twice,
		"put a thing in a list in private", "'0 'default' 0' | " . P.Asked . " " . P.Asked,
		"encode a thing in a list", "raised TypeError Nested Storage values must be strings, numbers, Maps, or Arrays. |",
		"put a value twice", "'1 [[Integer 1] [Integer 1]] 1' | write(BASE,k," . P.Mark . ":j:[[1],[1]]) " . P.Twice,
		"put a value twice in private", "'1 [[Integer 1] [Integer 1]] 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:[[1],[1]]"}\n) ' . P.Read . " " . P.Read,
		"encode a value twice", "'" . P.Mark . ":j:[[1],[1]]' |",
		"put an empty list", "'1 [] 1' | write(BASE,k," . P.Mark . ":j:[]) " . P.Twice,
		"put an empty list in private", "'1 [] 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:[]"}\n) ' . P.Read . " " . P.Read,
		"encode an empty list", "'" . P.Mark . ":j:[]' |",
		"put an empty object", "'1 {} 1' | write(BASE,k," . P.Mark . ":j:{}) " . P.Twice,
		"put an empty object in private", "'1 {} 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:{}"}\n) ' . P.Read . " " . P.Read,
		"encode an empty object", "'" . P.Mark . ":j:{}' |",
		"put an object", "'1 {k='v' n={z=Integer 1}} 1' | write(BASE,k," . P.Mark . ':j:{"k":"v","n":{"z":1}}) ' . P.Twice,
		"put an object in private", "'1 {k='v' n={z=Integer 1}} 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:{\"k\":\"v\",\"n\":{\"z\":1}}"}\n) ' . P.Read . " " . P.Read,
		"encode an object", "'" . P.Mark . ":j:{" . '"' . "k" . '"' . ":" . '"' . "v" . '"' . "," . '"' . "n" . '"' . ":{" . '"' . "z" . '"' . ":1}}' |",
		"put as deep as may be", "'1  1' | write(BASE,k," . P.Mark . ":j:[deep]) " . P.Twice,
		"put as deep as may be in private", "'1  1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':j:[deep]"}\n) ' . P.Read . " " . P.Read,
		"encode as deep as may be", "'" . P.Mark . ":j:<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<<>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>>' |",
		"put nothing", "'1 '' 1' | write(BASE,k," . P.Mark . ":s:) " . P.Twice,
		"put nothing in private", "'1 '' 1' | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':s:"}\n) ' . P.Read . " " . P.Read,
		"encode nothing", "'" . P.Mark . ":s:' |",
		"put too deep", "'0 'default' 0' | " . P.Twice,
		"put too deep in private", "'0 'default' 0' | " . P.Asked . " " . P.Asked,
		"encode too deep", "raised ValueError Storage value exceeds the JSON nesting limit. |"]
}

; Each kind of name.
__SVS_Names() {
	P := _SVSPiece
	return ["under a cut text", "[Integer 0 'default' Integer 0 Integer 0] |",
		"under a cut text in private", "[Integer 0 'default' Integer 0 Integer 0] |",
		"under a list", "[Integer 0 'default' Integer 0 Integer 0] |",
		"under a list in private", "[Integer 0 'default' Integer 0 Integer 0] |",
		"under a number", "[Integer 1 'v' Integer 1 Integer 1] | write(BASE,7," . P.Mark . ":s:v) try(BASE,7) try(BASE,7) delete(BASE,7)",
		"under a number in private", "[Integer 1 'v' Integer 1 Integer 1] | " . P.Asked . " " . P.Saved . '{"7":"' . P.Mark . ':s:v"}\n) ' . P.Read . " " . P.Read . " " . P.Read . " " . P.Saved . "{}\n)",
		"under a real", "[Integer 1 'v' Integer 1 Integer 1] | write(BASE,1.5," . P.Mark . ":s:v) try(BASE,1.5) try(BASE,1.5) delete(BASE,1.5)",
		"under a real in private", "[Integer 1 'v' Integer 1 Integer 1] | " . P.Asked . " " . P.Saved . '{"1.5":"' . P.Mark . ':s:v"}\n) ' . P.Read . " " . P.Read . " " . P.Read . " " . P.Saved . "{}\n)",
		"under nothing", "[Integer 1 'v' Integer 1 Integer 1] | write(BASE,," . P.Mark . ":s:v) try(BASE,) try(BASE,) delete(BASE,)",
		"under nothing in private", "[Integer 1 'v' Integer 1 Integer 1] | " . P.Asked . " " . P.Saved . '{"":"' . P.Mark . ':s:v"}\n) ' . P.Read . " " . P.Read . " " . P.Read . " " . P.Saved . "{}\n)"]
}

; The private file.
__SVS_Private1() {
	P := _SVSPiece
	return ["put in private", "Integer 1 | " . P.Asked . " " . P.Saved . '{"k":"' . P.Mark . ':s:v"}\n)',
		"put in private without exists1", "Integer 1 | " . P.Saved . '{"k":"' . P.Mark . ':s:v"}\n)',
		"put in private without folder1", "Integer 1 | save(" . P.File . ',ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{"k":"' . P.Mark . ':s:v"}\n)',
		"put in private without save1", "Integer 0 | " . P.Unwritten . "the private store '" . P.File . "' could not be written.>",
		"put in private without exists1 raising", "Integer 0 | " . P.Unwritten . "no exists1.>",
		"put in private without folder1 raising", "Integer 0 | " . P.Unwritten . "no folder1.>",
		"put in private without save1 raising", "Integer 0 | " . P.Unwritten . "no save1.>",
		"get nothing in private", "'default' | " . P.Asked,
		"get nothing in private without exists1", "'default' |",
		"get nothing in private without exists1 raising", "'default' | " . P.Unread . "no exists1.>",
		"has nothing in private", "Integer 0 | " . P.Asked,
		"has nothing in private without exists1", "Integer 0 |",
		"has nothing in private without exists1 raising", "Integer 0 | " . P.Unread . "no exists1.>",
		"exact nothing in private", "Object 1 '' | " . P.Asked,
		"exact nothing in private without exists1", "Object 1 '' |",
		"exact nothing in private without exists1 raising", "Object 0 |",
		"delete nothing in private", "Integer 1 | " . P.Asked,
		"delete nothing in private without exists1", "Integer 1 |",
		"delete nothing in private without exists1 raising", "Integer 0 | " . P.Undeleted . "no exists1.>",
		"get in private", "'v' | " . P.Read,
		"get in private without exists1", "'default' |",
		"get in private without load1", "'default' | " . P.Unread . "the private store '" . P.File . "' has no valid header.>",
		"get in private without exists1 raising", "'default' | " . P.Unread . "no exists1.>",
		"get in private without load1 raising", "'default' | " . P.Unread . "no load1.>",
		"has in private", "Integer 1 | " . P.Read,
		"has in private without exists1", "Integer 0 |",
		"has in private without load1", "Integer 0 | " . P.Unread . "the private store '" . P.File . "' has no valid header.>",
		"has in private without exists1 raising", "Integer 0 | " . P.Unread . "no exists1.>",
		"has in private without load1 raising", "Integer 0 | " . P.Unread . "no load1.>",
		"exact in private", "Object 1 'v' | " . P.Read,
		"exact in private without exists1", "Object 1 '' |",
		"exact in private without load1", "Object 0 |",
		"exact in private without exists1 raising", "Object 0 |",
		"exact in private without load1 raising", "Object 0 |",
		"delete in private", "[Integer 1 Integer 0] | " . P.Read . " " . P.Saved . '{"z":"' . P.Mark . ':i:1"}\n) ' . P.Read,
		"delete in private without exists1", "[Integer 1 Integer 1] | " . P.Read,
		"delete in private without load1", "[Integer 0 Integer 1] | " . P.Undeleted . "the private store '" . P.File . "' has no valid header.> " . P.Read,
		"delete in private without folder1", "[Integer 1 Integer 0] | save(" . P.File . ',ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{"z":"' . P.Mark . ':i:1"}\n) ' . P.Read,
		"delete in private without save1", "[Integer 0 Integer 1] | " . P.Undeleted . "the private store '" . P.File . "' could not be written.> " . P.Read,
		"delete in private without exists2", "[Integer 1 Integer 0] |",
		"delete in private without load2", "[Integer 1 Integer 0] | " . P.Unread . "the private store '" . P.File . "' has no valid header.>",
		"delete in private without exists1 raising", "[Integer 0 Integer 1] | " . P.Undeleted . "no exists1.> " . P.Read,
		"delete in private without load1 raising", "[Integer 0 Integer 1] | " . P.Undeleted . "no load1.> " . P.Read,
		"delete in private without folder1 raising", "[Integer 0 Integer 1] | " . P.Undeleted . "no folder1.> " . P.Read,
		"delete in private without save1 raising", "[Integer 0 Integer 1] | " . P.Undeleted . "no save1.> " . P.Read,
		"delete in private without exists2 raising", "[Integer 1 Integer 0] | " . P.Unread . "no exists2.>",
		"delete in private without load2 raising", "[Integer 1 Integer 0] | " . P.Unread . "no load2.>",
		"list in private", "['k' 'z'] | " . P.Read,
		"list in private without exists1", "[] |",
		"list in private without load1", "[] | " . P.Unlisted . "the private store '" . P.File . "' has no valid header.> " . P.Partial,
		"list in private without exists1 raising", "[] | " . P.Unlisted . "no exists1.> " . P.Partial,
		"list in private without load1 raising", "[] | " . P.Unlisted . "no load1.> " . P.Partial,
		"clear in private", "Integer 1 | " . P.Read . " " . P.Read . " " . P.Saved . '{"z":"' . P.Mark . ':i:1"}\n) ' . P.Read . " " . P.Saved . "{}\n)",
		"clear in private without exists1", "Integer 1 |",
		"clear in private without load1", "Integer 0 | " . P.Unlisted . "the private store '" . P.File . "' has no valid header.> " . P.Partial,
		"clear in private without exists2", "Integer 1 | " . P.Read . " " . P.Saved . '{"k":"' . P.Mark . ':s:v"}\n)',
		"clear in private without load2", "Integer 0 | " . P.Undeleted . "the private store '" . P.File . "' has no valid header.>",
		"clear in private without folder1", "Integer 1 | save(" . P.File . ',ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{"z":"' . P.Mark . ':i:1"}\n) ' . P.Read . " " . P.Saved . "{}\n)",
		"clear in private without save1", "Integer 0 | " . P.Undeleted . "the private store '" . P.File . "' could not be written.>",
		"clear in private without exists3", "Integer 1 |",
		"clear in private without load3", "Integer 0 | E<The private stored value z could not be deleted: the private store '" . P.File . "' has no valid header.>",
		"clear in private without folder2", "Integer 1 | save(" . P.File . ",ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{}\n)",
		"clear in private without save2", "Integer 0 | E<The private stored value z could not be deleted: the private store '" . P.File . "' could not be written.>",
		"clear in private without exists1 raising", "Integer 0 | " . P.Unlisted . "no exists1.> " . P.Partial,
		"clear in private without load1 raising", "Integer 0 | " . P.Unlisted . "no load1.> " . P.Partial,
		"clear in private without exists2 raising", "Integer 0 | " . P.Undeleted . "no exists2.>",
		"clear in private without load2 raising", "Integer 0 | " . P.Undeleted . "no load2.>",
		"clear in private without folder1 raising", "Integer 0 | " . P.Undeleted . "no folder1.>",
		"clear in private without save1 raising", "Integer 0 | " . P.Undeleted . "no save1.>",
		"clear in private without exists3 raising", "Integer 0 | E<The private stored value z could not be deleted: no exists3.>"]
}

; The private file.
__SVS_Private2() {
	P := _SVSPiece
	return ["clear in private without load3 raising", "Integer 0 | E<The private stored value z could not be deleted: no load3.>",
		"clear in private without folder2 raising", "Integer 0 | E<The private stored value z could not be deleted: no folder2.>",
		"clear in private without save2 raising", "Integer 0 | E<The private stored value z could not be deleted: no save2.>",
		"put beside in private", "[Integer 1 'v' Integer 1] | " . P.Read . " " . P.Saved . '{"k":"' . P.Mark . ':s:v","other":"' . P.Mark . ':i:1","z":"' . P.Mark . ':i:1"}\n) ' . P.Read . " " . P.Read,
		"kept as plain in private", "['plain' Object 1 'plain'] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:z:1 in private", "['default' Object 0] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:i:x in private", "['default' Object 0] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:i:12 in private", "[Integer 12 Object 1 Integer 12] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:f:1.5 in private", "[Float 1.5 Object 1 Float 1.5] | " . P.Read . " " . P.Read,
		'kept as __ERGOPTI_STORAGE_V1__:q:"a" in private', "['a' Object 1 'a'] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:q:5 in private", "['default' Object 0] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:q:[] in private", "['default' Object 0] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:j:[1] in private", "[[Integer 1] Object 1 [Integer 1]] | " . P.Read . " " . P.Read,
		'kept as __ERGOPTI_STORAGE_V1__:j:"a" in private', "['default' Object 0] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:j:{ in private", "['default' Object 0] | " . P.Read . " " . P.Read,
		"list by another door in private", "[] | " . P.Asked,
		"get by another case in private", "'v' | " . P.Read,
		"private file broken", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "JSON: expected string key at position 2..> " . P.Read . " " . P.Read . " " . P.Unlisted . "JSON: expected string key at position 2..> " . P.Partial . " " . P.Read . " " . P.Unwritten . "JSON: expected string key at position 2..> " . P.Read . " " . P.Undeleted . "JSON: expected string key at position 2..>",
		"private file cut", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' has no valid header.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' has no valid header.>",
		"private file empty", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' has no valid header.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' has no valid header.>",
		"private file of another place", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' has no valid header.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' has no valid header.>",
		"private file on CR LF", "['v' Object 1 'v' ['k'] Integer 1 Integer 1] | " . P.Read . " " . P.Read . " " . P.Read . " " . P.Read . " " . P.Saved . '{"k":"' . P.Mark . ':s:new"}\n) ' . P.Read . " " . P.Saved . "{}\n)",
		"private file that holds a number", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' holds an invalid value k.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' holds an invalid value k.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' holds an invalid value k.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' holds an invalid value k.>",
		"private file that is a list", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' holds no object.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' holds no object.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' holds no object.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' holds no object.>",
		"private file that is a text", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' holds no object.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' holds no object.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' holds no object.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' holds no object.>",
		"private file with a name twice", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' holds an invalid value k.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' holds an invalid value k.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' holds an invalid value k.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' holds an invalid value k.>",
		"private file with more line ends", "['v' Object 1 'v' ['k'] Integer 1 Integer 1] | " . P.Read . " " . P.Read . " " . P.Read . " " . P.Read . " " . P.Saved . '{"k":"' . P.Mark . ':s:new"}\n) ' . P.Read . " " . P.Saved . "{}\n)",
		"private file without header", "['default' Object 0 [] Integer 0 Integer 0] | " . P.Read . " " . P.Unread . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Read . " " . P.Unlisted . "the private store '" . P.File . "' has no valid header.> " . P.Partial . " " . P.Read . " " . P.Unwritten . "the private store '" . P.File . "' has no valid header.> " . P.Read . " " . P.Undeleted . "the private store '" . P.File . "' has no valid header.>",
		"private file without its last line end", "['v' Object 1 'v' ['k'] Integer 1 Integer 1] | " . P.Read . " " . P.Read . " " . P.Read . " " . P.Read . " " . P.Saved . '{"k":"' . P.Mark . ':s:new"}\n) ' . P.Read . " " . P.Saved . "{}\n)",
		"private path", "'" . P.File . "' |",
		"no private path", "'' |",
		"unknown private path", "'' |",
		"private door unknown", "raised ValueError The storage adapter has no private port named x. |",
		"private door", "Integer 1 |",
		"public door", "{x=Integer 1} |",
		"private values of another place", "[Integer 0 Integer 0 Integer 0 Integer 0] | " . P.Unwritten . "The private store stands for HKCU\Software\App\Storage only..> " . P.Undeleted . "The private store stands for HKCU\Software\App\Storage only..> " . P.Unread . "The private store stands for HKCU\Software\App\Storage only..> " . P.Unlisted . "The private store stands for HKCU\Software\App\Storage only..>",
		"private value of another place", "raised ValueError The private store stands for HKCU\Software\App\Storage only. |",
		"trials", "[Integer 1 Integer 1 Integer 1 Integer 1 'v'] | I<Isolated profile: the stored values go to the private store 'A:\storage_private.txt', never to the machine's registry.> exists(A:\storage_private.txt) folder(A:) save(A:\storage_private.txt,ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{" . '"' . "k" . '"' . ":" . '"' . P.Mark . ':s:v"}\n) exists(A:\storage_private.txt) load(A:\storage_private.txt) folder(A:) save(A:\storage_private.txt,ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{"k":"' . P.Mark . ":s:v" . '"' . "}\n) I<Isolated profile: the stored values go to the private store 'B:\storage_private.txt', never to the machine's registry.> exists(B:\storage_private.txt) load(B:\storage_private.txt) folder(B:) save(B:\storage_private.txt,ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{" . '"' . "k" . '"' . ":" . '"' . P.Mark . ":s:v" . '"' . "}\n) I<Isolated profile: the stored values go to the private store 'A:\storage_private.txt', never to the machine's registry.> exists(A:\storage_private.txt) load(A:\storage_private.txt) folder(A:) save(A:\storage_private.txt,ergopti-storage-private 1\nbase HKCU\Software\App\Storage\n{" . '"' . "k" . '"' . ":" . '"' . P.Mark . ':s:v"}\n) exists(A:\storage_private.txt) load(A:\storage_private.txt)',
		"trial read first", "Integer 1 | exists(C:\storage_private.txt) exists(C:\storage_private.txt) exists(C:\storage_private.txt) exists(C:\storage_private.txt) I<Isolated profile: the stored values go to the private store 'C:\storage_private.txt', never to the machine's registry.> exists(C:\storage_private.txt)"]
}

; The registry.
__SVS_Registry() {
	P := _SVSPiece
	return ["put", "Integer 1 | write(BASE,k," . P.Mark . ":s:v)",
		"put without write1", "Integer 0 |",
		"put without write1 raising", "Integer 0 |",
		"get nothing", "'default' | try(BASE,k)",
		"get nothing without try1", "'default' |",
		"get nothing without try1 raising", "'default' |",
		"has nothing", "Integer 0 | try(BASE,k)",
		"has nothing without try1", "Integer 0 |",
		"has nothing without try1 raising", "Integer 0 |",
		"exact nothing", "Object 1 '' | read(BASE,k)",
		"exact nothing without read1", "Object 1 Integer 0 |",
		"exact nothing without read1 raising", "Object 0 |",
		"delete nothing", "Integer 1 | delete(BASE,k)",
		"delete nothing without delete1", "Integer 0 |",
		"delete nothing without delete1 raising", "Integer 0 | E<ST_Delete failed for 'k': no delete1.>",
		"get", "'v' | try(BASE,k)",
		"get without try1", "'default' |",
		"get without try1 raising", "'default' |",
		"has", "Integer 1 | try(BASE,k)",
		"has without try1", "Integer 0 |",
		"has without try1 raising", "Integer 0 |",
		"exact", "Object 1 'v' | read(BASE,k)",
		"exact without read1", "Object 1 Integer 0 |",
		"exact without read1 raising", "Object 0 |",
		"delete", "[Integer 1 Integer 1] | delete(BASE,k) try(BASE,k)",
		"delete without delete1", "[Integer 0 Integer 1] | try(BASE,k)",
		"delete without try1", "[Integer 1 Integer 0] |",
		"delete without delete1 raising", "[Integer 0 Integer 1] | E<ST_Delete failed for 'k': no delete1.> try(BASE,k)",
		"delete without try1 raising", "[Integer 1 Integer 0] |",
		"list", "['k' 'z'] | list(BASE)",
		"list without list1", "['k' 'z'] | " . P.Partial,
		"list without list1 raising", "[] | E<Registry enumeration failed: no list1.>",
		"clear", "Integer 1 | list(BASE) delete(BASE,k) delete(BASE,z)",
		"clear without list1", "Integer 0 | " . P.Partial,
		"clear without delete1", "Integer 0 |",
		"clear without delete2", "Integer 0 |",
		"clear without list1 raising", "Integer 0 | E<Registry enumeration failed: no list1.>",
		"clear without delete1 raising", "Integer 0 | E<ST_Delete failed for 'k': no delete1.>",
		"clear without delete2 raising", "Integer 0 | E<ST_Delete failed for 'z': no delete2.>",
		"put beside", "[Integer 1 'v' Integer 1] | write(BASE,other," . P.Mark . ":i:1) try(BASE,k) try(BASE,other)",
		"kept as plain", "['plain' Object 1 'plain'] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:", "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:z:1", "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:i:x", "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:i:12", "[Integer 12 Object 1 Integer 12] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:f:1.5", "[Float 1.5 Object 1 Float 1.5] | try(BASE,k) read(BASE,k)",
		'kept as __ERGOPTI_STORAGE_V1__:q:"a"', "['a' Object 1 'a'] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:q:5", "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:q:[]", "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:j:[1]", "[[Integer 1] Object 1 [Integer 1]] | try(BASE,k) read(BASE,k)",
		'kept as __ERGOPTI_STORAGE_V1__:j:"a"', "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:j:{", "['default' Object 0] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__:s:s:", "['s:' Object 1 's:'] | try(BASE,k) read(BASE,k)",
		"kept as __ERGOPTI_STORAGE_V1__", "in private: ['default' Object 0] | " . P.Read . " " . P.Read,
		"kept as __ERGOPTI_STORAGE_V1__:s:s", "in private: ['s:' Object 1 's:'] | " . P.Read . " " . P.Read,
		"decode a number", "Integer 5 |",
		"read refused", "Object 0 | read(BASE,k)",
		"list by another door", "['a' 'b'] | door(BASE)",
		"list by another door without door1", "[] | E<Registry enumeration failed: Value not enumerable..>",
		"list by another door without door1 raising", "[] | E<Registry enumeration failed: no door1.>",
		"clear by other doors", "Integer 1 | door(BASE) drop(a) drop(b)",
		"clear by other doors without door1", "Integer 0 | E<Registry enumeration failed: Value not enumerable..>",
		"clear by other doors without drop1", "Integer 0 |",
		"clear by other doors without drop2", "Integer 0 |",
		"clear by other doors without door1 raising", "Integer 0 | E<Registry enumeration failed: no door1.>",
		"clear by other doors without drop1 raising", "raised Error no drop1 |",
		"clear by other doors without drop2 raising", "raised Error no drop2 |"]
}

__SVS_All() {
	Expected := __SVS_Kinds()
	Expected.Push(__SVS_Names()*)
	Expected.Push(__SVS_Private1()*)
	Expected.Push(__SVS_Private2()*)
	Expected.Push(__SVS_Registry()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\fs\stored_values_body.ahk"))
}
Test("stored values: a value comes back as it was put, or not at all, wherever it is kept (stored-values)", __SVS_All)
