; tests/fixtures/core/stand_ins/stories.ahk

; ==============================================================================
; MODULE: Stories With A Log
; DESCRIPTION:
; The stories of story.ahk for a body whose source logs and translates: each log
; line is an event of the story, and a key is its own text.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include story.ahk

LoggerError(Owner, Text, Values*) => Story.Say("E<" . Format(Text, Values*) . ">")
LoggerWarn(Owner, Text, Values*) => Story.Say("W<" . Format(Text, Values*) . ">")
LoggerInfo(Owner, Text, Values*) => Story.Say("I<" . Format(Text, Values*) . ">")
LoggerStart(Owner, Text, Values*) => Story.Say("S<" . Format(Text, Values*) . ">")
LoggerSuccess(Owner, Text, Values*) => Story.Say("OK<" . Format(Text, Values*) . ">")
t(Key) => Key
