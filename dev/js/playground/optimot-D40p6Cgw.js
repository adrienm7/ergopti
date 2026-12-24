var e=`<?xml version="1.1" encoding="UTF-8"?>
<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">
<!-- Optimot Version 1.8.1 -->
<!-- Last edited by Patrick Jamet on 2024-03-16 at 16:00 (UTC+1) -->
<keyboard group="126" id="-30622" name="Optimot" maxout="2">
	<!--
    This layout is designed for ISO and ANSI keyboards. The extra
    key on an ISO keyboard (next to the left Shift) is optional,
    characters on it are also accessible through other keys.

    Problem: On Mac ANSI keyboards, that extra key is not simply
    missing: on ISO keyboards, the extra key sends the code 50 and
    the key below the Esc key sends the code 10; on ANSI keyboards,
    the key below the Esc key sends the code 50. So the key next to
    the left Shift on ISO keyboards is moved below the Esc key on
    ANSI keyboards, the real missing key being the one that sends
    the code 10.
  -->

	<layouts>
		<layout first="0" last="0" mapSet="ISO" modifiers="commonModifiers"/>
		<layout first="1" last="6" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="10" last="10" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="12" last="12" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="14" last="15" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="24" last="24" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="27" last="28" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="37" last="37" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="40" last="40" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="195" last="195" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="198" last="198" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="204" last="204" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="202" last="202" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="34" last="34" mapSet="ANSI" modifiers="commonModifiers"/>
		<layout first="31" last="31" mapSet="ANSI" modifiers="commonModifiers"/>
	</layouts>

	<modifierMap id="commonModifiers" defaultIndex="0">
		<keyMapSelect mapIndex="0">
			<modifier keys=""/>
		</keyMapSelect>
		<keyMapSelect mapIndex="1">
			<modifier keys="anyShift"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="2">
			<modifier keys="caps"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="3">
			<modifier keys="anyShift caps"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="4">
			<modifier keys="anyOption"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="5">
			<modifier keys="anyShift anyOption"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="6">
			<modifier keys="anyShift caps anyOption"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="7">
			<modifier keys="caps anyOption"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="8">
			<modifier keys="anyShift anyOption control caps?"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="9">
			<modifier keys="command caps? anyOption? control?"/>
			<modifier keys="control caps? anyOption?"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="10">
			<modifier keys="anyShift command caps? anyOption? control?"/>
			<modifier keys="anyShift control caps?"/>
		</keyMapSelect>
	</modifierMap>

	<keyMapSet id="ANSI">
		<keyMap index="0" baseMapSet="ISO" baseIndex="0">
			<!-- No modifiers -->
			<key code="6" action="k"/>
			<key code="7" action="y"/>
			<key code="8" action="è"/>
			<key code="9" action="."/>
			<key code="10" action="caron"/>
			<key code="11" action="w"/>
			<key code="50" action="$"/>
		</keyMap>
		<keyMap index="1" baseMapSet="ISO" baseIndex="1">
			<!-- shift -->
			<key code="6" action="K"/>
			<key code="7" action="Y"/>
			<key code="8" action="È"/>
			<key code="9" action=":"/>
			<key code="10" action="virgule"/>
			<key code="11" action="W"/>
			<key code="50" action="€"/>
		</keyMap>
		<keyMap index="2" baseMapSet="ISO" baseIndex="2">
			<!-- caps lock -->
			<key code="6" action="K"/>
			<key code="7" action="Y"/>
			<key code="8" action="È"/>
			<key code="9" action="."/>
			<key code="10" action="caron"/>
			<key code="11" action="W"/>
			<key code="50" action="€"/>
		</keyMap>
		<keyMap index="3" baseMapSet="ISO" baseIndex="3">
			<!-- shift caps lock -->
			<key code="6" action="k"/>
			<key code="7" action="y"/>
			<key code="8" action="è"/>
			<key code="9" action=":"/>
			<key code="10" action="virgule"/>
			<key code="11" action="w"/>
			<key code="50" action="$"/>
		</keyMap>
		<keyMap index="4" baseMapSet="ISO" baseIndex="4">
			<!-- option -->
			<key code="6" action="barre"/>
			<key code="7" action="pointsuscrit"/>
			<key code="8" action="grave"/>
			<key code="9" action="…"/>
			<key code="10" output="~"/>
			<key code="11" action="bulle1"/>
			<key code="50" action="monnaie"/>
		</keyMap>
		<keyMap index="5" baseMapSet="ISO" baseIndex="5">
			<!-- shift option -->
			<key code="6" action="sh-alt-51"/>
			<key code="7" action="sh-alt-52"/>
			<key code="8" action="sh-alt-53"/>
			<key code="9" action="·"/>
			<key code="10" output="≈"/>
			<key code="11" action="bulle2"/>
			<key code="50" action="©"/>
		</keyMap>
		<keyMap index="6" baseMapSet="ISO" baseIndex="6">
			<!-- shift option caps lock -->
			<key code="6" action="sh-alt-51"/>
			<key code="7" action="sh-alt-52"/>
			<key code="8" action="sh-alt-53"/>
			<key code="9" action="·"/>
			<key code="10" output="≈"/>
			<key code="11" action="bulle2"/>
			<key code="50" action="©"/>
		</keyMap>
		<keyMap index="7" baseMapSet="ISO" baseIndex="7">
			<!-- option caps lock -->
			<key code="6" action="barre"/>
			<key code="7" action="pointsuscrit"/>
			<key code="8" action="grave"/>
			<key code="9" action="…"/>
			<key code="10" output="~"/>
			<key code="11" action="bulle1"/>
			<key code="50" action="monnaie"/>
		</keyMap>
		<keyMap index="8" baseMapSet="ISO" baseIndex="8">
			<!-- shift control option -->
			<key code="6" output="!"/>
			<key code="7" output="="/>
			<key code="8" output="&#x003C;"/>
			<key code="9" output="&#x003E;"/>
			<key code="10" output="~"/>
			<key code="11" output="/"/>
			<key code="50" output="~"/>
		</keyMap>
		<keyMap index="9" baseMapSet="ISO" baseIndex="9">
			<!-- command -->
			<key code="6" output="k"/>
			<key code="7" output="y"/>
			<key code="8" output="c"/>
			<key code="9" output="v"/>
			<key code="10" output="z"/>
			<key code="11" output="w"/>
			<key code="50" output="\`"/>
		</keyMap>
		<keyMap index="10" baseMapSet="ISO" baseIndex="10">
			<!-- shift command -->
			<key code="6" output="k"/>
			<key code="7" output="y"/>
			<key code="8" output="c"/>
			<key code="9" output="v"/>
			<key code="10" output="z"/>
			<key code="11" output="w"/>
			<key code="50" output="\`"/>
		</keyMap>
	</keyMapSet>

	<keyMapSet id="ISO">
		<keyMap index="0">
			<!-- No modifiers -->
			<key code="0" action="a"/>
			<key code="1" action="i"/>
			<key code="2" action="e"/>
			<key code="3" action="u"/>
			<key code="4" action="p"/>
			<key code="5" action=","/>
			<key code="6" action="y"/>
			<key code="7" action="è"/>
			<key code="8" action="."/>
			<key code="9" action="w"/>
			<key code="10" action="$"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="à"/>
			<key code="13" action="j"/>
			<key code="14" action="o"/>
			<key code="15" action="é"/>
			<key code="16" action="f"/>
			<key code="17" action="b"/>
			<key code="18" action="«"/>
			<key code="19" action="»"/>
			<key code="20" action="guillemet"/>
			<key code="21" action="-"/>
			<key code="22" action="*"/>
			<key code="23" action="+"/>
			<key code="24" action="#"/>
			<key code="25" action="("/>
			<key code="26" action="/"/>
			<key code="27" action="@"/>
			<key code="28" action="="/>
			<key code="29" action=")"/>
			<key code="30" action="z"/>
			<key code="31" action="apos"/>
			<key code="32" action="d"/>
			<key code="33" action="x"/>
			<key code="34" action="l"/>
			<key code="35" action="q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="r"/>
			<key code="38" action="t"/>
			<key code="39" action="circonflexe"/>
			<key code="40" action="s"/>
			<key code="41" action="n"/>
			<key code="42" action="ç"/>
			<key code="43" action="m"/>
			<key code="44" action="v"/>
			<key code="45" action="g"/>
			<key code="46" action="c"/>
			<key code="47" action="h"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="espace"/>
			<key code="50" action="k"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" action="num,"/>			    <!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" action="num*"/>
			<!-- gap, 68 -->
			<key code="69" action="num+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" action="num/"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="num-"/>
			<!-- gap, 79 through 80 -->
			<key code="81" action="num="/>
			<key code="82" action="num0"/>
			<key code="83" action="num1"/>
			<key code="84" action="num2"/>
			<key code="85" action="num3"/>
			<key code="86" action="num4"/>
			<key code="87" action="num5"/>
			<key code="88" action="num6"/>
			<key code="89" action="num7"/>
			<!-- gap, 90 -->
			<key code="91" action="num8"/>
			<key code="92" action="num9"/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="."/>     			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="1">
			<!-- shift -->
			<key code="0" action="A"/>
			<key code="1" action="I"/>
			<key code="2" action="E"/>
			<key code="3" action="U"/>
			<key code="4" action="P"/>
			<key code="5" action=";"/>
			<key code="6" action="Y"/>
			<key code="7" action="È"/>
			<key code="8" action=":"/>
			<key code="9" action="W"/>
			<key code="10" action="€"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="À"/>
			<key code="13" action="J"/>
			<key code="14" action="O"/>
			<key code="15" action="É"/>
			<key code="16" action="F"/>
			<key code="17" action="B"/>
			<key code="18" action="1"/>
			<key code="19" action="2"/>
			<key code="20" action="3"/>
			<key code="21" action="4"/>
			<key code="22" action="6"/>
			<key code="23" action="5"/>
			<key code="24" action="%"/>
			<key code="25" action="9"/>
			<key code="26" action="7"/>
			<key code="27" action="_"/>
			<key code="28" action="8"/>
			<key code="29" action="0"/>
			<key code="30" action="Z"/>
			<key code="31" action="?"/>
			<key code="32" action="D"/>
			<key code="33" action="X"/>
			<key code="34" action="L"/>
			<key code="35" action="Q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="R"/>
			<key code="38" action="T"/>
			<key code="39" action="!"/>
			<key code="40" action="S"/>
			<key code="41" action="N"/>
			<key code="42" action="Ç"/>
			<key code="43" action="M"/>
			<key code="44" action="V"/>
			<key code="45" action="G"/>
			<key code="46" action="C"/>
			<key code="47" action="H"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="shift-espace"/>
			<key code="50" action="K"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output="&#x003C;"/>			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" action="*"/>
			<!-- gap, 68 -->
			<key code="69" action="+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" action="/"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="_"/>
			<!-- gap, 79 through 80 -->
			<key code="81" action="="/>
			<key code="82" action=")"/>
			<key code="83" action="«"/>
			<key code="84" action="»"/>
			<key code="85" action="guillemet"/>
			<key code="86" action="-"/>
			<key code="87" action="+"/>
			<key code="88" action="*"/>
			<key code="89" action="/"/>
			<!-- gap, 90 -->
			<key code="91" action="="/>
			<key code="92" action="("/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="&#x003E;"/>			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="2">
			<!-- caps lock -->
			<key code="0" action="A"/>
			<key code="1" action="I"/>
			<key code="2" action="E"/>
			<key code="3" action="U"/>
			<key code="4" action="P"/>
			<key code="5" action=","/>
			<key code="6" action="Y"/>
			<key code="7" action="È"/>
			<key code="8" action="."/>
			<key code="9" action="W"/>
			<key code="10" action="€"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="À"/>
			<key code="13" action="J"/>
			<key code="14" action="O"/>
			<key code="15" action="É"/>
			<key code="16" action="F"/>
			<key code="17" action="B"/>
			<key code="18" action="1"/>
			<key code="19" action="2"/>
			<key code="20" action="3"/>
			<key code="21" action="4"/>
			<key code="22" action="6"/>
			<key code="23" action="5"/>
			<key code="24" action="%"/>
			<key code="25" action="9"/>
			<key code="26" action="7"/>
			<key code="27" action="_"/>
			<key code="28" action="8"/>
			<key code="29" action="0"/>
			<key code="30" action="Z"/>
			<key code="31" action="apos"/>
			<key code="32" action="D"/>
			<key code="33" action="X"/>
			<key code="34" action="L"/>
			<key code="35" action="Q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="R"/>
			<key code="38" action="T"/>
			<key code="39" action="circonflexe"/>
			<key code="40" action="S"/>
			<key code="41" action="N"/>
			<key code="42" action="Ç"/>
			<key code="43" action="M"/>
			<key code="44" action="V"/>
			<key code="45" action="G"/>
			<key code="46" action="C"/>
			<key code="47" action="H"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="espace"/>
			<key code="50" action="K"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" action="num,"/>			    <!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" action="num*"/>
			<!-- gap, 68 -->
			<key code="69" action="num+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" action="num/"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="num-"/>
			<!-- gap, 79 through 80 -->
			<key code="81" action="num="/>
			<key code="82" action="num0"/>
			<key code="83" action="num1"/>
			<key code="84" action="num2"/>
			<key code="85" action="num3"/>
			<key code="86" action="num4"/>
			<key code="87" action="num5"/>
			<key code="88" action="num6"/>
			<key code="89" action="num7"/>
			<!-- gap, 90 -->
			<key code="91" action="num8"/>
			<key code="92" action="num9"/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="."/>			        <!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="3">
			<!-- shift caps lock -->
			<key code="0" action="a"/>
			<key code="1" action="i"/>
			<key code="2" action="e"/>
			<key code="3" action="u"/>
			<key code="4" action="p"/>
			<key code="5" action=";"/>
			<key code="6" action="y"/>
			<key code="7" action="è"/>
			<key code="8" action=":"/>
			<key code="9" action="w"/>
			<key code="10" action="$"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="à"/>
			<key code="13" action="j"/>
			<key code="14" action="o"/>
			<key code="15" action="é"/>
			<key code="16" action="f"/>
			<key code="17" action="b"/>
			<key code="18" action="«"/>
			<key code="19" action="»"/>
			<key code="20" action="guillemet"/>
			<key code="21" action="-"/>
			<key code="22" action="*"/>
			<key code="23" action="+"/>
			<key code="24" action="#"/>
			<key code="25" action="("/>
			<key code="26" action="/"/>
			<key code="27" action="@"/>
			<key code="28" action="="/>
			<key code="29" action=")"/>
			<key code="30" action="z"/>
			<key code="31" action="?"/>
			<key code="32" action="d"/>
			<key code="33" action="x"/>
			<key code="34" action="l"/>
			<key code="35" action="q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="r"/>
			<key code="38" action="t"/>
			<key code="39" action="!"/>
			<key code="40" action="s"/>
			<key code="41" action="n"/>
			<key code="42" action="ç"/>
			<key code="43" action="m"/>
			<key code="44" action="v"/>
			<key code="45" action="g"/>
			<key code="46" action="c"/>
			<key code="47" action="h"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="shift-espace"/>
			<key code="50" action="k"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output="&#x003C;"/>			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" action="*"/>
			<!-- gap, 68 -->
			<key code="69" action="+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" action="/"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="_"/>
			<!-- gap, 79 through 80 -->
			<key code="81" action="="/>
			<key code="82" action=")"/>
			<key code="83" action="«"/>
			<key code="84" action="»"/>
			<key code="85" action="guillemet"/>
			<key code="86" action="-"/>
			<key code="87" action="+"/>
			<key code="88" action="*"/>
			<key code="89" action="/"/>
			<!-- gap, 90 -->
			<key code="91" action="="/>
			<key code="92" action="("/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="&#x003E;"/>			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="4">
			<!-- option -->
			<key code="0" action="æ"/>
			<key code="1" action="indices"/>
			<key code="2" action="exposant"/>
			<key code="3" action="ù"/>
			<key code="4" action="tick"/>
			<key code="5" action="alt-5"/>
			<key code="6" action="pointsuscrit"/>
			<key code="7" action="grave"/>
			<key code="8" action="…"/>
			<key code="9" action="bulle1"/>
			<key code="10" action="monnaie"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="inferieur"/>
			<key code="13" action="superieur"/>
			<key code="14" action="œ"/>
			<key code="15" action="aigu"/>
			<key code="16" action="alt-16"/>
			<key code="17" action="alt-17"/>
			<key code="18" action="“"/>
			<key code="19" action="”"/>
			<key code="20" action="„"/>
			<key code="21" action="‑"/>     			<!-- tiret insécable -->
			<key code="22" action="×"/>
			<key code="23" action="±"/>
			<key code="24" action="°"/>
			<key code="25" action="["/>
			<key code="26" action="antislash"/>
			<key code="27" action="−"/>
			<key code="28" action="≠"/>
			<key code="29" action="]"/>
			<key code="30" action="fleche"/>
			<key code="31" action="alt-apos"/>
			<key code="32" action="alt-32"/>
			<key code="33" action="|"/>
			<key code="34" action="alt-34"/>
			<key code="35" action="rond"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="latin"/>
			<key code="38" action="esperluette"/>
			<key code="39" action="trema"/>
			<key code="40" action="science"/>
			<key code="41" action="tilde"/>
			<key code="42" action="corne"/>
			<key code="43" action="macron"/>
			<key code="44" action="caron"/>
			<key code="45" action="grec"/>
			<key code="46" action="virgule"/>
			<key code="47" action="breve"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="alt-espace"/>
			<key code="50" action="barre"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output=";"/> 			    <!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="×"/>
			<!-- gap, 68 -->
			<key code="69" output="±"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="\\"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="@"/>
			<!-- gap, 79 through 80 -->
			<key code="81" output="≠"/>
            <key code="82" action="]"/>
			<key code="83" action="“"/>
			<key code="84" action="”"/>
			<key code="85" action="„"/>
			<key code="86" action="‑"/>
			<key code="87" action="±"/>
			<key code="88" action="×"/>
			<key code="89" action="antislash"/>
			<!-- gap, 90 -->
			<key code="91" action="≠"/>
			<key code="92" action="["/>
			<!-- gap, 93 through 94 -->
			<key code="95" output=":"/>     			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="5">
			<!-- shift option -->
			<key code="0" action="Æ"/>
			<key code="1" action="shalt-i"/>
			<key code="2" action="shalt-e"/>
			<key code="3" action="Ù"/>
			<key code="4" action="shalt-p"/>
			<key code="5" action="coche"/>
			<key code="6" action="sh-alt-52"/>
			<key code="7" action="sh-alt-53"/>
			<key code="8" action="·"/>
			<key code="9" action="bulle2"/>
			<key code="10" action="©"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="⩽"/>
			<key code="13" action="⩾"/>
			<key code="14" action="Œ"/>
			<key code="15" action="sh-alt-15"/>
			<key code="16" action="shalt-f"/>
			<key code="17" action="shalt-b"/>
			<key code="18" action="¼"/>
			<key code="19" action="½"/>
			<key code="20" action="¾"/>
			<key code="21" action="⅓"/>
			<key code="22" action="asterix"/>
			<key code="23" action="⅔"/>
			<key code="24" action="º"/>
			<key code="25" action="′"/>
			<key code="26" action="÷"/>
			<key code="27" action="ª"/>
			<key code="28" action="≈"/>
			<key code="29" action="″"/>
			<key code="30" action="shalt-z"/>
			<key code="31" action="¿"/>
			<key code="32" action="shalt-d"/>
			<key code="33" action="shalt-x"/>
			<key code="34" action="shalt-l"/>
			<key code="35" action="shalt-q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="shalt-r"/>
			<key code="38" action="shalt-t"/>
			<key code="39" action="¡"/>
			<key code="40" action="shalt-s"/>
			<key code="41" action="shalt-n"/>
			<key code="42" action="shalt-ç"/>
			<key code="43" action="shalt-m"/>
			<key code="44" action="shalt-v"/>
			<key code="45" action="shalt-g"/>
			<key code="46" action="shalt-c"/>
			<key code="47" action="shalt-h"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="shalt-espace"/>
			<key code="50" action="sh-alt-51"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output="&#x003C;"/>			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="✻"/>
			<!-- gap, 68 -->
			<key code="69" output="∓"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="÷"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="−"/>		        	<!-- signe moins math -->
			<!-- gap, 79 through 80 -->
			<key code="81" output="≈"/>
            <key code="82" action="″"/>
			<key code="83" action="¼"/>
			<key code="84" action="½"/>
			<key code="85" action="¾"/>
			<key code="86" action="⅓"/>
			<key code="87" action="⅔"/>
			<key code="88" action="asterix"/>
			<key code="89" action="÷"/>
			<!-- gap, 90 -->
			<key code="91" action="≈"/>
			<key code="92" action="′"/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="&#x003E;"/>			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="6">
			<!-- shift option caps lock -->
			<key code="0" action="æ"/>
			<key code="1" action="shalt-i"/>
			<key code="2" action="shalt-e"/>
			<key code="3" action="ù"/>
			<key code="4" action="cap-shalt-p"/>
			<key code="5" output="✔"/>
			<key code="6" action="sh-alt-52"/>
			<key code="7" action="sh-alt-53"/>
			<key code="8" action="·"/>
			<key code="9" output="✘"/>
			<key code="10" action="©"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="⩽"/>
			<key code="13" action="⩾"/>
			<key code="14" action="œ"/>
			<key code="15" action="sh-alt-15"/>
			<key code="16" action="cap-shalt-f"/>
			<key code="17" action="cap-shalt-b"/>
			<key code="18" action="“"/>
			<key code="19" action="”"/>
			<key code="20" action="„"/>
			<key code="21" action="⅓"/>
			<key code="22" action="asterix"/>
			<key code="23" action="⅔"/>
			<key code="24" action="º"/>
			<key code="25" action="′"/>
			<key code="26" action="antislash"/>
			<key code="27" action="−"/>
			<key code="28" action="≈"/>
			<key code="29" action="″"/>
			<key code="30" action="shalt-z"/>
			<key code="31" action="¿"/>
			<key code="32" action="shalt-d"/>
			<key code="33" action="shalt-x"/>
			<key code="34" action="shalt-l"/>
			<key code="35" action="shalt-q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="cap-shalt-r"/>
			<key code="38" action="cap-shalt-t"/>
			<key code="39" action="¡"/>
			<key code="40" action="cap-shalt-s"/>
			<key code="41" action="cap-shalt-n"/>
			<key code="42" action="shalt-ç"/>
			<key code="43" action="shalt-m"/>
			<key code="44" action="shalt-v"/>
			<key code="45" action="cap-shalt-g"/>
			<key code="46" action="shalt-c"/>
			<key code="47" action="shalt-h"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="shalt-espace"/>
			<key code="50" action="sh-alt-51"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output="&#x003C;"/>			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="✻"/>
			<!-- gap, 68 -->
			<key code="69" output="∓"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="÷"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="−"/>		        	<!-- signe moins math -->
			<!-- gap, 79 through 80 -->
			<key code="81" output="≈"/>
            <key code="82" action="″"/>
			<key code="83" action="¼"/>
			<key code="84" action="½"/>
			<key code="85" action="¾"/>
			<key code="86" action="⅓"/>
			<key code="87" action="⅔"/>
			<key code="88" action="asterix"/>
			<key code="89" action="÷"/>
			<!-- gap, 90 -->
			<key code="91" action="≈"/>
			<key code="92" action="′"/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="&#x003E;"/>			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="7">
			<!-- option caps lock -->
			<key code="0" action="Æ"/>
			<key code="1" action="indices"/>
			<key code="2" action="exposant"/>
			<key code="3" action="Ù"/>
			<key code="4" action="tick"/>
			<key code="5" action="alt-5"/>
			<key code="6" action="pointsuscrit"/>
			<key code="7" action="grave"/>
			<key code="8" action="…"/>
			<key code="9" action="bulle1"/>
			<key code="10" action="monnaie"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" action="inferieur"/>
			<key code="13" action="superieur"/>
			<key code="14" action="Œ"/>
			<key code="15" action="aigu"/>
			<key code="16" action="alt-16"/>
			<key code="17" action="alt-17"/>
			<key code="18" action="¼"/>
			<key code="19" action="½"/>
			<key code="20" action="¾"/>
			<key code="21" action="‑"/>     			<!-- tiret insécable -->
			<key code="22" action="×"/>
			<key code="23" action="±"/>
			<key code="24" action="°"/>
			<key code="25" action="["/>
			<key code="26" action="÷"/>
			<key code="27" action="ª"/>
			<key code="28" action="≠"/>
			<key code="29" action="]"/>
			<key code="30" action="fleche"/>
			<key code="31" action="alt-apos"/>
			<key code="32" action="alt-32"/>
			<key code="33" action="|"/>
			<key code="34" action="alt-34"/>
			<key code="35" action="rond"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" action="latin"/>
			<key code="38" action="esperluette"/>
			<key code="39" action="trema"/>
			<key code="40" action="science"/>
			<key code="41" action="tilde"/>
			<key code="42" action="corne"/>
			<key code="43" action="macron"/>
			<key code="44" action="caron"/>
			<key code="45" action="grec"/>
			<key code="46" action="virgule"/>
			<key code="47" action="breve"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" action="alt-espace"/>
			<key code="50" action="barre"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output=";"/>     			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="×"/>
			<!-- gap, 68 -->
			<key code="69" output="±"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="\\"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" action="@"/>
			<!-- gap, 79 through 80 -->
			<key code="81" output="≠"/>
            <key code="82" action="]"/>
			<key code="83" action="“"/>
			<key code="84" action="”"/>
			<key code="85" action="„"/>
			<key code="86" action="‑"/>
			<key code="87" action="±"/>
			<key code="88" action="×"/>
			<key code="89" action="antislash"/>
			<!-- gap, 90 -->
			<key code="91" action="≠"/>
			<key code="92" action="["/>
			<!-- gap, 93 through 94 -->
			<key code="95" output=":"/>     			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="8">
			<!-- shift control option -->
			<key code="0" output="{"/>
			<key code="1" output="}"/>
			<key code="2" output="("/>
			<key code="3" output=")"/>
			<key code="4" output="-"/>
			<key code="5" output="&#x005C;"/>
			<key code="6" output="="/>
			<key code="7" output="&#x003C;"/>
			<key code="8" output="&#x003E;"/>
			<key code="9" output="/"/>
			<key code="10" output="~"/>
			<key code="11" output="&#x0008;"/>			<!-- Backspace -->
			<key code="12" output="|"/>
			<key code="13" output="&#x0026;"/>
			<key code="14" output="&#x005B;"/>
			<key code="15" output="&#x005D;"/>
			<key code="16" output="+"/>
			<key code="17" output="*"/>
			<key code="18" output="\`"/>
			<key code="19" output="@"/>
			<key code="20" output="#"/>
			<key code="21" output="$"/>
			<key code="22" output="*"/>
			<key code="23" output="%"/>
			<key code="24" output="%"/>
			<key code="25" output="("/>
			<key code="26" output="/"/>
			<key code="27" output="−"/>
			<key code="28" output="="/>
			<key code="29" output=")"/>
			<key code="30" output="$"/>
			<key code="31" output="9"/>
			<key code="32" output="7"/>
			<key code="33" output="×"/>
			<key code="34" output="8"/>
			<key code="35" output=":"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" output="6"/>
			<key code="38" output="4"/>
			<key code="39" output="‒"/>
			<key code="40" output="5"/>
			<key code="41" output="0"/>
			<key code="42" output="€"/>
			<key code="43" output="2"/>
			<key code="44" output="."/>
			<key code="45" output=","/>
			<key code="46" output="1"/>
			<key code="47" output="3"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" output="_"/>
			<key code="50" output="!"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output=","/> 			    <!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="*"/>
			<!-- gap, 68 -->
			<key code="69" output="+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="/"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" output="‒"/>     			<!-- figure dash -->
			<!-- gap, 79 through 80 -->
			<key code="81" output="="/>
            <key code="82" output=")"/>
			<key code="83" output="\`"/>
			<key code="84" output="@"/>
			<key code="85" output="#"/>
			<key code="86" output="$"/>
			<key code="87" output="%"/>
			<key code="88" output="*"/>
			<key code="89" output="/"/>
			<!-- gap, 90 -->
			<key code="91" output="="/>
			<key code="92" output="("/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="."/>     			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="9">
			<!-- command (option) (control) -->
			<!-- control (option) -->
			<key code="0" output="a"/>
			<key code="1" output="i"/>
			<key code="2" output="e"/>
			<key code="3" output="u"/>
			<key code="4" output="p"/>
			<key code="5" output=";"/>
			<key code="6" output="y"/>
			<key code="7" output="c"/>
			<key code="8" output="v"/>
			<key code="9" output="w"/>
			<key code="10" output="\`"/>
			<key code="11" output="z"/>
			<key code="12" output="q"/>
			<key code="13" output="j"/>
			<key code="14" output="o"/>
			<key code="15" output="x"/>
			<key code="16" output="f"/>
			<key code="17" output="b"/>
			<key code="18" output="1"/>
			<key code="19" output="2"/>
			<key code="20" output="3"/>
			<key code="21" output="4"/>
			<key code="22" output="6"/>
			<key code="23" output="5"/>
			<key code="24" output="+"/>
			<key code="25" output="9"/>
			<key code="26" output="7"/>
			<key code="27" output="-"/>
			<key code="28" output="8"/>
			<key code="29" output="0"/>
			<key code="30" output="z"/>
			<key code="31" output="'"/>
			<key code="32" output="d"/>
			<key code="33" output="x"/>
			<key code="34" output="l"/>
			<key code="35" output="q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" output="r"/>
			<key code="38" output="t"/>
			<key code="39" output="a"/>
			<key code="40" output="s"/>
			<key code="41" output="n"/>
			<key code="42" output="w"/>
			<key code="43" output="m"/>
			<key code="44" output="v"/>
			<key code="45" output="g"/>
			<key code="46" output="c"/>
			<key code="47" output="h"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" output=" "/>
			<key code="50" output="k"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output=","/>     			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="]"/>
			<!-- gap, 68 -->
			<key code="69" output="+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="/"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" output="-"/>
			<!-- gap, 79 through 80 -->
			<key code="81" output="["/>
            <key code="82" output="0"/>
			<key code="83" output="1"/>
			<key code="84" output="2"/>
			<key code="85" output="3"/>
			<key code="86" output="4"/>
			<key code="87" output="5"/>
			<key code="88" output="6"/>
			<key code="89" output="7"/>
			<!-- gap, 90 -->
			<key code="91" output="8"/>
			<key code="92" output="9"/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="."/>     			<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
		<keyMap index="10">
			<!-- shift command (option) (control) -->
			<!-- shift control -->
			<key code="0" output="a"/>
			<key code="1" output="i"/>
			<key code="2" output="e"/>
			<key code="3" output="u"/>
			<key code="4" output="p"/>
			<key code="5" output=":"/>
			<key code="6" output="y"/>
			<key code="7" output="c"/>
			<key code="8" output="v"/>
			<key code="9" output="w"/>
			<key code="10" output="\`"/>
			<key code="11" output="z"/>
			<key code="12" output="q"/>
			<key code="13" output="j"/>
			<key code="14" output="o"/>
			<key code="15" output="x"/>
			<key code="16" output="f"/>
			<key code="17" output="b"/>
			<key code="18" output="&#x003C;"/>
			<key code="19" output="&#x003E;"/>
			<key code="20" output="&#x0022;"/>
			<key code="21" output="-"/>
			<key code="22" output="*"/>
			<key code="23" output="+"/>
			<key code="24" output="."/>
			<key code="25" output="["/>
			<key code="26" output="/"/>
			<key code="27" output=","/>
			<key code="28" output="\\"/>
			<key code="29" output="]"/>
			<key code="30" output="z"/>
			<key code="31" output="?"/>
			<key code="32" output="d"/>
			<key code="33" output="x"/>
			<key code="34" output="l"/>
			<key code="35" output="q"/>
			<key code="36" output="&#x000D;"/>			<!-- Return -->
			<key code="37" output="r"/>
			<key code="38" output="t"/>
			<key code="39" output="a"/>
			<key code="40" output="s"/>
			<key code="41" output="n"/>
			<key code="42" output="w"/>
			<key code="43" output="m"/>
			<key code="44" output="v"/>
			<key code="45" output="g"/>
			<key code="46" output="c"/>
			<key code="47" output="h"/>
			<key code="48" output="&#x0009;"/>			<!-- Tab -->
			<key code="49" output=" "/>
			<key code="50" output="k"/>
			<key code="51" output="&#x0008;"/>			<!-- Backspace -->
			<key code="52" output="&#x0003;"/>			<!-- Enter (Fn-Return) -->
			<key code="53" output="&#x001B;"/>			<!-- Escape -->
			<!-- gap, 54 through 64 -->
			<key code="65" output="&#x003C;"/>			<!-- keypad period -->
			<key code="66" output="&#x001D;"/>			<!-- keypad right arrow? -->
			<key code="67" output="}"/>
			<!-- gap, 68 -->
			<key code="69" output="+"/>
			<key code="70" output="&#x001C;"/>			<!-- keypad left arrow? -->
			<key code="71" output="&#x001B;"/>			<!-- Clear -->
			<key code="72" output="&#x001F;"/>			<!-- keypad down arrow? -->
			<!-- gap, 73 through 74 -->
			<key code="75" output="\\"/>
			<key code="76" output="&#x0003;"/>			<!-- Enter -->
			<key code="77" output="&#x001E;"/>			<!-- keypad up arrow? -->
			<key code="78" output="-"/>
			<!-- gap, 79 through 80 -->
			<key code="81" output="{"/>
            <key code="82" output="]"/>
			<key code="83" output="&#x003C;"/>
			<key code="84" output="&#x003E;"/>
			<key code="85" output="&#x0022;"/>
			<key code="86" output="-"/>
			<key code="87" output="+"/>
			<key code="88" output="*"/>
			<key code="89" output="/"/>
			<!-- gap, 90 -->
			<key code="91" output="&#x005C;"/>
			<key code="92" output="["/>
			<!-- gap, 93 through 94 -->
			<key code="95" output="&#x003E;"/>     		<!-- keypad comma -->
			<key code="96" output="&#x0010;"/>			<!-- F5 -->
			<key code="97" output="&#x0010;"/>			<!-- F6 -->
			<key code="98" output="&#x0010;"/>			<!-- F7 -->
			<key code="99" output="&#x0010;"/>			<!-- F3 -->
			<key code="100" output="&#x0010;"/>			<!-- F8 -->
			<key code="101" output="&#x0010;"/>			<!-- F9 -->
			<key code="102" output="&#x0010;"/>			<!-- ?? -->
			<key code="103" output="&#x0010;"/>			<!-- F11 -->
			<key code="104" output="&#x0010;"/>			<!-- ?? -->
			<key code="105" output="&#x0010;"/>			<!-- F13 -->
			<key code="106" output="&#x0010;"/>			<!-- F16 -->
			<key code="107" output="&#x0010;"/>			<!-- F14 -->
			<key code="108" output="&#x0010;"/>			<!-- ?? -->
			<key code="109" output="&#x0010;"/>			<!-- F10 -->
			<key code="110" output="&#x0010;"/>			<!-- ?? -->
			<key code="111" output="&#x0010;"/>			<!-- F12 -->
			<key code="112" output="&#x0010;"/>			<!-- ?? -->
			<key code="113" output="&#x0010;"/>			<!-- F15 -->
			<key code="114" output="&#x0005;"/>			<!-- Help -->
			<key code="115" output="&#x0001;"/>			<!-- Home -->
			<key code="116" output="&#x000B;"/>			<!-- Page Up -->
			<key code="117" output="&#x007F;"/>			<!-- Delete -->
			<key code="118" output="&#x0010;"/>			<!-- F4 -->
			<key code="119" output="&#x0004;"/>			<!-- End -->
			<key code="120" output="&#x0010;"/>			<!-- F2 -->
			<key code="121" output="&#x000C;"/>			<!-- Page Down -->
			<key code="122" output="&#x0010;"/>			<!-- F1 -->
			<key code="123" output="&#x001C;"/>			<!-- left arrow -->
			<key code="124" output="&#x001D;"/>			<!-- right arrow -->
			<key code="125" output="&#x001F;"/>			<!-- down arrow -->
			<key code="126" output="&#x001E;"/>			<!-- up arrow -->
		</keyMap>
	</keyMapSet>
	<actions>
		<action id="">
			<when state="none" output=""/>
			<when state="aigu" output=""/>
			<when state="aigucedille" output=""/>
			<when state="aigucorne" output=""/>
			<when state="aigumacron" output=""/>
			<when state="aigutilde" output=""/>
			<when state="aigutrema" output=""/>
			<when state="barre" output=""/>
			<when state="barrelatin" output=""/>
			<when state="breve" output=""/>
			<when state="breveinverse" output=""/>
			<when state="calligraphique" output=""/>
			<when state="caron" output=""/>
			<when state="cercle" output=""/>
			<when state="cir+" output=""/>
			<when state="cir-" output=""/>
			<when state="circonflexe" output=""/>
			<when state="circonflexeaigu" output=""/>
			<when state="circonflexecrochef" output=""/>
			<when state="circonflexegrave" output=""/>
			<when state="circonflexepoint" output=""/>
			<when state="circonflexesouscrit" output=""/>
			<when state="circonflexetilde" output=""/>
			<when state="corne" output=""/>
			<when state="crochef" output=""/>
			<when state="crosse" output=""/>
			<when state="cyril" output=""/>
			<when state="doubleaigu" output=""/>
			<when state="doublegrave" output=""/>
			<when state="doubletrait" output=""/>
			<when state="exposant" output=""/>
			<when state="fleche" output=""/>
			<when state="gotiques" output=""/>
			<when state="gotiquesgras" output=""/>
			<when state="gras" output=""/>
			<when state="grasitalique" output=""/>
			<when state="grave" output=""/>
			<when state="gravecorne" output=""/>
			<when state="gravemacron" output=""/>
			<when state="grec" output=""/>
			<when state="grec2" output=""/>
			<when state="grecaigu" output=""/>
			<when state="grectrema" output=""/>
			<when state="grectremaaigu" output=""/>
			<when state="hameçon" output=""/>
			<when state="indices" output=""/>
			<when state="italique" output=""/>
			<when state="latin" output=""/>
			<when state="latinexposant" output=""/>
			<when state="macron" output=""/>
			<when state="macronpoint" output=""/>
			<when state="macronsouscrit" output=""/>
			<when state="monnaie" output=""/>
			<when state="noir" output=""/>
			<when state="pointcorne" output=""/>
			<when state="pointsouscrit" output=""/>
			<when state="pointsuscrit" output=""/>
			<when state="raye" output=""/>
			<when state="rond" output=""/>
			<when state="science" output=""/>
			<when state="science_barre" output=""/>
			<when state="scriptes" output=""/>
			<when state="space" output=""/>
			<when state="tilde" output=""/>
			<when state="tildebarre" output=""/>
			<when state="tildecorne" output=""/>
			<when state="tildeinscrit" output=""/>
			<when state="trema" output=""/>
			<when state="tremamacron" output=""/>
			<when state="truc" output=""/>
			<when state="typewriter" output=""/>
			<when state="virgule" output=""/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="$">
			<when state="none" output="$"/>
			<when state="cir+" next="cir-" output="⁄"/>
			<when state="cir-" next="cir+" output="\\"/>
			<when state="circonflexe" next="indices" output="⁄"/>
			<when state="cyril" output="$" next="cyril"/>
			<when state="exposant" next="indices" output="⁄"/>
			<when state="fleche" output="⇥"/>
			<when state="grec2" next="grec2" output="$"/>
			<when state="indices" next="exposant" output="\\"/>
			<when state="latin" output="◌"/>
			<when state="monnaie" output="£"/>
			<when state="rond" output="⓪"/>
			<when state="science" output="♂"/>
			<when state="trema" output="£"/>
		</action>
		<action id="€">
			<when state="none" output="€"/>
			<when state="cir+" next="cir+" output="$"/>
			<when state="cir-" next="cir-" output="$"/>
			<when state="circonflexe" output="€"/>
			<when state="cyril" output="€" next="cyril"/>
			<when state="exposant" output="$"/>
			<when state="grec2" next="grec2" output="€"/>
			<when state="indices" output="$"/>
			<when state="science" output="☿"/>
		</action>
		<action id="monnaie">
			<when state="none" next="monnaie"/>
			<when state="aigu" next="monnaie"/>
			<when state="barre" next="monnaie"/>
			<when state="breve" next="monnaie"/>
			<when state="caron" next="monnaie"/>
			<when state="cercle" output="🔟"/>
			<when state="cir+" next="monnaie"/>
			<when state="cir-" next="monnaie"/>
			<when state="circonflexe" next="monnaie"/>
			<when state="corne" next="monnaie"/>
			<when state="exposant" next="monnaie"/>
			<when state="fleche" output="⇤"/>
			<when state="grave" next="monnaie"/>
			<when state="grec" next="monnaie"/>
			<when state="indices" next="monnaie"/>
			<when state="latin" next="monnaie"/>
			<when state="macron" next="monnaie"/>
			<when state="monnaie" output="£"/>
			<when state="pointsuscrit" next="monnaie"/>
			<when state="rond" next="monnaie"/>
			<when state="science" output="♃"/>
			<when state="tilde" next="monnaie"/>
			<when state="trema" next="monnaie"/>
			<when state="virgule" next="monnaie"/>
		</action>
		<action id="©">
			<when state="none" output="©"/>
			<when state="cir+" next="cir+" output="©"/>
			<when state="cir-" next="cir-" output="©"/>
            <when state="cyril" output="©" next="cyril"/>
			<when state="exposant" output="©"/>
            <when state="grec2" output="©" next="grec2"/>
			<when state="indices" output="©"/>
			<when state="science" output="♄"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="«">
			<when state="none" output="«"/>
			<when state="barre" output="⁄₁"/>
			<when state="cercle" output="⓵"/>
			<when state="cir+" next="cir+" output="¹"/>
			<when state="cir-" next="cir-" output="₁"/>
			<when state="circonflexe" output="¹"/>
			<when state="cyril" output="«" next="cyril"/>
			<when state="doubletrait" output="𝟙"/>
			<when state="exposant" output="¹"/>
			<when state="fleche" output="⇴"/>
			<when state="gras" next="gras" output="𝟏"/>
			<when state="grec2" next="grec2" output="«"/>
			<when state="indices" output="₁"/>
			<when state="latin" output="‹"/>
			<when state="latinexposant" output="Ⅰ"/>
			<when state="monnaie" output="&#x2003;"/>
			<when state="noir" next="noir" output="1⃣"/>
			<when state="rond" output="①"/>
			<when state="science" output="⟨"/>
			<when state="space" output="&#x2003;"/>
			<when state="tilde" output="≾"/>
			<when state="trema" output="₁"/>
			<when state="typewriter" next="typewriter" output="𝟷"/>
			<when state="virgule" output="♖"/>
		</action>
		<action id="1">
			<when state="none" output="1"/>
			<when state="cercle" output="⌽"/>
			<when state="cir+" next="cir+" output="¹"/>
			<when state="cir-" next="cir-" output="₁"/>
			<when state="circonflexe" output="¹"/>
			<when state="cyril" output="1" next="cyril"/>
			<when state="doubletrait" output="⟪"/>
			<when state="exposant" output="¹"/>
			<when state="grec2" next="grec2" output="1"/>
			<when state="indices" output="₁"/>
			<when state="rond" output="❶"/>
			<when state="trema" output="₁"/>
		</action>
		<action id="“">
			<when state="none" output="“"/>
			<when state="cercle" output="1⃣"/>
			<when state="cir+" next="cir+" output="“"/>
			<when state="cir-" next="cir-" output="“"/>
			<when state="cyril" output="„" next="cyril"/>
			<when state="exposant" output="“"/>
			<when state="fleche" output="⇃"/>
			<when state="grec2" next="grec2" output="“"/>
			<when state="indices" output="“"/>
			<when state="latin" output="᷄"/>
			<when state="latinexposant" output="Ⅹ"/>
			<when state="rond" output="➀"/>
			<when state="science" output="≺"/>
			<when state="science_barre" output="⊀"/>
		</action>
		<action id="¼">
			<when state="none" output="¼"/>
			<when state="cir+" next="cir+" output="¼"/>
			<when state="cir-" next="cir-" output="¼"/>
			<when state="cyril" output="¼" next="cyril"/>
			<when state="exposant" output="¼"/>
			<when state="indices" output="¼"/>
			<when state="rond" output="➊"/>
			<when state="science" output="≼"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="»">
			<when state="none" output="»"/>
			<when state="barre" output="⁄₂"/>
			<when state="cercle" output="⓶"/>
			<when state="cir+" next="cir+" output="²"/>
			<when state="cir-" next="cir-" output="₂"/>
			<when state="circonflexe" output="²"/>
			<when state="cyril" output="»" next="cyril"/>
			<when state="doubletrait" output="𝟚"/>
			<when state="exposant" output="²"/>
			<when state="fleche" output="⇸"/>
			<when state="gras" next="gras" output="𝟮"/>
			<when state="grec2" next="grec2" output="»"/>
			<when state="indices" output="₂"/>
			<when state="latin" output="›"/>
			<when state="latinexposant" output="Ⅱ"/>
			<when state="monnaie" output="&#x2002;"/>
			<when state="noir" next="noir" output="2⃣"/>
			<when state="rond" output="②"/>
			<when state="science" output="⟩"/>
			<when state="space" output="&#x2002;"/>
			<when state="tilde" output="≿"/>
			<when state="trema" output="₂"/>
			<when state="typewriter" next="typewriter" output="𝟸"/>
			<when state="virgule" output="♘"/>
		</action>
		<action id="2">
			<when state="none" output="2"/>
			<when state="cercle" output="⍟"/>
			<when state="cir+" next="cir+" output="²"/>
			<when state="cir-" next="cir-" output="₂"/>
			<when state="circonflexe" output="²"/>
			<when state="cyril" output="2" next="cyril"/>
			<when state="doubletrait" output="⟫"/>
			<when state="exposant" output="²"/>
			<when state="grec2" next="grec2" output="2"/>
			<when state="indices" output="₂"/>
			<when state="rond" output="❷"/>
			<when state="trema" output="₂"/>
		</action>
		<action id="”">
			<when state="none" output="”"/>
			<when state="cercle" output="2⃣"/>
			<when state="cir+" next="cir+" output="”"/>
			<when state="cir-" next="cir-" output="”"/>
			<when state="cyril" output="“" next="cyril"/>
			<when state="exposant" output="”"/>
			<when state="fleche" output="⇂"/>
			<when state="grec2" next="grec2" output="”"/>
			<when state="indices" output="”"/>
			<when state="latin" output="᷅"/>
			<when state="latinexposant" output="Ⅽ"/>
			<when state="rond" output="➁"/>
			<when state="science" output="≻"/>
			<when state="science_barre" output="⊁"/>
		</action>
		<action id="½">
			<when state="none" output="½"/>
			<when state="cir+" next="cir+" output="½"/>
			<when state="cir-" next="cir-" output="½"/>
			<when state="cyril" output="½" next="cyril"/>
			<when state="exposant" output="½"/>
			<when state="indices" output="½"/>
			<when state="rond" output="➋"/>
			<when state="science" output="≽"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="guillemet">
			<when state="none" output="&#x0022;"/>
			<when state="barre" output="⁄₃"/>
			<when state="cercle" output="⓷"/>
			<when state="cir+" next="cir+" output="³"/>
			<when state="cir-" next="cir-" output="₃"/>
			<when state="circonflexe" output="³"/>
			<when state="cyril" output="&#x0022;" next="cyril"/>
			<when state="doubletrait" output="𝟛"/>
			<when state="exposant" output="³"/>
			<when state="fleche" output="⇻"/>
			<when state="gras" next="gras" output="𝟯"/>
			<when state="grec2" next="grec2" output="&#x0022;"/>
			<when state="hameçon" output="ꜫ"/>
			<when state="indices" output="₃"/>
			<when state="latin" output="ʻ"/>
			<when state="latinexposant" output="Ⅲ"/>
			<when state="monnaie" output="&#x2004;"/>
			<when state="noir" next="noir" output="3⃣"/>
			<when state="rond" output="③"/>
			<when state="science" output="∣"/>
			<when state="science_barre" output="∤"/>
			<when state="space" output="&#x2004;"/>
			<when state="trema" output="₃"/>
			<when state="virgule" output="♗"/>
			<when state="typewriter" next="typewriter" output="𝟹"/>
		</action>
		<action id="3">
			<when state="none" output="3"/>
			<when state="cercle" output="⊛"/>
			<when state="cir+" next="cir+" output="³"/>
			<when state="cir-" next="cir-" output="₃"/>
			<when state="circonflexe" output="³"/>
			<when state="cyril" output="3" next="cyril"/>
			<when state="exposant" output="³"/>
			<when state="grec2" next="grec2" output="3"/>
			<when state="hameçon" output="Ꜫ"/>
			<when state="indices" output="₃"/>
			<when state="latin" output="ʼ"/>
			<when state="latinexposant" output="ↀ"/>
			<when state="rond" output="❸"/>
			<when state="science" output="⦀"/>
			<when state="trema" output="₃"/>
			<when state="typewriter" next="typewriter" output="&#x0022;"/>
		</action>
		<action id="„">
			<when state="none" output="„"/>
			<when state="cercle" output="3⃣"/>
			<when state="cir+" next="cir+" output="„"/>
			<when state="cir-" next="cir-" output="„"/>
			<when state="cyril" output="&#x0027;" next="cyril"/>
			<when state="exposant" output="„"/>
			<when state="fleche" output="⇌"/>
			<when state="grec2" next="grec2" output="„"/>
			<when state="indices" output="„"/>
			<when state="latin" output="᷈"/>
			<when state="latinexposant" output="Ⅿ"/>
			<when state="rond" output="➂"/>
			<when state="science" output="⊔"/>
		</action>
		<action id="¾">
			<when state="none" output="¾"/>
			<when state="cir+" next="cir+" output="¾"/>
			<when state="cir-" next="cir-" output="¾"/>
			<when state="cyril" output="¾" next="cyril"/>
			<when state="exposant" output="¾"/>
			<when state="indices" output="¾"/>
			<when state="rond" output="➌"/>
			<when state="science" output="⊓"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="-">
			<when state="none" output="-"/>
			<!-- trait d’union -->
			<when state="barre" output="⁄₄"/>
			<when state="cercle" output="⓸"/>
			<when state="cir+" next="cir+" output="⁴"/>
			<when state="cir-" next="cir-" output="₄"/>
			<when state="circonflexe" output="⁴"/>
			<when state="cyril" output="-" next="cyril"/>
			<when state="doubletrait" output="𝟜"/>
			<when state="exposant" output="⁴"/>
			<when state="fleche" output="⤼"/>
			<when state="gras" next="gras" output="𝟰"/>
			<when state="grec2" next="grec2" output="-"/>
			<when state="hameçon" output="ꜭ"/>
			<when state="indices" output="₄"/>
			<when state="latin" output="̞"/>
			<when state="latinexposant" output="Ⅳ"/>
			<when state="monnaie" output="&#x2005;"/>
			<when state="noir" next="noir" output="4⃣"/>
			<when state="pointsouscrit" output="⨪"/>
			<when state="pointsuscrit" output="∸"/>
			<when state="rond" output="④"/>
			<when state="science" output="¬"/>
			<when state="space" output="&#x2005;"/>
			<when state="tilde" output="≂"/>
			<when state="trema" output="₄"/>
			<when state="truc" output="-t‑"/>
			<when state="typewriter" next="typewriter" output="𝟺"/>
			<when state="virgule" output="♕"/>
		</action>
		<action id="4">
			<when state="none" output="4"/>
			<when state="cercle" output="⊖"/>
			<when state="cir+" next="cir+" output="⁻"/>
			<when state="cir-" next="cir-" output="₋"/>
			<when state="circonflexe" output="⁻"/>
			<when state="cyril" output="4" next="cyril"/>
			<when state="exposant" output="⁻"/>
			<when state="grec2" next="grec2" output="4"/>
			<when state="hameçon" output="Ꜭ"/>
			<when state="indices" output="₋"/>
			<when state="latin" output="&#x0319;"/>
			<when state="rond" output="❹"/>
			<when state="science" output="∓"/>
			<when state="trema" output="₋"/>
			<when state="typewriter" next="typewriter" output="-"/>
		</action>
		<action id="‑">
			<when state="none" output="‑"/>
			<!-- tiret insécable -->
			<when state="cercle" output="4⃣"/>
			<when state="cir+" next="cir+" output="ꜜ"/>
			<when state="cir-" next="cir-" output="‑"/>
			<when state="cyril" output="‑" next="cyril"/>
			<when state="exposant" output="ꜜ"/>
			<when state="fleche" output="⇀"/>
			<when state="grec2" next="grec2" output="‑"/>
			<when state="hameçon" output="ꜯ"/>
			<when state="indices" output="‑"/>
			<when state="latin" output="̠"/>
			<when state="latinexposant" output="ↂ"/>
			<when state="pointsouscrit" output="÷"/>
			<when state="pointsuscrit" output="÷"/>
			<when state="rond" output="➃"/>
			<when state="science" output="⊌"/>
			<when state="space" output=" ⧿ "/>
		</action>
		<action id="⅓">
			<when state="none" output="⅓"/>
			<when state="cir+" next="cir+" output="⅓"/>
			<when state="cir-" next="cir-" output="⅓"/>
			<when state="cyril" output="⅓" next="cyril"/>
			<when state="exposant" output="⅓"/>
			<when state="hameçon" output="Ꜯ"/>
			<when state="indices" output="⅓"/>
			<when state="rond" output="➍"/>
			<when state="science" output="⊟"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="+">
			<when state="none" output="+"/>
			<when state="barre" output="⁄₅"/>
			<when state="cercle" output="⓹"/>
			<when state="cir+" next="cir+" output="⁵"/>
			<when state="cir-" next="cir-" output="₅"/>
			<when state="circonflexe" output="⁵"/>
			<when state="cyril" output="+" next="cyril"/>
			<when state="doubletrait" output="𝟝"/>
			<when state="exposant" output="⁵"/>
			<when state="fleche" output="⤽"/>
			<when state="gras" next="gras" output="𝟱"/>
			<when state="grec2" next="grec2" output="+"/>
			<when state="indices" output="₅"/>
			<when state="latin" output="̝"/>
			<when state="latinexposant" output="Ⅴ"/>
			<when state="monnaie" output="&#x2009;"/>
			<when state="noir" next="noir" output="5⃣"/>
			<when state="pointsouscrit" output="⨥"/>
			<when state="pointsuscrit" output="∔"/>
			<when state="rond" output="⑤"/>
			<when state="science" output="⊕"/>
			<when state="space" output="&#x2009;"/>
			<when state="tilde" output="⨦"/>
			<when state="trema" output="₅"/>
			<when state="typewriter" next="typewriter" output="𝟻"/>
			<when state="virgule" output="♔"/>
		</action>
		<action id="5">
			<when state="none" output="5"/>
			<when state="cercle" output="⊕"/>
			<when state="cir+" next="cir+" output="⁺"/>
			<when state="cir-" next="cir-" output="₊"/>
			<when state="circonflexe" output="⁺"/>
			<when state="cyril" output="5" next="cyril"/>
			<when state="exposant" output="⁺"/>
			<when state="grec2" next="grec2" output="5"/>
			<when state="indices" output="₊"/>
			<when state="latin" output="&#x0318;"/>
			<when state="rond" output="❺"/>
			<when state="science" output="⨁"/>
			<when state="trema" output="₊"/>
		</action>
		<action id="±">
			<when state="none" output="±"/>
			<when state="cercle" output="5⃣"/>
			<when state="cir+" next="cir+" output="ꜛ"/>
			<when state="cir-" next="cir-" output="±"/>
			<when state="cyril" output="±" next="cyril"/>
			<when state="exposant" output="ꜛ"/>
			<when state="fleche" output="⇁"/>
			<when state="grec2" next="grec2" output="±"/>
			<when state="indices" output="±"/>
			<when state="latin" output="̟"/>
			<when state="latinexposant" output="ↈ"/>
			<when state="rond" output="➄"/>
			<when state="science" output="⊎"/>
			<when state="space" output=" ⧾ "/>
		</action>
		<action id="⅔">
			<when state="none" output="⅔"/>
			<when state="cir+" next="cir+" output="⅔"/>
			<when state="cir-" next="cir-" output="⅔"/>
			<when state="cyril" output="⅔" next="cyril"/>
			<when state="exposant" output="⅔"/>
			<when state="indices" output="⅔"/>
			<when state="rond" output="➎"/>
			<when state="science" output="⊞"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="*">
			<when state="none" output="*"/>
			<when state="barre" output="⁄₆"/>
			<when state="cercle" output="⓺"/>
			<when state="cir+" next="cir+" output="⁶"/>
			<when state="cir-" next="cir-" output="₆"/>
			<when state="circonflexe" output="⁶"/>
			<when state="cyril" output="*" next="cyril"/>
			<when state="doubletrait" output="𝟞"/>
			<when state="exposant" output="⁶"/>
			<when state="fleche" output="⥇"/>
			<when state="gras" next="gras" output="𝟲"/>
			<when state="grec2" next="grec2" output="*"/>
			<when state="indices" output="₆"/>
			<when state="latin" output="⁎"/>
			<when state="latinexposant" output="Ⅵ"/>
			<when state="macronsouscrit" output="⨱"/>
			<when state="monnaie" output="&#x2006;"/>
			<when state="noir" next="noir" output="6⃣"/>
			<when state="pointsuscrit" output="⨰"/>
			<when state="rond" output="⑥"/>
			<when state="science" output="⊗"/>
			<when state="science_barre" output="⊙"/>
			<when state="space" output="&#x2006;"/>
			<when state="trema" output="₆"/>
			<when state="truc" output="✻"/>
			<when state="typewriter" next="typewriter" output="𝟼"/>
			<when state="virgule" output="♚"/>
		</action>
		<action id="6">
			<when state="none" output="6"/>
			<when state="cercle" output="⊗"/>
			<when state="cir+" next="cir+" output="⁶"/>
			<when state="cir-" next="cir-" output="₆"/>
			<when state="circonflexe" output="⁶"/>
			<when state="cyril" output="6" next="cyril"/>
			<when state="exposant" output="⃰"/>
			<when state="grec2" next="grec2" output="6"/>
			<when state="indices" output="͙"/>
			<when state="latin" output="⁑"/>
			<when state="rond" output="❻"/>
			<when state="science" output="⨂"/>
			<when state="trema" output="₆"/>
		</action>
		<action id="×">
			<when state="none" output="×"/>
			<when state="cercle" output="6⃣"/>
			<when state="cir+" next="cir+" output="×"/>
			<when state="cir-" next="cir-" output="×"/>
			<when state="cyril" output="×" next="cyril"/>
			<when state="exposant" output="×"/>
			<when state="fleche" output="↽"/>
			<when state="grec2" next="grec2" output="×"/>
			<when state="indices" output="×"/>
			<when state="latin" output="⁂"/>
			<when state="latinexposant" output="Ⅴ"/>
			<when state="rond" output="➅"/>
			<when state="science" output="⊍"/>
		</action>
		<action id="asterix">
			<when state="none" output="✻"/>
			<when state="cir+" next="cir+" output="✻"/>
			<when state="cir-" next="cir-" output="✻"/>
			<when state="cyril" output="✻" next="cyril"/>
			<when state="exposant" output="✻"/>
			<when state="indices" output="✻"/>
			<when state="rond" output="➏"/>
			<when state="science" output="⊠"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="/">
			<when state="none" output="/"/>
			<when state="barre" output="⁄₇"/>
			<when state="cercle" output="⓻"/>
			<when state="cir+" next="cir+" output="⁷"/>
			<when state="cir-" next="cir-" output="₇"/>
			<when state="circonflexe" output="⁷"/>
			<when state="cyril" output="/" next="cyril"/>
			<when state="doubletrait" output="𝟟"/>
			<when state="exposant" output="⁷"/>
			<when state="fleche" output="↛"/>
			<when state="gras" next="gras" output="𝟳"/>
			<when state="grec2" next="grec2" output="/"/>
			<when state="indices" output="₇"/>
			<when state="latin" output="̪"/>
			<when state="latinexposant" output="Ⅶ"/>
			<when state="noir" next="noir" output="7⃣"/>
			<when state="rond" output="⑦"/>
			<when state="science" output="⁄"/>
			<when state="tilde" output="~/"/>
			<when state="trema" output="₇"/>
			<when state="typewriter" next="typewriter" output="𝟽"/>
			<when state="virgule" output="♛"/>
		</action>
		<action id="7">
			<when state="none" output="7"/>
			<when state="cercle" output="⊘"/>
			<when state="cir+" next="cir+" output="⁷"/>
			<when state="cir-" next="cir-" output="₇"/>
			<when state="circonflexe" output="⁷"/>
			<when state="cyril" output="7" next="cyril"/>
			<when state="exposant" output="⁷"/>
			<when state="grec2" next="grec2" output="7"/>
			<when state="indices" output="₇"/>
			<when state="latin" output="※"/>
			<when state="rond" output="❼"/>
			<when state="science" output="∕"/>
			<when state="trema" output="₇"/>
		</action>
		<action id="antislash">
			<when state="none" output="&#x005C;"/>
			<when state="cercle" output="7⃣"/>
			<when state="cir+" next="cir+" output="&#x005C;"/>
			<when state="cir-" next="cir-" output="&#x005C;"/>
			<when state="circonflexe" output="^&#x005C;"/>
			<when state="cyril" output="\\" next="cyril"/>
			<when state="exposant" output="&#x005C;"/>
			<when state="fleche" output="↼"/>
			<when state="grec2" next="grec2" output="&#x005C;"/>
			<when state="indices" output="&#x005C;"/>
			<when state="latin" output="★"/>
			<when state="latinexposant" output="Ⅼ"/>
			<when state="rond" output="➆"/>
			<when state="science" output="∖"/>
		</action>
		<action id="÷">
			<when state="none" output="÷"/>
			<when state="cir+" next="cir+" output="÷"/>
			<when state="cir-" next="cir-" output="÷"/>
			<when state="cyril" output="÷" next="cyril"/>
			<when state="exposant" output="÷"/>
			<when state="indices" output="÷"/>
			<when state="rond" output="➐"/>
			<when state="science" output="⊡"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="=">
			<when state="none" output="="/>
			<when state="barre" output="⁄₈"/>
			<when state="caron" output="≚"/>
			<when state="cercle" output="⓼"/>
			<when state="cir+" next="cir+" output="⁸"/>
			<when state="cir-" next="cir-" output="₈"/>
			<when state="circonflexe" output="⁸"/>
			<when state="crochef" output="≟"/>
			<when state="cyril" output="=" next="cyril"/>
			<when state="doubletrait" output="𝟠"/>
			<when state="exposant" output="⁸"/>
			<when state="fleche" output="⥱"/>
			<when state="gras" next="gras" output="𝟴"/>
			<when state="grec2" next="grec2" output="="/>
			<when state="indices" output="₈"/>
			<when state="latin" output="̺"/>
			<when state="latinexposant" output="Ⅷ"/>
			<when state="monnaie" output="&#x2060;"/>
			<when state="noir" next="noir" output="8⃣"/>
			<when state="pointsouscrit" output="⩦"/>
			<when state="pointsuscrit" output="≐"/>
			<when state="rond" output="⑧"/>
			<when state="science" output="∞"/>
			<when state="science_barre" output="∞̸"/>
			<when state="space" output="&#x2060;"/>
			<when state="tilde" output="≈"/>
			<when state="tildebarre" output="≉"/>
			<when state="trema" output="₈"/>
			<when state="typewriter" next="typewriter" output="𝟾"/>
			<when state="virgule" output="♝"/>
		</action>
		<action id="8">
			<when state="none" output="8"/>
			<when state="barre" output="≠"/>
			<when state="cercle" output="⊜"/>
			<when state="cir+" next="cir+" output="⁼"/>
			<when state="cir-" next="cir-" output="₌"/>
			<when state="circonflexe" output="⁼"/>
			<when state="cyril" output="8" next="cyril"/>
			<when state="exposant" output="⁼"/>
			<when state="indices" output="₌"/>
			<when state="grec2" next="grec2" output="8"/>
			<when state="latin" output="⁜"/>
			<when state="rond" output="❽"/>
			<when state="science" output="∝"/>
			<when state="tilde" output="≅"/>
			<when state="tildebarre" output="≆"/>
			<when state="trema" output="₌"/>
		</action>
		<action id="≠">
			<when state="none" output="≠"/>
			<when state="barre" output="≉"/>
			<when state="cercle" output="8⃣"/>
			<when state="cir+" next="cir+" output="≠"/>
			<when state="cir-" next="cir-" output="≠"/>
			<when state="cyril" output="≠" next="cyril"/>
			<when state="exposant" output="≠"/>
			<when state="fleche" output="⇋"/>
			<when state="grec2" next="grec2" output="≠"/>
			<when state="indices" output="≠"/>
			<when state="latin" output="☆"/>
			<when state="latinexposant" output="Ⅾ"/>
			<when state="pointsouscrit" output="≑"/>
			<when state="pointsuscrit" output="≑"/>
			<when state="rond" output="➇"/>
			<when state="science" output="≡"/>
			<when state="science_barre" output="≢"/>
			<when state="tilde" output="≃"/>
			<when state="tildebarre" output="≄"/>
		</action>
		<action id="≈">
			<when state="none" output="≈"/>
			<when state="cir+" next="cir+" output="≈"/>
			<when state="cir-" next="cir-" output="≈"/>
			<when state="cyril" output="≈" next="cyril"/>
			<when state="exposant" output="≈"/>
			<when state="indices" output="≈"/>
			<when state="rond" output="➑"/>
			<when state="science" output="≣"/>
			<when state="tilde" output="≋"/>
			<when state="tildebarre" output="≇"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="(">
			<when state="none" output="("/>
			<when state="barre" output="⁄₉"/>
			<when state="cercle" output="⓽"/>
			<when state="cir+" next="cir+" output="⁹"/>
			<when state="cir-" next="cir-" output="₉"/>
			<when state="circonflexe" output="⁹"/>
			<when state="cyril" output="(" next="cyril"/>
			<when state="doubletrait" output="𝟡"/>
			<when state="exposant" output="⁹"/>
			<when state="fleche" output="↪&#xFE0E;"/>
			<when state="gras" next="gras" output="𝟵"/>
			<when state="grec2" next="grec2" output="("/>
			<when state="indices" output="₉"/>
			<when state="latin" output="̜"/>
			<when state="latinexposant" output="Ⅸ"/>
			<when state="monnaie" output="&#x200A;"/>
			<when state="noir" next="noir" output="9⃣"/>
			<when state="rond" output="⑨"/>
			<when state="science" output="⌊"/>
			<when state="space" output="&#x200A;"/>
			<when state="trema" output="₉"/>
			<when state="typewriter" next="typewriter" output="𝟿"/>
			<when state="virgule" output="♞"/>
		</action>
		<action id="9">
			<when state="none" output="9"/>
			<when state="cir+" next="cir+" output="⁽"/>
			<when state="cir-" next="cir-" output="₍"/>
			<when state="circonflexe" output="⁽"/>
			<when state="cyril" output="9" next="cyril"/>
			<when state="doubletrait" output="⟦"/>
			<when state="exposant" output="⁽"/>
			<when state="fleche" output="↪&#xFE0F;"/>
			<when state="grec2" next="grec2" output="9"/>
			<when state="indices" output="₍"/>
			<when state="rond" output="❾"/>
			<when state="science" output="⌈"/>
			<when state="trema" output="₍"/>
		</action>
		<action id="[">
			<when state="none" output="["/>
			<when state="cercle" output="9⃣"/>
			<when state="cir+" next="cir+" output="˹"/>
			<when state="cir-" next="cir-" output="˻"/>
			<when state="cyril" output="[" next="cyril"/>
			<when state="exposant" output="˹"/>
			<when state="fleche" output="↳"/>
			<when state="grec2" next="grec2" output="["/>
			<when state="indices" output="˻"/>
			<when state="latin" output="ʿ"/>
			<when state="latinexposant" output="ↁ"/>
			<when state="rond" output="➈"/>
			<when state="science" output="⊏"/>
		</action>
		<action id="′">
			<when state="none" output="′"/>
			<when state="cir+" next="cir+" output="′"/>
			<when state="cir-" next="cir-" output="′"/>
			<when state="cyril" output="{" next="cyril"/>
			<when state="exposant" output="′"/>
			<when state="indices" output="′"/>
			<when state="latin" output="‴"/>
			<when state="rond" output="➒"/>
			<when state="science" output="⊑"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id=")">
			<when state="none" output=")"/>
			<when state="barre" output="⁄₁₀"/>
			<when state="cercle" output="⓾"/>
			<when state="cir+" next="cir+" output="⁰"/>
			<when state="cir-" next="cir-" output="₀"/>
			<when state="circonflexe" output="⁰"/>
			<when state="cyril" output=")" next="cyril"/>
			<when state="doubletrait" output="𝟘"/>
			<when state="exposant" output="⁰"/>
			<when state="fleche" output="↩&#xFE0E;"/>
			<when state="gras" next="gras" output="𝟬"/>
			<when state="grec2" next="grec2" output=")"/>
			<when state="indices" output="₀"/>
			<when state="latin" output="̹"/>
			<when state="latinexposant" output="Ⅹ"/>
			<when state="monnaie" output="&#x200B;"/>
			<when state="noir" next="noir" output="0⃣"/>
			<when state="rond" output="⑩"/>
			<when state="science" output="⌋"/>
			<when state="space" output="&#x200B;"/>
			<when state="trema" output="₀"/>
			<when state="typewriter" next="typewriter" output="𝟶"/>
			<when state="virgule" output="♜"/>
		</action>
		<action id="0">
			<when state="none" output="0"/>
			<when state="cir+" next="cir+" output="⁾"/>
			<when state="cir-" next="cir-" output="₎"/>
			<when state="circonflexe" output="⁾"/>
			<when state="cyril" output="0" next="cyril"/>
			<when state="doubletrait" output="⟧"/>
			<when state="exposant" output="⁾"/>
			<when state="fleche" output="↩&#xFE0F;"/>
			<when state="grec2" next="grec2" output="0"/>
			<when state="indices" output="₎"/>
			<when state="rond" output="❿"/>
			<when state="science" output="⌉"/>
			<when state="trema" output="₎"/>
		</action>
		<action id="]">
			<when state="none" output="]"/>
			<when state="cercle" output="0⃣"/>
			<when state="cir+" next="cir+" output="˺"/>
			<when state="cir-" next="cir-" output="˼"/>
			<when state="cyril" output="]" next="cyril"/>
			<when state="exposant" output="˺"/>
			<when state="fleche" output="↵"/>
			<when state="grec2" next="grec2" output="]"/>
			<when state="indices" output="˼"/>
			<when state="latin" output="ʾ"/>
			<when state="latinexposant" output="ↇ"/>
			<when state="rond" output="➉"/>
			<when state="science" output="⊐"/>
		</action>
		<action id="″">
			<when state="none" output="″"/>
			<when state="cir+" next="cir+" output="″"/>
			<when state="cir-" next="cir-" output="″"/>
			<when state="cyril" output="}" next="cyril"/>
			<when state="exposant" output="″"/>
			<when state="indices" output="″"/>
			<when state="latin" output="⁗"/>
			<when state="rond" output="➓"/>
			<when state="science" output="⊒"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="@">
			<when state="none" output="@"/>
			<when state="barre" output="⁄₂₀"/>
			<when state="cir+" next="cir+" output="@"/>
			<when state="cir-" next="cir-" output="@"/>
			<when state="circonflexe" output="⁄₂₀"/>
			<when state="cyril" output="@" next="cyril"/>
			<when state="exposant" output="@"/>
			<when state="fleche" output="⌦"/>
			<when state="grec2" next="grec2" output="@"/>
			<when state="indices" output="@"/>
			<when state="latin" output="̻"/>
			<when state="latinexposant" output="Ⅺ"/>
			<when state="rond" output="⑪"/>
			<when state="science" output="♀"/>
			<when state="trema" output="ª"/>
		</action>
		<action id="_">
			<when state="none" output="_"/>
			<when state="cir+" next="cir+" output="_"/>
			<when state="cir-" next="cir-" output="_"/>
			<when state="circonflexe" output="_"/>
			<when state="cyril" output="_" next="cyril"/>
			<when state="exposant" output="_"/>
			<when state="grec2" next="grec2" output="_"/>
			<when state="indices" output="_"/>
			<when state="latin" output="⁔"/>
			<when state="rond" output="⓫"/>
			<when state="science" output="♁"/>
		</action>
		<action id="−">
			<when state="none" output="−"/>
			<!-- signe moins -->
			<when state="cercle" output="&#x002A;&#xFE0F;&#x20E3;"/>
			<when state="cir+" next="cir+" output="−"/>
			<when state="cir-" next="cir-" output="−"/>
			<when state="cyril" output="−" next="cyril"/>
			<when state="exposant" output="−"/>
			<when state="fleche" output="↿"/>
			<when state="grec2" next="grec2" output="−"/>
			<when state="indices" output="−"/>
			<when state="latin" output="⁀"/>
			<when state="science" output="♆"/>
		</action>
		<action id="ª">
			<when state="none" output="‒"/>
			<!-- figure dash -->
			<when state="cir+" next="cir+" output="‒"/>
			<when state="cir-" next="cir-" output="‒"/>
			<when state="cyril" output="‒" next="cyril"/>
			<when state="exposant" output="‒"/>
			<when state="indices" output="‒"/>
			<when state="science" output="♅"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="#">
			<when state="none" output="#"/>
			<when state="barre" output="⁄₁₂"/>
			<when state="cir+" next="cir+" output="#"/>
			<when state="cir-" next="cir-" output="#"/>
			<when state="circonflexe" output="⁄₁₂"/>
			<when state="cyril" output="#" next="cyril"/>
			<when state="exposant" output="#"/>
			<when state="fleche" output="⌫"/>
			<when state="grec2" next="grec2" output="#"/>
			<when state="indices" output="#"/>
			<when state="latin" output="♯"/>
			<when state="latinexposant" output="Ⅻ"/>
			<when state="rond" output="⑫"/>
			<when state="science" output="‰"/>
			<when state="trema" output="º"/>
		</action>
		<action id="%">
			<when state="none" output="%"/>
			<when state="cir+" next="cir+" output="%"/>
			<when state="cir-" next="cir-" output="%"/>
			<when state="circonflexe" output="%"/>
			<when state="cyril" output="%" next="cyril"/>
			<when state="exposant" output="%"/>
			<when state="grec2" next="grec2" output="%"/>
			<when state="indices" output="%"/>
			<when state="latin" output="♮"/>
			<when state="rond" output="⓬"/>
			<when state="science" output="⁒"/>
		</action>
		<action id="°">
			<when state="none" output="°"/>
			<when state="cercle" output="&#x0023;&#xFE0F;&#x20E3;"/>
			<when state="cir+" next="cir+" output="°"/>
			<when state="cir-" next="cir-" output="°"/>
			<when state="cyril" output="°" next="cyril"/>
			<when state="exposant" output="°"/>
			<when state="fleche" output="↾"/>
			<when state="grec2" next="grec2" output="°"/>
			<when state="indices" output="°"/>
			<when state="latin" output="♭"/>
			<when state="science" output="‱"/>
		</action>
		<action id="º">
			<when state="none" output="º"/>
			<when state="cir+" next="cir+" output="º"/>
			<when state="cir-" next="cir-" output="º"/>
			<when state="cyril" output="º" next="cyril"/>
			<when state="exposant" output="º"/>
			<when state="indices" output="º"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id=".">
			<when state="none" output="."/>
			<when state="calligraphique" next="calligraphique" output="."/>
			<when state="cercle" output="⦿"/>
			<when state="cir+" next="cir+" output="."/>
			<when state="cir-" next="cir-" output="."/>
			<when state="circonflexe" output="&#x003E;"/>
			<when state="cyril" output="." next="cyril"/>
			<when state="exposant" output="."/>
			<when state="fleche" output="↦"/>
			<when state="gotiques" next="gotiques" output="."/>
			<when state="gotiquesgras" next="gotiquesgras" output="."/>
			<when state="gras" next="gras" output="."/>
			<when state="grec" output="·"/>
			<when state="grec2" next="grec2" output="."/>
			<when state="indices" output="."/>
			<when state="latin" output="ː"/>
			<when state="noir" next="noir" output="."/>
			<when state="science" output="∙"/>
			<when state="scriptes" next="scriptes" output="."/>
			<when state="space" output=" ⦿ "/>
			<when state="tilde" output="⩪"/>
			<when state="trema" output="·"/>
			<when state="truc" output="⤵️"/>
			<when state="typewriter" next="typewriter" output="."/>
			<when state="virgule" output="×"/>
		</action>
		<action id=":">
			<when state="none" output=":"/>
			<when state="cir+" next="cir+" output=":"/>
			<when state="cir-" next="cir-" output=":"/>
			<when state="circonflexe" output="/&#x003E;"/>
			<when state="cyril" output=":" next="cyril"/>
			<when state="exposant" output=":"/>
			<when state="grec2" next="grec2" output=":"/>
			<when state="indices" output=":"/>
			<when state="latin" output="ˑ"/>
			<when state="science" output="∶"/>
			<when state="tilde" output="∻"/>
			<when state="trema" output="·"/>
			<when state="typewriter" next="typewriter" output=":"/>
		</action>
		<action id="…">
			<when state="none" output="…"/>
			<when state="cir+" next="cir+" output="…"/>
			<when state="cir-" next="cir-" output="…"/>
			<when state="cyril" output="…" next="cyril"/>
			<when state="exposant" output="…"/>
			<when state="fleche" output="↘"/>
			<when state="grec2" next="grec2" output="…"/>
			<when state="indices" output="…"/>
			<when state="latin" output="▪"/>
			<when state="science" output="∷"/>
			<when state="space" output=" ⦾ "/>
			<when state="truc" output="⤵️"/>
			<when state="typewriter" next="typewriter" output="…"/>
		</action>
		<action id="·">
			<when state="none" output="·"/>
			<when state="cir+" next="cir+" output="·"/>
			<when state="cir-" next="cir-" output="·"/>
			<when state="cyril" output="•" next="cyril"/>
			<when state="exposant" output="·"/>
			<when state="grec2" next="grec2" output="·"/>
			<when state="indices" output="·"/>
			<when state="latin" output="▫"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id=",">
			<when state="none" output=","/>
			<when state="calligraphique" next="calligraphique" output=","/>
			<when state="cir+" next="cir+" output=","/>
			<when state="cir-" next="cir-" output=","/>
			<when state="circonflexe" output="_"/>
			<when state="cyril" output="," next="cyril"/>
			<when state="exposant" output=","/>
			<when state="fleche" output="↠"/>
			<when state="gotiques" next="gotiques" output=","/>
			<when state="gotiquesgras" next="gotiquesgras" output=","/>
			<when state="gras" next="gras" output=","/>
			<when state="grec" output=";"/>
			<when state="grec2" next="grec2" output=","/>
			<when state="indices" output=","/>
			<when state="latin" output="ˈ"/>
			<when state="noir" next="noir" output=","/>
			<when state="science" output="∋"/>
			<when state="science_barre" output="∌"/>
			<when state="scriptes" next="scriptes" output=","/>
			<when state="space" output=" ☑︎ "/>
			<when state="trema" output="–"/>
			<when state="truc" output="✥"/>
			<when state="typewriter" next="typewriter" output=","/>
			<when state="virgule" output="♙"/>
		</action>
		<action id=";">
			<when state="none" output=";"/>
			<when state="cir+" next="cir+" output=";"/>
			<when state="cir-" next="cir-" output=";"/>
			<when state="circonflexe" output="_"/>
			<when state="cyril" output=";" next="cyril"/>
			<when state="exposant" output=";"/>
			<when state="grec2" next="grec2" output="·"/>
			<when state="indices" output=";"/>
			<when state="latin" output="ˌ"/>
			<when state="science" output="⊇"/>
			<when state="science_barre" output="⊋"/>
			<when state="trema" output="–"/>
			<when state="typewriter" next="typewriter" output=";"/>
		</action>
		<action id="alt-5">
			<when state="none" output="–"/>
			<!-- semi-cadratin -->
			<when state="cir+" next="cir+" output="–"/>
			<when state="cir-" next="cir-" output="–"/>
			<when state="cyril" output="–" next="cyril"/>
			<when state="exposant" output="–"/>
			<when state="fleche" output="↝"/>
			<when state="grec2" next="grec2" output="–"/>
			<when state="indices" output="–"/>
			<when state="latin" output="‚"/>
			<when state="science" output="⊃"/>
			<when state="science_barre" output="⊅"/>
			<when state="space" output=" ✓ "/>
			<when state="typewriter" next="typewriter" output="–"/>
		</action>
		<action id="coche">
			<when state="none" output="✓"/>
			<when state="cyril" output="✓" next="cyril"/>
			<when state="science" output="℈"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="apos">
			<when state="none" output="&#x0027;"/>
			<!-- Apostrophe droite -->
			<when state="cir+" next="cir+" output="ʻ"/>
			<when state="cir-" next="cir-" output="ʻ"/>
			<when state="circonflexe" output="["/>
			<when state="cyril" output="ь" next="cyril"/>
			<when state="exposant" output="ʻ"/>
			<when state="fleche" output="⟶"/>
			<when state="gras" next="gras" output="&#x0027;"/>
			<when state="grec" output="ʹ"/>
			<when state="grec2" next="grec2" output="&#x0027;"/>
			<when state="indices" output="&#x0027;"/>
			<when state="latin" output="ꞌ"/>
			<when state="latinexposant" output="ˀ"/>
			<when state="noir" next="noir" output="&#x0027;"/>
			<when state="science" output="⎓"/>
			<when state="trema" output="‽"/>
			<when state="truc" output="🤔"/>
			<when state="typewriter" next="typewriter" output="&#x0027;"/>
		</action>
		<action id="?">
			<when state="none" output="?"/>
			<when state="cir+" next="cir+" output="ʼ"/>
			<when state="cir-" next="cir-" output="ʼ"/>
			<when state="circonflexe" output="¿"/>
			<when state="cyril" output="?" next="cyril"/>
			<when state="exposant" output="ʼ"/>
			<when state="grec2" next="grec2" output=";"/>
			<when state="indices" output="?"/>
			<when state="latin" output="Ꞌ"/>
			<when state="latinexposant" output="ˁ"/>
			<when state="science" output="∿"/>
			<when state="trema" output="‽"/>
			<when state="typewriter" next="typewriter" output="?"/>
		</action>
		<action id="alt-apos">
			<when state="none" output="’"/>
			<!-- Apostrophe typographique -->
			<when state="cir+" next="cir+" output="ʽ"/>
			<when state="cir-" next="cir-" output="ʽ"/>
			<when state="cyril" output="’" next="cyril"/>
			<when state="exposant" output="ʽ"/>
			<when state="fleche" output="⇗"/>
			<when state="grec" output="͵"/>
			<when state="grec2" next="grec2" output="’"/>
			<when state="indices" output="’"/>
			<when state="latin" output="ɂ"/>
			<when state="science" output="⏦"/>
		</action>
		<action id="¿">
			<when state="none" output="¿"/>
			<when state="cir+" next="cir+" output="¿"/>
			<when state="cir-" next="cir-" output="¿"/>
			<when state="cyril" output="Ь" next="cyril"/>
			<when state="exposant" output="¿"/>
			<when state="grec2" next="grec2" output="?"/>
			<when state="indices" output="¿"/>
			<when state="latin" output="Ɂ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="circonflexe">
			<when state="none" next="circonflexe"/>
			<when state="aigu" next="circonflexeaigu"/>
			<when state="barre" next="indices" output="⁄"/>
			<when state="breve" next="circonflexe"/>
			<when state="caron" next="circonflexe"/>
			<when state="cir+" next="cir-"/>
			<when state="cir-" next="cir+"/>
			<when state="circonflexe" next="trema"/>
			<when state="circonflexeaigu" next="aigu"/>
			<when state="circonflexecrochef" next="corne"/>
			<when state="circonflexegrave" next="grave"/>
			<when state="circonflexepoint" next="pointsuscrit"/>
			<when state="circonflexetilde" next="tilde"/>
			<when state="corne" next="circonflexecrochef"/>
			<when state="crochef" next="circonflexecrochef"/>
			<when state="cyril" output="ъ" next="cyril"/>
			<when state="exposant" next="indices"/>
			<when state="fleche" output="⌃"/>
			<when state="gras" next="gras" output="̂"/>
			<when state="grave" next="circonflexegrave"/>
			<when state="grec" output="ς"/>
			<when state="grec2" next="grec2" output="ς"/>
			<when state="indices" next="exposant"/>
			<when state="latin" output="͡"/>
			<when state="latinexposant" next="indices"/>
			<when state="macron" next="circonflexe"/>
			<when state="monnaie" next="circonflexe"/>
			<when state="noir" next="noir" output="̂"/>
			<when state="pointsouscrit" next="circonflexepoint"/>
			<when state="pointsuscrit" next="circonflexepoint"/>
			<when state="raye" next="circonflexe"/>
			<when state="rond" next="circonflexe"/>
			<when state="science" output="͞"/>
			<when state="tilde" next="circonflexetilde"/>
			<when state="trema" output="^"/>
			<when state="truc" output="😲"/>
			<when state="typewriter" next="typewriter" output="̂"/>
			<when state="virgule" next="circonflexe"/>
		</action>
		<action id="!">
			<when state="none" output="!"/>
			<when state="cir+" next="cir+" output="!"/>
			<when state="cir-" next="cir-" output="!"/>
			<when state="circonflexe" output="¡"/>
			<when state="cyril" output="!" next="cyril"/>
			<when state="exposant" output="!"/>
			<when state="grec" output="!"/>
			<when state="grec2" next="grec2" output="!"/>
			<when state="indices" output="!"/>
			<when state="latin" output="ǃ"/>
			<when state="science" output="≜"/>
			<when state="trema" output="!"/>
			<when state="typewriter" next="typewriter" output="!"/>
		</action>
		<action id="trema">
			<when state="none" next="trema"/>
			<when state="aigu" next="aigutrema"/>
			<when state="aigutrema" next="aigu"/>
			<when state="barre" next="trema"/>
			<when state="breve" next="trema"/>
			<when state="caron" output="ǚ"/>
			<when state="cir+" next="trema"/>
			<when state="cir-" next="trema"/>
			<when state="circonflexe" output="̤"/>
			<when state="corne" next="cyril"/>
			<when state="cyril" output="̈" next="cyril"/>
			<when state="exposant" next="trema"/>
			<when state="fleche" output="⌂"/>
			<when state="gras" next="gras" output="̈"/>
			<when state="grave" output="ǜ"/>
			<when state="grec" next="grectrema"/>
			<when state="grec2" next="grectrema"/>
			<when state="grecaigu" next="grectremaaigu"/>
			<when state="grectrema" next="grec2"/>
			<when state="grectremaaigu" next="grecaigu"/>
			<when state="indices" next="trema"/>
			<when state="latin" output="͜"/>
			<when state="macron" next="tremamacron"/>
			<when state="monnaie" next="trema"/>
			<when state="noir" next="noir" output="̈"/>
			<when state="pointsuscrit" next="trema"/>
			<when state="rond" next="trema"/>
			<when state="science" output="⃛"/>
			<when state="tilde" output="ṏ"/>
			<when state="trema" output="̤"/>
			<when state="tremamacron" next="macron"/>
			<when state="typewriter" next="typewriter" output="̈"/>
			<when state="virgule" next="trema"/>
		</action>
		<action id="¡">
			<when state="none" output="¡"/>
			<when state="caron" output="Ǚ"/>
			<when state="cir+" next="cir+" output="¡"/>
			<when state="cir-" next="cir-" output="¡"/>
			<when state="cyril" output="Ъ" next="cyril"/>
			<when state="exposant" output="¡"/>
			<when state="grave" output="Ǜ"/>
			<when state="indices" output="¡"/>
			<when state="science" output="⃜"/>
			<when state="tilde" output="Ṏ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="espace">
			<when state="none" output=" "/>
			<when state="aigu" output="′"/>
			<when state="barre" next="indices" output="⁄"/>
			<when state="barrelatin" output=""/>
			<when state="breve" output="̆"/>
			<when state="breveinverse" output="̑"/>
			<when state="calligraphique" next="calligraphique" output=" "/>
			<when state="caron" output="̌"/>
			<when state="cercle" output="⃝"/>
			<when state="cir+" output=""/>
			<when state="cir-" output=""/>
			<when state="circonflexe" output="^"/>
			<when state="circonflexesouscrit" output="˰"/>
			<when state="corne" output="̛"/>
			<when state="crochef" output="̉"/>
			<when state="crosse" output="ƈ"/>
			<when state="cyril" output=" " next="cyril"/>
			<when state="doubleaigu" output="″"/>
			<when state="doublegrave" output="̏"/>
			<when state="exposant" output="ᵉ\xA0"/>
			<when state="gotiques" next="gotiques" output=" "/>
			<when state="gotiquesgras" next="gotiquesgras" output=" "/>
			<when state="gras" next="gras" output=" "/>
			<when state="grave" output="\`"/>
			<when state="grec" output="µ"/>
			<when state="grec2" next="grec2" output=" "/>
			<when state="grecaigu" next="grec2" output="&#x0341;"/>
			<when state="grectrema" next="grec2" output="̈"/>
			<when state="grectremaaigu" next="grec2" output="̈́"/>
			<when state="hameçon" output="˞"/>
			<when state="latin" next="space"/>
			<when state="macron" output="̅"/>
			<when state="macronsouscrit" output="̲"/>
			<when state="monnaie" output="£"/>
			<when state="noir" next="noir" output=" "/>
			<when state="pointsouscrit" output="̣"/>
			<when state="pointsuscrit" output="̇"/>
			<when state="raye" output="̶"/>
			<when state="rond" output="°"/>
			<when state="science" output="&#x2007;"/>
			<!-- figure space -->
			<when state="science_barre" output=""/>
			<when state="space" output="&#x2003;"/>
			<when state="scriptes" next="scriptes" output=" "/>
			<when state="tilde" output="~"/>
			<when state="tildebarre" output="≁"/>
			<when state="tildeinscrit" output="∼"/>
			<when state="trema" output="̈"/>
			<when state="truc" output="&#x0026;"/>
			<when state="typewriter" next="typewriter" output=" "/>
			<when state="virgule" output="̦"/>
		</action>
		<action id="shift-espace">
			<when state="none" output="&#x202F;"/>
			<!-- espace fine insécable -->
			<when state="aigu" output="´"/>
			<when state="barre" output="̸"/>
			<when state="barrelatin" output=""/>
			<when state="breve" output="˘"/>
			<when state="breveinverse" output=" ̑"/>
			<when state="caron" output="ˇ"/>
			<when state="calligraphique" output=""/>
			<when state="cercle" output="◯"/>
			<when state="cir+" output=" "/>
			<when state="cir-" output=" "/>
			<when state="circonflexe" output="^"/>
			<when state="circonflexesouscrit" output="˰"/>
			<when state="corne" output=" &#x031B;"/>
			<when state="crochef" output=" &#x0309;"/>
			<when state="crosse" output="Ƈ"/>
			<when state="cyril" output="&#x000A;" next="cyril"/>
			<when state="doubleaigu" output="˝"/>
			<when state="doublegrave" output=" ̏"/>
			<when state="exposant" output="ʳᵉ\xA0"/>
			<when state="fleche" output="➜"/>
			<when state="gotiques" output=""/>
			<when state="gotiquesgras" output=""/>
			<when state="gras" output=""/>
			<when state="grave" output="\`"/>
			<when state="grec2" next="grec2" output="&#x000A;"/>
			<when state="hameçon" output="̢"/>
			<when state="indices" output="₁"/>
			<when state="latin" output="‿"/>
			<when state="macron" output="¯"/>
			<when state="macronsouscrit" output=" ̱"/>
			<when state="monnaie" output="¤"/>
			<when state="noir" next="noir" output="&#x000A;"/>
			<when state="pointsouscrit" output=" ̣"/>
			<when state="pointsuscrit" output="˙"/>
			<when state="raye" output="–"/>
			<when state="rond" output="̥"/>
			<when state="science" output="␣"/>
			<when state="science_barre" output=""/>
			<when state="scriptes" output=""/>
			<when state="space" output="&#x2003;"/>
			<when state="tilde" output="~"/>
			<when state="tildeinscrit" output="̴"/>
			<when state="trema" output="̤"/>
			<when state="typewriter" next="typewriter" output="&#x000A;"/>
			<when state="virgule" output="̨"/>
		</action>
		<action id="alt-espace">
			<when state="none" output="\xA0"/>
			<!-- espace insécable -->
			<when state="aigu" output="́"/>
			<when state="barre" output="̷"/>
			<when state="barrelatin" output=""/>
			<when state="breve" output="̆"/>
			<when state="breveinverse" output="̑"/>
			<when state="caron" output="̌"/>
			<when state="cercle" output="⃣"/>
			<when state="cir+" output="\xA0"/>
			<when state="cir-" output="\xA0"/>
			<when state="circonflexe" output="̂"/>
			<when state="circonflexesouscrit" output="̭"/>
			<when state="corne" output="̛"/>
			<when state="crochef" output="̉"/>
			<when state="crosse" output="ƈ"/>
			<when state="cyril" output="\xA0" next="cyril"/>
			<when state="doubleaigu" output="̋"/>
			<when state="doublegrave" output="̏"/>
			<when state="exposant" output="ᵉʳ\xA0"/>
			<when state="fleche" output="⇒"/>
			<when state="grave" output="̀"/>
			<when state="grec" output="Ω"/>
			<when state="grec2" next="grec2" output="\xA0"/>
			<when state="grecaigu" output="&#x0341;"/>
			<when state="hameçon" output="̡"/>
			<when state="indices" output="₂"/>
			<when state="latin" next="space"/>
			<when state="macron" output="̄"/>
			<when state="macronsouscrit" output="̱"/>
			<when state="monnaie" output="¤"/>
			<when state="noir" next="noir" output="\xA0"/>
			<when state="pointsouscrit" output="̣"/>
			<when state="pointsuscrit" output="̇"/>
			<when state="raye" output="̶"/>
			<when state="rond" output="̊"/>
			<when state="science" output="⎵"/>
			<when state="science_barre" output=""/>
			<when state="space" output="&#x2003;"/>
			<when state="tilde" output="̃"/>
			<when state="tildeinscrit" output="̰"/>
			<when state="trema" output="̈"/>
			<when state="truc" output="&#x0026;"/>
			<when state="typewriter" next="typewriter" output="\xA0"/>
			<when state="virgule" output="̧"/>
		</action>
		<action id="shalt-espace">
			<when state="none" output="­"/>
			<!-- tiret de césure -->
			<when state="aigu" output=""/>
			<when state="barre" output=""/>
			<when state="barrelatin" output=""/>
			<when state="breve" output=""/>
			<when state="breveinverse" output=""/>
			<when state="caron" output=""/>
			<when state="cercle" output=""/>
			<when state="cir+" output=""/>
			<when state="cir-" output=""/>
			<when state="circonflexe" output=""/>
			<when state="circonflexesouscrit" output=""/>
			<when state="corne" output=""/>
			<when state="crochef" output=""/>
			<when state="crosse" output=""/>
			<when state="cyril" output="­" next="cyril"/>
			<when state="doubleaigu" output=""/>
			<when state="doublegrave" output=""/>
			<when state="exposant" output=""/>
			<when state="fleche" output="➼"/>
			<when state="grave" output=""/>
			<when state="grec" output=""/>
			<when state="grec2" next="grec2" output="­"/>
			<when state="hameçon" output=""/>
			<when state="indices" output=""/>
			<when state="latin" output=""/>
			<when state="latinexposant" output=""/>
			<when state="macron" output=""/>
			<when state="macronsouscrit" output=""/>
			<when state="monnaie" output=""/>
			<when state="pointsouscrit" output=""/>
			<when state="pointsuscrit" output=""/>
			<when state="raye" output=""/>
			<when state="rond" output="˚"/>
			<when state="science" output=""/>
			<when state="science_barre" output=""/>
			<when state="space" output=""/>
			<when state="tilde" output=""/>
			<when state="tildeinscrit" output=""/>
			<when state="trema" output=""/>
			<when state="virgule" output=""/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="a">
			<when state="none" output="a"/>
			<when state="aigu" output="á"/>
			<when state="aigucedille" output="ą́"/>
			<when state="barre" output="ⱥ"/>
			<when state="breve" output="ă"/>
			<when state="breveinverse" output="ȃ"/>
			<when state="calligraphique" next="calligraphique" output="𝓪"/>
			<when state="caron" output="ǎ"/>
			<when state="cercle" output="ⓐ"/>
			<when state="cir+" next="cir+" output="ᵃ"/>
			<when state="cir-" next="cir-" output="ₐ"/>
			<when state="circonflexe" output="â"/>
			<when state="circonflexeaigu" output="ấ"/>
			<when state="circonflexecrochef" output="ẩ"/>
			<when state="circonflexegrave" output="ầ"/>
			<when state="circonflexepoint" output="ậ"/>
			<when state="circonflexesouscrit" output="a̭"/>
			<when state="circonflexetilde" output="ẫ"/>
			<when state="corne" output="ả"/>
			<when state="crochef" output="ả"/>
			<when state="cyril" output="а" next="cyril"/>
			<when state="doubleaigu" output="a̋"/>
			<when state="doublegrave" output="ȁ"/>
			<when state="doubletrait" output="𝔸"/>
			<when state="exposant" output="ᵃ"/>
			<when state="fleche" output="↞"/>
			<when state="gotiques" next="gotiques" output="𝔞"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖆"/>
			<when state="gras" next="gras" output="𝐚"/>
			<when state="grasitalique" output="𝒂"/>
			<when state="grave" output="à"/>
			<when state="grec" output="α"/>
			<when state="grec2" next="grec2" output="α"/>
			<when state="grecaigu" next="grec2" output="ά"/>
			<when state="hameçon" output="a˞"/>
			<when state="indices" output="ₐ"/>
			<when state="italique" output="𝑎"/>
			<when state="latin" output="ɑ"/>
			<when state="latinexposant" output="ᵅ"/>
			<when state="macron" output="ā"/>
			<when state="macronpoint" output="ǡ"/>
			<when state="macronsouscrit" output="a̱"/>
			<when state="monnaie" output="؋"/>
			<when state="noir" next="noir" output="&#x1F170;&#xFE0E;"/>
			<when state="pointsouscrit" output="ạ"/>
			<when state="pointsuscrit" output="ȧ"/>
			<when state="rond" output="å"/>
			<when state="science" output="∀"/>
			<when state="scriptes" next="scriptes" output="𝒶"/>
			<when state="space" output=" ‣ "/>
			<when state="tilde" output="ã"/>
			<when state="tildeinscrit" output="a̰"/>
			<when state="trema" output="ä"/>
			<when state="tremamacron" output="ǟ"/>
			<when state="truc" output="-à‑"/>
			<when state="typewriter" next="typewriter" output="𝚊"/>
			<when state="virgule" output="ą"/>
		</action>
		<action id="A">
			<when state="none" output="A"/>
			<when state="aigu" output="Á"/>
			<when state="aigucedille" output="Ą́"/>
			<when state="barre" output="Ⱥ"/>
			<when state="breve" output="Ă"/>
			<when state="breveinverse" output="Ȃ"/>
			<when state="calligraphique" next="calligraphique" output="𝓐"/>
			<when state="caron" output="Ǎ"/>
			<when state="cercle" output="Ⓐ"/>
			<when state="cir+" next="cir+" output="ᴬ"/>
			<when state="cir-" next="cir-" output="ᴀ"/>
			<when state="circonflexe" output="Â"/>
			<when state="circonflexeaigu" output="Ấ"/>
			<when state="circonflexecrochef" output="Ẩ"/>
			<when state="circonflexegrave" output="Ầ"/>
			<when state="circonflexepoint" output="Ậ"/>
			<when state="circonflexesouscrit" output="A̭"/>
			<when state="circonflexetilde" output="Ẫ"/>
			<when state="corne" output="Ả"/>
			<when state="crochef" output="Ả"/>
			<when state="cyril" output="А" next="cyril"/>
			<when state="doubleaigu" output="A̋"/>
			<when state="doublegrave" output="Ȁ"/>
			<when state="doubletrait" output="𝕒"/>
			<when state="exposant" output="ᴬ"/>
			<when state="gotiques" next="gotiques" output="𝔄"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕬"/>
			<when state="gras" next="gras" output="𝐀"/>
			<when state="grasitalique" output="𝑨"/>
			<when state="grave" output="À"/>
			<when state="grec" output="Α"/>
			<when state="grec2" next="grec2" output="Α"/>
			<when state="grecaigu" next="grec2" output="Ά"/>
			<when state="indices" output="ᴀ"/>
			<when state="italique" output="𝐴"/>
			<when state="latin" output="Ɑ"/>
			<when state="macron" output="Ā"/>
			<when state="macronpoint" output="Ǡ"/>
			<when state="macronsouscrit" output="A̱"/>
			<when state="monnaie" output="₳"/>
			<when state="pointsouscrit" output="Ạ"/>
			<when state="pointsuscrit" output="Ȧ"/>
			<when state="rond" output="Å"/>
			<when state="science" output="∡"/>
			<when state="scriptes" next="scriptes" output="𝒜"/>
			<when state="tilde" output="Ã"/>
			<when state="tildeinscrit" output="A̰"/>
			<when state="trema" output="Ä"/>
			<when state="tremamacron" output="Ǟ"/>
			<when state="truc" output="-À‑"/>
			<when state="typewriter" next="typewriter" output="𝙰"/>
			<when state="virgule" output="Ą"/>
		</action>
		<action id="æ">
			<when state="none" output="æ"/>
			<when state="aigu" output="ǽ"/>
			<when state="cercle" output="&#x1F170;&#xFE0E;"/>
			<when state="cir+" next="cir+" output="ᵅ"/>
			<when state="cir-" next="cir-" output="ᴁ"/>
			<when state="circonflexe" output="α"/>
			<when state="cyril" output="ӕ" next="cyril"/>
			<when state="exposant" output="ª"/>
			<when state="fleche" output="⇪"/>
			<when state="grec" output="ϡ"/>
			<when state="grec2" output="ϡ" next="grec2"/>
			<when state="hameçon" output="ɑ˞"/>
			<when state="indices" output="ᴁ"/>
			<when state="latin" output="ꜣ"/>
			<when state="latinexposant" output="ᵆ"/>
			<when state="macron" output="ǣ"/>
			<when state="noir" next="typewriter"/>
			<when state="rond" output="ḁ"/>
			<when state="science" next="typewriter"/>
			<when state="space" output=" ▻ "/>
			<when state="tilde" output="ɑ̃"/>
			<when state="trema" output="ä"/>
			<when state="typewriter" next="noir"/>
		</action>
		<action id="Æ">
			<when state="none" output="Æ"/>
			<when state="aigu" output="Ǽ"/>
			<when state="cir+" next="cir+" output="ᴭ"/>
			<when state="cir-" next="cir-" output="ᴁ"/>
			<when state="cyril" output="Ӕ" next="cyril"/>
			<when state="exposant" output="ᴭ"/>
			<when state="grec" output="Ϡ"/>
			<when state="grec2" output="Ϡ" next="grec2"/>
			<when state="indices" output="ᴁ"/>
			<when state="latin" output="Ꜣ"/>
			<when state="macron" output="Ǣ"/>
			<when state="rond" output="Ḁ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="à">
			<when state="none" output="à"/>
			<when state="aigu" output="ă"/>
			<when state="breve" output="ằ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="grave"/>
			<when state="cyril" output="я" next="cyril"/>
			<when state="doubleaigu" next="doublegrave"/>
			<when state="doublegrave" output="\`\`\`"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="↶"/>
			<when state="gras" next="gras" output="𝐚̀"/>
			<when state="grave" next="doublegrave"/>
			<when state="grec2" output=""/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ɐ"/>
			<when state="latinexposant" output="ᵄ"/>
			<when state="noir" next="noir" output="🅰︎̀"/>
			<when state="science" output="≤"/>
			<when state="science_barre" output="≰"/>
			<when state="space" output=" ↪&#xFE0E; "/>
			<when state="tilde" output="ɑ̃"/>
			<when state="trema" output="å"/>
			<when state="typewriter" next="typewriter" output="𝚊̀"/>
		</action>
		<action id="À">
			<when state="none" output="À"/>
			<when state="aigu" output="Ă"/>
			<when state="breve" output="Ằ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="grave"/>
			<when state="cyril" output="Я" next="cyril"/>
			<when state="doubleaigu" next="doublegrave"/>
			<when state="doublegrave" output="\`\`\`"/>
			<when state="exposant" next="exposant"/>
			<when state="gras" next="gras" output="𝐀̀"/>
			<when state="grave" next="doublegrave"/>
			<when state="grec2" output=""/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ɒ"/>
			<when state="latinexposant" output="ᶛ"/>
			<when state="science" output="&#x2266;"/>
			<when state="science_barre" output="≨"/>
			<when state="trema" output="Å"/>
			<when state="typewriter" next="typewriter" output="𝙰̀"/>
		</action>
		<action id="inferieur">
			<when state="none" output="&#x003C;"/>
			<when state="barre" output="≮"/>
			<when state="cir+" next="cir+" output="&#x003C;"/>
			<when state="cir-" next="cir-" output="&#x003C;"/>
			<when state="circonflexe" output="ầ"/>
			<when state="cyril" output="₽" next="cyril"/>
			<when state="exposant" output="&#x003C;"/>
			<when state="fleche" output="↹"/>
			<when state="grec2" next="grec2" output="&#x003C;"/>
			<when state="indices" output="&#x003C;"/>
			<when state="latin" output="ꜥ"/>
			<when state="pointsuscrit" output="⋖"/>
			<when state="science" output="&#x226A;"/>
			<when state="space" output=" ➺ "/>
			<when state="tilde" output="≲"/>
			<when state="tildebarre" output="≴"/>
		</action>
		<action id="⩽">
			<when state="none" output="⩽"/>
			<when state="cir+" next="cir+" output="⩽"/>
			<when state="cir-" next="cir-" output="⩽"/>
			<when state="cyril" output="₴" next="cyril"/>
			<when state="exposant" output="⩽"/>
			<when state="grec2" next="grec2" output="⩽"/>
			<when state="indices" output="⩽"/>
			<when state="latin" output="Ꜥ"/>
			<when state="pointsuscrit" output="⩿"/>
			<when state="science" output="&#x22D8;"/>
			<when state="tilde" output="≴"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="b">
			<when state="none" output="b"/>
			<when state="barre" output="␢"/>
			<when state="calligraphique" next="calligraphique" output="𝓫"/>
			<when state="cercle" output="ⓑ"/>
			<when state="cir+" next="cir+" output="ᵇ"/>
			<when state="cir-" next="cir-" output="ᵦ"/>
			<when state="circonflexe" next="tilde"/>
			<when state="crosse" output="ɓ"/>
			<when state="cyril" output="б" next="cyril"/>
			<when state="doubletrait" output="𝔹"/>
			<when state="exposant" output="ᵇ"/>
			<when state="fleche" output="↟"/>
			<when state="gotiques" next="gotiques" output="𝔟"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖇"/>
			<when state="gras" next="gras" output="𝐛"/>
			<when state="grasitalique" output="𝒃"/>
			<when state="grec" output="β"/>
			<when state="grec2" next="grec2" output="β"/>
			<when state="indices" output="ᵦ"/>
			<when state="italique" output="𝑏"/>
			<when state="latin" output="ꞵ"/>
			<when state="latinexposant" output="ᵝ"/>
			<when state="macronsouscrit" output="ḇ"/>
			<when state="monnaie" output="₿"/>
			<when state="noir" next="noir" output="&#x1F171;&#xFE0E;"/>
			<when state="pointsouscrit" output="ḅ"/>
			<when state="pointsuscrit" output="ḃ"/>
			<when state="raye" output="ƀ"/>
			<when state="rond" output="b̥"/>
			<when state="science" output="⋔"/>
			<when state="scriptes" next="scriptes" output="𝒷"/>
			<when state="space" output=" ➢ "/>
			<when state="tilde" output="~~"/>
			<when state="tildeinscrit" output="ᵬ"/>
			<when state="trema" output="ů"/>
			<when state="truc" output="❖"/>
			<when state="typewriter" next="typewriter" output="𝚋"/>
			<when state="virgule" output="±"/>
		</action>
		<action id="B">
			<when state="none" output="B"/>
			<when state="barre" output="␢"/>
			<when state="calligraphique" next="calligraphique" output="𝓑"/>
			<when state="cercle" output="Ⓑ"/>
			<when state="cir+" next="cir+" output="ᴮ"/>
			<when state="cir-" next="cir-" output="ʙ"/>
			<when state="circonflexe" next="tilde"/>
			<when state="crosse" output="Ɓ"/>
			<when state="cyril" output="Б" next="cyril"/>
			<when state="doubletrait" output="𝕓"/>
			<when state="exposant" output="ᴮ"/>
			<when state="gotiques" next="gotiques" output="𝔅"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕭"/>
			<when state="gras" next="gras" output="𝐁"/>
			<when state="grasitalique" output="𝑩"/>
			<when state="grec" output="Β"/>
			<when state="grec2" next="grec2" output="Β"/>
			<when state="indices" output="ʙ"/>
			<when state="italique" output="𝐵"/>
			<when state="latin" output="Ꞵ"/>
			<when state="macronsouscrit" output="Ḇ"/>
			<when state="monnaie" output="฿"/>
			<when state="pointsouscrit" output="Ḅ"/>
			<when state="pointsuscrit" output="Ḃ"/>
			<when state="raye" output="Ƀ"/>
			<when state="science" output="ℶ"/>
			<when state="scriptes" next="scriptes" output="ℬ"/>
			<when state="tilde" output="~~"/>
			<when state="trema" output="Ů"/>
			<when state="typewriter" next="typewriter" output="𝙱"/>
		</action>
		<action id="alt-17">
			<when state="none" output="—"/>
			<when state="cercle" output="&#x1F171;&#xFE0E;"/>
			<when state="cir+" next="cir+" output="ᵝ"/>
			<when state="cir-" next="cir-" output="ᵦ"/>
			<when state="cyril" output="—" next="cyril"/>
			<when state="exposant" output="ᵝ"/>
			<when state="fleche" output="⥅"/>
			<when state="grec2" next="grec2" output="—"/>
			<when state="indices" output="ᵦ"/>
			<when state="latin" output="ɞ"/>
			<when state="science" output="≀"/>
			<when state="space" output=" ➤ "/>
		</action>
		<action id="shalt-b">
			<when state="none" output="❏"/>
			<when state="cyril" output="❏" next="cyril"/>
			<when state="latin" output="ʙ"/>
		</action>
		<action id="cap-shalt-b">
			<when state="none" output="❍"/>
			<when state="cyril" output="❍" next="cyril"/>
			<when state="latin" output="ʙ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="c">
			<when state="none" output="c"/>
			<when state="aigu" output="ć"/>
			<when state="aigucedille" output="ḉ"/>
			<when state="barre" output="ȼ"/>
			<when state="calligraphique" next="calligraphique" output="𝓬"/>
			<when state="caron" output="č"/>
			<when state="cercle" output="ⓒ"/>
			<when state="cir+" next="cir+" output="ᶜ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ĉ"/>
			<when state="crosse" output="ƈ"/>
			<when state="cyril" output="к" next="cyril"/>
			<when state="doubletrait" output="ℂ"/>
			<when state="exposant" output="ᶜ"/>
			<when state="fleche" output="⇍"/>
			<when state="gotiques" next="gotiques" output="𝔠"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖈"/>
			<when state="gras" next="gras" output="𝐜"/>
			<when state="grasitalique" output="𝒄"/>
			<when state="grec" output="κ"/>
			<when state="grec2" next="grec2" output="κ"/>
			<when state="hameçon" output="ꞔ"/>
			<when state="indices" next="indices"/>
			<when state="italique" output="𝑐"/>
			<when state="latin" output="θ"/>
			<when state="latinexposant" output="ᶿ"/>
			<when state="monnaie" output="¢"/>
			<when state="noir" next="noir" output="🅲"/>
			<when state="pointsuscrit" output="ċ"/>
			<when state="raye" output="ꞓ"/>
			<when state="rond" output="℃"/>
			<when state="science" output="℃"/>
			<when state="scriptes" next="scriptes" output="𝒸"/>
			<when state="trema" next="virgule"/>
			<when state="truc" output="🙁"/>
			<when state="typewriter" next="typewriter" output="𝚌"/>
			<when state="virgule" output="ç"/>
		</action>
		<action id="C">
			<when state="none" output="C"/>
			<when state="aigu" output="Ć"/>
			<when state="aigucedille" output="Ḉ"/>
			<when state="barre" output="Ȼ"/>
			<when state="calligraphique" next="calligraphique" output="𝓒"/>
			<when state="caron" output="Č"/>
			<when state="cercle" output="Ⓒ"/>
			<when state="cir+" next="cir+" output="ꟲ"/>
			<when state="cir-" next="cir-" output="ᴄ"/>
			<when state="circonflexe" output="Ĉ"/>
			<when state="crosse" output="Ƈ"/>
			<when state="cyril" output="К" next="cyril"/>
			<when state="doubletrait" output="𝕔"/>
			<when state="exposant" output="ꟲ"/>
			<when state="gotiques" next="gotiques" output="ℭ"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕮"/>
			<when state="gras" next="gras" output="𝐂"/>
			<when state="grasitalique" output="𝑪"/>
			<when state="grec" output="Κ"/>
			<when state="grec2" next="grec2" output="Κ"/>
			<when state="hameçon" output="Ꞔ"/>
			<when state="indices" output="ᴄ"/>
			<when state="italique" output="𝐶"/>
			<when state="latin" output="ϴ"/>
			<when state="monnaie" output="₵"/>
			<when state="pointsuscrit" output="Ċ"/>
			<when state="raye" output="Ꞓ"/>
			<when state="rond" output="℃"/>
			<when state="science" output="∁"/>
			<when state="scriptes" next="scriptes" output="𝒞"/>
			<when state="trema" next="virgule"/>
			<when state="typewriter" next="typewriter" output="𝙲"/>
			<when state="virgule" output="Ç"/>
		</action>
		<action id="virgule">
			<when state="none" next="virgule"/>
			<when state="aigu" next="aigucedille"/>
			<when state="aigucedille" next="aigu"/>
			<when state="barre" next="virgule"/>
			<when state="breve" output="ḝ"/>
			<when state="calligraphique" next="scriptes"/>
			<when state="caron" next="virgule"/>
			<when state="cercle" output="🅲"/>
			<when state="cir+" next="virgule"/>
			<when state="cir-" next="virgule"/>
			<when state="circonflexe" next="virgule"/>
			<when state="corne" next="virgule"/>
			<when state="cyril" output="ќ" next="cyril"/>
			<when state="exposant" next="virgule"/>
			<when state="fleche" output="⇙"/>
			<when state="grave" next="virgule"/>
			<when state="grec" output="ϰ"/>
			<when state="indices" next="virgule"/>
			<when state="latin" output="&#x0255;"/>
			<when state="macron" output="ǭ"/>
			<when state="monnaie" output="₢"/>
			<when state="pointsuscrit" next="virgule"/>
			<when state="raye" next="virgule"/>
			<when state="rond" next="virgule"/>
			<when state="science" next="scriptes"/>
			<when state="scriptes" next="calligraphique"/>
			<when state="tilde" next="virgule"/>
			<when state="trema" next="virgule"/>
			<when state="virgule" output="Ç"/>
		</action>
		<action id="shalt-c">
			<when state="none" output="♠️"/>
			<when state="breve" output="Ḝ"/>
			<when state="cyril" output="Ќ" next="cyril"/>
			<when state="macron" output="Ǭ"/>
			<when state="monnaie" output="₡"/>
			<when state="virgule" output="Ç"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="d">
			<when state="none" output="d"/>
			<when state="barre" output="đ"/>
			<when state="calligraphique" next="calligraphique" output="𝓭"/>
			<when state="caron" output="ď"/>
			<when state="cercle" output="ⓓ"/>
			<when state="cir+" next="cir+" output="ᵈ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="{"/>
			<when state="circonflexesouscrit" output="ḓ"/>
			<when state="crosse" output="ɗ"/>
			<when state="cyril" output="д" next="cyril"/>
			<when state="doubletrait" output="𝔻"/>
			<when state="exposant" output="ᵈ"/>
			<when state="fleche" output="⟵"/>
			<when state="gotiques" next="gotiques" output="𝔡"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖉"/>
			<when state="gras" next="gras" output="𝐝"/>
			<when state="grasitalique" output="𝒅"/>
			<when state="grec" output="δ"/>
			<when state="grec2" next="grec2" output="δ"/>
			<when state="hameçon" output="ɖ"/>
			<when state="italique" output="𝑑"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ð"/>
			<when state="latinexposant" output="ᶞ"/>
			<when state="macronsouscrit" output="ḏ"/>
			<when state="monnaie" output="₫"/>
			<when state="noir" next="noir" output="🅳"/>
			<when state="pointsouscrit" output="ḍ"/>
			<when state="pointsuscrit" output="ḋ"/>
			<when state="raye" output="đ"/>
			<when state="rond" output="d̥"/>
			<when state="science" output="∂"/>
			<when state="scriptes" next="scriptes" output="𝒹"/>
			<when state="tildeinscrit" output="ᵭ"/>
			<when state="trema" output="ð"/>
			<when state="truc" output="🤨"/>
			<when state="typewriter" next="typewriter" output="𝚍"/>
			<when state="virgule" output="ḑ"/>
		</action>
		<action id="D">
			<when state="none" output="D"/>
			<when state="barre" output="Đ"/>
			<when state="calligraphique" next="calligraphique" output="𝓓"/>
			<when state="caron" output="Ď"/>
			<when state="cercle" output="Ⓓ"/>
			<when state="cir+" next="cir+" output="ᴰ"/>
			<when state="cir-" next="cir-" output="ᴅ"/>
			<when state="circonflexe" output="{"/>
			<when state="circonflexesouscrit" output="Ḓ"/>
			<when state="crosse" output="Ɗ"/>
			<when state="cyril" output="Д" next="cyril"/>
			<when state="doubletrait" output="𝕕"/>
			<when state="exposant" output="ᴰ"/>
			<when state="gotiques" next="gotiques" output="𝔇"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕯"/>
			<when state="gras" next="gras" output="𝐃"/>
			<when state="grasitalique" output="𝑫"/>
			<when state="grec" output="Δ"/>
			<when state="grec2" next="grec2" output="Δ"/>
			<when state="hameçon" output="Ɖ"/>
			<when state="indices" output="ᴅ"/>
			<when state="italique" output="𝐷"/>
			<when state="latin" output="Ð"/>
			<when state="macronsouscrit" output="Ḏ"/>
			<when state="monnaie" output="₯"/>
			<when state="pointsouscrit" output="Ḍ"/>
			<when state="pointsuscrit" output="Ḋ"/>
			<when state="raye" output="Đ"/>
			<when state="science" output="∆"/>
			<when state="scriptes" next="scriptes" output="𝒟"/>
			<when state="trema" output="Ð"/>
			<when state="typewriter" next="typewriter" output="𝙳"/>
			<when state="virgule" output="Ḑ"/>
		</action>
		<action id="alt-32">
			<when state="none" output="{"/>
			<when state="cercle" output="🅳"/>
			<when state="cir+" next="cir+" output="ᵟ"/>
			<when state="cir-" next="cir-"/>
			<when state="cyril" output="ђ" next="cyril"/>
			<when state="exposant" output="ᵟ"/>
			<when state="fleche" output="⇖"/>
			<when state="gras" output="𝛁"/>
			<when state="grasitalique" output="𝜵"/>
			<when state="grec2" next="grec2" output="{"/>
			<when state="italique" output="𝛻"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="̩"/>
			<when state="latinexposant" output="ᵟ"/>
			<when state="science" output="∇"/>
		</action>
		<action id="shalt-d">
			<when state="none" output="†"/>
			<when state="cyril" output="Ђ" next="cyril"/>
			<when state="latin" output="̯"/>
			<when state="science" output="⊲"/>
			<when state="science_barre" output="⋪"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="e">
			<when state="none" output="e"/>
			<when state="aigu" output="é"/>
			<when state="aigucedille" output="ę́"/>
			<when state="aigumacron" output="ḗ"/>
			<when state="barre" output="ɇ"/>
			<when state="breve" output="ĕ"/>
			<when state="breveinverse" output="ȇ"/>
			<when state="calligraphique" next="calligraphique" output="𝓮"/>
			<when state="caron" output="ě"/>
			<when state="cercle" output="ⓔ"/>
			<when state="cir+" next="cir+" output="ᵉ"/>
			<when state="cir-" next="cir-" output="ₑ"/>
			<when state="circonflexe" output="ê"/>
			<when state="circonflexeaigu" output="ế"/>
			<when state="circonflexecrochef" output="ể"/>
			<when state="circonflexegrave" output="ề"/>
			<when state="circonflexepoint" output="ệ"/>
			<when state="circonflexesouscrit" output="ḙ"/>
			<when state="circonflexetilde" output="ễ"/>
			<when state="corne" output="ẻ"/>
			<when state="crochef" output="ẻ"/>
			<when state="cyril" output="е" next="cyril"/>
			<when state="doubleaigu" output="e̋"/>
			<when state="doublegrave" output="ȅ"/>
			<when state="doubletrait" output="𝔼"/>
			<when state="exposant" output="ᵉ"/>
			<when state="fleche" output="↔&#xFE0E;"/>
			<when state="gotiques" next="gotiques" output="𝔢"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖊"/>
			<when state="gras" next="gras" output="𝐞"/>
			<when state="grasitalique" output="𝒆"/>
			<when state="grave" output="è"/>
			<when state="gravemacron" output="ḕ"/>
			<when state="grec" output="ε"/>
			<when state="grec2" next="grec2" output="ε"/>
			<when state="grecaigu" next="grec2" output="έ"/>
			<when state="hameçon" output="e˞"/>
			<when state="indices" output="ₑ"/>
			<when state="italique" output="𝑒"/>
			<when state="latin" output="ə"/>
			<when state="latinexposant" output="ᵊ"/>
			<when state="macron" output="ē"/>
			<when state="macronsouscrit" output="e̱"/>
			<when state="monnaie" output="₠"/>
			<when state="noir" next="noir" output="🅴"/>
			<when state="pointsouscrit" output="ẹ"/>
			<when state="pointsuscrit" output="ė"/>
			<when state="rond" output="e̊"/>
			<when state="science" output="∈"/>
			<when state="science_barre" output="∉"/>
			<when state="scriptes" next="scriptes" output="ℯ"/>
			<when state="space" output=" ▪ "/>
			<when state="tilde" output="ẽ"/>
			<when state="tildeinscrit" output="ḛ"/>
			<when state="trema" output="ë"/>
			<when state="truc" output="⬇️"/>
			<when state="typewriter" next="typewriter" output="𝚎"/>
			<when state="virgule" output="ę"/>
		</action>
		<action id="E">
			<when state="none" output="E"/>
			<when state="aigu" output="É"/>
			<when state="aigucedille" output="Ę́"/>
			<when state="aigumacron" output="Ḗ"/>
			<when state="barre" output="Ɇ"/>
			<when state="breve" output="Ĕ"/>
			<when state="breveinverse" output="Ȇ"/>
			<when state="calligraphique" next="calligraphique" output="𝓔"/>
			<when state="caron" output="Ě"/>
			<when state="cercle" output="Ⓔ"/>
			<when state="cir+" next="cir+" output="ᴱ"/>
			<when state="cir-" next="cir-" output="ᴇ"/>
			<when state="circonflexe" output="Ê"/>
			<when state="circonflexeaigu" output="Ế"/>
			<when state="circonflexecrochef" output="Ể"/>
			<when state="circonflexegrave" output="Ề"/>
			<when state="circonflexepoint" output="Ệ"/>
			<when state="circonflexesouscrit" output="Ḙ"/>
			<when state="circonflexetilde" output="Ễ"/>
			<when state="corne" output="Ẻ"/>
			<when state="crochef" output="Ẻ"/>
			<when state="cyril" output="Е" next="cyril"/>
			<when state="doubleaigu" output="E̋"/>
			<when state="doublegrave" output="Ȅ"/>
			<when state="doubletrait" output="𝕖"/>
			<when state="exposant" output="ᴱ"/>
			<when state="fleche" output="↕&#xFE0E;"/>
			<when state="gotiques" next="gotiques" output="𝔈"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕰"/>
			<when state="gras" next="gras" output="𝐄"/>
			<when state="grasitalique" output="𝑬"/>
			<when state="grave" output="È"/>
			<when state="gravemacron" output="Ḕ"/>
			<when state="grec" output="Ε"/>
			<when state="grec2" next="grec2" output="Ε"/>
			<when state="grecaigu" next="grec2" output="Έ"/>
			<when state="indices" output="ᴇ"/>
			<when state="italique" output="𝐸"/>
			<when state="latin" output="Ə"/>
			<when state="latinexposant" output="ᴲ"/>
			<when state="macron" output="Ē"/>
			<when state="macronsouscrit" output="E̱"/>
			<when state="pointsouscrit" output="Ẹ"/>
			<when state="pointsuscrit" output="Ė"/>
			<when state="rond" output="E̊"/>
			<when state="science" output="⊆"/>
			<when state="science_barre" output="⊊"/>
			<when state="scriptes" next="scriptes" output="ℰ"/>
			<when state="tilde" output="Ẽ"/>
			<when state="tildeinscrit" output="Ḛ"/>
			<when state="trema" output="Ë"/>
			<when state="truc" output="🠛"/>
			<when state="typewriter" next="typewriter" output="𝙴"/>
			<when state="virgule" output="Ę"/>
		</action>
		<action id="exposant">
			<when state="none" next="exposant"/>
			<when state="aigu" next="exposant"/>
			<when state="barre" next="cir+" output="\\"/>
			<when state="breve" next="exposant"/>
			<when state="caron" next="exposant"/>
			<when state="cercle" output="🅴"/>
			<when state="cir+" next="cir+" output="ᵋ"/>
			<when state="cir-" next="cir+"/>
			<when state="circonflexe" next="exposant"/>
			<when state="corne" next="exposant"/>
			<when state="crochef" next="exposant"/>
			<when state="crosse" next="latinexposant"/>
			<when state="cyril" output="є" next="cyril"/>
			<when state="exposant" next="cir+"/>
			<when state="fleche" output="↔️"/>
			<when state="grave" next="exposant"/>
			<when state="grec" output="ϵ"/>
			<when state="hameçon" next="latinexposant"/>
			<when state="indices" next="exposant"/>
			<when state="latin" next="latinexposant"/>
			<when state="latinexposant" next="latin"/>
			<when state="macron" next="exposant"/>
			<when state="monnaie" next="exposant"/>
			<when state="pointsuscrit" next="exposant"/>
			<when state="raye" next="exposant"/>
			<when state="rond" next="exposant"/>
			<when state="science" output="⊂"/>
			<when state="science_barre" output="⊄"/>
			<when state="space" output=" ▫ "/>
			<when state="tilde" output="œ̃"/>
			<when state="trema" output="ë"/>
			<when state="truc" output="🠟"/>
			<when state="virgule" output="ȩ"/>
		</action>
		<action id="shalt-e">
			<when state="none" output="¶"/>
			<when state="cyril" output="Є" next="cyril"/>
			<when state="fleche" output="↕️"/>
            <when state="grec" output="϶"/>
			<when state="science" output="ℇ"/>
			<when state="virgule" output="Ȩ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="é">
			<when state="none" output="é"/>
			<when state="aigu" next="doubleaigu"/>
			<when state="aigucorne" next="corne"/>
			<when state="aigumacron" output="ḗ"/>
			<when state="aigutilde" next="tilde"/>
			<when state="aigutrema" next="trema"/>
			<when state="barre" output="ǿ"/>
			<when state="breve" output="ắ"/>
			<when state="caron" next="aigu"/>
			<when state="cir+" next="cir+" output="ᵋ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="aigu"/>
			<when state="circonflexeaigu" output="ế"/>
			<when state="corne" next="aigucorne"/>
			<when state="cyril" output="й" next="cyril"/>
			<when state="doubleaigu" output="‴"/>
			<when state="doublegrave" next="doubleaigu"/>
			<when state="exposant" output="ᵋ"/>
			<when state="fleche" output="⟼"/>
			<when state="gras" next="gras" output="𝐞́"/>
			<when state="grave" output="ĕ"/>
			<when state="grec" next="grecaigu"/>
			<when state="grec2" next="grecaigu"/>
			<when state="grecaigu" next="grec2"/>
			<when state="grectrema" next="grectremaaigu"/>
			<when state="grectremaaigu" next="grectrema"/>
			<when state="hameçon" output="ɛ˞"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ɛ"/>
			<when state="latinexposant" output="ᵋ"/>
			<when state="macron" output="ḗ"/>
			<when state="noir" next="noir" output="🅴́"/>
			<when state="pointsouscrit" output="ẹ́"/>
			<when state="pointsuscrit" output="ẹ́"/>
			<when state="rond" output="ǻ"/>
			<when state="science" output="∧"/>
			<when state="science_barre" output="⊼"/>
			<when state="space" output=" — "/>
			<when state="tilde" output="ɛ̃"/>
			<when state="trema" output="ŭ"/>
			<when state="truc" output="👌🏻"/>
			<when state="typewriter" next="typewriter" output="𝚎́"/>
			<when state="virgule" output="ę́"/>
		</action>
		<action id="É">
			<when state="none" output="É"/>
			<when state="aigu" next="doubleaigu"/>
			<when state="aigumacron" output="Ḗ"/>
			<when state="aigutrema" next="trema"/>
			<when state="barre" output="Ǿ"/>
			<when state="breve" output="Ắ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="aigu"/>
			<when state="circonflexeaigu" output="Ế"/>
			<when state="cyril" output="Й" next="cyril"/>
			<when state="doubleaigu" output="‴"/>
			<when state="doublegrave" next="doubleaigu"/>
			<when state="exposant" next="exposant"/>
			<when state="gras" next="gras" output="𝐄́"/>
			<when state="grave" output="Ĕ"/>
			<when state="grec" next="grectremaaigu"/>
			<when state="grec2" next="grectremaaigu"/>
			<when state="grecaigu" next="grectremaaigu"/>
			<when state="grectrema" next="grectremaaigu"/>
			<when state="grectremaaigu" next="grec2"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="Ɛ"/>
			<when state="macron" output="Ḗ"/>
			<when state="pointsouscrit" output="Ẹ́"/>
			<when state="pointsuscrit" output="Ẹ́"/>
			<when state="rond" output="Ǻ"/>
			<when state="science" output="⩑"/>
			<when state="tilde" output="Ɛ̃"/>
			<when state="trema" output="Ŭ"/>
			<when state="typewriter" next="typewriter" output="𝙴́"/>
			<when state="virgule" output="Ę́"/>
		</action>
		<action id="aigu">
			<when state="none" next="aigu"/>
			<when state="aigu" next="doubleaigu"/>
			<when state="aigucedille" next="virgule"/>
			<when state="aigucorne" next="corne"/>
			<when state="aigumacron" next="macron"/>
			<when state="aigutilde" next="tilde"/>
			<when state="aigutrema" next="trema"/>
			<when state="barre" next="aigu"/>
			<when state="breve" output="ắ"/>
			<when state="caron" next="aigu"/>
			<when state="cir+" next="aigu"/>
			<when state="cir-" next="aigu"/>
			<when state="circonflexe" next="circonflexeaigu"/>
			<when state="circonflexeaigu" next="circonflexe"/>
			<when state="corne" next="aigucorne"/>
			<when state="cyril" output="́" next="cyril"/>
			<when state="doubleaigu" next="aigu"/>
			<when state="doublegrave" next="doubleaigu"/>
			<when state="exposant" next="aigu"/>
			<when state="fleche" output="↗"/>
			<when state="grave" next="aigu"/>
			<when state="grec" next="grecaigu"/>
			<when state="grec2" next="grecaigu"/>
			<when state="grecaigu" next="grec2"/>
			<when state="grectrema" next="grectremaaigu"/>
			<when state="grectremaaigu" next="grectrema"/>
			<when state="hameçon" output="ɝ"/>
			<when state="indices" next="aigu"/>
			<when state="latin" output="ɜ"/>
			<when state="latinexposant" output="ᵌ"/>
			<when state="macron" next="aigumacron"/>
			<when state="monnaie" next="aigu"/>
			<when state="pointsouscrit" output="ọ́"/>
			<when state="pointsuscrit" output="ọ́"/>
			<when state="raye" next="aigu"/>
			<when state="rond" output="ǻ"/>
			<when state="science" output="⊼"/>
			<when state="space" output=" ✻ "/>
			<when state="tilde" next="aigutilde"/>
			<when state="trema" next="aigutrema"/>
			<when state="virgule" next="aigucedille"/>
		</action>
		<action id="sh-alt-15">
			<when state="none" next="cyril"/>
			<when state="breve" output="Ắ"/>
			<when state="cyril" next="cyril"/>
			<when state="grec" next="grectremaaigu"/>
			<when state="grec2" next="grectremaaigu"/>
			<when state="grecaigu" next="grectremaaigu"/>
			<when state="grectrema" next="grectremaaigu"/>
			<when state="grectremaaigu" next="grec2"/>
			<when state="latin" output="Ɜ"/>
			<when state="pointsouscrit" output="Ọ́"/>
			<when state="pointsuscrit" output="Ọ́"/>
			<when state="rond" output="Ǻ"/>
			<when state="trema" next="aigutrema"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="è">
			<when state="none" output="è"/>
			<when state="aigu" next="grave"/>
			<when state="barre" next="grave"/>
			<when state="breve" output="ằ"/>
			<when state="caron" next="grave"/>
			<when state="cercle" output="⦾"/>
			<when state="cir+" next="cir+" output="ᵊ"/>
			<when state="cir-" next="cir-" output="ₔ"/>
			<when state="circonflexe" output="&#x003C;"/>
			<when state="circonflexegrave" output="ề"/>
			<when state="corne" next="gravecorne"/>
			<when state="cyril" output="э" next="cyril"/>
			<when state="doubleaigu" next="doublegrave"/>
			<when state="doublegrave" output="\`\`\`"/>
			<when state="exposant" output="ᵊ"/>
			<when state="fleche" output="↓&#xFE0E;"/>
			<when state="gras" next="gras" output="𝐞̀"/>
			<when state="grave" next="doublegrave"/>
			<when state="gravecorne" next="corne"/>
			<when state="gravemacron" output="ḕ"/>
			<when state="grec" output="η"/>
			<when state="grec2" next="grec2" output="η"/>
			<when state="grecaigu" next="grec2" output="ή"/>
			<when state="hameçon" output="ɚ"/>
			<when state="indices" output="ₔ"/>
			<when state="latin" output="ǝ"/>
			<when state="macron" output="ḕ"/>
			<when state="noir" next="noir" output="🅴̀"/>
			<when state="pointsouscrit" output="ẹ̀"/>
			<when state="pointsuscrit" output="ẹ̀"/>
			<when state="rond" next="grave"/>
			<when state="science" output="⊥"/>
			<when state="space" output=" ❏ "/>
			<when state="tilde" output="ǝ̃"/>
			<when state="trema" output="œ"/>
			<when state="truc" output="aujourd’hui"/>
			<when state="typewriter" next="typewriter" output="𝚎̀"/>
		</action>
		<action id="È">
			<when state="none" output="È"/>
			<when state="aigu" next="grave"/>
			<when state="breve" output="Ằ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="&#x003C;/"/>
			<when state="circonflexegrave" output="Ề"/>
			<when state="cyril" output="Э" next="cyril"/>
			<when state="doubleaigu" next="doublegrave"/>
			<when state="doublegrave" output="\`\`\`"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="⇣"/>
			<when state="gras" next="gras" output="𝐄̀"/>
			<when state="grave" next="doublegrave"/>
			<when state="gravemacron" output="Ḕ"/>
			<when state="grec" output="Η"/>
			<when state="grec2" next="grec2" output="Η"/>
			<when state="grecaigu" next="grec2" output="Ή"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="Ǝ"/>
			<when state="pointsouscrit" output="Ẹ̀"/>
			<when state="pointsuscrit" output="Ẹ̀"/>
			<when state="macron" output="Ḕ"/>
			<when state="science" output="⊤"/>
			<when state="tilde" output="Ǝ̃"/>
			<when state="trema" output="Œ"/>
			<when state="truc" output="Aujourd’hui"/>
			<when state="typewriter" next="typewriter" output="𝙴̀"/>
		</action>
		<action id="grave">
			<when state="none" next="grave"/>
			<when state="aigu" next="grave"/>
			<when state="barre" next="grave"/>
			<when state="breve" output="ằ"/>
			<when state="caron" next="grave"/>
			<when state="cir+" next="grave"/>
			<when state="cir-" next="grave"/>
			<when state="circonflexe" next="circonflexegrave"/>
			<when state="circonflexegrave" next="circonflexe"/>
			<when state="corne" next="gravecorne"/>
			<when state="crosse" next="latin"/>
			<when state="cyril" output="̀" next="cyril"/>
			<when state="doubleaigu" next="doublegrave"/>
			<when state="doublegrave" next="grave"/>
			<when state="exposant" next="grave"/>
			<when state="fleche" output="⬇️"/>
			<when state="grave" next="doublegrave"/>
			<when state="gravecorne" next="corne"/>
			<when state="gravemacron" next="macron"/>
			<when state="grec" next="grave"/>
			<when state="hameçon" next="crosse"/>
			<when state="indices" next="grave"/>
			<when state="latin" next="crosse"/>
			<when state="latinexposant" next="crosse"/>
			<when state="macron" next="gravemacron"/>
			<when state="monnaie" next="grave"/>
			<when state="pointsouscrit" output="ọ̀"/>
			<when state="pointsuscrit" output="ọ̀"/>
			<when state="raye" next="grave"/>
			<when state="rond" next="grave"/>
			<when state="science" output="⋊"/>
			<when state="space" output=" ❍ "/>
			<when state="tilde" next="grave"/>
			<when state="trema" output="ǜ"/>
			<when state="virgule" output="ḝ"/>
		</action>
		<action id="sh-alt-53">
			<when state="none" output="⌘"/>
			<when state="breve" output="Ằ"/>
			<when state="cyril" output="⌘" next="cyril"/>
			<when state="fleche" output="🠛"/>
			<when state="pointsouscrit" output="Ọ̀"/>
			<when state="pointsuscrit" output="Ọ̀"/>
			<when state="science" output="⋈"/>
			<when state="trema" output="Ǜ"/>
			<when state="virgule" output="Ḝ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="ê">
			<when state="none" output="ê"/>
			<when state="aigu" output="ế"/>
			<when state="aigucedille" output="ę́"/>
			<when state="crochef" output="ể"/>
			<when state="grave" output="ề"/>
			<when state="pointsouscrit" output="ệ"/>
			<when state="tilde" output="ễ"/>
		</action>
		<action id="Ê">
			<when state="none" output="Ê"/>
			<when state="aigu" output="Ế"/>
			<when state="crochef" output="Ể"/>
			<when state="grave" output="Ề"/>
			<when state="pointsouscrit" output="Ệ"/>
			<when state="tilde" output="Ễ"/>
		</action>
		<action id="ø">
			<when state="none" output="ø"/>
			<when state="aigu" output="ǿ"/>
		</action>
		<action id="Ø">
			<when state="none" output="Ø"/>
			<when state="aigu" output="Ǿ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="f">
			<when state="none" output="f"/>
			<when state="calligraphique" next="calligraphique" output="𝓯"/>
			<when state="cercle" output="ⓕ"/>
			<when state="cir+" next="cir+" output="ᶠ"/>
			<when state="cir-" next="cir-" output="ᵩ"/>
			<when state="circonflexe" output="%"/>
			<when state="cyril" output="ф" next="cyril"/>
			<when state="doubletrait" output="𝔽"/>
			<when state="exposant" output="ᶠ"/>
			<when state="fleche" output="↬"/>
			<when state="gotiques" next="gotiques" output="𝔣"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖋"/>
			<when state="gras" next="gras" output="𝐟"/>
			<when state="grasitalique" output="𝒇"/>
			<when state="grec" output="φ"/>
			<when state="grec2" next="grec2" output="φ"/>
			<when state="hameçon" output="ƒ"/>
			<when state="indices" output="ᵩ"/>
			<when state="italique" output="𝑓"/>
			<when state="latin" output="ɸ"/>
			<when state="latinexposant" output="ᶲ"/>
			<when state="monnaie" output="ƒ"/>
			<when state="noir" next="noir" output="🅵"/>
			<when state="pointsuscrit" output="ḟ"/>
			<when state="raye" output="ꞙ"/>
			<when state="rond" output="℉"/>
			<when state="science" output="℉"/>
			<when state="scriptes" next="scriptes" output="𝒻"/>
			<when state="tildeinscrit" output="ᵮ"/>
			<when state="trema" output="§"/>
			<when state="truc" output="✦"/>
			<when state="typewriter" next="typewriter" output="𝚏"/>
			<when state="virgule" output="∓"/>
		</action>
		<action id="F">
			<when state="none" output="F"/>
			<when state="calligraphique" next="calligraphique" output="𝓕"/>
			<when state="cercle" output="Ⓕ"/>
			<when state="cir+" next="cir+" output="ꟳ"/>
			<when state="cir-" next="cir-" output="ꜰ"/>
			<when state="circonflexe" output="%"/>
			<when state="cyril" output="Ф" next="cyril"/>
			<when state="doubletrait" output="𝕗"/>
			<when state="exposant" output="ꟳ"/>
			<when state="gotiques" next="gotiques" output="𝔉"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕱"/>
			<when state="gras" next="gras" output="𝐅"/>
			<when state="grasitalique" output="𝑭"/>
			<when state="grec" output="Φ"/>
			<when state="grec2" next="grec2" output="Φ"/>
			<when state="hameçon" output="Ƒ"/>
			<when state="indices" output="ꜰ"/>
			<when state="italique" output="𝐹"/>
			<when state="latin" output="ɸ"/>
			<when state="monnaie" output="₣"/>
			<when state="pointsuscrit" output="Ḟ"/>
			<when state="raye" output="Ꞙ"/>
			<when state="rond" output="℉"/>
			<when state="scriptes" next="scriptes" output="ℱ"/>
			<when state="trema" output="§"/>
			<when state="typewriter" next="typewriter" output="𝙵"/>
		</action>
		<action id="alt-16">
			<when state="none" output="‘"/>
			<!-- Apostrophe gauche -->
			<when state="cercle" output="🅵"/>
			<when state="cir+" next="cir+" output="ᵠ"/>
			<when state="cir-" next="cir-" output="ᵩ"/>
			<when state="cyril" output="‘" next="cyril"/>
			<when state="exposant" output="ᵠ"/>
			<when state="fleche" output="⥮"/>
			<when state="gotiques" next="gotiquesgras"/>
			<when state="gotiquesgras" next="gotiques"/>
			<when state="grec" output="ϕ"/>
			<when state="grec2" next="grec2" output="‘"/>
			<when state="indices" output="ᵩ"/>
			<when state="latin" output="̼"/>
			<when state="latinexposant" output="ᵠ"/>
			<when state="science" next="gotiques"/>
		</action>
		<action id="shalt-f">
			<when state="none" output="✦"/>
			<when state="cyril" output="✦" next="cyril"/>
			<when state="latin" output="̰"/>
		</action>
		<action id="cap-shalt-f">
			<when state="none" output="❖"/>
			<when state="cyril" output="❖" next="cyril"/>
			<when state="latin" output="̰"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="g">
			<when state="none" output="g"/>
			<when state="aigu" output="ǵ"/>
			<when state="barre" output="ꞡ"/>
			<when state="breve" output="ğ"/>
			<when state="calligraphique" next="calligraphique" output="𝓰"/>
			<when state="caron" output="ǧ"/>
			<when state="cercle" output="ⓖ"/>
			<when state="cir+" next="cir+" output="ᵍ"/>
			<when state="cir-" next="cir-" output="ᵧ"/>
			<when state="circonflexe" output="ĝ"/>
			<when state="crosse" output="ɠ"/>
			<when state="cyril" output="г" next="cyril"/>
			<when state="doubletrait" output="𝔾"/>
			<when state="exposant" output="ᵍ"/>
			<when state="fleche" output="⇄"/>
			<when state="gotiques" next="gotiques" output="𝔤"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖌"/>
			<when state="gras" next="gras" output="𝐠"/>
			<when state="grasitalique" output="𝒈"/>
			<when state="grec" output="γ"/>
			<when state="grec2" next="grec2" output="γ"/>
			<when state="indices" output="ᵧ"/>
			<when state="italique" output="𝑔"/>
			<when state="latin" output="ɣ"/>
			<when state="latinexposant" output="ˠ"/>
			<when state="macron" output="ḡ"/>
			<when state="monnaie" output="₲"/>
			<when state="noir" next="noir" output="🅶"/>
			<when state="pointsuscrit" output="ġ"/>
			<when state="raye" output="ǥ"/>
			<when state="rond" output="g̊"/>
			<when state="science" output="∥"/>
			<when state="science_barre" output="∦"/>
			<when state="scriptes" next="scriptes" output="ℊ"/>
			<when state="trema" output="ğ"/>
			<when state="truc" output="✣"/>
			<when state="typewriter" next="typewriter" output="𝚐"/>
			<when state="virgule" output="ģ"/>
		</action>
		<action id="G">
			<when state="none" output="G"/>
			<when state="aigu" output="Ǵ"/>
			<when state="barre" output="Ꞡ"/>
			<when state="breve" output="Ğ"/>
			<when state="calligraphique" next="calligraphique" output="𝓖"/>
			<when state="caron" output="Ǧ"/>
			<when state="cercle" output="Ⓖ"/>
			<when state="cir+" next="cir+" output="ᴳ"/>
			<when state="cir-" next="cir-" output="ɢ"/>
			<when state="circonflexe" output="Ĝ"/>
			<when state="crosse" output="Ɠ"/>
			<when state="cyril" output="Г" next="cyril"/>
			<when state="doubletrait" output="𝕘"/>
			<when state="exposant" output="ᴳ"/>
			<when state="gotiques" next="gotiques" output="𝔊"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕲"/>
			<when state="gras" next="gras" output="𝐆"/>
			<when state="grasitalique" output="𝑮"/>
			<when state="grec" output="Γ"/>
			<when state="grec2" next="grec2" output="Γ"/>
			<when state="indices" output="ɢ"/>
			<when state="italique" output="𝐺"/>
			<when state="latin" output="Ɣ"/>
			<when state="macron" output="Ḡ"/>
			<when state="monnaie" output="₲"/>
			<when state="pointsuscrit" output="Ġ"/>
			<when state="raye" output="Ǥ"/>
			<when state="science" output="⦜"/>
			<when state="scriptes" next="scriptes" output="𝒢"/>
			<when state="trema" output="Ğ"/>
			<when state="typewriter" next="typewriter" output="𝙶"/>
			<when state="virgule" output="Ģ"/>
		</action>
		<action id="grec">
			<when state="none" next="grec"/>
			<when state="aigu" next="grecaigu"/>
			<when state="aigutrema" next="grectremaaigu"/>
			<when state="barre" next="grec"/>
			<when state="breve" next="grec"/>
			<when state="caron" next="grec"/>
			<when state="cercle" output="🅶"/>
			<when state="cir+" next="cir+" output="ᵞ"/>
			<when state="cir-" next="cir-" output="ᵧ"/>
			<when state="circonflexe" next="grec"/>
			<when state="corne" next="grec"/>
			<when state="cyril" output="ґ" next="cyril"/>
			<when state="doubletrait" output="ℾ"/>
			<when state="exposant" output="ᵞ"/>
			<when state="fleche" output="⇅"/>
			<when state="gras" next="gras"/>
			<when state="grave" next="grec"/>
			<when state="grec" next="grec2"/>
			<when state="grec2" next="grec"/>
			<when state="grecaigu" next="aigu"/>
			<when state="grectrema" next="trema"/>
			<when state="grectremaaigu" next="aigutrema"/>
			<when state="indices" output="ᵧ"/>
			<when state="latin" output="ɤ"/>
			<when state="latinexposant" output="ᵞ"/>
			<when state="macron" next="grec"/>
			<when state="monnaie" next="grec"/>
			<when state="pointsuscrit" next="grec"/>
			<when state="raye" next="grec"/>
			<when state="rond" next="grec"/>
			<when state="science" next="gras"/>
			<when state="tilde" next="grec"/>
			<when state="trema" next="grectrema"/>
			<when state="virgule" next="grec"/>
		</action>
		<action id="shalt-g">
			<when state="none" output="✣"/>
			<when state="cyril" output="Ґ" next="cyril"/>
			<when state="latin" output="ɢ"/>
			<when state="science" output="⟂"/>
		</action>
		<action id="cap-shalt-g">
			<when state="none" output="✥"/>
			<when state="cyril" output="Ґ" next="cyril"/>
			<when state="latin" output="ɢ"/>
			<when state="science" output="⟂"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="h">
			<when state="none" output="h"/>
			<when state="barre" output="ℏ"/>
			<when state="barrelatin" output="ʡ"/>
			<when state="breve" output="ḫ"/>
			<when state="breveinverse" output="ḫ"/>
			<when state="calligraphique" next="calligraphique" output="𝓱"/>
			<when state="caron" output="ȟ"/>
			<when state="cercle" output="ⓗ"/>
			<when state="cir+" next="cir+" output="ʰ"/>
			<when state="cir-" next="cir-" output="ₕ"/>
			<when state="circonflexe" output="ĥ"/>
			<when state="crosse" output="ɦ"/>
			<when state="cyril" output="ч" next="cyril"/>
			<when state="doubletrait" output="ℍ"/>
			<when state="exposant" output="ʰ"/>
			<when state="fleche" output="⇏"/>
			<when state="gotiques" next="gotiques" output="𝔥"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖍"/>
			<when state="gras" next="gras" output="𝐡"/>
			<when state="grasitalique" output="𝒉"/>
			<when state="grec" output="θ"/>
			<when state="grec2" next="grec2" output="θ"/>
			<when state="hameçon" output="ꜧ"/>
			<when state="indices" output="ₕ"/>
			<when state="italique" output="ℎ"/>
			<when state="latin" output="ʔ"/>
			<when state="latinexposant" output="ʱ"/>
			<when state="macronsouscrit" output="ẖ"/>
			<when state="monnaie" output="₴"/>
			<when state="noir" next="noir" output="🅷"/>
			<when state="pointsouscrit" output="ḥ"/>
			<when state="pointsuscrit" output="ḣ"/>
			<when state="raye" output="ħ"/>
			<when state="science" output="ℎ"/>
			<when state="science_barre" output="ℏ"/>
			<when state="scriptes" next="scriptes" output="𝒽"/>
			<when state="trema" output="ḧ"/>
			<when state="truc" output="🤣"/>
			<when state="typewriter" next="typewriter" output="𝚑"/>
			<when state="virgule" output="ḩ"/>
		</action>
		<action id="H">
			<when state="none" output="H"/>
			<when state="breve" output="Ḫ"/>
			<when state="breveinverse" output="Ḫ"/>
			<when state="calligraphique" next="calligraphique" output="𝓗"/>
			<when state="caron" output="Ȟ"/>
			<when state="cercle" output="Ⓗ"/>
			<when state="cir+" next="cir+" output="ᴴ"/>
			<when state="cir-" next="cir-" output="ʜ"/>
			<when state="circonflexe" output="Ĥ"/>
			<when state="crosse" output="Ɦ"/>
			<when state="cyril" output="Ч" next="cyril"/>
			<when state="doubletrait" output="𝕙"/>
			<when state="exposant" output="ᴴ"/>
			<when state="gotiques" next="gotiques" output="ℌ"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕳"/>
			<when state="gras" next="gras" output="𝐇"/>
			<when state="grasitalique" output="𝑯"/>
			<when state="grec" output="Θ"/>
			<when state="grec2" next="grec2" output="Θ"/>
			<when state="hameçon" output="Ꜧ"/>
			<when state="indices" output="ʜ"/>
			<when state="italique" output="𝐻"/>
			<when state="latin" output="ʜ"/>
			<when state="monnaie" output="₴"/>
			<when state="pointsouscrit" output="Ḥ"/>
			<when state="pointsuscrit" output="Ḣ"/>
			<when state="raye" output="Ħ"/>
			<when state="scriptes" next="scriptes" output="ℋ"/>
			<when state="trema" output="Ḧ"/>
			<when state="typewriter" next="typewriter" output="𝙷"/>
			<when state="virgule" output="Ḩ"/>
		</action>
		<action id="breve">
			<when state="none" next="breve"/>
			<when state="aigu" output="ắ"/>
			<when state="barre" next="breve"/>
			<when state="barrelatin" output="ʢ"/>
			<when state="breve" next="breveinverse"/>
			<when state="breveinverse" next="breve"/>
			<when state="caron" next="breve"/>
			<when state="cercle" output="🅷"/>
			<when state="cir+" next="cir+" output="ᶿ"/>
			<when state="cir-" next="breve"/>
			<when state="circonflexe" next="breve"/>
			<when state="corne" output="ẳ"/>
			<when state="crochef" output="ẳ"/>
			<when state="crosse" output="ɧ"/>
			<when state="cyril" output="̆" next="cyril"/>
			<when state="exposant" output="ᶿ"/>
			<when state="fleche" output="⇘"/>
			<when state="grave" output="ằ"/>
			<when state="grec" output="ϑ"/>
			<when state="hameçon" output="ɧ"/>
			<when state="indices" next="breve"/>
			<when state="latin" output="ʕ"/>
			<when state="latinexposant" output="ˤ"/>
			<when state="macron" next="breve"/>
			<when state="monnaie" next="breve"/>
			<when state="pointsouscrit" output="ặ"/>
			<when state="pointsuscrit" output="ặ"/>
			<when state="raye" next="breve"/>
			<when state="rond" next="breve"/>
			<when state="science" output="ℏ"/>
			<when state="tilde" output="ẵ"/>
			<when state="trema" next="breve"/>
			<when state="virgule" output="ḝ"/>
		</action>
		<action id="shalt-h">
			<when state="none" output="♦️"/>
			<when state="aigu" output="Ắ"/>
			<when state="corne" output="Ẳ"/>
			<when state="crochef" output="Ẳ"/>
			<when state="cyril" output="§" next="cyril"/>
			<when state="grave" output="Ằ"/>
			<when state="grec" output="ϴ"/>
			<when state="pointsouscrit" output="Ặ"/>
			<when state="pointsuscrit" output="Ặ"/>
			<when state="tilde" output="Ẵ"/>
			<when state="virgule" output="Ḝ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="i">
			<when state="none" output="i"/>
			<when state="aigu" output="í"/>
			<when state="aigucedille" output="į́"/>
			<when state="aigutrema" output="ḯ"/>
			<when state="barre" output="ɨ"/>
			<when state="barrelatin" output="ᵻ"/>
			<when state="breve" output="ĭ"/>
			<when state="breveinverse" output="ȋ"/>
			<when state="calligraphique" next="calligraphique" output="𝓲"/>
			<when state="caron" output="ǐ"/>
			<when state="cercle" output="ⓘ"/>
			<when state="cir+" next="cir+" output="ⁱ"/>
			<when state="cir-" next="cir-" output="ᵢ"/>
			<when state="circonflexe" output="î"/>
			<when state="circonflexesouscrit" output="i̭"/>
			<when state="corne" output="ỉ"/>
			<when state="crochef" output="ỉ"/>
			<when state="cyril" output="и" next="cyril"/>
			<when state="doubleaigu" output="ı̋"/>
			<when state="doublegrave" output="ȉ"/>
			<when state="doubletrait" output="𝕀"/>
			<when state="exposant" output="ⁱ"/>
			<when state="fleche" output="←&#xFE0E;"/>
			<when state="gotiques" next="gotiques" output="𝔦"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖎"/>
			<when state="gras" next="gras" output="𝐢"/>
			<when state="grasitalique" output="𝒊"/>
			<when state="grave" output="ì"/>
			<when state="grec" output="ι"/>
			<when state="grec2" next="grec2" output="ι"/>
			<when state="grecaigu" next="grec2" output="ί"/>
			<when state="grectrema" next="grec2" output="ϊ"/>
			<when state="grectremaaigu" next="grec2" output="ΐ"/>
			<when state="hameçon" output="i˞"/>
			<when state="indices" output="ᵢ"/>
			<when state="italique" output="𝑖"/>
			<when state="latin" output="ɪ"/>
			<when state="macron" output="ī"/>
			<when state="macronsouscrit" output="i̱"/>
			<when state="monnaie" output="﷼"/>
			<when state="noir" next="noir" output="🅸"/>
			<when state="pointsouscrit" output="ị"/>
			<when state="pointsuscrit" output="ı"/>
			<when state="raye" output="ɨ"/>
			<when state="rond" output="ı̊"/>
			<when state="science" output="∃"/>
			<when state="science_barre" output="∄"/>
			<when state="scriptes" next="scriptes" output="𝒾"/>
			<when state="space" output=" ◆ "/>
			<when state="tilde" output="ĩ"/>
			<when state="tildeinscrit" output="ḭ"/>
			<when state="trema" output="ï"/>
			<when state="truc" output="⬅&#xFE0F;"/>
			<when state="typewriter" next="typewriter" output="𝚒"/>
			<when state="virgule" output="į"/>
		</action>
		<action id="I">
			<when state="none" output="I"/>
			<when state="aigu" output="Í"/>
			<when state="aigucedille" output="Į́"/>
			<when state="aigutrema" output="Ḯ"/>
			<when state="barre" output="Ɨ"/>
			<when state="breve" output="Ĭ"/>
			<when state="breveinverse" output="Ȋ"/>
			<when state="calligraphique" next="calligraphique" output="𝓘"/>
			<when state="caron" output="Ǐ"/>
			<when state="cercle" output="Ⓘ"/>
			<when state="cir+" next="cir+" output="ᴵ"/>
			<when state="cir-" next="cir-" output="ɪ"/>
			<when state="circonflexe" output="Î"/>
			<when state="circonflexesouscrit" output="I̭"/>
			<when state="corne" output="Ỉ"/>
			<when state="crochef" output="Ỉ"/>
			<when state="cyril" output="И" next="cyril"/>
			<when state="doubleaigu" output="I̋"/>
			<when state="doublegrave" output="Ȉ"/>
			<when state="doubletrait" output="𝕚"/>
			<when state="exposant" output="ᴵ"/>
			<when state="fleche" output="⇠"/>
			<when state="gotiques" next="gotiques" output="ℑ"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕴"/>
			<when state="gras" next="gras" output="𝐈"/>
			<when state="grasitalique" output="𝑰"/>
			<when state="grave" output="Ì"/>
			<when state="grec" output="Ι"/>
			<when state="grec2" next="grec2" output="Ι"/>
			<when state="grecaigu" next="grec2" output="Ί"/>
			<when state="grectrema" next="grec2" output="Ϊ"/>
			<when state="indices" output="ɪ"/>
			<when state="italique" output="𝐼"/>
			<when state="latin" output="Ɪ"/>
			<when state="macron" output="Ī"/>
			<when state="macronsouscrit" output="I̱"/>
			<when state="monnaie" output="៛"/>
			<when state="pointsouscrit" output="Ị"/>
			<when state="pointsuscrit" output="İ"/>
			<when state="raye" output="Ɨ"/>
			<when state="rond" output="I̊"/>
            <when state="science" output="∄"/>
			<when state="scriptes" next="scriptes" output="ℐ"/>
			<when state="tilde" output="Ĩ"/>
			<when state="tildeinscrit" output="Ḭ"/>
			<when state="trema" output="Ï"/>
			<when state="truc" output="🠘"/>
			<when state="typewriter" next="typewriter" output="𝙸"/>
			<when state="virgule" output="Į"/>
		</action>
		<action id="indices">
			<when state="none" next="indices"/>
			<when state="aigu" next="indices"/>
			<when state="barre" next="cir-" output="⁄"/>
			<when state="barrelatin" output="ᵼ"/>
			<when state="breve" next="indices"/>
			<when state="caron" next="indices"/>
			<when state="cercle" output="🅸"/>
			<when state="cir+" next="cir-"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="indices"/>
			<when state="corne" next="indices"/>
			<when state="crochef" next="indices"/>
			<when state="cyril" output="і" next="cyril"/>
			<when state="exposant" next="indices"/>
			<when state="fleche" output="⬅️"/>
			<when state="grasitalique" next="italique"/>
			<when state="grave" next="indices"/>
			<when state="grec" next="indices"/>
			<when state="indices" next="cir-"/>
			<when state="italique" next="grasitalique"/>
			<when state="latin" output="ɩ"/>
			<when state="latinexposant" output="ᶥ"/>
			<when state="macron" next="indices"/>
			<when state="monnaie" next="indices"/>
			<when state="pointsuscrit" next="indices"/>
			<when state="raye" next="indices"/>
			<when state="rond" next="indices"/>
			<when state="science" next="italique"/>
			<when state="space" output=" ◇ "/>
			<when state="tilde" output="ɨ̃"/>
			<when state="trema" output="ï"/>
			<when state="truc" output="🠜"/>
			<when state="virgule" next="indices"/>
		</action>
		<action id="shalt-i">
			<when state="none" output="§"/>
			<when state="cyril" output="І" next="cyril"/>
			<when state="fleche" output="🠘"/>
			<when state="latin" output="Ɩ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="j">
			<when state="none" output="j"/>
			<when state="aigu" output="ı"/>
			<when state="calligraphique" next="calligraphique" output="𝓳"/>
			<when state="caron" output="ǰ"/>
			<when state="cercle" output="ⓙ"/>
			<when state="cir+" next="cir+" output="ʲ"/>
			<when state="cir-" next="cir-" output="ⱼ"/>
			<when state="circonflexe" output="ĵ"/>
			<when state="crosse" output="ʄ"/>
			<when state="cyril" output="ж" next="cyril"/>
			<when state="doubletrait" output="𝕁"/>
			<when state="exposant" output="ʲ"/>
			<when state="fleche" output="⟻"/>
			<when state="gotiques" next="gotiques" output="𝔧"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖏"/>
			<when state="gras" next="gras" output="𝐣"/>
			<when state="grasitalique" output="𝒋"/>
			<when state="grec" output="ω"/>
			<when state="grec2" next="grec2" output="ω"/>
			<when state="grecaigu" next="grec2" output="ώ"/>
			<when state="indices" output="ⱼ"/>
			<when state="italique" output="𝑗"/>
			<when state="latin" output="ĳ"/>
			<when state="latinexposant" output="ᶡ"/>
			<when state="noir" next="noir" output="🅹"/>
			<when state="pointsuscrit" output="ȷ"/>
			<when state="raye" output="ɉ"/>
			<when state="rond" output="ʒ̊"/>
			<when state="science" output="≥"/>
			<when state="science_barre" output="≱"/>
			<when state="scriptes" next="scriptes" output="𝒿"/>
			<when state="space" output=" ⁃ "/>
			<when state="tilde" output="ɔ̃"/>
			<when state="trema" output="ø"/>
			<when state="truc" output="👍🏻"/>
			<when state="typewriter" next="typewriter" output="𝚓"/>
		</action>
		<action id="J">
			<when state="none" output="J"/>
			<when state="aigu" output="İ"/>
			<when state="calligraphique" next="calligraphique" output="𝓙"/>
			<when state="caron" output="J̌"/>
			<when state="cercle" output="Ⓙ"/>
			<when state="cir+" next="cir+" output="ᴶ"/>
			<when state="cir-" next="cir-" output="ᴊ"/>
			<when state="circonflexe" output="Ĵ"/>
			<when state="cyril" output="Ж" next="cyril"/>
			<when state="doubletrait" output="𝕛"/>
			<when state="exposant" output="ᴶ"/>
			<when state="gotiques" next="gotiques" output="𝔍"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕵"/>
			<when state="gras" next="gras" output="𝐉"/>
			<when state="grasitalique" output="𝑱"/>
			<when state="grec" output="Ω"/>
			<when state="grec2" next="grec2" output="Ω"/>
			<when state="grecaigu" next="grec2" output="Ώ"/>
			<when state="indices" output="ᴊ"/>
			<when state="italique" output="𝐽"/>
			<when state="latin" output="Ĳ"/>
			<when state="pointsuscrit" output="J̇"/>
			<when state="raye" output="Ɉ"/>
			<when state="science" output="≧"/>
			<when state="science_barre" output="≩"/>
			<when state="scriptes" next="scriptes" output="𝒥"/>
			<when state="trema" output="Ø"/>
			<when state="typewriter" next="typewriter" output="𝙹"/>
		</action>
		<action id="superieur">
			<when state="none" output="&#x003E;"/>
			<when state="barre" output="≯"/>
			<when state="cercle" output="🅹"/>
			<when state="cir+" next="cir+" output="&#x003E;"/>
			<when state="cir-" next="cir-" output="&#x003E;"/>
			<when state="circonflexe" output="ʒ"/>
			<when state="cyril" output="ј" next="cyril"/>
			<when state="exposant" output="&#x003E;"/>
			<when state="fleche" output="↖"/>
			<when state="grec2" next="grec2" output="&#x003E;"/>
			<when state="indices" output="&#x003E;"/>
			<when state="latin" output="ʝ"/>
			<when state="latinexposant" output="ᶨ"/>
			<when state="pointsuscrit" output="⋗"/>
			<when state="raye" output="ɟ"/>
			<when state="science" output="≫"/>
			<when state="space" output=" ➼ "/>
			<when state="tilde" output="≳"/>
			<when state="tildebarre" output="≵"/>
		</action>
		<action id="⩾">
			<when state="none" output="⩾"/>
			<when state="cir+" next="cir+" output="⩾"/>
			<when state="cir-" next="cir-" output="⩾"/>
			<when state="cyril" output="Ј" next="cyril"/>
			<when state="exposant" output="⩾"/>
			<when state="grec2" next="grec2" output="⩾"/>
			<when state="indices" output="⩾"/>
			<when state="pointsuscrit" output="⪀"/>
			<when state="science" output="&#x22D9;"/>
			<when state="tilde" output="≵"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="k">
			<when state="none" output="k"/>
			<when state="aigu" output="ḱ"/>
			<when state="barre" output="ꝃ"/>
			<when state="calligraphique" next="calligraphique" output="𝓴"/>
			<when state="caron" output="ǩ"/>
			<when state="cercle" output="ⓚ"/>
			<when state="cir+" next="cir+" output="ᵏ"/>
			<when state="cir-" next="cir-" output="ₖ"/>
			<when state="circonflexe" output="="/>
			<when state="crosse" output="ƙ"/>
			<when state="cyril" output="ы" next="cyril"/>
			<when state="doubletrait" output="𝕂"/>
			<when state="exposant" output="ᵏ"/>
			<when state="fleche" output="↷"/>
			<when state="gotiques" next="gotiques" output="𝔨"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖐"/>
			<when state="gras" next="gras" output="𝐤"/>
			<when state="grasitalique" output="𝒌"/>
			<when state="grec" output="κ"/>
			<when state="grec2" next="grec2" output="κ"/>
			<when state="indices" output="ₖ"/>
			<when state="italique" output="𝑘"/>
			<when state="latin" output="ĸ"/>
			<when state="macronsouscrit" output="ḵ"/>
			<when state="monnaie" output="₭"/>
			<when state="noir" next="noir" output="🅺"/>
			<when state="pointsouscrit" output="ḳ"/>
			<when state="pointsuscrit" output="k̇"/>
			<when state="raye" output="ꝁ"/>
			<when state="science" output="⊨"/>
			<when state="science_barre" output="⊭"/>
			<when state="scriptes" next="scriptes" output="𝓀"/>
			<when state="space" output=" ★ "/>
			<when state="trema" output="æ"/>
			<when state="typewriter" next="typewriter" output="𝚔"/>
			<when state="virgule" output="ķ"/>
		</action>
		<action id="K">
			<when state="none" output="K"/>
			<when state="aigu" output="Ḱ"/>
			<when state="barre" output="Ꝃ"/>
			<when state="calligraphique" next="calligraphique" output="𝓚"/>
			<when state="caron" output="Ǩ"/>
			<when state="cercle" output="Ⓚ"/>
			<when state="cir+" next="cir+" output="ᴷ"/>
			<when state="cir-" next="cir-" output="ᴋ"/>
			<when state="circonflexe" output="!="/>
			<when state="crosse" output="Ƙ"/>
			<when state="cyril" output="Ы" next="cyril"/>
			<when state="doubletrait" output="𝕜"/>
			<when state="exposant" output="ᴷ"/>
			<when state="gotiques" next="gotiques" output="𝔎"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕶"/>
			<when state="gras" next="gras" output="𝐊"/>
			<when state="grasitalique" output="𝑲"/>
			<when state="grec" output="Κ"/>
			<when state="grec2" next="grec2" output="Κ"/>
			<when state="indices" output="ᴋ"/>
			<when state="italique" output="𝐾"/>
			<when state="latin" output="Kʼ"/>
			<when state="macronsouscrit" output="Ḵ"/>
			<when state="pointsuscrit" output="K̇"/>
			<when state="monnaie" output="₭"/>
			<when state="pointsouscrit" output="Ḳ"/>
			<when state="raye" output="Ꝁ"/>
			<when state="science" output="⊩"/>
			<when state="science_barre" output="⊮"/>
			<when state="scriptes" next="scriptes" output="𝒦"/>
			<when state="trema" output="Æ"/>
			<when state="typewriter" next="typewriter" output="𝙺"/>
			<when state="virgule" output="Ķ"/>
		</action>
		<action id="barre">
			<when state="none" next="barre"/>
			<when state="aigu" next="barre"/>
			<when state="barre" next="raye"/>
			<when state="barrelatin" next="latin"/>
			<when state="breve" next="barre"/>
			<when state="caron" next="barre"/>
			<when state="cercle" output="🅺"/>
			<when state="cir+" next="cir-" output="⁄"/>
			<when state="cir-" next="cir+" output="\\"/>
			<when state="circonflexe" next="barre"/>
			<when state="corne" next="barre"/>
			<when state="cyril" output="№" next="cyril"/>
			<when state="exposant" next="indices" output="⁄"/>
			<when state="fleche" output="⇧"/>
			<when state="grave" next="barre"/>
			<when state="grec" output="ϰ"/>
			<when state="indices" next="exposant" output="\\"/>
			<when state="latin" next="barrelatin"/>
			<when state="macron" next="barre"/>
			<when state="monnaie" next="barre"/>
			<when state="pointsuscrit" next="barre"/>
			<when state="raye" next="barre"/>
			<when state="rond" next="barre"/>
			<when state="science" next="science_barre"/>
			<when state="science_barre" next="science"/>
			<when state="space" output=" ☆ "/>
			<when state="tilde" next="tildebarre"/>
			<when state="tildebarre" next="tilde"/>
			<when state="trema" next="barre"/>
			<when state="virgule" next="barre"/>
		</action>
		<action id="sh-alt-51">
			<when state="none" output=""/>
			<when state="cyril" output="⌥" next="cyril"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="l">
			<when state="none" output="l"/>
			<when state="aigu" output="ĺ"/>
			<when state="barre" output="ł"/>
			<when state="calligraphique" next="calligraphique" output="𝓵"/>
			<when state="caron" output="ľ"/>
			<when state="cercle" output="ⓛ"/>
			<when state="cir+" next="cir+" output="ˡ"/>
			<when state="cir-" next="cir-" output="ₗ"/>
			<when state="circonflexe" output="}"/>
			<when state="circonflexesouscrit" output="ḽ"/>
			<when state="cyril" output="л" next="cyril"/>
			<when state="doubletrait" output="𝕃"/>
			<when state="exposant" output="ˡ"/>
			<when state="fleche" output="⟷"/>
			<when state="gotiques" next="gotiques" output="𝔩"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖑"/>
			<when state="gras" next="gras" output="𝐥"/>
			<when state="grasitalique" output="𝒍"/>
			<when state="grec" output="λ"/>
			<when state="grec2" next="grec2" output="λ"/>
			<when state="hameçon" output="ɭ"/>
			<when state="indices" output="ₗ"/>
			<when state="italique" output="𝑙"/>
			<when state="latin" output="ɬ"/>
			<when state="latinexposant" output="ᶩ"/>
			<when state="macronpoint" output="ḹ"/>
			<when state="macronsouscrit" output="ḻ"/>
			<when state="monnaie" output="₺"/>
			<when state="noir" next="noir" output="🅻"/>
			<when state="pointsouscrit" output="ḷ"/>
			<when state="pointsuscrit" output="ŀ"/>
			<when state="raye" output="ƚ"/>
			<when state="rond" output="ꬹ"/>
			<when state="science" output="ℓ"/>
			<when state="scriptes" next="scriptes" output="𝓁"/>
			<when state="tilde" output="ɫ"/>
			<when state="tildeinscrit" output="ɫ"/>
			<when state="trema" output="ł"/>
			<when state="truc" output="🧐"/>
			<when state="typewriter" next="typewriter" output="𝚕"/>
			<when state="virgule" output="ļ"/>
		</action>
		<action id="L">
			<when state="none" output="L"/>
			<when state="aigu" output="Ĺ"/>
			<when state="barre" output="Ł"/>
			<when state="calligraphique" next="calligraphique" output="𝓛"/>
			<when state="caron" output="Ľ"/>
			<when state="cercle" output="Ⓛ"/>
			<when state="cir+" next="cir+" output="ᴸ"/>
			<when state="cir-" next="cir-" output="ʟ"/>
			<when state="circonflexe" output="}"/>
			<when state="circonflexesouscrit" output="Ḽ"/>
			<when state="cyril" output="Л" next="cyril"/>
			<when state="doubletrait" output="𝕝"/>
			<when state="exposant" output="ᴸ"/>
			<when state="gotiques" next="gotiques" output="𝔏"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕷"/>
			<when state="gras" next="gras" output="𝐋"/>
			<when state="grasitalique" output="𝑳"/>
			<when state="grec" output="Λ"/>
			<when state="grec2" next="grec2" output="Λ"/>
			<when state="indices" output="ʟ"/>
			<when state="italique" output="𝐿"/>
			<when state="latin" output="Ɬ"/>
			<when state="macronpoint" output="Ḹ"/>
			<when state="macronsouscrit" output="Ḻ"/>
			<when state="monnaie" output="₤"/>
			<when state="pointsouscrit" output="Ḷ"/>
			<when state="pointsuscrit" output="Ŀ"/>
			<when state="raye" output="Ƚ"/>
			<when state="science" output="∯"/>
			<when state="scriptes" next="scriptes" output="ℒ"/>
			<when state="tilde" output="Ɫ"/>
			<when state="tildeinscrit" output="Ɫ"/>
			<when state="trema" output="Ł"/>
			<when state="typewriter" next="typewriter" output="𝙻"/>
			<when state="virgule" output="Ļ"/>
		</action>
		<action id="alt-34">
			<when state="none" output="}"/>
			<when state="cercle" output="🅻"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="cyril" output="љ" next="cyril"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="⇑"/>
			<when state="grec2" next="grec2" output="}"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ɮ"/>
			<when state="monnaie" output="₾"/>
			<when state="raye" output="ⱡ"/>
			<when state="science" output="∮"/>
		</action>
		<action id="shalt-l">
			<when state="none" output="‡"/>
			<when state="cyril" output="Љ" next="cyril"/>
			<when state="latin" output="ɺ"/>
			<when state="monnaie" output="₶"/>
			<when state="raye" output="Ⱡ"/>
			<when state="science" output="∰"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="m">
			<when state="none" output="m"/>
			<when state="aigu" output="ḿ"/>
			<when state="barre" output="₥"/>
			<when state="calligraphique" next="calligraphique" output="𝓶"/>
			<when state="cercle" output="ⓜ"/>
			<when state="cir+" next="cir+" output="ᵐ"/>
			<when state="cir-" next="cir-" output="ₘ"/>
			<when state="circonflexe" output="ç"/>
			<when state="cyril" output="м" next="cyril"/>
			<when state="doubletrait" output="𝕄"/>
			<when state="exposant" output="ᵐ"/>
			<when state="fleche" output="⇎"/>
			<when state="gotiques" next="gotiques" output="𝔪"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖒"/>
			<when state="gras" next="gras" output="𝐦"/>
			<when state="grasitalique" output="𝒎"/>
			<when state="grave" output="m̀"/>
			<when state="grec" output="μ"/>
			<when state="grec2" next="grec2" output="μ"/>
			<when state="hameçon" output="ɱ"/>
			<when state="indices" output="ₘ"/>
			<when state="italique" output="𝑚"/>
			<when state="latin" output="ɱ"/>
			<when state="latinexposant" output="ᶬ"/>
			<when state="monnaie" output="₥"/>
			<when state="noir" next="noir" output="🅼"/>
			<when state="pointsouscrit" output="ṃ"/>
			<when state="pointsuscrit" output="ṁ"/>
			<when state="rond" output="m̥"/>
			<when state="scriptes" next="scriptes" output="𝓂"/>
			<when state="science" output="∴"/>
			<when state="tildeinscrit" output="ᵯ"/>
			<when state="trema" output="Ç"/>
			<when state="truc" output="😬"/>
			<when state="typewriter" next="typewriter" output="𝚖"/>
			<when state="virgule" output="ş"/>
		</action>
		<action id="M">
			<when state="none" output="M"/>
			<when state="aigu" output="Ḿ"/>
			<when state="calligraphique" next="calligraphique" output="𝓜"/>
			<when state="cercle" output="&#x24C2;&#xFE0E;"/>
			<when state="cir+" next="cir+" output="ᴹ"/>
			<when state="cir-" next="cir-" output="ᴍ"/>
			<when state="circonflexe" output="Ç"/>
			<when state="cyril" output="М" next="cyril"/>
			<when state="doubletrait" output="𝕞"/>
			<when state="exposant" output="ᴹ"/>
			<when state="gotiques" next="gotiques" output="𝔐"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕸"/>
			<when state="gras" next="gras" output="𝐌"/>
			<when state="grasitalique" output="𝑴"/>
			<when state="grave" output="M̀"/>
			<when state="grec" output="Μ"/>
			<when state="grec2" next="grec2" output="Μ"/>
			<when state="hameçon" output="Ɱ"/>
			<when state="indices" output="ᴍ"/>
			<when state="italique" output="𝑀"/>
			<when state="latin" output="Ɱ"/>
			<when state="monnaie" output="ℳ"/>
			<when state="pointsouscrit" output="Ṃ"/>
			<when state="pointsuscrit" output="Ṁ"/>
			<when state="science" output="∵"/>
			<when state="scriptes" next="scriptes" output="ℳ"/>
			<when state="trema" output="Ç"/>
			<when state="typewriter" next="typewriter" output="𝙼"/>
			<when state="virgule" output="Ş"/>
		</action>
		<action id="macron">
			<when state="none" next="macron"/>
			<when state="aigu" next="aigumacron"/>
			<when state="aigumacron" next="aigu"/>
			<when state="barre" next="macron"/>
			<when state="breve" next="macron"/>
			<when state="caron" next="macron"/>
			<when state="cercle" output="🅼"/>
			<when state="cir+" next="macron"/>
			<when state="cir-" next="macron"/>
			<when state="circonflexe" next="macron"/>
			<when state="corne" next="macron"/>
			<when state="cyril" output="̄" next="cyril"/>
			<when state="exposant" next="macron"/>
			<when state="fleche" output="⇓"/>
			<when state="grave" next="gravemacron"/>
			<when state="gravemacron" next="grave"/>
			<when state="grec" next="macron"/>
			<when state="indices" next="macron"/>
			<when state="latin" output="ɯ"/>
			<when state="latinexposant" output="ᵚ"/>
			<when state="macron" next="macronsouscrit"/>
			<when state="macronpoint" next="pointsuscrit"/>
			<when state="macronsouscrit" next="macron"/>
			<when state="monnaie" output="₼"/>
			<when state="pointsouscrit" next="macronpoint"/>
			<when state="pointsuscrit" next="macronpoint"/>
			<when state="raye" next="macron"/>
			<when state="rond" output="ɱ̊"/>
			<when state="science" output="̿"/>
			<when state="tilde" output="ȭ"/>
			<when state="trema" next="tremamacron"/>
			<when state="tremamacron" next="trema"/>
			<when state="virgule" output="ǭ"/>
		</action>
		<action id="shalt-m">
			<when state="none" output="♥️"/>
			<when state="cyril" output="^" next="cyril"/>
			<when state="latin" output="ɰ"/>
			<when state="latinexposant" output="ᶭ"/>
			<when state="monnaie" output="₻"/>
			<when state="science" output="̳"/>
			<when state="tilde" output="Ȭ"/>
			<when state="virgule" output="Ǭ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="n">
			<when state="none" output="n"/>
			<when state="aigu" output="ń"/>
			<when state="barre" output="ꞥ"/>
			<when state="calligraphique" next="calligraphique" output="𝓷"/>
			<when state="caron" output="ň"/>
			<when state="cercle" output="ⓝ"/>
			<when state="cir+" next="cir+" output="ⁿ"/>
			<when state="cir-" next="cir-" output="ₙ"/>
			<when state="circonflexe" output="ñ"/>
			<when state="circonflexesouscrit" output="ṋ"/>
			<when state="cyril" output="н" next="cyril"/>
			<when state="doubletrait" output="ℕ"/>
			<when state="exposant" output="ⁿ"/>
			<when state="fleche" output="⥴"/>
			<when state="gotiques" next="gotiques" output="𝔫"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖓"/>
			<when state="gras" next="gras" output="𝐧"/>
			<when state="grasitalique" output="𝒏"/>
			<when state="grave" output="ǹ"/>
			<when state="grec" output="ν"/>
			<when state="grec2" next="grec2" output="ν"/>
			<when state="hameçon" output="ɲ"/>
			<when state="indices" output="ₙ"/>
			<when state="italique" output="𝑛"/>
			<when state="latin" output="ŋ"/>
			<when state="latinexposant" output="ᵑ"/>
			<when state="macronsouscrit" output="ṉ"/>
			<when state="monnaie" output="₦"/>
			<when state="noir" next="noir" output="🅽"/>
			<when state="pointsouscrit" output="ṇ"/>
			<when state="pointsuscrit" output="ṅ"/>
			<when state="rond" output="n̥"/>
			<when state="science" output="‖"/>
			<when state="scriptes" next="scriptes" output="𝓃"/>
			<when state="tilde" output="ñ"/>
			<when state="tildeinscrit" output="ᵰ"/>
			<when state="trema" output="👉"/>
			<when state="truc" output="😉"/>
			<when state="typewriter" next="typewriter" output="𝚗"/>
			<when state="virgule" output="ņ"/>
		</action>
		<action id="N">
			<when state="none" output="N"/>
			<when state="aigu" output="Ń"/>
			<when state="barre" output="Ꞥ"/>
			<when state="calligraphique" next="calligraphique" output="𝓝"/>
			<when state="caron" output="Ň"/>
			<when state="cercle" output="Ⓝ"/>
			<when state="cir+" next="cir+" output="ᴺ"/>
			<when state="cir-" next="cir-" output="ɴ"/>
			<when state="circonflexe" output="Ñ"/>
			<when state="circonflexesouscrit" output="Ṋ"/>
			<when state="cyril" output="Н" next="cyril"/>
			<when state="doubletrait" output="𝕟"/>
			<when state="exposant" output="ᴺ"/>
			<when state="gotiques" next="gotiques" output="𝔑"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕹"/>
			<when state="gras" next="gras" output="𝐍"/>
			<when state="grasitalique" output="𝑵"/>
			<when state="grave" output="Ǹ"/>
			<when state="grec" output="Ν"/>
			<when state="grec2" next="grec2" output="Ν"/>
			<when state="hameçon" output="Ɲ"/>
			<when state="indices" output="ɴ"/>
			<when state="italique" output="𝑁"/>
			<when state="latin" output="Ŋ"/>
			<when state="latinexposant" output="ᶯ"/>
			<when state="macronsouscrit" output="Ṉ"/>
			<when state="monnaie" output="₦"/>
			<when state="pointsouscrit" output="Ṇ"/>
			<when state="pointsuscrit" output="Ṅ"/>
			<when state="rond" output="№"/>
			<when state="science" output="ℵ"/>
			<when state="scriptes" next="scriptes" output="𝒩"/>
			<when state="tilde" output="Ñ"/>
			<when state="trema" output="☞"/>
			<when state="typewriter" next="typewriter" output="𝙽"/>
			<when state="virgule" output="Ņ"/>
		</action>
		<action id="tilde">
			<when state="none" next="tilde"/>
			<when state="aigu" next="aigutilde"/>
			<when state="aigutilde" next="aigu"/>
			<when state="barre" next="tildebarre"/>
			<when state="breve" output="ẵ"/>
			<when state="caron" next="tilde"/>
			<when state="cercle" output="🅽"/>
			<when state="cir+" next="tilde"/>
			<when state="cir-" next="tilde"/>
			<when state="circonflexe" next="circonflexetilde"/>
			<when state="circonflexetilde" next="circonflexe"/>
			<when state="corne" next="tildecorne"/>
			<when state="cyril" output="њ" next="cyril"/>
			<when state="exposant" next="tilde"/>
			<when state="fleche" output="⥲"/>
			<when state="grave" next="tilde"/>
			<when state="grec" next="tilde"/>
			<when state="hameçon" output="ɳ"/>
			<when state="indices" next="tilde"/>
			<when state="latin" output="ɲ"/>
			<when state="latinexposant" output="ᶮ"/>
			<when state="macron" output="ȭ"/>
			<when state="monnaie" next="tilde"/>
			<when state="pointsuscrit" next="tilde"/>
			<when state="raye" next="tilde"/>
			<when state="rond" output="ŋ̊"/>
			<when state="science" next="doubletrait"/>
			<when state="tilde" next="tildeinscrit"/>
			<when state="tildebarre" next="barre"/>
			<when state="tildecorne" next="corne"/>
			<when state="tildeinscrit" output="~~"/>
			<when state="trema" output="ṏ"/>
			<when state="virgule" next="tilde"/>
		</action>
		<action id="shalt-n">
			<when state="none" output="➡️"/>
			<when state="breve" output="Ẵ"/>
			<when state="cyril" output="Њ" next="cyril"/>
			<when state="latin" output="ɴ"/>
			<when state="macron" output="Ȭ"/>
			<when state="tildeinscrit" output="~~"/>
			<when state="trema" output="Ṏ"/>
		</action>
		<action id="cap-shalt-n">
			<when state="none" output="☞"/>
			<when state="breve" output="Ẵ"/>
			<when state="cyril" output="Њ" next="cyril"/>
			<when state="latin" output="ɴ"/>
			<when state="macron" output="Ȭ"/>
			<when state="tildeinscrit" output="~~"/>
			<when state="trema" output="Ṏ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="o">
			<when state="none" output="o"/>
			<when state="aigu" output="ó"/>
			<when state="aigucedille" output="ǫ́"/>
			<when state="aigucorne" output="ớ"/>
			<when state="aigumacron" output="ṓ"/>
			<when state="aigutilde" output="ṍ"/>
			<when state="barre" output="ø"/>
			<when state="breve" output="ŏ"/>
			<when state="breveinverse" output="ȏ"/>
			<when state="calligraphique" next="calligraphique" output="𝓸"/>
			<when state="caron" output="ǒ"/>
			<when state="cercle" output="ⓞ"/>
			<when state="cir+" next="cir+" output="ᵒ"/>
			<when state="cir-" next="cir-" output="ₒ"/>
			<when state="circonflexe" output="ô"/>
			<when state="circonflexeaigu" output="ố"/>
			<when state="circonflexecrochef" output="ổ"/>
			<when state="circonflexegrave" output="ồ"/>
			<when state="circonflexepoint" output="ộ"/>
			<when state="circonflexesouscrit" output="o̭"/>
			<when state="circonflexetilde" output="ỗ"/>
			<when state="corne" output="ơ"/>
			<when state="crochef" output="ỏ"/>
			<when state="cyril" output="о" next="cyril"/>
			<when state="doubleaigu" output="ő"/>
			<when state="doublegrave" output="ȍ"/>
			<when state="doubletrait" output="𝕆"/>
			<when state="exposant" output="ᵒ"/>
			<when state="fleche" output="↑&#xFE0E;"/>
			<when state="gotiques" next="gotiques" output="𝔬"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖔"/>
			<when state="gras" next="gras" output="𝐨"/>
			<when state="grasitalique" output="𝒐"/>
			<when state="grave" output="ò"/>
			<when state="gravecorne" output="ờ"/>
			<when state="gravemacron" output="ṑ"/>
			<when state="grec" output="ο"/>
			<when state="grec2" next="grec2" output="ο"/>
			<when state="grecaigu" next="grec2" output="ό"/>
			<when state="hameçon" output="o˞"/>
			<when state="indices" output="ₒ"/>
			<when state="italique" output="𝑜"/>
			<when state="latin" output="ɔ"/>
			<when state="latinexposant" output="ᵓ"/>
			<when state="macron" output="ō"/>
			<when state="macronpoint" output="ȱ"/>
			<when state="macronsouscrit" output="o̱"/>
			<when state="monnaie" output="௹"/>
			<when state="noir" next="noir" output="&#x1F17E;&#xFE0E;"/>
			<when state="pointsouscrit" output="ọ"/>
			<when state="pointcorne" output="ợ"/>
			<when state="pointsuscrit" output="ȯ"/>
			<when state="raye" output="ɵ"/>
			<when state="rond" output="o̊"/>
			<when state="science" output="⸰"/>
			<when state="scriptes" next="scriptes" output="ℴ"/>
			<when state="space" output=" – "/>
			<when state="tilde" output="õ"/>
			<when state="tildecorne" output="ỡ"/>
			<when state="tildeinscrit" output="o̰"/>
			<when state="trema" output="ö"/>
			<when state="tremamacron" output="ȫ"/>
			<when state="truc" output="⬆️"/>
			<when state="typewriter" next="typewriter" output="𝚘"/>
			<when state="virgule" output="ǫ"/>
		</action>
		<action id="O">
			<when state="none" output="O"/>
			<when state="aigu" output="Ó"/>
			<when state="aigucedille" output="Ǫ́"/>
			<when state="aigucorne" output="Ớ"/>
			<when state="aigumacron" output="Ṓ"/>
			<when state="aigutilde" output="Ṍ"/>
			<when state="barre" output="Ø"/>
			<when state="breve" output="Ŏ"/>
			<when state="breveinverse" output="Ȏ"/>
			<when state="calligraphique" next="calligraphique" output="𝓞"/>
			<when state="caron" output="Ǒ"/>
			<when state="cercle" output="Ⓞ"/>
			<when state="cir+" next="cir+" output="ᴼ"/>
			<when state="cir-" next="cir-" output="ᴏ"/>
			<when state="circonflexe" output="Ô"/>
			<when state="circonflexeaigu" output="Ố"/>
			<when state="circonflexecrochef" output="Ổ"/>
			<when state="circonflexegrave" output="Ồ"/>
			<when state="circonflexepoint" output="Ộ"/>
			<when state="circonflexesouscrit" output="O̭"/>
			<when state="circonflexetilde" output="Ỗ"/>
			<when state="corne" output="Ơ"/>
			<when state="crochef" output="Ỏ"/>
			<when state="cyril" output="О" next="cyril"/>
			<when state="doubleaigu" output="Ő"/>
			<when state="doublegrave" output="Ȍ"/>
			<when state="doubletrait" output="𝕠"/>
			<when state="exposant" output="ᴼ"/>
			<when state="fleche" output="⇡"/>
			<when state="gotiques" next="gotiques" output="𝔒"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕺"/>
			<when state="gras" next="gras" output="𝐎"/>
			<when state="grasitalique" output="𝑶"/>
			<when state="grave" output="Ò"/>
			<when state="gravecorne" output="Ờ"/>
			<when state="gravemacron" output="Ṑ"/>
			<when state="grec" output="Ο"/>
			<when state="grec2" next="grec2" output="Ο"/>
			<when state="grecaigu" next="grec2" output="Ό"/>
			<when state="indices" output="ᴏ"/>
			<when state="italique" output="𝑂"/>
			<when state="latin" output="Ɔ"/>
			<when state="macron" output="Ō"/>
			<when state="macronpoint" output="Ȱ"/>
			<when state="macronsouscrit" output="O̱"/>
			<when state="monnaie" output="૱"/>
			<when state="pointsouscrit" output="Ọ"/>
			<when state="pointcorne" output="Ợ"/>
			<when state="pointsuscrit" output="Ȯ"/>
			<when state="raye" output="Ɵ"/>
			<when state="rond" output="O̊"/>
			<when state="science" output="∅"/>
			<when state="scriptes" next="scriptes" output="𝒪"/>
			<when state="tilde" output="Õ"/>
			<when state="tildecorne" output="Ỡ"/>
			<when state="tildeinscrit" output="O̰"/>
			<when state="trema" output="Ö"/>
			<when state="tremamacron" output="Ȫ"/>
			<when state="truc" output="🠙"/>
			<when state="typewriter" next="typewriter" output="𝙾"/>
			<when state="virgule" output="Ǫ"/>
		</action>
		<action id="œ">
			<when state="none" output="œ"/>
			<when state="aigu" output="ǿ"/>
			<when state="cercle" output="&#x1F17E;&#xFE0E;"/>
			<when state="cir+" next="cir+" output="º"/>
			<when state="cir-" next="cir-" output="ɶ"/>
			<when state="circonflexe" output="ø"/>
			<when state="corne" output="ở"/>
			<when state="crochef" output="ở"/>
			<when state="cyril" output="ё" next="cyril"/>
			<when state="exposant" output="º"/>
			<when state="fleche" output="⬆️"/>
			<when state="grec" output="ϟ"/>
			<when state="grec2" output="ϟ" next="grec2"/>
			<when state="hameçon" output="ɔ˞"/>
			<when state="indices" output="ɶ"/>
			<when state="latin" output="ø"/>
			<when state="latinexposant" output="ꟹ"/>
			<when state="rond" output="ⱺ"/>
			<when state="science" output="⌀"/>
			<when state="space" output=" ✣ "/>
			<when state="tilde" output="ɔ̃"/>
			<when state="trema" output="ö"/>
			<when state="truc" output="🠝"/>
			<when state="virgule" output="ǭ"/>
		</action>
		<action id="Œ">
			<when state="none" output="Œ"/>
			<when state="aigu" output="Ǿ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-" output="ɶ"/>
			<when state="circonflexe" output="Ø"/>
			<when state="corne" output="Ở"/>
			<when state="crochef" output="Ở"/>
			<when state="cyril" output="Ё" next="cyril"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="🠙"/>
			<when state="grec" output="Ϟ"/>
			<when state="grec2" output="Ϟ" next="grec2"/>
			<when state="indices" output="ɶ"/>
			<when state="latin" output="Ø"/>
			<when state="virgule" output="Ǭ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="p">
			<when state="none" output="p"/>
			<when state="aigu" output="ṕ"/>
			<when state="barrelatin" output="ʄ"/>
			<when state="calligraphique" next="calligraphique" output="𝓹"/>
			<when state="cercle" output="ⓟ"/>
			<when state="cir+" next="cir+" output="ᵖ"/>
			<when state="cir-" next="cir-" output="ₚ"/>
			<when state="circonflexe" output="|"/>
			<when state="crosse" output="ƥ"/>
			<when state="cyril" output="п" next="cyril"/>
			<when state="doubletrait" output="ℙ"/>
			<when state="exposant" output="ᵖ"/>
			<when state="fleche" output="⥳"/>
			<when state="gotiques" next="gotiques" output="𝔭"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖕"/>
			<when state="gras" next="gras" output="𝐩"/>
			<when state="grasitalique" output="𝒑"/>
			<when state="grec" output="π"/>
			<when state="grec2" next="grec2" output="π"/>
			<when state="indices" output="ₚ"/>
			<when state="italique" output="𝑝"/>
			<when state="latin" output="ʃ"/>
			<when state="latinexposant" output="ᶴ"/>
			<when state="monnaie" output="₱"/>
			<when state="noir" next="noir" output="&#x1F17F;&#xFE0E;"/>
			<when state="pointsuscrit" output="ṗ"/>
			<when state="raye" output="ᵽ"/>
			<when state="science" output="∏"/>
			<when state="scriptes" next="scriptes" output="𝓅"/>
			<when state="tildeinscrit" output="ᵱ"/>
			<when state="trema" next="fleche"/>
			<when state="truc" output="★"/>
			<when state="typewriter" next="typewriter" output="𝚙"/>
			<when state="virgule" output="♟"/>
		</action>
		<action id="P">
			<when state="none" output="P"/>
			<when state="aigu" output="Ṕ"/>
			<when state="calligraphique" next="calligraphique" output="𝓟"/>
			<when state="cercle" output="Ⓟ"/>
			<when state="cir+" next="cir+" output="ᴾ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="|"/>
			<when state="crosse" output="Ƥ"/>
			<when state="cyril" output="П" next="cyril"/>
			<when state="doubletrait" output="𝕡"/>
			<when state="exposant" output="ᴾ"/>
			<when state="gotiques" next="gotiques" output="𝔓"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕻"/>
			<when state="gras" next="gras" output="𝐏"/>
			<when state="grasitalique" output="𝑷"/>
			<when state="grec" output="Π"/>
			<when state="grec2" next="grec2" output="Π"/>
			<when state="italique" output="𝑃"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="Ʃ"/>
			<when state="monnaie" output="₧"/>
			<when state="pointsuscrit" output="Ṗ"/>
			<when state="raye" output="Ᵽ"/>
			<when state="science" output="⅋"/>
			<when state="scriptes" next="scriptes" output="𝒫"/>
			<when state="trema" next="fleche"/>
			<when state="typewriter" next="typewriter" output="𝙿"/>
		</action>
		<action id="tick">
			<when state="none" output="\`"/>
			<when state="cercle" output="&#x1F17F;&#xFE0E;"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="cyril" output="\`" next="cyril"/>
			<when state="doubletrait" output="ℿ"/>
			<when state="fleche" output="⥯"/>
			<when state="grec" output="ϖ"/>
			<when state="grec2" output="ʹ" next="grec2"/>
			<when state="latin" output="̚"/>
			<when state="monnaie" output="₰"/>
			<when state="raye" output="ꝑ"/>
			<when state="science" output="∐"/>
		</action>
		<action id="shalt-p">
			<when state="none" output="★"/>
			<when state="cyril" output="★" next="cyril"/>
			<when state="grec2" output="͵" next="grec2"/>
			<when state="latin" output="⁊"/>
			<when state="raye" output="Ꝑ"/>
		</action>
		<action id="cap-shalt-p">
			<when state="none" output="❊"/>
			<when state="cyril" output="★" next="cyril"/>
			<when state="grec2" output="͵" next="grec2"/>
			<when state="latin" output="⁊"/>
			<when state="raye" output="Ꝑ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="q">
			<when state="none" output="q"/>
			<when state="barre" output="ꝙ"/>
			<when state="calligraphique" next="calligraphique" output="𝓺"/>
			<when state="cercle" output="ⓠ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="]"/>
			<when state="crosse" output="ʠ"/>
			<when state="cyril" output="ц" next="cyril"/>
			<when state="doubletrait" output="ℚ"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="↻"/>
			<when state="gotiques" next="gotiques" output="𝔮"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖖"/>
			<when state="gras" next="gras" output="𝐪"/>
			<when state="grasitalique" output="𝒒"/>
			<when state="grec" output="χ"/>
			<when state="grec2" next="grec2" output="χ"/>
			<when state="hameçon" output="ɋ"/>
			<when state="italique" output="𝑞"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ǀ"/>
			<when state="noir" next="noir" output="🆀"/>
			<when state="pointsuscrit" output="q̇"/>
			<when state="raye" output="ꝗ"/>
			<when state="rond" output="№"/>
			<when state="science" output="□"/>
			<when state="scriptes" next="scriptes" output="𝓆"/>
			<when state="trema" output="⸮"/>
			<when state="truc" output="🤓"/>
			<when state="typewriter" next="typewriter" output="𝚚"/>
		</action>
		<action id="Q">
			<when state="none" output="Q"/>
			<when state="barre" output="Ꝙ"/>
			<when state="calligraphique" next="calligraphique" output="𝓠"/>
			<when state="cercle" output="Ⓠ"/>
			<when state="cir+" next="cir+" output="ꟴ"/>
			<when state="cir-" next="cir-" output="ꞯ"/>
			<when state="circonflexe" output="]"/>
			<when state="cyril" output="Ц" next="cyril"/>
			<when state="exposant" output="ꟴ"/>
			<when state="doubletrait" output="𝕢"/>
			<when state="gotiques" next="gotiques" output="𝔔"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕼"/>
			<when state="gras" next="gras" output="𝐐"/>
			<when state="grasitalique" output="𝙌"/>
			<when state="grec" output="Χ"/>
			<when state="grec2" next="grec2" output="Χ"/>
			<when state="hameçon" output="Ɋ"/>
			<when state="indices" output="ꞯ"/>
			<when state="italique" output="𝘘"/>
			<when state="latin" output="ǁ"/>
			<when state="pointsuscrit" output="Q̇"/>
			<when state="raye" output="Ꝗ"/>
			<when state="science" output="◊"/>
			<when state="scriptes" next="scriptes" output="𝒬"/>
			<when state="trema" output="⸮"/>
			<when state="typewriter" next="typewriter" output="𝚀"/>
		</action>
		<action id="rond">
			<when state="none" next="rond"/>
			<when state="aigu" output="ǻ"/>
			<when state="barre" next="rond"/>
			<when state="breve" next="rond"/>
			<when state="caron" next="rond"/>
			<when state="cercle" output="🆀"/>
			<when state="cir+" next="rond"/>
			<when state="cir-" next="rond"/>
			<when state="circonflexe" next="rond"/>
			<when state="corne" next="rond"/>
			<when state="cyril" output="џ" next="cyril"/>
			<when state="exposant" next="rond"/>
			<when state="fleche" output="⤾"/>
			<when state="grave" next="rond"/>
			<when state="grec" next="rond"/>
			<when state="indices" next="rond"/>
			<when state="latin" output="ǂ"/>
			<when state="macron" next="rond"/>
			<when state="monnaie" next="rond"/>
			<when state="noir" output=""/>
			<when state="pointsuscrit" next="rond"/>
			<when state="raye" next="rond"/>
			<when state="rond" next="cercle"/>
			<when state="science" output="∎"/>
			<when state="tilde" next="rond"/>
			<when state="trema" next="rond"/>
			<when state="virgule" next="rond"/>
		</action>
		<action id="shalt-q">
			<when state="none" output="⸮"/>
			<when state="aigu" output="Ǻ"/>
			<when state="cyril" output="Џ" next="cyril"/>
			<when state="latin" output="ʘ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="r">
			<when state="none" output="r"/>
			<when state="aigu" output="ŕ"/>
			<when state="barre" output="ꞧ"/>
			<when state="breveinverse" output="ȓ"/>
			<when state="calligraphique" next="calligraphique" output="𝓻"/>
			<when state="caron" output="ř"/>
			<when state="cercle" output="ⓡ"/>
			<when state="cir+" next="cir+" output="ʳ"/>
			<when state="cir-" next="cir-" output="ᵣ"/>
			<when state="circonflexe" output="&#x005C;"/>
			<when state="cyril" output="р" next="cyril"/>
			<when state="doublegrave" output="ȑ"/>
			<when state="doubletrait" output="ℝ"/>
			<when state="exposant" output="ʳ"/>
			<when state="fleche" output="⇒"/>
			<when state="gotiques" next="gotiques" output="𝔯"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖗"/>
			<when state="gras" next="gras" output="𝐫"/>
			<when state="grasitalique" output="𝒓"/>
			<when state="grave" output="r̀"/>
			<when state="grec" output="ρ"/>
			<when state="grec2" next="grec2" output="ρ"/>
			<when state="hameçon" output="ɽ"/>
			<when state="indices" output="ᵣ"/>
			<when state="italique" output="𝑟"/>
			<when state="latin" output="ʁ"/>
			<when state="macronpoint" output="ṝ"/>
			<when state="macronsouscrit" output="ṟ"/>
			<when state="monnaie" output="₽"/>
			<when state="noir" next="noir" output="🆁"/>
			<when state="pointsouscrit" output="ṛ"/>
			<when state="pointsuscrit" output="ṙ"/>
			<when state="raye" output="ɍ"/>
			<when state="science" output="√"/>
			<when state="scriptes" next="scriptes" output="𝓇"/>
			<when state="tildeinscrit" output="ᵲ"/>
			<!-- commentaire antibug -->
			<when state="trema" output="❤️"/>
			<when state="truc" output="😁"/>
			<when state="typewriter" next="typewriter" output="𝚛"/>
			<when state="virgule" output="ŗ"/>
		</action>
		<action id="R">
			<when state="none" output="R"/>
			<when state="aigu" output="Ŕ"/>
			<when state="barre" output="Ꞧ"/>
			<when state="breveinverse" output="Ȓ"/>
			<when state="calligraphique" next="calligraphique" output="𝓡"/>
			<when state="caron" output="Ř"/>
			<when state="cercle" output="Ⓡ"/>
			<when state="cir+" next="cir+" output="ᴿ"/>
			<when state="cir-" next="cir-" output="ʀ"/>
			<when state="circonflexe" output="&#x005C;"/>
			<when state="cyril" output="Р" next="cyril"/>
			<when state="doublegrave" output="Ȑ"/>
			<when state="doubletrait" output="𝕣"/>
			<when state="exposant" output="ᴿ"/>
			<when state="gotiques" next="gotiques" output="ℜ"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕽"/>
			<when state="gras" next="gras" output="𝐑"/>
			<when state="grasitalique" output="𝑹"/>
			<when state="grave" output="R̀"/>
			<when state="grec" output="Ρ"/>
			<when state="grec2" next="grec2" output="Ρ"/>
			<when state="hameçon" output="Ɽ"/>
			<when state="indices" output="ʀ"/>
			<when state="italique" output="𝑅"/>
			<when state="latin" output="ɹ"/>
			<when state="macronpoint" output="Ṝ"/>
			<when state="macronsouscrit" output="Ṟ"/>
			<when state="monnaie" output="₹"/>
			<when state="pointsouscrit" output="Ṛ"/>
			<when state="pointsuscrit" output="Ṙ"/>
			<when state="raye" output="Ɍ"/>
			<when state="science" output="∛"/>
			<when state="scriptes" next="scriptes" output="ℛ"/>
			<when state="trema" output="💔"/>
			<when state="typewriter" next="typewriter" output="𝚁"/>
			<when state="virgule" output="Ŗ"/>
		</action>
		<action id="latin">
			<when state="none" next="latin"/>
			<when state="aigu" next="latin"/>
			<when state="barre" next="barrelatin"/>
			<when state="barrelatin" next="barre"/>
			<when state="breve" next="latin"/>
			<when state="caron" next="latin"/>
			<when state="cercle" output="🆁"/>
			<when state="cir+" next="latinexposant"/>
			<when state="cir-" next="cir-" output="ᵨ"/>
			<when state="circonflexe" next="latin"/>
			<when state="corne" next="latin"/>
			<when state="exposant" next="latinexposant"/>
			<when state="fleche" output="⇨"/>
			<when state="grave" next="latin"/>
			<when state="grec" output="ϱ"/>
			<when state="hameçon" output="ɻ"/>
			<when state="indices" output="ᵨ"/>
			<when state="latin" output="ɾ"/>
			<when state="latinexposant" next="exposant"/>
			<when state="macron" next="latin"/>
			<when state="monnaie" output="₨"/>
			<when state="pointsouscrit" next="latin"/>
			<when state="pointsuscrit" next="latin"/>
			<when state="raye" next="barrelatin"/>
			<when state="rond" next="latin"/>
			<when state="science" next="latin"/>
			<when state="science_barre" next="barrelatin"/>
			<when state="tilde" next="latin"/>
			<when state="tildeinscrit" output="ᵳ"/>
			<when state="trema" next="latin"/>
			<when state="truc" next="latin"/>
			<when state="virgule" next="latin"/>
		</action>
		<action id="shalt-r">
			<when state="none" output="⬆️"/>
			<when state="cyril" output="&#x003E;" next="cyril"/>
			<when state="latin" output="ʀ"/>
			<when state="science" output="∜"/>
		</action>
		<action id="cap-shalt-r">
			<when state="none" output="☝"/>
			<when state="cyril" output="&#x003E;" next="cyril"/>
			<when state="latin" output="ʀ"/>
			<when state="science" output="∜"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="s">
			<when state="none" output="s"/>
			<when state="aigu" output="ś"/>
			<when state="barre" output="ꞩ"/>
			<when state="calligraphique" next="calligraphique" output="𝓼"/>
			<when state="caron" output="š"/>
			<when state="cercle" output="ⓢ"/>
			<when state="cir+" next="cir+" output="ˢ"/>
			<when state="cir-" next="cir-" output="ₛ"/>
			<when state="circonflexe" output="ŝ"/>
			<when state="cyril" output="с" next="cyril"/>
			<when state="doubletrait" output="𝕊"/>
			<when state="exposant" output="ˢ"/>
			<when state="fleche" output="⇔"/>
			<when state="gotiques" next="gotiques" output="𝔰"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖘"/>
			<when state="gras" next="gras" output="𝐬"/>
			<when state="grasitalique" output="𝒔"/>
			<when state="grec" output="σ"/>
			<when state="grec2" next="grec2" output="σ"/>
			<when state="hameçon" output="ʂ"/>
			<when state="indices" output="ₛ"/>
			<when state="italique" output="𝑠"/>
			<when state="latin" output="ß"/>
			<when state="monnaie" output="₪"/>
			<when state="noir" next="noir" output="🆂"/>
			<when state="pointsouscrit" output="ṣ"/>
			<when state="pointsuscrit" output="ṡ"/>
			<when state="raye" output="ꟊ"/>
			<when state="science" output="∑"/>
			<when state="science_barre" output="⨍"/>
			<when state="scriptes" next="scriptes" output="𝓈"/>
			<when state="tildeinscrit" output="ᵴ"/>
			<when state="trema" output="ß"/>
			<when state="truc" output="😃"/>
			<when state="typewriter" next="typewriter" output="𝚜"/>
			<when state="virgule" output="ș"/>
		</action>
		<action id="S">
			<when state="none" output="S"/>
			<when state="aigu" output="Ś"/>
			<when state="barre" output="Ꞩ"/>
			<when state="calligraphique" next="calligraphique" output="𝓢"/>
			<when state="caron" output="Š"/>
			<when state="cercle" output="Ⓢ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-" output="ꜱ"/>
			<when state="circonflexe" output="Ŝ"/>
			<when state="cyril" output="С" next="cyril"/>
			<when state="doubletrait" output="𝕤"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="⟺"/>
			<when state="gotiques" next="gotiques" output="𝔖"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕾"/>
			<when state="gras" next="gras" output="𝐒"/>
			<when state="grasitalique" output="𝑺"/>
			<when state="grec" output="Σ"/>
			<when state="grec2" next="grec2" output="Σ"/>
			<when state="indices" output="ꜱ"/>
			<when state="italique" output="𝑆"/>
			<when state="latin" output="ẞ"/>
			<when state="monnaie" output="₷"/>
			<when state="pointsouscrit" output="Ṣ"/>
			<when state="pointsuscrit" output="Ṡ"/>
			<when state="raye" output="Ꟊ"/>
			<when state="science" output="∬"/>
			<when state="scriptes" next="scriptes" output="𝒮"/>
			<when state="trema" output="ẞ"/>
			<when state="typewriter" next="typewriter" output="𝚂"/>
			<when state="virgule" output="Ș"/>
		</action>
		<action id="science">
			<when state="none" next="science"/>
			<when state="aigu" next="science"/>
			<when state="barre" next="science_barre"/>
			<when state="barrelatin" next="science_barre"/>
			<when state="breve" next="science"/>
			<when state="caron" next="science"/>
			<when state="cercle" output="🆂"/>
			<when state="cir+" next="science"/>
			<when state="cir-" next="science"/>
			<when state="circonflexe" next="science"/>
			<when state="corne" next="science"/>
			<when state="doubletrait" output="⅀"/>
			<when state="exposant" next="latinexposant"/>
			<when state="fleche" output="⇕"/>
			<when state="grave" next="science"/>
			<when state="grec" output="ϲ"/>
			<when state="indices" next="science"/>
			<when state="latin" next="science"/>
			<when state="latinexposant" next="exposant"/>
			<when state="macron" next="science"/>
			<when state="monnaie" output="⃀"/>
			<when state="pointsouscrit" output="ṩ"/>
			<when state="pointsuscrit" output="ṥ"/>
			<when state="raye" next="science_barre"/>
			<when state="rond" next="science"/>
			<when state="science" output="∫"/>
			<when state="science_barre" next="barre"/>
			<when state="tilde" next="science"/>
			<when state="trema" next="science"/>
			<when state="truc" next="science"/>
			<when state="virgule" output="ş"/>
		</action>
		<action id="shalt-s">
			<when state="none" output="⬇️"/>
			<when state="cyril" output="&#x003C;" next="cyril"/>
			<when state="grec" output="Ϲ"/>
			<when state="pointsouscrit" output="Ṩ"/>
			<when state="pointsuscrit" output="Ṥ"/>
			<when state="science" output="∭"/>
			<when state="virgule" output="Ş"/>
		</action>
		<action id="cap-shalt-s">
			<when state="none" output="☟"/>
			<when state="cyril" output="&#x003C;" next="cyril"/>
			<when state="grec" output="Ϲ"/>
			<when state="pointsouscrit" output="Ṩ"/>
			<when state="pointsuscrit" output="Ṥ"/>
			<when state="science" output="∭"/>
			<when state="virgule" output="Ş"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="t">
			<when state="none" output="t"/>
			<when state="barre" output="ⱦ"/>
			<when state="barrelatin" output="ꝥ"/>
			<when state="calligraphique" next="calligraphique" output="𝓽"/>
			<when state="caron" output="ť"/>
			<when state="cercle" output="ⓣ"/>
			<when state="cir+" next="cir+" output="ᵗ"/>
			<when state="cir-" next="cir-" output="ₜ"/>
			<when state="circonflexe" output="&#x0026;"/>
			<when state="circonflexesouscrit" output="ṱ"/>
			<when state="crosse" output="ƭ"/>
			<when state="cyril" output="т" next="cyril"/>
			<when state="doubletrait" output="𝕋"/>
			<when state="exposant" output="ᵗ"/>
			<when state="fleche" output="⇐"/>
			<when state="gotiques" next="gotiques" output="𝔱"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖙"/>
			<when state="gras" next="gras" output="𝐭"/>
			<when state="grasitalique" output="𝒕"/>
			<when state="grec" output="τ"/>
			<when state="grec2" next="grec2" output="τ"/>
			<when state="hameçon" output="ʈ"/>
			<when state="indices" output="ₜ"/>
			<when state="italique" output="𝑡"/>
			<when state="latin" output="þ"/>
			<when state="macronsouscrit" output="ṯ"/>
			<when state="monnaie" output="₸"/>
			<when state="noir" next="noir" output="🆃"/>
			<when state="pointsouscrit" output="ṭ"/>
			<when state="pointsuscrit" output="ṫ"/>
			<when state="raye" output="ŧ"/>
			<when state="science" output="⃗"/>
			<when state="scriptes" next="scriptes" output="𝓉"/>
			<when state="tildeinscrit" output="ᵵ"/>
			<when state="trema" output="þ"/>
			<when state="truc" output="🙂"/>
			<when state="typewriter" next="typewriter" output="𝚝"/>
			<when state="virgule" output="ț"/>
		</action>
		<action id="T">
			<when state="none" output="T"/>
			<when state="barre" output="Ⱦ"/>
			<when state="barrelatin" output="Ꝥ"/>
			<when state="calligraphique" next="calligraphique" output="𝓣"/>
			<when state="caron" output="Ť"/>
			<when state="cercle" output="Ⓣ"/>
			<when state="cir+" next="cir+" output="ᵀ"/>
			<when state="cir-" next="cir-" output="ᴛ"/>
			<when state="circonflexe" output="&#x0026;"/>
			<when state="circonflexesouscrit" output="Ṱ"/>
			<when state="crosse" output="Ƭ"/>
			<when state="cyril" output="Т" next="cyril"/>
			<when state="doubletrait" output="𝕥"/>
			<when state="exposant" output="ᵀ"/>
			<when state="gotiques" next="gotiques" output="𝔗"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝕿"/>
			<when state="gras" next="gras" output="𝐓"/>
			<when state="grasitalique" output="𝑻"/>
			<when state="grec" output="Τ"/>
			<when state="grec2" next="grec2" output="Τ"/>
			<when state="hameçon" output="Ʈ"/>
			<when state="indices" output="ᴛ"/>
			<when state="italique" output="𝑇"/>
			<when state="latin" output="Þ"/>
			<when state="macronsouscrit" output="Ṯ"/>
			<when state="monnaie" output="₮"/>
			<when state="pointsouscrit" output="Ṭ"/>
			<when state="pointsuscrit" output="Ṫ"/>
			<when state="raye" output="Ŧ"/>
			<when state="science" output="⃕"/>
			<when state="scriptes" next="scriptes" output="𝒯"/>
			<when state="trema" output="Þ"/>
			<when state="typewriter" next="typewriter" output="𝚃"/>
			<when state="virgule" output="Ț"/>
		</action>
		<action id="esperluette">
			<when state="none" output="&#x0026;"/>
			<when state="barrelatin" output="ꝧ"/>
			<when state="cercle" output="🆃"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ʃ"/>
			<when state="crosse" next="hameçon"/>
			<when state="cyril" output="ћ" next="cyril"/>
			<when state="fleche" output="⇦"/>
			<when state="grec2" next="grec2" output="&#x0026;"/>
			<when state="hameçon" next="latin"/>
			<when state="latin" next="hameçon"/>
			<when state="latinexposant" next="hameçon"/>
			<when state="monnaie" output="৳"/>
            <when state="science" next="fleche"/>
			<when state="trema" output="ẗ"/>
			<when state="virgule" output="ţ"/>
		</action>
		<action id="truc">
			<when state="none" next="truc"/>
			<when state="barrelatin" output="ꝧ"/>
			<when state="cercle" output="🆃"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ʃ"/>
			<when state="crosse" next="hameçon"/>
			<when state="cyril" output="ћ" next="cyril"/>
			<when state="fleche" output="⇦"/>
			<when state="grec2" next="grec2" output="&#x0026;"/>
			<when state="hameçon" next="latin"/>
			<when state="latin" next="hameçon"/>
			<when state="latinexposant" next="hameçon"/>
			<when state="monnaie" output="৳"/>
            <when state="science" next="fleche"/>
			<when state="trema" output="ẗ"/>
			<when state="truc" output="&#x0026;"/>
			<when state="virgule" output="ţ"/>
		</action>
		<action id="shalt-t">
			<when state="none" output="⬅️"/>
			<when state="barrelatin" output="Ꝧ"/>
			<when state="cyril" output="Ћ" next="cyril"/>
			<when state="monnaie" output="৲"/>
			<when state="virgule" output="Ţ"/>
		</action>
		<action id="cap-shalt-t">
			<when state="none" output="☜"/>
			<when state="barrelatin" output="Ꝧ"/>
			<when state="cyril" output="Ћ" next="cyril"/>
			<when state="monnaie" output="৲"/>
			<when state="virgule" output="Ţ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="u">
			<when state="none" output="u"/>
			<when state="aigu" output="ú"/>
			<when state="aigucorne" output="ứ"/>
			<when state="aigucedille" output="ų́"/>
			<when state="aigutilde" output="ṹ"/>
			<when state="aigutrema" output="ǘ"/>
			<when state="barre" output="ʉ"/>
			<when state="barrelatin" output="ᵿ"/>
			<when state="breve" output="ŭ"/>
			<when state="breveinverse" output="ȗ"/>
			<when state="calligraphique" next="calligraphique" output="𝓾"/>
			<when state="caron" output="ǔ"/>
			<when state="cercle" output="ⓤ"/>
			<when state="cir+" next="cir+" output="ᵘ"/>
			<when state="cir-" next="cir-" output="ᵤ"/>
			<when state="circonflexe" output="û"/>
			<when state="circonflexesouscrit" output="ṷ"/>
			<when state="corne" output="ư"/>
			<when state="crochef" output="ủ"/>
			<when state="crosse" output="ʋ"/>
			<when state="cyril" output="у" next="cyril"/>
			<when state="doubleaigu" output="ű"/>
			<when state="doublegrave" output="ȕ"/>
			<when state="doubletrait" output="𝕌"/>
			<when state="exposant" output="ᵘ"/>
			<when state="fleche" output="→&#xFE0E;"/>
			<when state="gotiques" next="gotiques" output="𝔲"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖚"/>
			<when state="gras" next="gras" output="𝐮"/>
			<when state="grasitalique" output="𝒖"/>
			<when state="grave" output="ù"/>
			<when state="gravecorne" output="ừ"/>
			<when state="grec" output="υ"/>
			<when state="grec2" next="grec2" output="υ"/>
			<when state="grecaigu" next="grec2" output="ύ"/>
			<when state="grectrema" next="grec2" output="ϋ"/>
			<when state="grectremaaigu" next="grec2" output="ΰ"/>
			<when state="hameçon" output="u˞"/>
			<when state="indices" output="ᵤ"/>
			<when state="italique" output="𝑢"/>
			<when state="latin" output="ʊ"/>
			<when state="latinexposant" output="ᶷ"/>
			<when state="macron" output="ū"/>
			<when state="macronsouscrit" output="u̱"/>
			<when state="monnaie" output="元"/>
			<when state="noir" next="noir" output="🆄"/>
			<when state="pointsouscrit" output="ụ"/>
			<when state="pointcorne" output="ự"/>
			<when state="pointsuscrit" output="u̇"/>
			<when state="raye" output="ʉ"/>
			<when state="rond" output="ů"/>
			<when state="science" output="∪"/>
			<when state="scriptes" next="scriptes" output="𝓊"/>
			<when state="space" output=" • "/>
			<when state="tilde" output="ũ"/>
			<when state="tildecorne" output="ữ"/>
			<when state="tildeinscrit" output="ṵ"/>
			<when state="trema" output="ü"/>
			<when state="tremamacron" output="ǖ"/>
			<when state="truc" output="➡&#xFE0F;"/>
			<when state="typewriter" next="typewriter" output="𝚞"/>
			<when state="virgule" output="ų"/>
		</action>
		<action id="U">
			<when state="none" output="U"/>
			<when state="aigu" output="Ú"/>
			<when state="aigucedille" output="Ų́"/>
			<when state="aigucorne" output="Ứ"/>
			<when state="aigutilde" output="Ṹ"/>
			<when state="aigutrema" output="Ǘ"/>
			<when state="barre" output="Ʉ"/>
			<when state="breve" output="Ŭ"/>
			<when state="breveinverse" output="Ȗ"/>
			<when state="calligraphique" next="calligraphique" output="𝓤"/>
			<when state="caron" output="Ǔ"/>
			<when state="cercle" output="Ⓤ"/>
			<when state="cir+" next="cir+" output="ᵁ"/>
			<when state="cir-" next="cir-" output="ᴜ"/>
			<when state="circonflexe" output="Û"/>
			<when state="circonflexesouscrit" output="Ṷ"/>
			<when state="corne" output="Ư"/>
			<when state="crochef" output="Ủ"/>
			<when state="crosse" output="Ʋ"/>
			<when state="cyril" output="У" next="cyril"/>
			<when state="doubleaigu" output="Ű"/>
			<when state="doublegrave" output="Ȕ"/>
			<when state="doubletrait" output="𝕦"/>
			<when state="exposant" output="ᵁ"/>
			<when state="fleche" output="⇢"/>
			<when state="gotiques" next="gotiques" output="𝔘"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖀"/>
			<when state="gras" next="gras" output="𝐔"/>
			<when state="grasitalique" output="𝑼"/>
			<when state="grave" output="Ù"/>
			<when state="gravecorne" output="Ừ"/>
			<when state="grec" output="Υ"/>
			<when state="grec2" next="grec2" output="Υ"/>
			<when state="grecaigu" next="grec2" output="Ύ"/>
			<when state="grectrema" next="grec2" output="Ϋ"/>
			<when state="indices" output="ᴜ"/>
			<when state="italique" output="𝑈"/>
			<when state="latin" output="Ʊ"/>
			<when state="macron" output="Ū"/>
			<when state="macronsouscrit" output="U̱"/>
			<when state="monnaie" output="圓"/>
			<when state="pointsouscrit" output="Ụ"/>
			<when state="pointcorne" output="Ự"/>
			<when state="pointsuscrit" output="U̇"/>
			<when state="raye" output="Ʉ"/>
			<when state="rond" output="Ů"/>
			<when state="science" output="⋃"/>
			<when state="scriptes" next="scriptes" output="𝒰"/>
			<when state="tilde" output="Ũ"/>
			<when state="tildecorne" output="Ữ"/>
			<when state="tildeinscrit" output="Ṵ"/>
			<when state="trema" output="Ü"/>
			<when state="tremamacron" output="Ǖ"/>
			<when state="truc" output="🠚"/>
			<when state="typewriter" next="typewriter" output="𝚄"/>
			<when state="virgule" output="Ų"/>
		</action>
		<action id="ù">
			<when state="none" output="ù"/>
			<when state="aigu" output="û"/>
			<when state="cercle" output="🆄"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ɤ"/>
			<when state="corne" output="ử"/>
			<when state="crochef" output="ử"/>
			<when state="cyril" output="ў" next="cyril"/>
			<when state="fleche" output="➡️"/>
			<when state="gras" next="gras" output="𝐮̀"/>
			<when state="grave" output="ȕ"/>
			<when state="grec" output="ϛ"/>
			<when state="grec2" output="ϛ" next="grec2"/>
			<when state="latin" output="ɥ"/>
			<when state="latinexposant" output="ᶣ"/>
			<when state="noir" next="noir" output="🆄̀"/>
			<when state="science" output="∩"/>
			<when state="space" output=" ◦ "/>
			<when state="trema" output="ǜ"/>
			<when state="tremamacron" output="ṻ"/>
			<when state="tilde" output="ʊ̃"/>
			<when state="truc" output="🠞"/>
			<when state="typewriter" next="typewriter" output="𝚞̀"/>
		</action>
		<action id="Ù">
			<when state="none" output="Ù"/>
			<when state="aigu" output="Û"/>
			<when state="corne" output="Ử"/>
			<when state="crochef" output="Ử"/>
			<when state="cyril" output="Ў" next="cyril"/>
			<when state="fleche" output="🠚"/>
			<when state="gras" next="gras" output="𝐔̀"/>
			<when state="grave" output="Ȕ"/>
			<when state="grec" output="Ϛ"/>
			<when state="grec2" output="Ϛ" next="grec2"/>
			<when state="latin" output="Ɥ"/>
			<when state="science" output="⋂"/>
			<when state="trema" output="Ǜ"/>
			<when state="tremamacron" output="Ṻ"/>
			<when state="typewriter" next="typewriter" output="𝚄̀"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="v">
			<when state="none" output="v"/>
			<when state="aigu" output="ǘ"/>
			<when state="barre" output="ꝟ"/>
			<when state="calligraphique" next="calligraphique" output="𝓿"/>
			<when state="caron" output="ǚ"/>
			<when state="cercle" output="ⓥ"/>
			<when state="cir+" next="cir+" output="ᵛ"/>
			<when state="cir-" next="cir-" output="ᵥ"/>
			<when state="circonflexe" next="caron"/>
			<when state="crosse" output="ⱱ"/>
			<when state="cyril" output="в" next="cyril"/>
			<when state="doubletrait" output="𝕍"/>
			<when state="exposant" output="ᵛ"/>
			<when state="fleche" output="⌄"/>
			<when state="gotiques" next="gotiques" output="𝔳"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖛"/>
			<when state="gras" next="gras" output="𝐯"/>
			<when state="grasitalique" output="𝒗"/>
			<when state="grave" output="ǜ"/>
			<when state="grec" output="β"/>
			<when state="grec2" next="grec2" output="β"/>
			<when state="indices" output="ᵥ"/>
			<when state="italique" output="𝑣"/>
			<when state="latin" output="ʌ"/>
			<when state="latinexposant" output="ᶺ"/>
			<when state="macron" output="ǖ"/>
			<when state="noir" next="noir" output="🆅"/>
			<when state="pointsouscrit" output="ṿ"/>
			<when state="pointsuscrit" output="v̇"/>
			<when state="rond" output="v̥"/>
			<when state="science" output="∨"/>
			<when state="science_barre" output="⊽"/>
			<when state="scriptes" next="scriptes" output="𝓋"/>
			<when state="tilde" output="ṽ"/>
			<when state="trema" output="👇"/>
			<when state="truc" output="😏"/>
			<when state="typewriter" next="typewriter" output="𝚟"/>
		</action>
		<action id="V">
			<when state="none" output="V"/>
			<when state="aigu" output="Ǘ"/>
			<when state="barre" output="Ꝟ"/>
			<when state="calligraphique" next="calligraphique" output="𝓥"/>
			<when state="caron" output="Ǚ"/>
			<when state="cercle" output="Ⓥ"/>
			<when state="cir+" next="cir+" output="ⱽ"/>
			<when state="cir-" next="cir-" output="ᴠ"/>
			<when state="circonflexe" next="caron"/>
			<when state="cyril" output="В" next="cyril"/>
			<when state="doubletrait" output="𝕧"/>
			<when state="exposant" output="ⱽ"/>
			<when state="gotiques" next="gotiques" output="𝔙"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖁"/>
			<when state="gras" next="gras" output="𝐕"/>
			<when state="grasitalique" output="𝑽"/>
			<when state="grave" output="Ǜ"/>
			<when state="grec" output="Β"/>
			<when state="grec2" next="grec2" output="Β"/>
			<when state="indices" output="ᴠ"/>
			<when state="italique" output="𝑉"/>
			<when state="latin" output="Ʌ"/>
			<when state="macron" output="Ǖ"/>
			<when state="pointsouscrit" output="Ṿ"/>
			<when state="pointsuscrit" output="V̇"/>
			<when state="science" output="⩒"/>
			<when state="scriptes" next="scriptes" output="𝒱"/>
			<when state="tilde" output="Ṽ"/>
			<when state="trema" output="☟"/>
			<when state="typewriter" next="typewriter" output="𝚅"/>
		</action>
		<action id="caron">
			<when state="none" next="caron"/>
			<when state="aigu" next="caron"/>
			<when state="barre" next="caron"/>
			<when state="breve" next="caron"/>
			<when state="caron" next="circonflexesouscrit"/>
			<when state="cercle" output="🆅"/>
			<when state="cir+" next="caron"/>
			<when state="cir-" next="caron"/>
			<when state="circonflexe" next="caron"/>
			<when state="circonflexesouscrit" next="caron"/>
			<when state="corne" next="caron"/>
			<when state="cyril" output="ѓ" next="cyril"/>
			<when state="exposant" next="caron"/>
			<when state="fleche" output="⇩"/>
			<when state="grave" next="caron"/>
			<when state="grec" next="caron"/>
			<when state="indices" next="caron"/>
			<when state="latin" output="̬"/>
			<when state="macron" next="caron"/>
			<when state="monnaie" next="caron"/>
			<when state="pointsouscrit" output="ṧ"/>
			<when state="pointsuscrit" output="ṧ"/>
			<when state="raye" next="caron"/>
			<when state="rond" next="caron"/>
			<when state="science" output="⊽"/>
			<when state="tilde" next="caron"/>
			<when state="trema" output="ǚ"/>
			<when state="virgule" next="caron"/>
		</action>
		<action id="shalt-v">
			<when state="none" output="♣️"/>
			<when state="cyril" output="Ѓ" next="cyril"/>
			<when state="pointsouscrit" output="Ṧ"/>
			<when state="pointsuscrit" output="Ṧ"/>
			<when state="trema" output="Ǚ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="w">
			<when state="none" output="w"/>
			<when state="aigu" output="ẃ"/>
			<when state="calligraphique" next="calligraphique" output="𝔀"/>
			<when state="caron" output="ů"/>
			<when state="cercle" output="ⓦ"/>
			<when state="cir+" next="cir+" output="ʷ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ŵ"/>
			<when state="crosse" output="ⱳ"/>
			<when state="cyril" output="ш" next="cyril"/>
			<when state="doubletrait" output="𝕎"/>
			<when state="exposant" output="ʷ"/>
			<when state="fleche" output="↡"/>
			<when state="gotiques" next="gotiques" output="𝔴"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖜"/>
			<when state="gras" next="gras" output="𝐰"/>
			<when state="grasitalique" output="𝒘"/>
			<when state="grave" output="ẁ"/>
			<when state="grec" output="ζ"/>
			<when state="grec2" next="grec2" output="ζ"/>
			<when state="indices" next="indices"/>
			<when state="italique" output="𝑤"/>
			<when state="latin" output="ʍ"/>
			<when state="monnaie" output="₩"/>
			<when state="noir" next="noir" output="🆆"/>
			<when state="pointsouscrit" output="ẉ"/>
			<when state="pointsuscrit" output="ẇ"/>
			<when state="rond" output="ẘ"/>
			<when state="science" output="⋯"/>
			<when state="scriptes" next="scriptes" output="𝓌"/>
			<when state="space" output=" ☒&#xFE0E; "/>
			<when state="trema" output="ẅ"/>
			<when state="truc" output="❊"/>
			<when state="typewriter" next="typewriter" output="𝚠"/>
		</action>
		<action id="W">
			<when state="none" output="W"/>
			<when state="aigu" output="Ẃ"/>
			<when state="calligraphique" next="calligraphique" output="𝓦"/>
			<when state="caron" output="Ů"/>
			<when state="cercle" output="Ⓦ"/>
			<when state="cir+" next="cir+" output="ᵂ"/>
			<when state="cir-" next="cir-" output="ᴡ"/>
			<when state="circonflexe" output="Ŵ"/>
			<when state="crosse" output="Ⱳ"/>
			<when state="cyril" output="Ш" next="cyril"/>
			<when state="doubletrait" output="𝕨"/>
			<when state="exposant" output="ᵂ"/>
			<when state="gotiques" next="gotiques" output="𝔚"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖂"/>
			<when state="gras" next="gras" output="𝐖"/>
			<when state="grasitalique" output="𝑾"/>
			<when state="grave" output="Ẁ"/>
			<when state="grec" output="Ζ"/>
			<when state="grec2" next="grec2" output="Ζ"/>
			<when state="indices" output="ᴡ"/>
			<when state="italique" output="𝑊"/>
			<when state="monnaie" output="₩"/>
			<when state="pointsouscrit" output="Ẉ"/>
			<when state="pointsuscrit" output="Ẇ"/>
			<when state="rond" output="W̊"/>
			<when state="science" output="⋮"/>
			<when state="scriptes" next="scriptes" output="𝒲"/>
			<when state="trema" output="Ẅ"/>
			<when state="typewriter" next="typewriter" output="𝚆"/>
		</action>
		<action id="bulle1">
			<when state="none" output="•"/>
			<when state="cercle" output="🆆"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="cyril" output="щ" next="cyril"/>
			<when state="fleche" output="⥆"/>
			<when state="grec2" next="grec2" output="•"/>
			<when state="latin" output="ƿ"/>
			<when state="science" output="⋱"/>
			<when state="space" output=" ✗ "/>
		</action>
		<action id="bulle2">
			<when state="none" output="✗"/>
			<when state="cyril" output="Щ" next="cyril"/>
			<when state="latin" output="Ƿ"/>
			<when state="science" output="⋰"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="x">
			<when state="none" output="x"/>
			<when state="calligraphique" next="calligraphique" output="𝔁"/>
			<when state="cercle" output="ⓧ"/>
			<when state="cir+" next="cir+" output="ˣ"/>
			<when state="cir-" next="cir-" output="ₓ"/>
			<when state="circonflexe" output="×"/>
			<when state="cyril" output="х" next="cyril"/>
			<when state="doubletrait" output="𝕏"/>
			<when state="exposant" output="ˣ"/>
			<when state="fleche" output="↺"/>
			<when state="gotiques" next="gotiques" output="𝔵"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖝"/>
			<when state="gras" next="gras" output="𝐱"/>
			<when state="grasitalique" output="𝒙"/>
			<when state="grec" output="ξ"/>
			<when state="grec2" next="grec2" output="ξ"/>
			<when state="indices" output="ₓ"/>
			<when state="italique" output="𝑥"/>
			<when state="latin" output="ꭓ"/>
			<when state="latinexposant" output="ᵡ"/>
			<when state="noir" next="noir" output="🆇"/>
			<when state="pointsouscrit" output="x̣"/>
			<when state="pointsuscrit" output="ẋ"/>
			<when state="science" output="⨯"/>
			<when state="scriptes" next="scriptes" output="𝓍"/>
			<when state="trema" output="ẍ"/>
			<when state="typewriter" next="typewriter" output="𝚡"/>
		</action>
		<action id="X">
			<when state="none" output="X"/>
			<when state="calligraphique" next="calligraphique" output="𝓧"/>
			<when state="cercle" output="Ⓧ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="×"/>
			<when state="cyril" output="Х" next="cyril"/>
			<when state="doubletrait" output="𝕩"/>
			<when state="exposant" next="exposant"/>
			<when state="gotiques" next="gotiques" output="𝔛"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖃"/>
			<when state="gras" next="gras" output="𝐗"/>
			<when state="grasitalique" output="𝑿"/>
			<when state="grec" output="Ξ"/>
			<when state="grec2" next="grec2" output="Ξ"/>
			<when state="indices" next="indices"/>
			<when state="italique" output="𝑋"/>
			<when state="latin" output="Ꭓ"/>
			<when state="pointsouscrit" output="X̣"/>
			<when state="pointsuscrit" output="Ẋ"/>
			<when state="science" output="⊻"/>
			<when state="scriptes" next="scriptes" output="𝒳"/>
			<when state="trema" output="Ẍ"/>
			<when state="typewriter" next="typewriter" output="𝚇"/>
		</action>
		<action id="|">
			<when state="none" output="|"/>
			<when state="barre" output="¦"/>
			<when state="cercle" output="🆇"/>
			<when state="cir+" next="cir+" output="ᵡ"/>
			<when state="cir-" next="cir-" output="ᵪ"/>
			<when state="cyril" output="ҳ" next="cyril"/>
			<when state="exposant" output="ᵡ"/>
			<when state="fleche" output="⤿"/>
			<when state="grec2" next="grec2" output="|"/>
			<when state="indices" output="ᵪ"/>
			<when state="latin" output="̽"/>
			<when state="science" output="∗"/>
		</action>
		<action id="shalt-x">
			<when state="none" output="®"/>
			<when state="cyril" output="Ҳ" next="cyril"/>
			<when state="science" output="⋆"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="y">
			<when state="none" output="y"/>
			<when state="aigu" output="ý"/>
			<when state="calligraphique" next="calligraphique" output="𝔂"/>
			<when state="cercle" output="ⓨ"/>
			<when state="cir+" next="cir+" output="ʸ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ŷ"/>
			<when state="corne" output="ỷ"/>
			<when state="crochef" output="ỷ"/>
			<when state="crosse" output="ƴ"/>
			<when state="cyril" output="ю" next="cyril"/>
			<when state="doubleaigu" output="y̋"/>
			<when state="doublegrave" output="y̏"/>
			<when state="doubletrait" output="𝕐"/>
			<when state="exposant" output="ʸ"/>
			<when state="fleche" output="↤"/>
			<when state="gotiques" next="gotiques" output="𝔶"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖞"/>
			<when state="gras" next="gras" output="𝐲"/>
			<when state="grasitalique" output="𝒚"/>
			<when state="grave" output="ỳ"/>
			<when state="grec" output="ψ"/>
			<when state="grec2" next="grec2" output="ψ"/>
			<when state="indices" next="indices"/>
			<when state="italique" output="𝑦"/>
			<when state="latin" output="ʏ"/>
			<when state="latinexposant" output="ᶹ"/>
			<when state="macron" output="ȳ"/>
			<when state="monnaie" output="¥"/>
			<when state="noir" next="noir" output="🆈"/>
			<when state="pointsouscrit" output="ỵ"/>
			<when state="pointsuscrit" output="ẏ"/>
			<when state="raye" output="ɏ"/>
			<when state="rond" output="ẙ"/>
			<when state="science" output="⊢"/>
			<when state="science_barre" output="⊬"/>
			<when state="scriptes" next="scriptes" output="𝓎"/>
			<when state="space" output=" ☞ "/>
			<when state="tilde" output="ỹ"/>
			<when state="trema" output="ÿ"/>
			<when state="truc" output="👎🏻"/>
			<when state="typewriter" next="typewriter" output="𝚢"/>
		</action>
		<action id="Y">
			<when state="none" output="Y"/>
			<when state="aigu" output="Ý"/>
			<when state="barrelatin" output="ƛ"/>
			<when state="calligraphique" next="calligraphique" output="𝓨"/>
			<when state="cercle" output="Ⓨ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-" output="ʏ"/>
			<when state="circonflexe" output="Ŷ"/>
			<when state="corne" output="Ỷ"/>
			<when state="crochef" output="Ỷ"/>
			<when state="crosse" output="Ƴ"/>
			<when state="cyril" output="Ю" next="cyril"/>
			<when state="doubleaigu" output="Y̋"/>
			<when state="doublegrave" output="Y̏"/>
			<when state="doubletrait" output="𝕪"/>
			<when state="exposant" next="exposant"/>
			<when state="gotiques" next="gotiques" output="𝔜"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖄"/>
			<when state="gras" next="gras" output="𝐘"/>
			<when state="grasitalique" output="𝒀"/>
			<when state="grave" output="Ỳ"/>
			<when state="grec" output="Ψ"/>
			<when state="grec2" next="grec2" output="Ψ"/>
			<when state="indices" output="ʏ"/>
			<when state="italique" output="𝑌"/>
			<when state="latin" output="ʎ"/>
			<when state="macron" output="Ȳ"/>
			<when state="monnaie" output="円"/>
			<when state="pointsouscrit" output="Ỵ"/>
			<when state="pointsuscrit" output="Ẏ"/>
			<when state="raye" output="Ɏ"/>
			<when state="rond" output="Y̊"/>
			<when state="science" output="⊣"/>
			<when state="scriptes" next="scriptes" output="𝒴"/>
			<when state="tilde" output="Ỹ"/>
			<when state="trema" output="Ÿ"/>
			<when state="typewriter" next="typewriter" output="𝚈"/>
		</action>
		<action id="pointsuscrit">
			<when state="none" next="pointsuscrit"/>
			<when state="aigu" output="ọ́"/>
			<when state="barre" next="pointsuscrit"/>
			<when state="breve" output="ặ"/>
			<when state="caron" output="ṧ"/>
			<when state="cercle" output="🆈"/>
			<when state="cir+" next="pointsuscrit"/>
			<when state="cir-" next="pointsuscrit"/>
			<when state="circonflexe" next="circonflexepoint"/>
			<when state="circonflexepoint" next="circonflexe"/>
			<when state="corne" next="pointcorne"/>
			<when state="cyril" output="ї" next="cyril"/>
			<when state="exposant" next="pointsuscrit"/>
			<when state="fleche" output="↙"/>
			<when state="grave" output="ọ̀"/>
			<when state="grec" next="pointsuscrit"/>
			<when state="indices" next="pointsuscrit"/>
			<when state="latin" output="ȝ"/>
			<when state="macron" next="macronpoint"/>
			<when state="macronpoint" next="macron"/>
			<when state="monnaie" next="pointsuscrit"/>
			<when state="pointcorne" next="corne"/>
			<when state="pointsouscrit" next="pointsuscrit"/>
			<when state="pointsuscrit" next="pointsouscrit"/>
			<when state="raye" next="pointsuscrit"/>
			<when state="rond" next="pointsuscrit"/>
			<when state="science" output="⋉"/>
			<when state="space" output=" ☛ "/>
			<when state="tilde" next="pointsuscrit"/>
			<when state="trema" output="ÿ"/>
			<when state="virgule" next="pointsuscrit"/>
		</action>
		<action id="sh-alt-52">
			<when state="none" output="⌥"/>
			<when state="aigu" output="Ọ́"/>
			<when state="breve" output="Ặ"/>
			<when state="caron" output="Ṧ"/>
			<when state="cyril" output="Ї" next="cyril"/>
			<when state="grave" output="Ọ̀"/>
			<when state="latin" output="Ȝ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="z">
			<when state="none" output="z"/>
			<when state="aigu" output="ź"/>
			<when state="barre" output="ƶ"/>
			<when state="calligraphique" next="calligraphique" output="𝔃"/>
			<when state="caron" output="ž"/>
			<when state="cercle" output="ⓩ"/>
			<when state="cir+" next="cir+" output="ᶻ"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" output="ẑ"/>
			<when state="cyril" output="з" next="cyril"/>
			<when state="doubletrait" output="ℤ"/>
			<when state="exposant" output="ᶻ"/>
			<when state="fleche" output="➜"/>
			<when state="gotiques" next="gotiques" output="𝔷"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖟"/>
			<when state="gras" next="gras" output="𝐳"/>
			<when state="grasitalique" output="𝒛"/>
			<when state="grave" output="z̀"/>
			<when state="grec" output="ζ"/>
			<when state="grec2" next="grec2" output="ζ"/>
			<when state="hameçon" output="ʐ"/>
			<when state="indices" next="indices"/>
			<when state="italique" output="𝑧"/>
			<when state="latin" output="ʒ"/>
			<when state="latinexposant" output="ᶾ"/>
			<when state="macronsouscrit" output="ẕ"/>
			<when state="noir" next="noir" output="🆉"/>
			<when state="pointsouscrit" output="ẓ"/>
			<when state="pointsuscrit" output="ż"/>
			<when state="raye" output="ƶ"/>
			<when state="rond" output="z̥"/>
			<when state="science" next="science_barre"/>
			<when state="science_barre" next="science"/>
			<when state="scriptes" next="scriptes" output="𝓏"/>
			<when state="tildeinscrit" output="ᵶ"/>
			<when state="trema" output="ż"/>
			<when state="typewriter" next="typewriter" output="𝚣"/>
		</action>
		<action id="Z">
			<when state="none" output="Z"/>
			<when state="aigu" output="Ź"/>
			<when state="barre" output="Ƶ"/>
			<when state="calligraphique" next="calligraphique" output="𝓩"/>
			<when state="caron" output="Ž"/>
			<when state="cercle" output="Ⓩ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-" output="ᴢ"/>
			<when state="circonflexe" output="Ẑ"/>
			<when state="cyril" output="З" next="cyril"/>
			<when state="doubletrait" output="𝕫"/>
			<when state="exposant" next="exposant"/>
			<when state="gotiques" next="gotiques" output="ℨ"/>
			<when state="gotiquesgras" next="gotiquesgras" output="𝖅"/>
			<when state="gras" next="gras" output="𝐙"/>
			<when state="grasitalique" output="𝒁"/>
			<when state="grave" output="Z̀"/>
			<when state="grec" output="Ζ"/>
			<when state="grec2" next="grec2" output="Ζ"/>
			<when state="indices" output="ᴢ"/>
			<when state="italique" output="𝑍"/>
			<when state="latin" output="Ʒ"/>
			<when state="macronsouscrit" output="Ẕ"/>
			<when state="pointsouscrit" output="Ẓ"/>
			<when state="pointsuscrit" output="Ż"/>
			<when state="raye" output="Ƶ"/>
			<when state="science" next="science_barre"/>
			<when state="science_barre" next="science"/>
			<when state="scriptes" next="scriptes" output="𝒵"/>
			<when state="trema" output="Ż"/>
			<when state="typewriter" next="typewriter" output="𝚉"/>
		</action>
		<action id="fleche">
			<when state="none" next="fleche"/>
			<when state="aigu" next="fleche"/>
			<when state="barre" next="fleche"/>
			<when state="breve" next="fleche"/>
			<when state="caron" output="ǯ"/>
			<when state="cercle" output="🆉"/>
			<when state="cir+" next="fleche"/>
			<when state="cir-" next="fleche"/>
			<when state="circonflexe" next="fleche"/>
			<when state="corne" next="fleche"/>
			<when state="cyril" output="ѕ" next="cyril"/>
			<when state="exposant" next="fleche"/>
			<when state="fleche" output="➼"/>
			<when state="grave" next="fleche"/>
			<when state="grec" next="fleche"/>
			<when state="grec2" next="fleche"/>
			<when state="hameçon" output="ȥ"/>
			<when state="indices" next="fleche"/>
			<when state="latin" output="ʑ"/>
			<when state="macron" next="fleche"/>
			<when state="monnaie" next="fleche"/>
			<when state="pointsuscrit" next="fleche"/>
			<when state="raye" next="fleche"/>
			<when state="rond" next="fleche"/>
			<when state="science" next="fleche"/>
			<when state="tilde" next="fleche"/>
			<when state="trema" next="fleche"/>
			<when state="virgule" next="fleche"/>
		</action>
		<action id="shalt-z">
			<when state="none" output="™"/>
			<when state="caron" output="Ǯ"/>
			<when state="cyril" output="Ѕ" next="cyril"/>
			<when state="hameçon" output="Ȥ"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="ç">
			<when state="none" output="ç"/>
			<when state="aigu" output="ḉ"/>
			<when state="barre" output="ẜ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="science"/>
			<when state="cyril" output="щ" next="cyril"/>
			<when state="exposant" next="exposant"/>
			<when state="fleche" output="⏎"/>
			<when state="gras" next="gras" output="𝐜̧"/>
			<when state="grec" next="science"/>
			<when state="grec2" next="grec2" output="&#x000A;"/>
			<when state="indices" next="indices"/>
			<when state="latin" output="ſ"/>
			<when state="monnaie" output="©"/>
			<when state="noir" next="noir" output="🅲̧"/>
			<when state="pointsuscrit" output="ẛ"/>
			<when state="raye" output="ẝ"/>
			<when state="science" next="grec"/>
			<when state="trema" next="cyril"/>
			<when state="typewriter" next="typewriter" output="𝚌̧"/>
		</action>
		<action id="Ç">
			<when state="none" output="Ç"/>
			<when state="aigu" output="Ḉ"/>
			<when state="cir+" next="cir+"/>
			<when state="cir-" next="cir-"/>
			<when state="circonflexe" next="science"/>
			<when state="cyril" output="Щ" next="cyril"/>
			<when state="exposant" next="exposant"/>
			<when state="gras" next="gras" output="𝐂̧"/>
			<when state="grec" next="science"/>
			<when state="grec2" next="grec2" output="&#x000A;"/>
			<when state="indices" next="indices"/>
			<when state="monnaie" output="🄯"/>
			<when state="science" next="grec"/>
			<when state="trema" next="cyril"/>
			<when state="typewriter" next="typewriter" output="𝙲̧"/>
		</action>
		<action id="corne">
			<when state="none" next="corne"/>
			<when state="aigu" next="aigucorne"/>
			<when state="aigucorne" next="aigu"/>
			<when state="barre" next="corne"/>
			<when state="breve" output="ẳ"/>
			<when state="caron" next="corne"/>
			<when state="circonflexe" next="circonflexecrochef"/>
			<when state="circonflexecrochef" next="circonflexe"/>
			<when state="corne" next="crochef"/>
			<when state="crochef" next="corne"/>
			<when state="cyril" output="&#x0026;" next="cyril"/>
			<when state="exposant" next="corne"/>
			<when state="fleche" output="⎋"/>
			<when state="grave" next="gravecorne"/>
			<when state="gravecorne" next="grave"/>
			<when state="grec" next="corne"/>
			<when state="grec2" next="grec2" output="&#x000A;"/>
			<when state="indices" next="corne"/>
			<when state="latin" output="̥"/>
			<when state="macron" next="corne"/>
			<when state="monnaie" next="corne"/>
			<when state="pointcorne" next="pointsuscrit"/>
			<when state="pointsouscrit" next="pointcorne"/>
			<when state="pointsuscrit" next="pointcorne"/>
			<when state="rond" next="corne"/>
			<when state="science" next="corne"/>
			<when state="tilde" next="tildecorne"/>
			<when state="tildecorne" next="tilde"/>
			<when state="trema" next="cyril"/>
			<when state="virgule" next="corne"/>
		</action>
		<action id="shalt-ç">
			<when state="none" output="🄯"/>
			<when state="breve" output="Ẳ"/>
			<when state="cyril" output="🄯" next="cyril"/>
			<when state="grec2" next="grec2" output="&#x000A;"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

		<action id="num0">
			<when state="none" output="0"/>
			<when state="cercle" output="⓾"/>
			<when state="cir+" next="cir+" output="⁰"/>
			<when state="cir-" next="cir-" output="₀"/>
			<when state="circonflexe" output="⁰"/>
			<when state="doubletrait" output="𝟘"/>
			<when state="exposant" output="⁰"/>
			<when state="fleche" output="↕️"/>
			<when state="indices" output="₀"/>
			<when state="latin" output="̹"/>
			<when state="noir" next="noir" output="0️⃣"/>
			<when state="rond" output="❿"/>
			<when state="science" output="⌉"/>
			<when state="space" output="​"/>
			<when state="trema" output="₀"/>
			<when state="typewriter" next="typewriter" output="𝟶"/>
			<when state="virgule" output="♜"/>
		</action>

		<action id="num1">
			<when state="none" output="1"/>
			<when state="cercle" output="⓵"/>
			<when state="cir+" next="cir+" output="¹"/>
			<when state="cir-" next="cir-" output="₁"/>
			<when state="circonflexe" output="¹"/>
			<when state="doubletrait" output="𝟙"/>
			<when state="exposant" output="¹"/>
			<when state="fleche" output="↙️"/>
			<when state="indices" output="₁"/>
			<when state="latin" output="‹"/>
			<when state="noir" next="noir" output="1️⃣"/>
			<when state="rond" output="❶"/>
			<when state="science" output="⟨"/>
			<when state="space" output=" "/>
			<when state="trema" output="₁"/>
			<when state="typewriter" next="typewriter" output="𝟷"/>
			<when state="virgule" output="♖"/>
		</action>

		<action id="num2">
			<when state="none" output="2"/>
			<when state="cercle" output="⓶"/>
			<when state="cir+" next="cir+" output="²"/>
			<when state="cir-" next="cir-" output="₂"/>
			<when state="circonflexe" output="²"/>
			<when state="doubletrait" output="𝟚"/>
			<when state="exposant" output="²"/>
			<when state="fleche" output="⬇️"/>
			<when state="indices" output="₂"/>
			<when state="latin" output="›"/>
			<when state="noir" next="noir" output="2️⃣"/>
			<when state="rond" output="❷"/>
			<when state="science" output="⟩"/>
			<when state="space" output=" "/>
			<when state="trema" output="₂"/>
			<when state="typewriter" next="typewriter" output="𝟸"/>
			<when state="virgule" output="♘"/>
		</action>

		<action id="num3">
			<when state="none" output="3"/>
			<when state="cercle" output="⓷"/>
			<when state="cir+" next="cir+" output="³"/>
			<when state="cir-" next="cir-" output="₃"/>
			<when state="circonflexe" output="³"/>
			<when state="doubletrait" output="𝟛"/>
			<when state="exposant" output="³"/>
			<when state="fleche" output="↘️"/>
			<when state="indices" output="₃"/>
			<when state="latin" output="ʼ"/>
			<when state="noir" next="noir" output="3️⃣"/>
			<when state="rond" output="❸"/>
			<when state="science" output="⦀"/>
			<when state="space" output=" "/>
			<when state="trema" output="₃"/>
			<when state="typewriter" next="typewriter" output="𝟹"/>
			<when state="virgule" output="♗"/>
		</action>

		<action id="num4">
			<when state="none" output="4"/>
			<when state="cercle" output="⓸"/>
			<when state="cir+" next="cir+" output="⁴"/>
			<when state="cir-" next="cir-" output="₄"/>
			<when state="circonflexe" output="⁴"/>
			<when state="doubletrait" output="𝟜"/>
			<when state="exposant" output="⁴"/>
			<when state="fleche" output="⬅️"/>
			<when state="indices" output="₄"/>
			<when state="latin" output="̙"/>
			<when state="noir" next="noir" output="4️⃣"/>
			<when state="rond" output="❹"/>
			<when state="science" output="∓"/>
			<when state="space" output=" "/>
			<when state="trema" output="₄"/>
			<when state="typewriter" next="typewriter" output="𝟺"/>
			<when state="virgule" output="♕"/>
		</action>

		<action id="num5">
			<when state="none" output="5"/>
			<when state="cercle" output="⓹"/>
			<when state="cir+" next="cir+" output="⁵"/>
			<when state="cir-" next="cir-" output="₅"/>
			<when state="circonflexe" output="⁵"/>
			<when state="doubletrait" output="𝟝"/>
			<when state="exposant" output="⁵"/>
			<when state="fleche" output="↔️"/>
			<when state="indices" output="₅"/>
			<when state="latin" output="̘"/>
			<when state="noir" next="noir" output="5️⃣"/>
			<when state="rond" output="❺"/>
			<when state="science" output="⨁"/>
			<when state="space" output=" "/>
			<when state="trema" output="₅"/>
			<when state="typewriter" next="typewriter" output="𝟻"/>
			<when state="virgule" output="♔"/>
		</action>

		<action id="num6">
			<when state="none" output="6"/>
			<when state="cercle" output="⓺"/>
			<when state="cir+" next="cir+" output="⁶"/>
			<when state="cir-" next="cir-" output="₆"/>
			<when state="circonflexe" output="⁶"/>
			<when state="doubletrait" output="𝟞"/>
			<when state="exposant" output="⁶"/>
			<when state="fleche" output="➡️"/>
			<when state="indices" output="₆"/>
			<when state="latin" output="⁎"/>
			<when state="noir" next="noir" output="6️⃣"/>
			<when state="rond" output="❻"/>
			<when state="science" output="⨂"/>
			<when state="space" output=" "/>
			<when state="trema" output="₆"/>
			<when state="typewriter" next="typewriter" output="𝟼"/>
			<when state="virgule" output="♚"/>
		</action>

		<action id="num7">
			<when state="none" output="7"/>
			<when state="cercle" output="⓻"/>
			<when state="cir+" next="cir+" output="⁷"/>
			<when state="cir-" next="cir-" output="₇"/>
			<when state="circonflexe" output="⁷"/>
			<when state="doubletrait" output="𝟟"/>
			<when state="exposant" output="⁷"/>
			<when state="fleche" output="↖️"/>
			<when state="indices" output="₇"/>
			<when state="latin" output="̪"/>
			<when state="noir" next="noir" output="7️⃣"/>
			<when state="rond" output="❼"/>
			<when state="science" output="∕"/>
			<when state="trema" output="₇"/>
			<when state="typewriter" next="typewriter" output="𝟽"/>
			<when state="virgule" output="♛"/>
		</action>

		<action id="num8">
			<when state="none" output="8"/>
			<when state="cercle" output="⓼"/>
			<when state="cir+" next="cir+" output="⁸"/>
			<when state="cir-" next="cir-" output="₈"/>
			<when state="circonflexe" output="⁸"/>
			<when state="doubletrait" output="𝟠"/>
			<when state="exposant" output="⁸"/>
			<when state="fleche" output="⬆️"/>
			<when state="indices" output="₈"/>
			<when state="latin" output="̺"/>
			<when state="noir" next="noir" output="8️⃣"/>
			<when state="rond" output="❽"/>
			<when state="science" output="∝"/>
			<when state="space" output="&#x2060;"/>
			<when state="trema" output="₈"/>
			<when state="typewriter" next="typewriter" output="𝟾"/>
			<when state="virgule" output="♝"/>
		</action>

		<action id="num9">
			<when state="none" output="9"/>
			<when state="cercle" output="⓽"/>
			<when state="cir+" next="cir+" output="⁹"/>
			<when state="cir-" next="cir-" output="₉"/>
			<when state="circonflexe" output="⁹"/>
			<when state="doubletrait" output="𝟡"/>
			<when state="exposant" output="⁹"/>
			<when state="fleche" output="↗️"/>
			<when state="indices" output="₉"/>
			<when state="latin" output="̜"/>
			<when state="noir" next="noir" output="9️⃣"/>
			<when state="rond" output="❾"/>
			<when state="science" output="⌈"/>
			<when state="space" output=" "/>
			<when state="trema" output="₉"/>
			<when state="typewriter" next="typewriter" output="𝟿"/>
			<when state="virgule" output="♞"/>
		</action>

		<action id="num,">
			<when state="none" output=","/>
			<when state="noir" next="noir" output="🔟"/>
			<when state="typewriter" next="typewriter" output=","/>
		</action>

		<action id="num-">
			<when state="none" output="-"/>
			<when state="cir+" next="cir+" output="⁻"/>
			<when state="cir-" next="cir-" output="₋"/>
			<when state="circonflexe" output="⁻"/>
			<when state="exposant" output="⁻"/>
			<when state="fleche" output="⏬"/>
			<when state="indices" output="₋"/>
			<when state="space" output="⧿"/>
			<when state="trema" output="₋"/>
			<when state="typewriter" next="typewriter" output="-"/>
		</action>

		<action id="num+">
			<when state="none" output="+"/>
			<when state="cir+" next="cir+" output="⁺"/>
			<when state="cir-" next="cir-" output="₊"/>
			<when state="circonflexe" output="⁺"/>
			<when state="exposant" output="⁺"/>
			<when state="fleche" output="⏫"/>
			<when state="indices" output="₊"/>
			<when state="space" output="⧾"/>
			<when state="trema" output="₊"/>
		</action>

		<action id="num*">
			<when state="none" output="*"/>
			<when state="fleche" output="🔄"/>
			<when state="noir" next="noir" output="*️⃣"/>
		</action>

		<action id="num/">
			<when state="none" output="/"/>
			<when state="fleche" output="⏪"/>
		</action>

		<action id="num=">
			<when state="none" output="="/>
			<when state="cir+" next="cir+" output="⁼"/>
			<when state="cir-" next="cir-" output="₌"/>
			<when state="circonflexe" output="⁼"/>
			<when state="exposant" output="⁼"/>
			<when state="fleche" output="⏩"/>
			<when state="indices" output="₌"/>
			<when state="noir" next="noir" output="#️⃣"/>
			<when state="trema" output="₌"/>
		</action>

<!-- _/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/_/ -->

	</actions>
	<terminators>
		<when state="aigu" output="´"/>
		<when state="aigucedille" output="ǫ́"/>
		<when state="aigucorne" output="ớ"/>
		<when state="aigumacron" output="ṓ"/>
		<when state="aigutilde" output="ṍ"/>
		<when state="aigutrema" output="ǘ"/>
		<when state="barre" output=" ̷"/>
		<when state="barrelatin" output="Ł"/>
		<when state="breve" output=" ̆"/>
		<when state="breveinverse" output=" ̑"/>
		<when state="calligraphique" output="•"/>
		<when state="caron" output=" ̌"/>
		<when state="cercle" output="◯"/>
		<when state="cir+" output="⁺"/>
		<when state="cir-" output="₋"/>
		<when state="circonflexe" output="ˆ"/>
		<when state="circonflexeaigu" output="ố"/>
		<when state="circonflexecrochef" output="ổ"/>
		<when state="circonflexegrave" output="ồ"/>
		<when state="circonflexepoint" output="ộ"/>
		<when state="circonflexesouscrit" output=" ̭"/>
		<when state="circonflexetilde" output="ỗ"/>
		<when state="corne" output=" ̛"/>
		<when state="crochef" output=" ̉"/>
		<when state="crosse" output="ƈ"/>
		<when state="doubleaigu" output=" ̋"/>
		<when state="doublegrave" output=" ̏"/>
		<when state="doubletrait" output="ℕ"/>
		<when state="exposant" output="ᵉ"/>
		<when state="fleche" output="→"/>
		<when state="gotiques" output="◦"/>
		<when state="gotiquesgras" output="•"/>
		<when state="gras" output="•"/>
		<when state="grasitalique" output="𝒙"/>
		<when state="grave" output="\`"/>
		<when state="gravecorne" output="ờ"/>
		<when state="gravemacron" output="ṑ"/>
		<when state="grec" output="µ"/>
		<when state="grecaigu" output="΄"/>
		<when state="grectrema" output="¨"/>
		<when state="grectremaaigu" output="΅"/>
		<when state="hameçon" output="˞"/>
		<when state="indices" output="ᵢ"/>
		<when state="italique" output="𝑥"/>
		<when state="latin" output="L"/>
		<when state="latinexposant" output="ᵋ"/>
		<when state="macron" output=" ̄"/>
		<when state="macronpoint" output="ȱ"/>
		<when state="macronsouscrit" output=" ̱"/>
		<when state="monnaie" output="¤"/>
		<when state="noir" output="▪︎"/>
		<when state="pointcorne" output="ợ"/>
		<when state="pointsouscrit" output=" ̣"/>
		<when state="pointsuscrit" output=" ̇"/>
		<when state="raye" output=" ̶"/>
		<when state="rond" output="˚"/>
		<when state="science" output="∞"/>
		<when state="science_barre" output="∞̸"/>
		<when state="scriptes" output="◦"/>
		<when state="space" output=" "/>
		<when state="tilde" output="˜"/>
		<when state="tildebarre" output="≁"/>
		<when state="tildecorne" output="ỡ"/>
		<when state="tildeinscrit" output="˷"/>
		<when state="trema" output="¨"/>
		<when state="tremamacron" output="ȫ"/>
		<when state="truc" output="&#x0026;"/>
		<when state="typewriter" output="▫︎"/>
		<when state="virgule" output=" ̧"/>
	</terminators>
</keyboard>`;export{e as default};