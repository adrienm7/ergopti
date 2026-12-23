; _shared/tests/corpus/hotstring_import/autohotkey/input/hotstrings.ahk
#Requires AutoHotkey v2.0
::btw::by the way
:*:@@::someone@example.org
:?:ing::ING ; inside a word
:C:CPU::central processing unit
:R:raw::{Enter} stays literal
::addr::12 Main Street{Enter}Springfield{Left 3}
::copyall::^a^c done
::uni::caf{U+00E9}
::esc::line`nnext`ttab
:X:run::Run("notepad")
::sig::
(
Best regards,
Ada
)
::code::
{
    MsgBox("hi")
}
:O:omit::omitted
/*
::hidden::never read
*/
Hotstring("::call", "from a call")
^j::Send("hotkey, not a hotstring")
::unterminated::
(
never closed
