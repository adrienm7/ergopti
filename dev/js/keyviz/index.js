var e=Object.freeze([[`Space`,49],[`Digit1`,18],[`Digit2`,19],[`Digit3`,20],[`Digit4`,21],[`Digit5`,23],[`Digit6`,22],[`Digit7`,26],[`Digit8`,28],[`Digit9`,25],[`Digit0`,29],[`Minus`,27],[`Equal`,24],[`KeyQ`,12],[`KeyW`,13],[`KeyE`,14],[`KeyR`,15],[`KeyT`,17],[`KeyY`,16],[`KeyU`,32],[`KeyI`,34],[`KeyO`,31],[`KeyP`,35],[`BracketLeft`,33],[`BracketRight`,30],[`KeyA`,0],[`KeyS`,1],[`KeyD`,2],[`KeyF`,3],[`KeyG`,5],[`KeyH`,4],[`KeyJ`,38],[`KeyK`,40],[`KeyL`,37],[`Semicolon`,41],[`Quote`,39],[`Backslash`,42],[`KeyZ`,6],[`KeyX`,7],[`KeyC`,8],[`KeyV`,9],[`KeyB`,11],[`KeyN`,45],[`KeyM`,46],[`Comma`,43],[`Period`,47],[`Slash`,44],[`IntlYen`,93],[`IntlRo`,94],[`NumpadComma`,95]]),t=Object.freeze({ansi:Object.freeze([[`Backquote`,50],[`IntlBackslash`,10]]),iso:Object.freeze([[`Backquote`,10],[`IntlBackslash`,50]])});Object.freeze(Object.keys(t));var n=Object.freeze(e.map(([e])=>e).concat(t.ansi.map(([e])=>e))),r=Object.freeze({shift:`shift`,rightShift:`shift`,anyShift:`shift`,option:`option`,rightOption:`option`,anyOption:`option`,control:`control`,rightControl:`control`,anyControl:`control`,command:`command`,caps:`caps`}),i=new Set([`keyboard`,`layouts`,`layout`,`modifierMap`,`keyMapSelect`,`modifier`,`keyMapSet`,`keyMap`,`key`,`actions`,`action`,`when`,`terminators`]),a=Object.freeze({lt:`<`,gt:`>`,amp:`&`,quot:`"`,apos:`'`}),o=`none`,s=1114111,c=/[\u0000-\u001F\u007F-\u009F]/,l=Object.freeze([Object.freeze({id:`base`,modifiers:Object.freeze([])}),Object.freeze({id:`shift`,modifiers:Object.freeze([`shift`])}),Object.freeze({id:`option`,modifiers:Object.freeze([`option`])}),Object.freeze({id:`shift_option`,modifiers:Object.freeze([`shift`,`option`])}),Object.freeze({id:`caps`,modifiers:Object.freeze([`caps`])}),Object.freeze({id:`caps_shift`,modifiers:Object.freeze([`caps`,`shift`])}),Object.freeze({id:`caps_option`,modifiers:Object.freeze([`caps`,`option`])}),Object.freeze({id:`caps_shift_option`,modifiers:Object.freeze([`caps`,`shift`,`option`])}),Object.freeze({id:`command`,modifiers:Object.freeze([`command`])}),Object.freeze({id:`control`,modifiers:Object.freeze([`control`])})]),u=class extends Error{constructor(e,t){super(t===void 0?e:`${e}: ${t}`),this.name=`KeylayoutError`,this.code=e}};function d(e){return e.replace(/&(#x[0-9A-Fa-f]+|#[0-9]+|[A-Za-z]+);/g,(e,t)=>{let n;if(t.startsWith(`#x`))n=parseInt(t.slice(2),16);else if(t.startsWith(`#`))n=parseInt(t.slice(1),10);else return Object.prototype.hasOwnProperty.call(a,t)?a[t]:e;if(!(n<=s)||n>=55296&&n<=57343)throw new u(`keylayout_entity`,e);return String.fromCodePoint(n)})}function f(e){let t=[],n=0;for(;;){let r=e.indexOf(`<!--`,n);if(r===-1)break;let i=e.indexOf(`-->`,r+4);if(i===-1)break;t.push(e.slice(n,r)),n=i+3}return t.push(e.slice(n)),t.join(``)}var p=/[A-Za-z][A-Za-z0-9]*/y,m=/\s+/y,h=/[A-Za-z_:][\w:.-]*/y,g=/\s*=\s*(["'])/y,_=/\s*/y;function v(e,t,n){return e.lastIndex=n,e.exec(t)}function y(e,t){let n=t+1,r=!1;e[n]===`/`&&(r=!0,n++);let i=v(p,e,n);if(!i)return null;n+=i[0].length;let a={};for(;;){let t=v(m,e,n);if(!t)break;let r=n+t[0].length,i=v(h,e,r);if(!i)break;let o=r+i[0].length,s=v(g,e,o);if(!s)break;let c=o+s[0].length,l=e.indexOf(s[1],c);if(l===-1)break;a[i[0]]=d(e.slice(c,l)),n=l+1}n+=v(_,e,n)[0].length;let o=!1;return e[n]===`/`&&(o=!0,n++),e[n]===`>`?{closing:r,name:i[0],attrs:a,selfClosing:o,next:n+1}:null}function b(e,t){let n=/^<\/?([A-Za-z][A-Za-z0-9]*)[\s/>]/.exec(e.slice(t,t+64));return n!==null&&i.has(n[1])}function x(e,t){if(e===void 0||!/^\s*\d+\s*$/.test(e))throw new u(t,e);return parseInt(e,10)}function S(e){let t=new Set,n=new Set;for(let i of e.split(/\s+/)){if(i===``)continue;let e=i.endsWith(`?`),a=e?i.slice(0,-1):i;if(!Object.prototype.hasOwnProperty.call(r,a))throw new u(`keylayout_modifier_token`,i);(e?n:t).add(r[a])}return{required:[...t].sort(),optional:[...n].filter(e=>!t.has(e)).sort()}}function C(e){if(typeof e!=`string`)throw new u(`keylayout_text`);let t=f(e),n=``,r=[],i=new Map,a=new Map,s=new Map,c=new Map,l=null,d=null,p=null,m=null,h=null,g=!1,_=0;for(;;){let e=t.indexOf(`<`,_);if(e===-1)break;let f=y(t,e);if(!f){if(b(t,e))throw new u(`keylayout_malformed_tag`,`line ${t.slice(0,e).split(`
`).length}`);_=e+1;continue}_=f.next;let{attrs:v}=f;if(f.closing)f.name===`modifierMap`?l=null:f.name===`keyMapSelect`?d=null:f.name===`keyMapSet`?p=null:f.name===`keyMap`?m=null:f.name===`action`?h=null:f.name===`terminators`&&(g=!1);else switch(f.name){case`keyboard`:n=v.name??``;break;case`layout`:r.push(v);break;case`modifierMap`:if(v.id===void 0)throw new u(`keylayout_modifier_map_id`);l={default_index:x(v.defaultIndex??`0`,`keylayout_default_index`),selects:[]},i.set(v.id,l),f.selfClosing&&(l=null);break;case`keyMapSelect`:l&&(d={index:x(v.mapIndex,`keylayout_map_index`),modifiers:[]},l.selects.push(d),f.selfClosing&&(d=null));break;case`modifier`:d&&d.modifiers.push(S(v.keys??``));break;case`keyMapSet`:if(v.id===void 0)throw new u(`keylayout_key_map_set_id`);a.has(v.id)||a.set(v.id,new Map),p={id:v.id,maps:a.get(v.id)},f.selfClosing&&(p=null);break;case`keyMap`:if(p){let e=x(v.index,`keylayout_key_map_index`);p.maps.has(e)||p.maps.set(e,{index:e,keys:new Map}),m=p.maps.get(e),v.baseIndex!==void 0&&(m.base={set:v.baseMapSet??p.id,index:x(v.baseIndex,`keylayout_base_index`)}),f.selfClosing&&(m=null)}break;case`key`:if(p&&m){let e=x(v.code,`keylayout_key_code`);if(m.keys.has(e))break;v.output===void 0?v.action!==void 0&&m.keys.set(e,{code:e,action:v.action}):m.keys.set(e,{code:e,output:v.output})}break;case`action`:if(v.id===void 0)throw new u(`keylayout_action_id`);s.has(v.id)?h={whens:new Map,discarded:!0}:(h={id:v.id,whens:new Map},s.set(v.id,h)),f.selfClosing&&(h=null);break;case`when`:if(h){let e=v.state??o;if(!h.whens.has(e)){let t={state:e};v.output!==void 0&&v.output!==``&&(t.output=v.output),v.next!==void 0&&(t.next=v.next),h.whens.set(e,t)}}else g&&v.state!==void 0&&!c.has(v.state)&&c.set(v.state,v.output??``);break;case`terminators`:g=!f.selfClosing}}let v=r.find(e=>e.first===`0`);if(!v)throw new u(`keylayout_no_layout`);let C=v.mapSet??``,w=v.modifiers??``;if(!a.has(C))throw new u(`keylayout_no_map_set`,C);if(!i.has(w))throw new u(`keylayout_no_modifier_map`,w);let T=i.get(w);return{schema:1,name:n,map_set:C,default_index:T.default_index,selects:T.selects,key_map_sets:[...a].map(([e,t])=>({id:e,key_maps:[...t.values()].map(e=>{let t={index:e.index};return e.base&&(t.base=e.base),t.keys=[...e.keys.values()],t})})),actions:[...s.values()].map(e=>({id:e.id,whens:[...e.whens.values()]})),terminators:[...c].map(([e,t])=>({state:e,output:t}))}}function w(e,t){for(let n of e.required)if(!t.has(n))return!1;for(let n of t)if(!e.required.includes(n)&&!e.optional.includes(n))return!1;return!0}function T(e,t){let n=new Set(t);for(let t of e.selects)for(let e of t.modifiers)if(w(e,n))return t.index;return e.default_index}function E(e){if(!e||e.schema!==1)throw new u(`keylayout_schema`,String(e&&e.schema));let t=new Map;for(let n of e.key_map_sets){let e=new Map;for(let t of n.key_maps)e.set(t.index,{base:t.base,keys:new Map(t.keys.map(e=>[e.code,e]))});t.set(n.id,e)}let n=new Map(e.actions.map(e=>[e.id,new Map(e.whens.map(e=>[e.state,e]))])),r=new Map(e.terminators.map(e=>[e.state,e.output]));for(let[,e]of t)for(let[,r]of e){let e=new Set,i=r;for(;i&&i.base;){if(e.has(i))throw new u(`keylayout_base_cycle`);e.add(i);let n=t.get(i.base.set);if(!n||!n.has(i.base.index))throw new u(`keylayout_undefined_base`,`${i.base.set}/${i.base.index}`);i=n.get(i.base.index)}for(let e of r.keys.values())if(e.action!==void 0&&!n.has(e.action))throw new u(`keylayout_undefined_action`,e.action)}return{sets:t,actions:n,terminators:r}}function D(e,t,n,r){let i=e.sets.get(t.map_set),a=i.get(n);for(;a;){if(a.keys.has(r))return a.keys.get(r);if(!a.base)return null;i=e.sets.get(a.base.set),a=i.get(a.base.index)}return null}function O(e){return c.test(e)||e===``?{kind:`control`,text:e}:{kind:`text`,text:e}}function k(e,t){return t.next!==void 0&&t.next!==``&&t.next!==o?{kind:`dead`,state:t.next,terminator:e.terminators.get(t.next)??``}:t.output===void 0?null:O(t.output)}function A(e,t,n){if(!t)return null;if(t.output!==void 0)return n===o?O(t.output):null;let r=e.actions.get(t.action).get(n);return r?k(e,r):null}function j(n,r={}){let i=r.convention??`ansi`,a=function(n){if(!Object.prototype.hasOwnProperty.call(t,n))throw Error(`keyviz: unknown key code convention « ${n} »`);return new Map(e.concat(t[n]).map(([e,t])=>[t,e]))}(i),s=E(n),c=[],u={},d=new Map;for(let e of l){let t=T(n,e.modifiers);if(!d.has(t)){let n={id:e.id,index:t,modifiers:[...e.modifiers]};d.set(t,n),c.push(n)}u[e.id]=d.get(t).id}for(let e of n.selects)if(!d.has(e.index)){let t={id:`keymap_${e.index}`,index:e.index,modifiers:e.modifiers.length?[...e.modifiers[0].required]:[]};d.set(e.index,t),c.push(t)}let f=new Set;for(let e of c){let t=s.sets.get(n.map_set),r=t.get(e.index);for(;r;){for(let e of r.keys.keys())f.add(e);if(!r.base)break;t=s.sets.get(r.base.set),r=t.get(r.base.index)}}let p=[...f].filter(e=>!a.has(e)).sort((e,t)=>e-t),m=[...f].filter(e=>a.has(e)).sort((e,t)=>e-t),h=new Set;for(let e of s.actions.values())for(let t of e.keys())t!==o&&h.add(t);for(let e of s.terminators.keys())h.add(e);let g=e=>{let t={};for(let r of m){let i={};for(let t of c){let a=A(s,D(s,n,t.index,r),e);a&&(i[t.id]=a)}Object.keys(i).length&&(t[a.get(r)]=i)}return t},_={};for(let e of[...h].sort())_[e]={state:e,terminator:s.terminators.get(e)??``,keys:g(e)};return{name:n.name,convention:i,layers:c,combinations:u,keys:g(o),deadKeys:_,unmappedCodes:p}}function ee(e,t={}){return j(C(e),t)}var M=Object.freeze({escape:Object.freeze({symbol:`Esc`,name:`Escape`}),tab:Object.freeze({symbol:`↹`,name:`Tab`}),caps_lock:Object.freeze({symbol:`⇪`,classic:`🔒`,name:`Caps Lock`}),shift:Object.freeze({symbol:`⇧`,name:`Shift`}),control:Object.freeze({symbol:`Ctrl`,name:`Control`}),alt:Object.freeze({symbol:`Alt`,name:`Alt`}),alt_graph:Object.freeze({symbol:`AltGr`,name:`AltGr`}),meta:Object.freeze({symbol:`⊞`,classic:`Win`,name:`Windows`}),command:Object.freeze({symbol:`⌘`,name:`Command`}),option:Object.freeze({symbol:`⌥`,classic:`Option`,name:`Option`}),fn:Object.freeze({symbol:`Fn`,name:`Function`}),menu:Object.freeze({symbol:`☰`,name:`Menu`}),space:Object.freeze({symbol:`␣`,name:`Space`}),enter:Object.freeze({symbol:`↩︎`,name:`Enter`}),backspace:Object.freeze({symbol:`⌫`,name:`Backspace`}),delete:Object.freeze({symbol:`⌦`,name:`Delete`}),print_screen:Object.freeze({symbol:`PrtSc`,name:`Print Screen`}),insert:Object.freeze({symbol:`Ins`,name:`Insert`}),home:Object.freeze({symbol:`⇱`,name:`Home`}),end:Object.freeze({symbol:`⇲`,name:`End`}),page_up:Object.freeze({symbol:`⇞`,name:`Page Up`}),page_down:Object.freeze({symbol:`⇟`,name:`Page Down`}),arrow_left:Object.freeze({symbol:`←`,name:`Left`}),arrow_right:Object.freeze({symbol:`→`,name:`Right`}),arrow_up:Object.freeze({symbol:`↑`,name:`Up`}),arrow_down:Object.freeze({symbol:`↓`,name:`Down`}),layer:Object.freeze({symbol:`Layer`,name:`Layer`}),layer_lower:Object.freeze({symbol:`▽`,name:`Lower layer`}),layer_raise:Object.freeze({symbol:`△`,name:`Raise layer`}),one_shot:Object.freeze({symbol:`OneShot`,name:`One-shot Shift`}),caps_word:Object.freeze({symbol:`CapsWord`,name:`Caps Word`}),copy:Object.freeze({symbol:`Ⓒ`,name:`Copy`}),paste:Object.freeze({symbol:`Ⓥ`,name:`Paste`}),cut:Object.freeze({symbol:`Ⓧ`,name:`Cut`}),alt_tab:Object.freeze({symbol:`Alt ↹`,name:`Alt+Tab`}),magic:Object.freeze({symbol:`★`,name:`Magic key`}),convert:Object.freeze({symbol:`変換`,name:`Convert`}),non_convert:Object.freeze({symbol:`無変換`,name:`Non-convert`}),kana:Object.freeze({symbol:`かな`,name:`Kana`}),hankaku:Object.freeze({symbol:`半/全`,name:`Hankaku/Zenkaku`}),eisu:Object.freeze({symbol:`英数`,name:`Eisu`}),touch_id:Object.freeze({symbol:`◎`,name:`Touch ID`}),...Object.fromEntries(Array.from({length:12},(e,t)=>`F${t+1}`).map(e=>[e.toLowerCase(),Object.freeze({symbol:e,name:e})]))}),te=Object.freeze(Object.keys(M)),ne=Object.freeze([`contrast`,`classic`]);function N(e){if(!ne.includes(e))throw Error(`keyviz: unknown look « ${e} »`);return e}function P(e,t={},n=ne[0]){if(!Object.prototype.hasOwnProperty.call(M,e))throw Error(`keyviz: unknown legend « ${e} »`);let{symbol:r,classic:i,name:a}=M[e];return{symbol:N(n)===`classic`&&i!==void 0?i:r,name:t[e]??a}}function re(e,t,n){if(Array.isArray(e)){if(e.length===0)throw Error(`keyviz: a chord names at least one legend`);let r=e.map(e=>P(e,t.legends,n));return{text:r.map(e=>e.symbol).join(` `),name:r.map(e=>e.name).join(` + `),legend:null}}let{symbol:r,name:i}=P(e,t.legends,n);return{text:r,name:i,legend:e}}var ie=Object.freeze([`Escape`,`Tab`,`CapsLock`,`ShiftLeft`,`ShiftRight`,`ControlLeft`,`ControlRight`,`AltLeft`,`AltRight`,`MetaLeft`,`MetaRight`,`ContextMenu`,`Fn`,`Enter`,`Backspace`,`Delete`,`Insert`,`Home`,`End`,`PageUp`,`PageDown`,`PrintScreen`,`ArrowLeft`,`ArrowRight`,`ArrowUp`,`ArrowDown`,`Convert`,`NonConvert`,`KanaMode`,`Lang1`,`Lang2`,...Array.from({length:12},(e,t)=>`F${t+1}`)]),ae=Object.freeze([`left`,`right`]),F=Object.freeze([`pinky`,`ring`,`middle`,`index`,`thumb`]),oe=new Set([`id`,`code`,`legend`,`x`,`y`,`w`,`h`,`bottom`,`r`,`rx`,`ry`,`hand`,`finger`]),se=new Set([`id`,`name`,`family`,`keys`]),ce=new Set([`row_staggered`,`ortholinear`,`columnar`,`split_columnar`]),le=new Set([...n,...ie]),ue=1e-6,I=e=>typeof e==`number`&&Number.isFinite(e);function de(e){let t=e.w??1,n=e.h??1;return e.bottom?[{x:e.x,y:e.y,w:t,h:1},{x:e.bottom.x,y:e.y+1,w:e.bottom.w,h:n-1}]:[{x:e.x,y:e.y,w:t,h:n}]}function et(e,t){return e.x+e.w>t.x+ue&&t.x+t.w>e.x+ue&&e.y+e.h>t.y+ue&&t.y+t.h>e.y+ue}function tt(e){let t=[];if(!e||typeof e!=`object`)return[`geometry is not an object`];for(let n of Object.keys(e))se.has(n)||t.push(`unknown geometry field « ${n} »`);if(typeof e.id==`string`&&/^[a-z][a-z0-9_]*$/.test(e.id)||t.push(`geometry id must match ^[a-z][a-z0-9_]*$`),(typeof e.name!=`string`||e.name===``)&&t.push(`geometry has no name`),ce.has(e.family)||t.push(`unknown family « ${e.family} »`),!Array.isArray(e.keys)||e.keys.length===0)return t.concat(`geometry has no keys`);let n=new Set,r=new Set;for(let i of e.keys){let e=`key ${i&&i.id}`;for(let n of Object.keys(i))oe.has(n)||t.push(`${e}: unknown field « ${n} »`);typeof i.id!=`string`||!/^[A-Za-z][A-Za-z0-9_]*$/.test(i.id)?t.push(`${e}: id must match ^[A-Za-z][A-Za-z0-9_]*$`):n.has(i.id)&&t.push(`${e}: duplicate id`),n.add(i.id),i.code!==void 0&&(le.has(i.code)?r.has(i.code)&&t.push(`${e}: code ${i.code} appears twice`):t.push(`${e}: unknown code « ${i.code} »`),r.add(i.code)),i.legend!==void 0&&!te.includes(i.legend)&&t.push(`${e}: unknown legend « ${i.legend} »`),I(i.x)&&I(i.y)||t.push(`${e}: x and y must be numbers`);for(let n of[`w`,`h`])i[n]!==void 0&&!(I(i[n])&&i[n]>0)&&t.push(`${e}: ${n} must be a positive number`);if(i.bottom!==void 0){let{bottom:n}=i,r=i.w??1;(i.h??1)>1||t.push(`${e}: an L key spans more than one row`),!n||!I(n.x)||!(I(n.w)&&n.w>0)?t.push(`${e}: bottom needs x and a positive w`):n.x<=i.x||n.x+n.w>i.x+r+ue?t.push(`${e}: the lower row must sit under the upper one, notched on the left`):Object.keys(n).some(e=>e!==`x`&&e!==`w`)&&t.push(`${e}: bottom holds only x and w`)}i.r===void 0?(i.rx!==void 0||i.ry!==void 0)&&t.push(`${e}: rx and ry belong to a rotated key`):(I(i.r)||t.push(`${e}: r must be a number of degrees`),I(i.rx)&&I(i.ry)||t.push(`${e}: a rotated key needs its centre rx, ry`)),i.hand!==void 0&&!ae.includes(i.hand)&&t.push(`${e}: unknown hand « ${i.hand} »`),i.finger!==void 0&&!F.includes(i.finger)&&t.push(`${e}: unknown finger « ${i.finger} »`),i.hand===void 0!=(i.finger===void 0)&&t.push(`${e}: hand and finger go together`)}let i=e.keys.filter(e=>!e.r&&I(e.x)&&I(e.y));for(let e=0;e<i.length;e++)for(let n=e+1;n<i.length;n++)for(let r of de(i[e]))for(let a of de(i[n]))et(r,a)&&t.push(`keys ${i[e].id} and ${i[n].id} overlap`);return[...new Set(t)]}function nt(e){let t=tt(e);if(t.length)throw Error(`keyviz: invalid geometry ${e&&e.id}: ${t.join(`; `)}`);return e}function rt(e,t,n){if(!n.r)return[e,t];let r=n.r*Math.PI/180,i=e-n.rx,a=t-n.ry;return[n.rx+i*Math.cos(r)-a*Math.sin(r),n.ry+i*Math.sin(r)+a*Math.cos(r)]}function it(e){let t=1/0,n=1/0,r=-1/0,i=-1/0;for(let a of e.keys){let e=a.w??1,o=a.h??1;for(let[s,c]of[[a.x,a.y],[a.x+e,a.y],[a.x,a.y+o],[a.x+e,a.y+o]]){let[e,o]=rt(s,c,a);t=Math.min(t,e),n=Math.min(n,o),r=Math.max(r,e),i=Math.max(i,o)}}return{minX:t,minY:n,width:r-t,height:i-n}}function at(e,t){if(!e.bottom||!((e.h??1)>1))throw Error(`keyviz: the key is not a two-row L`);let{gap:n,radius:r}=t;if(!(n>=0)||!(r>=0))throw Error(`keyviz: gap and radius are key units`);let i=(e.w??1)-n,a=e.h-n,o=e.bottom.x-e.x,s=1-n;if(!(o>0)||o+e.bottom.w-n>i+1e-9)throw Error(`keyviz: the lower row does not sit under the upper one`);let c=Math.min(r,o/2,s/2),l=e=>Number(e.toFixed(4));return{d:[`M ${l(c)} 0`,`H ${l(i-c)}`,`A ${l(c)} ${l(c)} 0 0 1 ${l(i)} ${l(c)}`,`V ${l(a-c)}`,`A ${l(c)} ${l(c)} 0 0 1 ${l(i-c)} ${l(a)}`,`H ${l(o+c)}`,`A ${l(c)} ${l(c)} 0 0 1 ${l(o)} ${l(a-c)}`,`V ${l(s+c)}`,`A ${l(c)} ${l(c)} 0 0 0 ${l(o-c)} ${l(s)}`,`H ${l(c)}`,`A ${l(c)} ${l(c)} 0 0 1 0 ${l(s-c)}`,`V ${l(c)}`,`A ${l(c)} ${l(c)} 0 0 1 ${l(c)} 0`,`Z`].join(` `),width:i,height:a,notchX:o,notchY:s}}function ot(e,t={}){let n=e.keys.filter(e=>e.h<1).map(e=>[e.id,{figure:!0}]);return{...Object.fromEntries(n),...t}}var L=Object.freeze({left:Object.freeze({pinky:[`Escape`,`Backquote`,`Digit1`,`Tab`,`KeyQ`,`CapsLock`,`KeyA`,`ShiftLeft`,`IntlBackslash`,`KeyZ`,`ControlLeft`,`MetaLeft`,`Fn`],ring:[`Digit2`,`KeyW`,`KeyS`,`KeyX`],middle:[`Digit3`,`KeyE`,`KeyD`,`KeyC`],index:[`Digit4`,`Digit5`,`KeyR`,`KeyT`,`KeyF`,`KeyG`,`KeyV`,`KeyB`],thumb:[`AltLeft`,`NonConvert`,`Lang2`,`Space`]}),right:Object.freeze({index:[`Digit6`,`Digit7`,`KeyY`,`KeyU`,`KeyH`,`KeyJ`,`KeyN`,`KeyM`],middle:[`Digit8`,`KeyI`,`KeyK`,`Comma`],ring:[`Digit9`,`KeyO`,`KeyL`,`Period`],pinky:[`Digit0`,`Minus`,`Equal`,`IntlYen`,`Backspace`,`KeyP`,`BracketLeft`,`BracketRight`,`Backslash`,`Semicolon`,`Quote`,`Enter`,`Slash`,`IntlRo`,`ShiftRight`,`ControlRight`,`ContextMenu`,`MetaRight`],thumb:[`AltRight`,`Convert`,`KanaMode`,`Lang1`]})}),st=new Map;for(let[e,t]of Object.entries(L))for(let[n,r]of Object.entries(t))for(let t of r)st.set(t,{hand:e,finger:n});function R(e){let t={id:e.id??e.code,...e},n=e.code===void 0?void 0:st.get(e.code);return n&&t.hand===void 0&&Object.assign(t,n),t}var ct=e=>Math.round(e*1e6)/1e6;function z(e,t,n){let r=[],i=t;for(let t of n){let n=typeof t==`string`?{code:t}:t,{gap:a=0,...o}=n;i=ct(i+a),r.push(R({...o,x:i,y:e})),i=ct(i+(n.w??1))}return r}function B(e){let t=[],n=e.x0;for(let r of e.columns)r.keys.forEach((i,a)=>{if(i===null)return;let o=typeof i==`string`?{code:i}:i,s={id:o.id??o.code,...o,x:n+(o.dx??0),y:e.y0+a+(r.dy??0),hand:e.hand,finger:o.finger??r.finger};delete s.dx,r.w!==void 0&&s.w===void 0&&(s.w=r.w),t.push(s)}),n+=r.w??1;return t}function V(e,t,n,r){return e.map(e=>({...e,r:t,rx:n,ry:r}))}function H(e){for(let t of e.keys)t.bottom&&Object.freeze(t.bottom),Object.freeze(t);return Object.freeze(e.keys),Object.freeze(e)}var U=[`Digit1`,`Digit2`,`Digit3`,`Digit4`,`Digit5`,`Digit6`,`Digit7`,`Digit8`,`Digit9`,`Digit0`],lt=[`KeyQ`,`KeyW`,`KeyE`,`KeyR`,`KeyT`,`KeyY`,`KeyU`,`KeyI`,`KeyO`,`KeyP`],ut=[`KeyA`,`KeyS`,`KeyD`,`KeyF`,`KeyG`,`KeyH`,`KeyJ`,`KeyK`,`KeyL`,`Semicolon`],W=[`KeyZ`,`KeyX`,`KeyC`,`KeyV`,`KeyB`,`KeyN`,`KeyM`,`Comma`,`Period`,`Slash`],G=(e,t,n=1)=>({code:e,legend:t,w:n}),K=Array.from({length:12},(e,t)=>G(`F${t+1}`,`f${t+1}`));function dt(e){return z(e,0,[G(`ControlLeft`,`control`,1.25),G(`MetaLeft`,`meta`,1.25),G(`AltLeft`,`alt`,1.25),G(`Space`,`space`,6.25),G(`AltRight`,`alt_graph`,1.25),G(`MetaRight`,`meta`,1.25),G(`ContextMenu`,`menu`,1.25),G(`ControlRight`,`control`,1.25)])}function en(e){return z(e,0,[G(`ControlLeft`,`control`,1.25),G(`MetaLeft`,`meta`,1.25),G(`AltLeft`,`alt`,1.25),G(`Space`,`space`,6.25),G(`AltRight`,`alt_graph`),G(`Fn`,`fn`),G(`ControlRight`,`control`),G(`ArrowLeft`,`arrow_left`),G(`ArrowDown`,`arrow_down`),G(`ArrowRight`,`arrow_right`)])}function tn(e){let t=1.2;return[...z(e,0,[G(`ControlLeft`,`control`,t),G(`Fn`,`fn`),G(`MetaLeft`,`meta`),G(`AltLeft`,`alt`),G(`Space`,`space`,5),G(`AltRight`,`alt_graph`),G(`ControlRight`,`control`),G(`ArrowLeft`,`arrow_left`,t)]),R({...G(`ArrowUp`,`arrow_up`,t),x:12.399999999999999,y:e,h:.5}),R({...G(`ArrowDown`,`arrow_down`,t),x:12.399999999999999,y:e+.5,h:.5}),R({...G(`ArrowRight`,`arrow_right`,t),x:13.6,y:e})]}function nn(e,t=[G(`ShiftRight`,`shift`,2.75)]){return[...z(0,0,[`Backquote`,...U,`Minus`,`Equal`,G(`Backspace`,`backspace`,2)]),...z(1,0,[G(`Tab`,`tab`,1.5),...lt,`BracketLeft`,`BracketRight`,{code:`Backslash`,w:1.5}]),...z(2,0,[G(`CapsLock`,`caps_lock`,1.75),...ut,`Quote`,G(`Enter`,`enter`,2.25)]),...z(3,0,[G(`ShiftLeft`,`shift`,2.25),...W,...t]),...e(4)]}var rn=Object.freeze({code:`Enter`,legend:`enter`,x:13.5,y:1,w:1.5,h:2,bottom:{x:13.75,w:1.25}});function an(e,t=[G(`ShiftRight`,`shift`,2.75)]){return[...z(0,0,[`Backquote`,...U,`Minus`,`Equal`,G(`Backspace`,`backspace`,2)]),...z(1,0,[G(`Tab`,`tab`,1.5),...lt,`BracketLeft`,`BracketRight`]),R({...rn,bottom:{...rn.bottom}}),...z(2,0,[G(`CapsLock`,`caps_lock`,1.75),...ut,`Quote`,`Backslash`]),...z(3,0,[G(`ShiftLeft`,`shift`,1.25),`IntlBackslash`,...W,...t]),...e(4)]}var on=H({id:`ansi`,name:`ANSI`,family:`row_staggered`,keys:nn(dt)});function sn(e){let t=[`Backquote`,...U,`Minus`,`Equal`,G(`Backspace`,`backspace`,1.8)],n=[G(`Tab`,`tab`,1.4),...lt,`BracketLeft`,`BracketRight`],r=[G(`CapsLock`,`caps_lock`,1.6),...ut,`Quote`],i=G(`ShiftRight`,`shift`,2.6);return e?[...z(0,0,t),...z(1,0,n),R({...G(`Enter`,`enter`,1.4),x:13.4,y:1,h:2,bottom:{x:13.6,w:1.2}}),...z(2,0,[...r,`Backslash`]),...z(3,0,[G(`ShiftLeft`,`shift`,1.2),`IntlBackslash`,...W,i]),...tn(4)]:[...z(0,0,t),...z(1,0,[...n,{code:`Backslash`,w:1.4}]),...z(2,0,[...r,G(`Enter`,`enter`,2.2)]),...z(3,0,[G(`ShiftLeft`,`shift`,2.2),...W,i]),...tn(4)]}var cn=H({id:`ansi_laptop`,name:`ANSI (laptop)`,family:`row_staggered`,keys:sn(!1)}),ln=[G(`ShiftRight`,`shift`,1.75),G(`ArrowUp`,`arrow_up`)],un=()=>[R({...G(`Home`,`home`),x:15,y:0}),R({...G(`PageUp`,`page_up`),x:15,y:1}),R({...G(`PageDown`,`page_down`),x:15,y:2}),R({...G(`End`,`end`),x:15,y:3})],dn=H({id:`ansi_75`,name:`ANSI 75 %`,family:`row_staggered`,keys:[...nn(en,ln),...un()]}),er=H({id:`iso`,name:`ISO`,family:`row_staggered`,keys:an(dt)}),tr=H({id:`iso_laptop`,name:`ISO (laptop)`,family:`row_staggered`,keys:sn(!0)}),nr=H({id:`iso_75`,name:`ISO 75 %`,family:`row_staggered`,keys:[...an(en,ln),...un()]}),rr=H({id:`abnt`,name:`ABNT`,family:`row_staggered`,keys:an(dt,[`IntlRo`,G(`ShiftRight`,`shift`,1.75)])}),ir=H({id:`jis`,name:`JIS`,family:`row_staggered`,keys:[...z(0,0,[{code:`Backquote`},...U,`Minus`,`Equal`,`IntlYen`,G(`Backspace`,`backspace`)]),...z(1,0,[G(`Tab`,`tab`,1.5),...lt,`BracketLeft`,`BracketRight`]),R({...rn,bottom:{...rn.bottom}}),...z(2,0,[G(`CapsLock`,`eisu`,1.75),...ut,`Quote`,`Backslash`]),...z(3,0,[G(`ShiftLeft`,`shift`,2.25),...W,`IntlRo`,G(`ShiftRight`,`shift`,1.75)]),...z(4,0,[G(`ControlLeft`,`control`,1.25),G(`MetaLeft`,`meta`),G(`AltLeft`,`alt`,1.25),G(`NonConvert`,`non_convert`),G(`Space`,`space`,4.5),G(`Convert`,`convert`,1.25),G(`KanaMode`,`kana`,1.25),G(`AltRight`,`alt_graph`,1.25),G(`ContextMenu`,`menu`),G(`ControlRight`,`control`,1.25)])]}),ar=Object.freeze(z(-1.25,0,[G(`Escape`,`escape`),{...K[0],gap:1},...K.slice(1,4),{...K[4],gap:.5},...K.slice(5,8),{...K[8],gap:.5},...K.slice(9)]).map(Object.freeze)),or=Object.freeze(z(-1,0,[G(`Escape`,`escape`),...K,G(`PrintScreen`,`print_screen`),G(`Insert`,`insert`),G(`Delete`,`delete`)]).map(Object.freeze)),sr=Object.freeze(z(-.6,0,[G(`Escape`,`escape`,1.2),...K,G(`Delete`,`delete`,1.6)].map(e=>({...e,h:.6}))).map(Object.freeze)),cr=(e,t)=>({...e,hand:t,finger:`thumb`}),lr=(e,t)=>({...e,hand:t,finger:`pinky`});function ur(e){return[...z(e,0,[G(`Fn`,`fn`),G(`ControlLeft`,`control`),lr(G(`AltLeft`,`option`),`left`),cr(G(`MetaLeft`,`command`,1.25),`left`),G(`Space`,`space`,5),cr(G(`MetaRight`,`command`,1.25),`right`),cr(G(`AltRight`,`option`),`right`),G(`ArrowLeft`,`arrow_left`)]),R({...G(`ArrowUp`,`arrow_up`),x:12.5,y:e,h:.5}),R({...G(`ArrowDown`,`arrow_down`),x:12.5,y:e+.5,h:.5}),R({...G(`ArrowRight`,`arrow_right`),x:13.5,y:e})]}function dr(e){return z(e,0,[G(`ControlLeft`,`control`,1.5),lr(G(`AltLeft`,`option`,1.25),`left`),cr(G(`MetaLeft`,`command`,1.5),`left`),G(`Space`,`space`,6),cr(G(`MetaRight`,`command`,1.5),`right`),cr(G(`AltRight`,`option`,1.25),`right`),G(`ControlRight`,`control`,1.5)])}var ei=()=>z(0,0,[`Backquote`,...U,`Minus`,`Equal`,G(`Backspace`,`backspace`,1.5)]);function ti(e){return[...ei(),...z(1,0,[G(`Tab`,`tab`,1.5),...lt,`BracketLeft`,`BracketRight`]),R({...G(`Enter`,`enter`),x:13.5,y:1,h:2,bottom:{x:13.75,w:.75}}),...z(2,0,[G(`CapsLock`,`caps_lock`,1.75),...ut,`Quote`,`Backslash`]),...z(3,0,[G(`ShiftLeft`,`shift`,1.25),`IntlBackslash`,...W,G(`ShiftRight`,`shift`,2.25)]),...e(4)]}function ni(e){return[...ei(),...z(1,0,[G(`Tab`,`tab`,1.5),...lt,`BracketLeft`,`BracketRight`,`Backslash`]),...z(2,0,[G(`CapsLock`,`caps_lock`,1.75),...ut,`Quote`,G(`Enter`,`enter`,1.75)]),...z(3,0,[G(`ShiftLeft`,`shift`,2.25),...W,G(`ShiftRight`,`shift`,2.25)]),...e(4)]}var ri=Object.freeze(z(-1,0,[G(`Escape`,`escape`,1.5),...K,{id:`TouchId`,legend:`touch_id`}]).map(Object.freeze)),ii=(e,t,n)=>H({id:e,name:t,family:`row_staggered`,keys:n}),ai=ii(`apple_iso`,`Apple ISO`,ti(ur)),oi=ii(`apple_ansi`,`Apple ANSI`,ni(ur)),si=ii(`apple_iso_keypad`,`Apple ISO (with keypad)`,ti(dr)),ci=ii(`apple_ansi_keypad`,`Apple ANSI (with keypad)`,ni(dr)),q=(e,t,n={})=>({code:e,legend:t,...n}),J=(e,t={})=>({id:e,...t}),li=[.25,.25,.125,0,.125,.25],Y=[.375,.375,.125,0,.125,.25],ui=H({id:`ergodox`,name:`ErgoDox`,family:`split_columnar`,keys:function(){let e=B({hand:`left`,x0:0,y0:0,columns:[{dy:Y[0],w:1.5,finger:`pinky`,keys:[`Backquote`,q(`Tab`,`tab`),q(`CapsLock`,`caps_lock`),q(`ShiftLeft`,`shift`),null]},{dy:Y[1],finger:`pinky`,keys:[`Digit1`,`KeyQ`,`KeyA`,`KeyZ`,J(`L_B1`)]},{dy:Y[2],finger:`ring`,keys:[`Digit2`,`KeyW`,`KeyS`,`KeyX`,J(`L_B2`)]},{dy:Y[3],finger:`middle`,keys:[`Digit3`,`KeyE`,`KeyD`,`KeyC`,J(`L_B3`)]},{dy:Y[4],finger:`index`,keys:[`Digit4`,`KeyR`,`KeyF`,`KeyV`,J(`L_B4`)]},{dy:Y[5],finger:`index`,keys:[`Digit5`,`KeyT`,`KeyG`,`KeyB`,null]}]});e.push({id:`L_B0`,x:.5,y:4+Y[0],hand:`left`,finger:`pinky`}),e.push({id:`L_I0`,x:6.5,y:.25,hand:`left`,finger:`index`},{id:`L_I1`,x:6.5,y:1.25,h:1.5,hand:`left`,finger:`index`},{id:`L_I2`,x:6.5,y:2.75,h:1.5,hand:`left`,finger:`index`});let t=V([{id:`L_T0`,x:7.5,y:4.5},{id:`L_T1`,x:8.5,y:4.5},{id:`L_T2`,x:8.5,y:5.5},{id:`L_T3`,x:6.5,y:5.5,h:2},{id:`L_T4`,x:7.5,y:5.5,h:2},{id:`L_T5`,x:8.5,y:6.5}].map(e=>({...e,hand:`left`,finger:`thumb`})),25,6.5,4.5),n=B({hand:`right`,x0:12,y0:0,columns:[{dy:Y[5],finger:`index`,keys:[`Digit6`,`KeyY`,`KeyH`,`KeyN`,null]},{dy:Y[4],finger:`index`,keys:[`Digit7`,`KeyU`,`KeyJ`,`KeyM`,J(`R_B4`)]},{dy:Y[3],finger:`middle`,keys:[`Digit8`,`KeyI`,`KeyK`,`Comma`,J(`R_B3`)]},{dy:Y[2],finger:`ring`,keys:[`Digit9`,`KeyO`,`KeyL`,`Period`,J(`R_B2`)]},{dy:Y[1],finger:`pinky`,keys:[`Digit0`,`KeyP`,`Semicolon`,`Slash`,J(`R_B1`)]},{dy:Y[0],w:1.5,finger:`pinky`,keys:[`Minus`,`BracketLeft`,`Quote`,q(`ShiftRight`,`shift`),null]}]});n.push({id:`R_B0`,x:17,y:4+Y[0],hand:`right`,finger:`pinky`}),n.push({id:`R_I0`,code:`Equal`,x:11,y:.25,hand:`right`,finger:`index`},{id:`R_I1`,code:`BracketRight`,x:11,y:1.25,h:1.5,hand:`right`,finger:`index`},{id:`R_I2`,code:`Backslash`,x:11,y:2.75,h:1.5,hand:`right`,finger:`index`});let r=V([{id:`R_T0`,x:10,y:4.5},{id:`R_T1`,x:9,y:4.5},{id:`R_T2`,x:9,y:5.5},{id:`R_T3`,x:11,y:5.5,h:2,code:`Space`,legend:`space`},{id:`R_T4`,x:10,y:5.5,h:2,code:`Enter`,legend:`enter`},{id:`R_T5`,x:9,y:6.5}].map(e=>({...e,hand:`right`,finger:`thumb`})),-25,12,4.5);return[...e,...t,...n,...r]}()}),di=H({id:`moonlander`,name:`Moonlander`,family:`split_columnar`,keys:function(){let e=(e,t,n)=>B({hand:e,x0:t,y0:0,columns:n}),t=e(`left`,0,[{dy:.25,finger:`pinky`,keys:[`Backquote`,q(`Tab`,`tab`),q(`CapsLock`,`caps_lock`),q(`ShiftLeft`,`shift`),J(`L_B0`)]},{dy:.25,finger:`pinky`,keys:[`Digit1`,`KeyQ`,`KeyA`,`KeyZ`,J(`L_B1`)]},{dy:.125,finger:`ring`,keys:[`Digit2`,`KeyW`,`KeyS`,`KeyX`,J(`L_B2`)]},{dy:0,finger:`middle`,keys:[`Digit3`,`KeyE`,`KeyD`,`KeyC`,J(`L_B3`)]},{dy:.125,finger:`index`,keys:[`Digit4`,`KeyR`,`KeyF`,`KeyV`,J(`L_B4`)]},{dy:.25,finger:`index`,keys:[`Digit5`,`KeyT`,`KeyG`,`KeyB`,null]},{dy:.25,finger:`index`,keys:[J(`L_I0`),J(`L_I1`),J(`L_I2`),null,null]}]),n=e(`right`,10,[{dy:.25,finger:`index`,keys:[q(`Equal`),`BracketRight`,`Backslash`,null,null]},{dy:.25,finger:`index`,keys:[`Digit6`,`KeyY`,`KeyH`,`KeyN`,null]},{dy:.125,finger:`index`,keys:[`Digit7`,`KeyU`,`KeyJ`,`KeyM`,J(`R_B4`)]},{dy:0,finger:`middle`,keys:[`Digit8`,`KeyI`,`KeyK`,`Comma`,J(`R_B3`)]},{dy:.125,finger:`ring`,keys:[`Digit9`,`KeyO`,`KeyL`,`Period`,J(`R_B2`)]},{dy:.25,finger:`pinky`,keys:[`Digit0`,`KeyP`,`Semicolon`,`Slash`,J(`R_B1`)]},{dy:.25,finger:`pinky`,keys:[`Minus`,`BracketLeft`,`Quote`,q(`ShiftRight`,`shift`),J(`R_B0`)]}]),r=(e,t,n,r,i)=>V(t.map(t=>({...t,hand:e,finger:`thumb`})),n,r,i);return[...t,{id:`L_R`,x:6,y:4.25,hand:`left`,finger:`thumb`},...r(`left`,[J(`L_T0`,{x:4.5,y:5.5,code:`Space`,legend:`space`}),J(`L_T1`,{x:5.5,y:5.5}),J(`L_T2`,{x:6.5,y:5.5})],20,4.5,5.5),...n,{id:`R_R`,x:10,y:4.25,hand:`right`,finger:`thumb`},...r(`right`,[J(`R_T2`,{x:9.5,y:5.5}),J(`R_T1`,{x:10.5,y:5.5}),J(`R_T0`,{x:11.5,y:5.5,code:`Enter`,legend:`enter`})],-20,12.5,5.5)]}()}),ea=e=>({...e,hand:`right`,finger:`index`}),ta=H({id:`typematrix_2030`,name:`TypeMatrix 2030`,family:`ortholinear`,keys:[...z(0,0,[`Backquote`,`Digit1`,`Digit2`,`Digit3`,`Digit4`,`Digit5`]),ea({id:`Delete`,code:`Delete`,legend:`delete`,x:6,y:0}),...z(0,7,[`Digit6`,`Digit7`,`Digit8`,`Digit9`,`Digit0`,`Minus`,`Equal`]),...z(1,0,[q(`Tab`,`tab`),`KeyQ`,`KeyW`,`KeyE`,`KeyR`,`KeyT`]),ea({id:`Backspace`,code:`Backspace`,legend:`backspace`,x:6,y:1,h:2}),...z(1,7,[`KeyY`,`KeyU`,`KeyI`,`KeyO`,`KeyP`,`BracketLeft`,`BracketRight`]),R({code:`ShiftLeft`,legend:`shift`,x:0,y:2,h:2}),...z(2,1,[`KeyA`,`KeyS`,`KeyD`,`KeyF`,`KeyG`]),...z(2,7,[`KeyH`,`KeyJ`,`KeyK`,`KeyL`,`Semicolon`,`Quote`,`Backslash`]),...z(3,1,[`KeyZ`,`KeyX`,`KeyC`,`KeyV`,`KeyB`]),ea({id:`Enter`,code:`Enter`,legend:`enter`,x:6,y:3}),...z(3,7,[`KeyN`,`KeyM`,`Comma`,`Period`,`Slash`,q(`ShiftRight`,`shift`,{w:2})]),...z(4,0,[q(`ControlLeft`,`control`,{w:1.5}),q(`MetaLeft`,`meta`),q(`AltLeft`,`alt`),q(`Space`,`space`,{w:6}),q(`AltRight`,`alt_graph`),q(`ContextMenu`,`menu`),q(`ControlRight`,`control`,{w:1.5})])]}),na=[q(`Escape`,`escape`),`KeyA`,`KeyS`,`KeyD`,`KeyF`,`KeyG`,`KeyH`,`KeyJ`,`KeyK`,`KeyL`,`Semicolon`,`Quote`],ra=[q(`ShiftLeft`,`shift`),`KeyZ`,`KeyX`,`KeyC`,`KeyV`,`KeyB`,`KeyN`,`KeyM`,`Comma`,`Period`,`Slash`,q(`Enter`,`enter`)],ia=[q(`ControlLeft`,`control`),q(`Fn`,`fn`),q(`MetaLeft`,`meta`),q(`AltLeft`,`alt`),{id:`Lower`,legend:`layer_lower`,hand:`left`,finger:`thumb`},q(`Space`,`space`,{w:2}),{id:`Raise`,legend:`layer_raise`,hand:`right`,finger:`thumb`},q(`ArrowLeft`,`arrow_left`),q(`ArrowDown`,`arrow_down`),q(`ArrowUp`,`arrow_up`),q(`ArrowRight`,`arrow_right`)],aa=[`KeyQ`,`KeyW`,`KeyE`,`KeyR`,`KeyT`,`KeyY`,`KeyU`,`KeyI`,`KeyO`,`KeyP`],oa=H({id:`ortho_4x12`,name:`Ortholinear 4×12 (Planck)`,family:`ortholinear`,keys:[...z(0,0,[q(`Tab`,`tab`),...aa,q(`Backspace`,`backspace`)]),...z(1,0,na),...z(2,0,ra),...z(3,0,ia)]}),sa=H({id:`ortho_5x12`,name:`Ortholinear 5×12 (Preonic)`,family:`ortholinear`,keys:[...z(0,0,[`Backquote`,`Digit1`,`Digit2`,`Digit3`,`Digit4`,`Digit5`,`Digit6`,`Digit7`,`Digit8`,`Digit9`,`Digit0`,q(`Backspace`,`backspace`)]),...z(1,0,[q(`Tab`,`tab`),...aa,q(`Delete`,`delete`)]),...z(2,0,na),...z(3,0,ra),...z(4,0,ia)]}),ca=[`pinky`,`pinky`,`ring`,`middle`,`index`,`index`];function la(e,t,n){return B({hand:e,x0:t,y0:0,columns:(e===`left`?[0,1,2,3,4,5]:[5,4,3,2,1,0]).map(e=>({dy:li[e]+.125,finger:ca[e],keys:n[e]}))})}var X=(e,t)=>t.map(t=>({id:t.code,...t,hand:e,finger:`thumb`})),ua=H({id:`split_3x6_3`,name:`Split 3×6+3 (Corne)`,family:`split_columnar`,keys:[...la(`left`,0,[[q(`Tab`,`tab`),q(`ControlLeft`,`control`),q(`ShiftLeft`,`shift`)],[`KeyQ`,`KeyA`,`KeyZ`],[`KeyW`,`KeyS`,`KeyX`],[`KeyE`,`KeyD`,`KeyC`],[`KeyR`,`KeyF`,`KeyV`],[`KeyT`,`KeyG`,`KeyB`]]),...X(`left`,[q(`MetaLeft`,`meta`,{x:3.5,y:3.625}),{id:`L_Lower`,legend:`layer_lower`,x:4.5,y:3.625}]),...V(X(`left`,[q(`Space`,`space`,{x:5.6,y:3.625})]),15,5.6,3.625),...la(`right`,8.5,[[q(`Backspace`,`backspace`),`Quote`,q(`Escape`,`escape`)],[`KeyP`,`Semicolon`,`Slash`],[`KeyO`,`KeyL`,`Period`],[`KeyI`,`KeyK`,`Comma`],[`KeyU`,`KeyJ`,`KeyM`],[`KeyY`,`KeyH`,`KeyN`]]),...V(X(`right`,[q(`Enter`,`enter`,{x:7.9,y:3.625})]),-15,8.9,3.625),...X(`right`,[{id:`R_Raise`,legend:`layer_raise`,x:9,y:3.625},q(`AltRight`,`alt_graph`,{x:10,y:3.625})])]}),da=H({id:`split_4x6_5`,name:`Split 4×6+5 (Lily58, Sofle)`,family:`split_columnar`,keys:[...la(`left`,0,[[`Backquote`,q(`Tab`,`tab`),q(`ControlLeft`,`control`),q(`ShiftLeft`,`shift`)],[`Digit1`,`KeyQ`,`KeyA`,`KeyZ`],[`Digit2`,`KeyW`,`KeyS`,`KeyX`],[`Digit3`,`KeyE`,`KeyD`,`KeyC`],[`Digit4`,`KeyR`,`KeyF`,`KeyV`],[`Digit5`,`KeyT`,`KeyG`,`KeyB`]]),{id:`BracketLeft`,code:`BracketLeft`,x:6,y:3.5,hand:`left`,finger:`index`},...X(`left`,[q(`AltLeft`,`alt`,{x:2.5,y:4.625}),q(`MetaLeft`,`meta`,{x:3.5,y:4.625}),{id:`L_Lower`,legend:`layer_lower`,x:4.5,y:4.625}]),...V(X(`left`,[q(`Space`,`space`,{x:5.6,y:4.625})]),15,5.6,4.625),{id:`BracketRight`,code:`BracketRight`,x:8,y:3.5,hand:`right`,finger:`index`},...la(`right`,9,[[`Minus`,`Backslash`,`Quote`,q(`ShiftRight`,`shift`)],[`Digit0`,`KeyP`,`Semicolon`,`Slash`],[`Digit9`,`KeyO`,`KeyL`,`Period`],[`Digit8`,`KeyI`,`KeyK`,`Comma`],[`Digit7`,`KeyU`,`KeyJ`,`KeyM`],[`Digit6`,`KeyY`,`KeyH`,`KeyN`]]),...V(X(`right`,[q(`Enter`,`enter`,{x:8.4,y:4.625})]),-15,9.4,4.625),...X(`right`,[{id:`R_Raise`,legend:`layer_raise`,x:9.5,y:4.625},q(`Backspace`,`backspace`,{x:10.5,y:4.625}),q(`MetaRight`,`meta`,{x:11.5,y:4.625})])]}),eo=[.5,.5,.25,0,.25,.375];function to(e,t,n){return B({hand:e,x0:t,y0:0,columns:(e===`left`?[0,1,2,3,4,5]:[5,4,3,2,1,0]).map(e=>({dy:eo[e],w:e===0?1.25:1,finger:ca[e],keys:n[e]}))})}var no=H({id:`kinesis_advantage`,name:`Kinesis Advantage`,family:`split_columnar`,keys:[...to(`left`,0,[[`Equal`,q(`Tab`,`tab`),q(`CapsLock`,`caps_lock`),q(`ShiftLeft`,`shift`),null],[`Digit1`,`KeyQ`,`KeyA`,`KeyZ`,`Backquote`],[`Digit2`,`KeyW`,`KeyS`,`KeyX`,`IntlBackslash`],[`Digit3`,`KeyE`,`KeyD`,`KeyC`,q(`ArrowLeft`,`arrow_left`)],[`Digit4`,`KeyR`,`KeyF`,`KeyV`,q(`ArrowRight`,`arrow_right`)],[`Digit5`,`KeyT`,`KeyG`,`KeyB`,null]]),...X(`left`,[q(`ControlLeft`,`control`,{x:7.25,y:5}),q(`AltLeft`,`alt`,{x:8.25,y:5}),q(`Backspace`,`backspace`,{x:6.25,y:6,h:2}),q(`Delete`,`delete`,{x:7.25,y:6,h:2}),q(`Home`,`home`,{x:8.25,y:6}),q(`End`,`end`,{x:8.25,y:7})]),...X(`right`,[q(`MetaRight`,`meta`,{x:11.75,y:5}),q(`ControlRight`,`control`,{x:12.75,y:5}),q(`PageUp`,`page_up`,{x:11.75,y:6}),q(`PageDown`,`page_down`,{x:11.75,y:7}),q(`Enter`,`enter`,{x:12.75,y:6,h:2}),q(`Space`,`space`,{x:13.75,y:6,h:2})]),...to(`right`,14.75,[[`Minus`,`Backslash`,`Quote`,q(`ShiftRight`,`shift`),null],[`Digit0`,`KeyP`,`Semicolon`,`Slash`,`BracketRight`],[`Digit9`,`KeyO`,`KeyL`,`Period`,`BracketLeft`],[`Digit8`,`KeyI`,`KeyK`,`Comma`,q(`ArrowDown`,`arrow_down`)],[`Digit7`,`KeyU`,`KeyJ`,`KeyM`,q(`ArrowUp`,`arrow_up`)],[`Digit6`,`KeyY`,`KeyH`,`KeyN`,null]])]}),ro=H({id:`ergo`,name:`Ergo (ortholinear, Ergo-L)`,family:`ortholinear`,keys:[...z(0,0,[`Backquote`,`Digit1`,`Digit2`,`Digit3`,`Digit4`,`Digit5`]),...z(0,7,[`Digit6`,`Digit7`,`Digit8`,`Digit9`,`Digit0`,`Minus`]),...z(1,0,[q(`Tab`,`tab`),`KeyQ`,`KeyW`,`KeyE`,`KeyR`,`KeyT`]),...z(1,7,[`KeyY`,`KeyU`,`KeyI`,`KeyO`,`KeyP`,`BracketLeft`]),...z(2,1,[`KeyA`,`KeyS`,`KeyD`,`KeyF`,`KeyG`]),...z(2,7,[`KeyH`,`KeyJ`,`KeyK`,`KeyL`,`Semicolon`,`Quote`]),...z(3,0,[`IntlBackslash`,`KeyZ`,`KeyX`,`KeyC`,`KeyV`,`KeyB`]),...z(3,7,[`KeyN`,`KeyM`,`Comma`,`Period`,`Slash`,`BracketRight`]),...z(4,2.5,[q(`MetaLeft`,`meta`),q(`AltLeft`,`alt`),q(`Space`,`space`,{w:1.5})]),...z(4,7,[q(`AltRight`,`alt_graph`,{w:1.5}),q(`ShiftRight`,`shift`)])]}),io=Object.freeze(Object.fromEntries([er,on,rr,ir,tr,cn,nr,dn,ai,oi,si,ci,ui,di,ta,oa,sa,ua,da,no,ro].map(e=>[e.id,e]))),ao=Object.freeze({macos:Object.freeze({iso:ai.id,ansi:oi.id}),windows:Object.freeze({iso:er.id,ansi:on.id}),linux:Object.freeze({iso:er.id,ansi:on.id})}),oo=Object.freeze({iso:ar,ansi:ar,abnt:ar,jis:ar,iso_laptop:sr,ansi_laptop:sr,iso_75:or,ansi_75:or,apple_iso:ri,apple_ansi:ri,apple_iso_keypad:ri,apple_ansi_keypad:ri});function so(e,{functionRow:t=!1}={}){if(!Object.prototype.hasOwnProperty.call(io,e))throw Error(`keyviz: unknown geometry « ${e} »`);let n=io[e];if(!t)return n;if(!function(e){return Object.prototype.hasOwnProperty.call(oo,e)}(e))throw Error(`keyviz: the geometry ${e} has no function row`);return Object.freeze({...n,keys:Object.freeze([...oo[e],...n.keys])})}var co=`◌`,lo=Object.freeze({768:"`",769:`´`,770:`^`,771:`~`,772:`¯`,774:`˘`,775:`˙`,776:`¨`,778:`˚`,779:`˝`,780:`ˇ`,807:`¸`,808:`˛`}),uo=Object.freeze({32:`␣`,160:`⍽`,8239:`␣̲`}),es=uo[160],ts=uo[8239],ns=e=>e>=768&&e<=879;function rs(e){if(e===``)return`∅`;let t=Array.from(e);return t.map((e,n)=>{let r=e.codePointAt(0);return t.length===1&&Object.prototype.hasOwnProperty.call(uo,r)?uo[r]:r===160||r===8239?uo[160]:r<32?String.fromCodePoint(9216+r):ns(r)&&n===0?co+e:e}).join(``)}function is(e){let t=Array.from(String(e)).filter(e=>e!==co).map(e=>{let t=e.codePointAt(0);return ns(t)?lo[t]||co+e:t<32?String.fromCodePoint(9216+t):e}).join(``).trim();return t===``?co:t}function as(e){return e.replaceAll(`­`,``)}function Z(e){return String(e).replaceAll(`&`,`&amp;`).replaceAll(`<`,`&lt;`).replaceAll(`>`,`&gt;`).replaceAll(`"`,`&quot;`)}var os=`…`,ss=.7,Q=Object.freeze({sign:.28,signMinimum:.17,signY:.24,signAloneY:.4,word:.19,wordMinimum:.15,wordShrink:.01,lineHeight:1,wordsY:.6,wordsAloneY:.42,lines:2,linesAlone:3,corner:.16,cornerX:.14,cornerY:.15,signBandY:.18,wordsBandY:.45,wordsBandAloneY:.32,bandY:.62,bandHeight:.26,bandInset:.05,bandRadius:.06,cornerRoom:.2,padding:.085}),cs=/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}ー]/u,ls=Object.freeze([[cs,1],[/\p{Script=Hangul}/u,.92],[/\p{Script=Arabic}/u,.5],[/[ijlI.,:;'’|!·]/u,.29],[/[ftr\-() ]/u,.4],[/[mwMW@%…]/u,.93],[/\p{Lu}/u,.72],[/[\p{Ll}\p{N}\p{Script=Hebrew}]/u,.6]]),us=.7;function ds(e){let t=0;for(let n of Array.from(e.normalize(`NFC`))){if(/\p{M}/u.test(n))continue;let e=/\p{Script=Hangul}/u.test(n)?n:n.normalize(`NFD`)[0],r=ls.find(([t])=>t.test(e));t+=r?r[1]:us}return t}var ec=e=>Number(e.toFixed(3)),tc=(e,t,n)=>n(as(e))<=t;function nc(e){let t=Array.from(e);return t.flatMap((e,n)=>{if(n===0)return[];let[r,i]=[t.slice(0,n).join(``),t.slice(n).join(``)];return e===`­`?[[`${as(r)}-`,i.slice(1)]]:t[n-1]===`-`||cs.test(e)&&cs.test(t[n-1])?[[r,i]]:[]})}function rc(e,t,n){return nc(e).reverse().find(([e])=>tc(e,t,n))||null}function ic(e,t,n){let r=[],i=``,a=e.split(/\s+/).filter(Boolean);for(;a.length;){let e=a.shift(),o=i?`${i} ${e}`:e;if(tc(o,t,n)){i=o;continue}if(i&&tc(e,t,n)){r.push(i),i=e;continue}let s=rc(o,t,n);if(s)r.push(s[0]),i=``,a.unshift(s[1]);else if(i)r.push(i),i=``,a.unshift(e);else return null}return i&&r.push(i),r.map(as)}function ac(e,t,n){let r=Array.from(e);for(;r.length>1&&n(r.join(``).trimEnd()+os)>t;)r.pop();return r.join(``).trimEnd()+os}function oc(e,t,n,r=ds){let i=Math.round((Q.word-Q.wordMinimum)/Q.wordShrink);for(let a=0;a<=i;a++){let i=Q.word-a*Q.wordShrink,o=ic(e,t/i,r);if(o&&o.length<=n)return{size:i,lines:o}}let a=Q.wordMinimum,o=t/a,s=[],c=as(e).split(/\s+/).filter(Boolean);for(;c.length&&s.length<n;){let e=s.length===n-1,t=c.length;for(;t>1&&r(c.slice(0,t).join(` `))>o;)t--;let i=c.slice(0,t).join(` `),a=r(i)<=o;e&&(t<c.length||!a)?s.push(ac(c.join(` `),o,r)):s.push(a?i:ac(i,o,r)),c=c.slice(t)}return{size:a,lines:s}}function sc({sign:e,corner:t,held:n},{box:r,short:i,room:a,words:o,ems:s},c){if(!e)return[];let l=t&&!i?a-2*Q.cornerRoom:a,u=Math.min(Q.sign,Math.max(l,0)/Math.max(c(e),s(e))),d=i?r.h/2:Q.signAloneY;return[{part:`sign`,text:e,x:r.w/2,y:n&&!i?Q.signBandY:o?Q.signY:d,size:Math.max(Q.signMinimum,u)}]}function cc(e,t,n,r,i,a){let{size:o,lines:s}=oc(t,r,1,a);return[{part:e,text:s[0],x:n.w/2,y:i,size:o}]}function lc({sign:e,held:t},{box:n,short:r,room:i,words:a,ems:o}){if(!a)return[];if(t&&!r)return cc(`words`,a,n,i,e?Q.wordsBandY:Q.wordsBandAloneY,o);let[s,c]=e?[Q.lines,Q.wordsY]:[Q.linesAlone,Q.wordsAloneY],{size:l,lines:u}=oc(a,i,r?1:s,o),d=r?n.h/2:c;return u.map((e,t)=>({part:`words`,text:e,x:n.w/2,y:d+(t-(u.length-1)/2)*l*Q.lineHeight,size:l}))}function uc(e,t,n,r,i){let a=Q.bandY+r,o=t.w-2*Q.bandInset,s={x:Q.bandInset,y:a,width:o,height:Q.bandHeight,rx:Q.bandRadius};return{rect:`<rect class="keyviz-action-band" ${Object.entries(s).map(([e,t])=>`${e}="${ec(t*n)}"`).join(` `)}/>`,texts:cc(`held`,e,t,o-Q.bandInset,a+Q.bandHeight/2,i)}}function dc(e,t,n,r,i=ds){let a=t.h<ss,o={box:t,short:a,room:t.w-2*Q.padding,words:a&&e.sign?``:e.words,ems:i},s=Math.max(t.h-1,0)/2,c=[...sc(e,o,r),...lc(e,o)].map(e=>({...e,y:e.y+s}));e.corner&&!a&&c.push({part:`corner`,text:e.corner,x:Q.cornerX,y:Q.cornerY,size:Q.corner});let l=e.held&&!a?uc(e.held,t,n,s,i):null;l&&c.push(...l.texts);let u=c.map(({part:e,text:t,x:r,y:i,size:a})=>`<text class="keyviz-legend keyviz-kind-action keyviz-action-${e}" x="${ec(r*n)}" y="${ec(i*n)}" font-size="${ec(a*n)}" text-anchor="middle" dominant-baseline="central">${Z(t)}</text>`);return`<g class="keyviz-action"${t.r?` transform="rotate(${ec(-t.r)} ${ec(t.w/2*n)} ${ec(t.h/2*n)})"`:``}>${l?l.rect:``}${u.join(``)}</g>`}var el=Object.freeze([`caps`,`shift`,`option`,`command`,`layer`]),tl=Object.freeze({caps_lock:`caps`,shift:`shift`,alt_graph:`option`,option:`option`,command:`command`,control:`command`,layer:`layer`}),nl=Object.freeze({layer:`all`,deadKey:null}),rl=Object.freeze([`caps`,`shift`,`option`]),il=Object.freeze([`all`,`base`]),al=`dead:`;function ol(e){return il.includes(e)?[]:e===`command`||e===`layer`?[e]:e.split(`_`).filter(e=>rl.includes(e))}function sl(e){return e.length===0?`all`:el.filter(t=>e.includes(t)).join(`_`)}function cl(e,t,n={}){return t.deadKey!==null&&!Object.prototype.hasOwnProperty.call(e.deadKeys,t.deadKey)?!1:il.includes(t.layer)?!0:t.layer===`layer`||Object.prototype.hasOwnProperty.call(n,t.layer)?t.deadKey===null&&Object.prototype.hasOwnProperty.call(n,t.layer):Object.prototype.hasOwnProperty.call(e.combinations,t.layer)}function ll(e,t,n,r={}){let i;if(n.select)i=n.select;else if(n.escape)i=t.deadKey!==null||t.layer!==`all`?nl:t;else if(n.deadKey!==void 0)i=t.deadKey===n.deadKey?nl:{layer:`all`,deadKey:n.deadKey};else if(n.modifier!==void 0){let e=n.modifier;if(!el.includes(e))throw Error(`keyviz: unknown modifier « ${e} »`);let r=ol(t.layer),a=!r.includes(e),o;if(!rl.includes(e))o=a?[e]:[];else{let t=r.filter(t=>rl.includes(t)&&t!==e);o=a?[...t,e]:t}let s=e===`shift`?t.deadKey:null;i=t.layer!==`base`&&t.view!==`base`?{layer:sl(o),deadKey:s}:o.length===0?{layer:`base`,deadKey:s}:{layer:sl(o),deadKey:s,view:`base`}}else throw Error(`keyviz: unknown layer action`);return cl(e,i,r)?i:t}function ul(e,t={}){let n={single:void 0,slots:void 0,overlay:void 0,deadKey:e.deadKey,layerState:e};return e.layer===`layer`||Object.prototype.hasOwnProperty.call(t,e.layer)?n.overlay=t[e.layer]??void 0:e.layer===`base`?n.single=`base`:e.layer===`all`?e.deadKey!==null&&(n.slots=[`base`,`shift`]):n.single=e.layer,n}function dl(e){if(!e.startsWith(al))return{layer:e,deadKey:null};let[t,n]=e.slice(5).split(`+`);return{layer:n??`all`,deadKey:t}}function eu(e,t,n,r){let i=[{id:`all`,label:t.allLayers,state:nl},{id:`base`,label:t.layers.base,state:{layer:`base`,deadKey:null}}],a=new Set([e.combinations.base]);for(let n of[`shift`,`option`,`shift_option`,`caps`,`command`]){let r=e.combinations[n];r===void 0||a.has(r)||(a.add(r),i.push({id:n,label:t.layers[n]??n,state:{layer:n,deadKey:null}}))}for(let[e,r]of Object.entries(n??{}))i.push({id:e,label:r?.name??t.layers[e]??e,state:{layer:e,deadKey:null}});let o=new Map;for(let t of Object.values(e.keys))for(let e of Object.values(t))e.kind===`dead`&&!o.has(e.state)&&o.set(e.state,e.terminator);for(let[e,n]of o)i.push({id:al+e,label:`${t.deadKeyChoice} ${r(n)}`,state:{layer:`all`,deadKey:e}});return i}var tu=Object.freeze([`base`,`shift`,`option`,`shift_option`]),nu=Object.freeze({layers:Object.freeze({base:`Base`,shift:`Shift`,option:`AltGr`,shift_option:`Shift AltGr`,caps:`Caps Lock`,caps_shift:`Caps Lock Shift`,caps_option:`Caps Lock AltGr`,caps_shift_option:`Caps Lock Shift AltGr`,command:`Command`,control:`Control`,layer:`Layer`}),legends:Object.freeze({}),hands:Object.freeze({left:`left`,right:`right`}),fingers:Object.freeze({pinky:`pinky`,ring:`ring`,middle:`middle`,index:`index`,thumb:`thumb`}),finger:`Finger`,deadKey:`dead key`,deadKeyOpen:`Showing what follows the dead key {key}. Press Escape to go back.`,deadKeyClosed:`Back to the layout.`,empty:`nothing`,key:`Key`,tap:`tap`,hold:`hold`,keyboard:`Keyboard {name}`,instructions:`Arrow keys move between keys. Enter on a dead key shows what it gives, on a modifier latches it; Escape goes back.`,allLayers:`All layers`,deadKeyChoice:`Dead key`,layerSelector:`Layer shown`,geometrySelector:`Keyboard`,exportSvg:`Download as SVG`,exportPng:`Download as PNG`,legendTitle:`How to read a key`,legendToggle:`How to read this keyboard`,legendSlots:`Each character sits where its layer prints it.`,legendDead:`Dead key: click it to see what it gives`,legendEmpty:`Key that types nothing`,legendSpace:`a no-break space before or after the character`,fingersTitle:`The finger that types the key`,deadPanel:`Dead key {key}: what each key gives after it`,deadPanelClose:`Back to the layout`,layerShown:`Showing the layer {layer}.`,tableView:`Table view`,tableCaption:`{name}: what each key types`,tableDeadCaption:`{name}: what each key gives after the dead key {key}`,terminator:`alone`});function ru(e={}){let t={...nu,...e};for(let n of[`layers`,`legends`,`hands`,`fingers`])t[n]={...nu[n],...e[n]??{}};return t}function iu(e,t){return e.replace(/\{(\w+)\}/g,(e,n)=>n in t?t[n]:e)}function au(e,t,n){return!e||e.kind===`control`?null:e.kind===`dead`?{slot:t,layer:n,kind:`dead`,text:is(e.terminator),state:e.state,value:e.terminator}:{slot:t,layer:n,kind:`text`,text:rs(e.text),value:e.text}}function ou(e,t){if(t.single)return[{slot:`single`,layer:e.combinations[t.single]??t.single}];let n=new Set,r=[];for(let i of t.slots??tu){let t=e.combinations[i]??i;n.has(t)||(n.add(t),r.push({slot:i,layer:t}))}return r}function su(e,t,n={}){nt(t);let r=ru(n.labels),i=N(n.look??ne[0]),a=n.deadKey??null;if(a!==null&&!Object.prototype.hasOwnProperty.call(e.deadKeys,a))throw Error(`keyviz: the layout has no dead key « ${a} »`);let o=new Set(t.keys.map(e=>e.id));for(let e of n.only??[])if(!o.has(e))throw Error(`keyviz: only names key « ${e} », not in ${t.id}`);for(let e of[`remap`,`keys`])for(let r of Object.keys(n[e]??{}))if(!o.has(r))throw Error(`keyviz: ${e} names key « ${r} », not in ${t.id}`);for(let[e,t]of Object.entries(n.keys??{}))nd(e,t);let s=ou(e,n),c=a===null?e.keys:e.deadKeys[a].keys,l=n.name??e.name,u=t.keys.some(e=>e.legend===`command`),d=[];for(let o of t.keys){let t=n.keys?.[o.id]??{};if(t.hidden||n.hands&&o.hand!==void 0&&!n.hands.includes(o.hand)||n.only&&!n.only.includes(o.id))continue;let l=n.remap?.[o.id],f=n.remap!==void 0&&Object.prototype.hasOwnProperty.call(n.remap,o.id),p=l===null?void 0:typeof l==`object`?l.code:f?l:o.code,m={id:o.id,code:o.code,source:p,x:o.x,y:o.y,w:o.w??1,h:o.h??1,bottom:o.bottom,r:o.r,rx:o.rx,ry:o.ry,hand:o.hand,finger:o.finger,legends:[],deadState:null,classes:[...t.classes??[]],style:t.style?{...t.style}:null,badge:t.badge??null,tooltip:t.tooltip??null},h=p===void 0?void 0:e.keys[p],g=a!==null&&h&&Object.values(h).some(e=>e.state===a),_=p===void 0?void 0:g?h:c[p];g&&m.classes.push(`keyviz-dead-open`);let v=n.overlay?.keys?.[p];if(n.overlay&&v)m.legends.push({slot:`single`,kind:`overlay`,text:v.symbol,name:v.name}),m.classes.push(`keyviz-overlay`);else if(t.action)m.legends.push(ed(t.action)),m.classes.push(`keyviz-runs-action`);else if(t.caption!==void 0)m.legends.push({slot:`single`,kind:`caption`,text:t.caption,name:t.caption,captionSize:t.captionSize});else if(_&&!t.legend&&!t.tap){if(typeof l==`object`&&l.layer){let t=e.combinations[l.layer]??l.layer,n=au(_[t],s[0].slot===`single`?`single`:`base`,t);n&&m.legends.push(n)}else for(let{slot:e,layer:t}of s){let n=au(_[t],e,t);n&&m.legends.push(n)}m.legends=id(n.keycap?rd(m.legends):m.legends)}if((t.tap||t.hold)&&!(n.overlay&&v))t.hold&&m.legends.push({slot:`hold`,kind:`function`,...re(t.hold,r,i)}),t.tap&&m.legends.push({slot:`tap`,kind:`function`,...re(t.tap,r,i)}),m.classes.push(`keyviz-tap-hold`);else if(m.legends.length===0){let e=t.legend??o.legend;e&&m.legends.push({slot:`single`,kind:`function`,...re(e,r,i)})}(t.legend||t.tap||t.hold||o.legend)&&m.classes.push(`keyviz-function`),n.overlay&&!v&&m.classes.push(`keyviz-dimmed`);let y=Array.isArray(t.hold)?null:t.hold??m.legends.find(e=>e.legend)?.legend;m.modifier=y===`control`&&u?null:tl[y]??null,m.modifier&&n.layerState&&(m.toggle=!0,m.active=ol(n.layerState.layer).includes(m.modifier),m.active&&m.classes.push(`keyviz-pressed`));let b=m.legends.find(e=>e.slot===`base`||e.slot===`single`);b&&b.kind===`dead`&&(m.deadState=b.state),m.legends.some(e=>e.kind===`dead`)&&m.classes.push(`keyviz-has-dead`),m.legends.length===0&&m.classes.push(`keyviz-blank`),m.name=t.name??od(m,r),m.description=t.description??(o.hand===void 0?``:`${r.finger}: ${r.fingers[o.finger]} ${r.hands[o.hand]}`),t.figure&&(m.figure=!0),t.pressed!==void 0&&!m.toggle&&!m.deadState&&(m.toggle=!0,m.active=t.pressed,t.pressed&&m.classes.push(`keyviz-pressed`)),d.push(m)}let f=new Set(d.map(e=>e.id)),p=it({keys:t.keys.filter(e=>f.has(e.id))}),m={name:l,labels:r,geometry:{id:t.id,name:t.name,...p},slots:s,deadKey:a,deadKeyLegend:a===null?null:is(e.deadKeys[a].terminator),keys:d};return n.customize&&(m=n.customize(m,{model:e,geometry:t,options:n})),m}var cu=3,lu=/^--[a-z][a-z0-9-]*$/,uu=/^[^;{}<>"\\]*$/,du=[`sign`,`words`,`name`,`corner`,`held`];function ed(e){let{sign:t=``,words:n=``,corner:r=``,held:i=``}=e;return{slot:`single`,kind:`action`,text:t||as(n),name:e.name??as(n),action:{sign:t,words:n,corner:r,held:i}}}function td(e,t){if(!t||typeof t!=`object`)throw Error(`${e} must be an object`);for(let[n,r]of Object.entries(t))if(!du.includes(n)||typeof r!=`string`||r===``)throw Error(`${e}.${n} must be one of its non-empty texts`);if(!t.words&&!t.name)throw Error(`${e} needs words or a name`);if(!t.words&&!t.sign)throw Error(`${e} needs words or a sign`)}function nd(e,t){let n=`keyviz: keys.${e}`;if(t.style!==void 0){if(!t.style||typeof t.style!=`object`)throw Error(`${n}.style must be an object`);for(let[e,r]of Object.entries(t.style)){if(!lu.test(e))throw Error(`${n}.style names « ${e} », not a CSS custom property`);let t=typeof r==`number`&&Number.isFinite(r)?String(r):r;if(typeof t!=`string`||!uu.test(t))throw Error(`${n}.style gives ${e} the invalid value « ${r} »`)}}for(let e of[`name`,`description`,`tooltip`])if(t[e]!==void 0&&(typeof t[e]!=`string`||t[e]===``))throw Error(`${n}.${e} must be a non-empty text`);if(t.captionSize!==void 0&&t.captionSize!==`word`)throw Error(`${n}.captionSize must be 'word'`);t.action!==void 0&&td(`${n}.action`,t.action);for(let e of[`pressed`,`figure`])if(t[e]!==void 0&&typeof t[e]!=`boolean`)throw Error(`${n}.${e} must be a boolean`);if(t.badge!==void 0&&(typeof t.badge!=`string`||t.badge===``||Array.from(t.badge).length>cu))throw Error(`${n}.badge must be a text of 1 to ${cu} characters`)}function rd(e){let t=e.find(e=>e.slot===`base`),n=e.find(e=>e.slot===`shift`);if(!t||!n||t.kind!==`text`||n.kind!==`text`)return e;let r=Array.from(t.value).length===1&&/\p{L}/u.test(t.value),i=t.value.toUpperCase()===n.value||n.value.toLowerCase().startsWith(t.value);if(!r||!i||t.value===n.value)return e;let a=e.filter(e=>e!==t&&e!==n);return a.length?[n,...a]:[{...n,slot:`single`}]}function id(e){let t=[[`base`,`shift`,`left`],[`option`,`shift_option`,`right`]],n=e;for(let[e,r,i]of t){let t=n.find(t=>t.slot===e),a=n.find(e=>e.slot===r);t&&a&&t.kind===a.kind&&t.text===a.text&&(t.kind!==`dead`||t.state===a.state)&&(n=n.filter(e=>e!==a).map(e=>e===t?{...t,span:i,mergedLayer:a.layer}:e))}return n.length===1&&n[0].span===`left`?[{...n[0],slot:`single`,span:void 0}]:n}var ad=/[\p{L}\p{N}]/u;function od(e,t){if(e.legends.length===0)return`${t.key} ${t.empty}`;let n=sd(e,t);return ad.test(n)?n:`${t.key} ${n}`}function sd(e,t){return e.legends.map(e=>{let n=(e.kind,e.text);if(e.kind===`function`)return e.slot===`tap`?`${t.tap} ${e.name}`:e.slot===`hold`?`${t.hold} ${e.name}`:e.name;if([`overlay`,`caption`,`action`].includes(e.kind))return e.name;let r=e.kind===`dead`?`${t.deadKey} ${n}`:n,i=e.mergedLayer?`, ${t.layers[e.mergedLayer]??e.mergedLayer} ${r}`:``;return e.slot===`base`||e.slot===`single`?r+i:`${t.layers[e.layer]??e.layer} ${r}${i}`}).join(`, `)}var cd=Object.freeze({unit:60,gap:.1,radius:.12,margin:.08}),ld=Object.freeze({single:.44,merged:.38,slot:.34,word:.22,tapHold:.2,minimum:.17}),ud=Object.freeze({single:.4,merged:.4,slot:.34,word:.3,caption:.28,corner:.19,stacked:.28,tapHold:.2,minimum:.15,legends:Object.freeze({backspace:.34,delete:.34,alt_graph:.28,option:.28})}),dd=Object.freeze({inset:.08,radius:.17,size:.2}),ef=Object.freeze({contrast:.045,classic:.06}),tf=Object.freeze({x:.1,y:.06}),nf=Object.freeze({side:.055,top:.035,bottom:.1}),rf=Object.freeze({side:0,top:0,bottom:0}),af=Object.freeze({radius:.064}),of=.04,sf=Object.freeze({step:.1,width:.03,fade:.06}),cf=Object.freeze({classic:.484,contrast:.5}),lf=new Set([`shift`,`shift_option`,`hold`]),uf=.85,df=.1,ep=Object.freeze({base:{x:.28,y:.72},shift:{x:.28,y:.3},option:{x:.72,y:.72},shift_option:{x:.72,y:.3},hold:{x:.5,y:.3},tap:{x:.5,y:.72},single:{x:.5,y:.5}}),tp=Object.freeze({left:{x:.28,y:.5},right:{x:.72,y:.5}}),np=Object.freeze({top:{x:.5,y:.329},bottom:{x:.5,y:.639}}),rp=Object.freeze({weight:500,gap:.04,edge:.04,shrink:.92}),ip=/[\p{L}\p{Nd}\p{Po}]/u,ap=/^[\p{Sk}\p{Lm}\p{Pc}\p{So}\p{Lo}\p{No}\p{Sm}\p{Ps}\p{Pe}\p{Pi}\p{Pf}]$/u,op=Object.freeze({height:.5,offset:.15}),sp=Object.freeze({shift:{x:.2,y:.22},shift_option:{x:.8,y:.22},option:{x:.8,y:.78},right:{x:.8,y:.5}}),$=e=>Number(e.toFixed(3));function cp(e){let t=0;for(let n of Array.from(e)){let e=n.codePointAt(0);e>=768&&e<=879||(e>=4352&&/[\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}\p{Script=Hangul}]/u.test(n)?t+=1:e===8240?t+=1.35:e===8241?t+=1.75:/[\p{Lu}MW@%]/u.test(n)?t+=.72:/[\p{Ll}\p{N}]/u.test(n)?t+=.56:t+=.7)}return Math.max(t,.5)}var lp=/^\p{L}[\p{L}\p{N}]+$/u,up=e=>e.kind===`function`?e.text:``;function dp(e,t){return e.slot===`tap`||e.slot===`hold`?`tapHold`:e.corner?`corner`:e.stack?`stacked`:e.captionSize?e.captionSize:e.kind===`caption`?Object.prototype.hasOwnProperty.call(t,`caption`)?`caption`:`single`:e.slot===`single`?Array.from(e.text).length<=2&&!lp.test(up(e))?`single`:`word`:e.span?`merged`:`slot`}function em(e,t,n,r=ld,i){let a=dp(e,r),o=(r.legends?.[e.legend]??r[a])*n,s=r.minimum*n,c=i?.(e)??cp(e.text),l=Math.max(s,Math.min(o,t/c));return{size:l,length:c*l>t?t:null,step:a}}function tm(e,t){if(!t)return e;let n=e.find(e=>e.slot===`base`&&e.span!==`right`||e.span===`left`);if(!n||e.some(e=>e.slot===`tap`||e.slot===`hold`))return e;let r=n.span===`left`?null:e.find(e=>e.slot===`shift`),i=r?function(e){let t=e.split(ts).join(``).split(es).join(``);return t===``?e:t}(r.text):null,a=r!=null&&i!==n.text;return e.flatMap(e=>e===n?a?[{...e,slot:`single`,span:void 0,stack:`bottom`}]:[{...e,slot:`single`,span:void 0}]:e===r?a?[{...e,slot:`single`,text:i,stack:`top`}]:[]:[{...e,corner:e.span===`right`?`right`:e.slot}])}function nm(e){let t=!1,n=!1;for(let r of e)if(r.kind===`dead`){if(r.stack)r.stack===`top`?t=!0:n=!0;else if(r.corner){if(r.corner===`right`)return`whole`;lf.has(r.corner)?t=!0:n=!0}else if(r.slot===`single`||r.span)return`whole`;else lf.has(r.slot)?t=!0:n=!0}return t&&n?`whole`:t?`upper`:n?`lower`:null}function rm(e,t,n){let r=[];for(let i=-t;i<e;i+=n)r.push(`M ${$(i)} ${$(t)} L ${$(i+t)} 0`);return r.join(` `)}function im(e,t){return Array.from(e).length!==1||!ap.test(e)||ip.test(e)&&!/\p{Lm}/u.test(e)?!1:t.height<op.height&&Math.abs(t.centre)>op.offset}function am(e,t,n,r,i,a){let o=new Map,s=e.map(e=>{let r=t(e.text,rp.weight),a=im(e.text,r);return{entry:e,metrics:r,mark:a,slot:n.y+np[e.stack].y*n.h,size:a?i(e):e.size}}),c=rp.edge*r,l=e=>{let t=e.mark?e.slot:e.slot-e.metrics.centre*e.size,r=e.metrics.height*e.size/2,i=n.y+c+r,a=n.y+n.h-c-r;return Math.min(Math.max(t,i),Math.max(i,a))},u=e=>{let t=e.metrics.height*e.size/2;return{top:l(e)-t,bottom:l(e)+t}},d=s.find(e=>e.entry.stack===`top`),f=s.find(e=>e.entry.stack===`bottom`),p=()=>u(f).top-u(d).bottom,m=e=>e.mark&&e.size>e.entry.size?e.entry.size:a;for(;d&&f&&p()<rp.gap*r;){let e=s.filter(e=>e.mark&&e.size>e.entry.size),t=e.length?e:s.filter(e=>e.size>a);if(t.length===0)break;for(let e of t)e.size=Math.max(m(e),e.size*rp.shrink)}for(let e of s)o.set(e.entry.stack,{ty:l(e)+e.metrics.centre*e.size,size:e.size,mark:e.mark});return o}function om(e,t,n,r){let{unit:i,gap:a,radius:o}=t,s=t.look===`classic`?rf:nf,c=(e.x-n.minX)*i,l=(e.y-n.minY)*i,u=[];if(e.r){let t=(e.rx-n.minX)*i,r=(e.ry-n.minY)*i;u.push(`rotate(${$(e.r)} ${$(t)} ${$(r)})`)}u.push(`translate(${$(c+a*i/2)} ${$(l+a*i/2)})`);let d=(e.w-a)*i,f=(e.h-a)*i,p=[`keyviz-key`,...e.classes];e.finger&&p.push(`keyviz-finger-${e.finger}`),e.hand&&p.push(`keyviz-hand-${e.hand}`),e.deadState&&p.push(`keyviz-dead`);let m=t.look===`classic`,h=tm(e.legends,m),g=nm(h);g&&p.push(`keyviz-dead-hatched`,`keyviz-dead-${g}`),e.modifier&&p.push(`keyviz-modifier`);let _=[`class="${Z(p.join(` `))}"`,`data-key-id="${Z(e.id)}"`,e.source?`data-code="${Z(e.source)}"`:``,e.deadState?`data-dead-state="${Z(e.deadState)}"`:``,e.modifier?`data-modifier="${Z(e.modifier)}"`:``,e.style?`style="${Z(function(e){return Object.entries(e).map(([e,t])=>`${e}: ${t}`).join(`; `)}(e.style))}"`:``,`transform="${u.join(` `)}"`].filter(Boolean),v=e.figure?`img`:t.keyRole,y=v===`button`&&(e.deadState||e.toggle)?e.active:null,b=[`class="keyviz-button"`,`role="${v}"`,e.figure?``:`tabindex="${e.id===r?0:-1}"`,`aria-label="${Z(e.name)}"`,e.description?`aria-description="${Z(e.description)}"`:``,y==null?``:`aria-pressed="${y?`true`:`false`}"`].filter(Boolean),x=$(o*i),S=$(ef[t.look]*i),C,w=``,T=(t,n=``)=>e.bottom?`<path class="${t}" d="${at(e,{gap:a,radius:o}).d}"${n} vector-effect="non-scaling-stroke"/>`:`<rect class="${t}" width="${$(d)}" height="${$(f)}" rx="${x}"${n}/>`,E=(t,n)=>e.bottom?` transform="translate(${t} ${n}) scale(${i})"`:` transform="translate(${t} ${n})"`;if(t.look===`classic`){let n=`${t.id}-mask-${e.id}`,r=$(i),o=tf;C=`<mask id="${Z(n)}" maskUnits="userSpaceOnUse" x="${-r}" y="${-r}" width="${$(d+2*r)}" height="${$((e.h-a)*i+2*r)}"><rect x="${-r}" y="${-r}" width="${$(d+2*r)}" height="${$((e.h-a)*i+2*r)}" fill="#ffffff"/>`+T(`keyviz-mask-cut`,` fill="#000000"${E(0,0)}`)+`</mask><g mask="url(#${Z(n)})">`+T(`keyviz-drop`,E($(o.x*i),$(o.y*i)))+T(`keyviz-shadow`,E(0,S))+`</g>`+T(`keyviz-cap`,E(0,0))}else e.bottom?C=T(`keyviz-shadow`,E(0,S))+T(`keyviz-cap`,E(0,0)):(C=T(`keyviz-shadow`,` y="${S}"`)+T(`keyviz-cap`),w=`<rect class="keyviz-top" x="${$(s.side*i)}" y="${$(s.top*i)}" width="${$(d-2*s.side*i)}" height="${$(f-(s.top+s.bottom)*i)}" rx="${$(Math.max(o-s.side,.04)*i)}"/>`);let D=``;if(g){let n=Z(`${t.id}-dead-${e.id}`),r=`<path class="keyviz-dead-hatch" stroke-width="${$(sf.width*i)}" d="${rm(d,f,sf.step*i)}"/>`,a=e=>m?`<rect class="keyviz-dead-live" width="${$(d)}" height="${$(f)}"${e}/>`:``;if(D=`<clipPath id="${n}">${T(`keyviz-dead-clip`,E(0,0))}</clipPath>`,g===`whole`)D+=`<g clip-path="url(#${n})">${r}</g>`;else{let e=cf[t.look]*f,o=sf.fade*i,s=(t,n)=>`<linearGradient id="${t}" gradientUnits="userSpaceOnUse" x1="0" y1="${$(e-o)}" x2="0" y2="${$(e+o)}"><stop offset="0" stop-color="${n}"/><stop offset="1" stop-color="${n===`#ffffff`?`#000000`:`#ffffff`}"/></linearGradient><mask id="${t}-mask" maskUnits="userSpaceOnUse" x="0" y="0" width="${$(d)}" height="${$(f)}"><rect width="${$(d)}" height="${$(f)}" fill="url(#${t})"/></mask>`,c=g===`upper`;D+=s(`${n}-hatch`,c?`#ffffff`:`#000000`)+(m?s(`${n}-live`,c?`#000000`:`#ffffff`):``)+`<g clip-path="url(#${n})">${a(` mask="url(#${n}-live-mask)"`)}<g mask="url(#${n}-hatch-mask)">${r}</g></g>`}}let O=s.side*i,k=s.top*i,A=d-2*s.side*i,j=(e.bottom?1-a:e.h-a)*i-(s.top+s.bottom)*i,ee=Math.min(A,(1.5-a)*i-2*s.side*i),M=Math.min(j,(1-a)*i-(s.top+s.bottom)*i),te=O+(A-ee)/2,ne=k+(j-M)/2,N=df*i,P=m?ud:ld,re=null,ie=h.filter(e=>e.stack);if(m&&t.ink&&ie.length){let e=A-2*N;re=am(ie.map(t=>({...t,size:em(t,e,i,P).size})),t.ink,{y:k,h:j},i,t=>em({...t,stack:void 0},e,i,P).size,P.minimum*i)}let ae=h.map(n=>{if(n.kind===`action`){if(!t.actionLegend)throw Error(`keyviz: drawing a key that runs an action needs the actionLegend option`);return t.actionLegend(n.action,{w:e.w-a,h:(e.bottom?1:e.h)-a,r:e.r},i,cp)}let r=n.slot===`single`,o=n.stack?np[n.stack]:n.corner?sp[n.corner]:n.span?tp[n.span]:ep[n.slot],s=r?O:te,c=r?k:ne,l=r?A:ee,u=r?j:M,d=s+o.x*l,f=c+o.y*u,p=n.slot===`single`||n.slot===`tap`||n.slot===`hold`,h=em(n,n.corner?l*.4-N/2:p?l-2*N:l/2-N,i,P,t.width);r&&e.h<1&&(h.size=Math.min(h.size,u*uf));let g=n.stack?re?.get(n.stack):void 0;g&&(f=g.ty,h.size=g.size),m&&!n.stack&&(f-=of*h.size);let _=[`keyviz-legend`,`keyviz-slot-${n.slot}`,`keyviz-kind-${n.kind}`,`keyviz-size-${h.step}`];n.span&&_.push(`keyviz-span-${n.span}`),n.corner&&_.push(`keyviz-corner`),n.stack&&_.push(`keyviz-stacked`,`keyviz-stack-${n.stack}`),g?.mark&&_.push(`keyviz-stack-mark`),n.legend&&_.push(`keyviz-fn-${n.legend}`);let v=e.r?` transform="rotate(${$(-e.r)} ${$(d)} ${$(f)})"`:``,y=h.length?` textLength="${$(h.length)}" lengthAdjust="spacingAndGlyphs"`:``;return`<text class="${_.join(` `)}" x="${$(d)}" y="${$(f)}" font-size="${$(h.size)}" text-anchor="middle" dominant-baseline="central"${y}${v}>${function(e){let t=Array.from(e);return t.length<2?Z(e):t.map(e=>e===es?`<tspan class="keyviz-mark">${Z(e)}</tspan>`:Z(e)).join(``)}(n.text)}</text>`}),F=e.badge?`<g class="keyviz-badge" aria-hidden="true"><circle cx="${$(dd.inset*i)}" cy="${$(dd.inset*i)}" r="${$(dd.radius*i)}"/><text x="${$(dd.inset*i)}" y="${$(dd.inset*i)}" font-size="${$(dd.size*i)}" text-anchor="middle" dominant-baseline="central">${Z(e.badge)}</text></g>`:``,oe=e.tooltip&&!e.figure?`<title>${Z(e.tooltip)}</title>`:``;return`<g ${_.join(` `)}><g ${b.join(` `)}>${oe}${C}${w}${D}</g><g class="keyviz-legends" aria-hidden="true">${ae.join(``)}</g>${F}</g>`}var sm=Object.freeze([`button`,`img`]);function cm(e,t={}){let n={...cd,...t.look===`classic`?af:{},...t,id:t.id??`keyviz`,look:N(t.look??ne[0]),keyRole:t.keyRole??sm[0]};if(!sm.includes(n.keyRole))throw Error(`keyviz: a key is a ${sm.join(` or `)}, not « ${n.keyRole} »`);let{unit:r}=n,i=n.margin*r,a=$(e.geometry.width*r+2*i),o=$(e.geometry.height*r+2*i),s=t.focusId??e.keys.find(e=>!e.classes.includes(`keyviz-blank`))?.id,c=iu(e.labels.keyboard,{name:e.name}),{id:l}=n,u=e.keys.map(t=>om({...t,active:t.deadState?t.deadState===e.deadKey:t.active},n,e.geometry,s)),d=[`keyviz`,`keyviz-geometry-${e.geometry.id}`,`keyviz-look-${n.look}`];return e.deadKey!==null&&d.push(`keyviz-dead-mode`),{open:`<svg xmlns="http://www.w3.org/2000/svg" class="${d.join(` `)}" viewBox="${$(-i)} ${$(-i)} ${a} ${o}" style="--keyviz-units: ${$(e.geometry.width)}" role="group" aria-label="${Z(c)}" aria-describedby="${Z(l)}-instructions"><desc id="${Z(l)}-instructions">${Z(e.labels.instructions)}</desc>`,keys:u,close:`</svg>`}}function lm(e){let{labels:t}=e,n=e.deadKey===null?iu(t.tableCaption,{name:e.name}):iu(t.tableDeadCaption,{name:e.name,key:e.deadKeyLegend}),r=e.slots.map(({slot:e,layer:n})=>({slot:e,label:t.layers[n]??n})),i=r.map(e=>`<th scope="col">${Z(e.label)}</th>`).join(``),a=[];for(let n of e.keys){let e=n.legends.filter(e=>e.kind===`text`||e.kind===`dead`);if(e.length===0)continue;let i=r.map((n,r)=>{let i=e.find(e=>e.slot===n.slot),a=r===0?`th scope="row"`:`td`,o=r===0?`th`:`td`;return i?`<${a}>${Z(i.kind===`dead`?`${i.text} (${t.deadKey})`:i.text)}</${o}>`:`<${a}>${r===0?Z(t.empty):``}</${o}>`});a.push(`<tr data-row-key="${Z(n.id)}">${i.join(``)}</tr>`)}return`<table class="keyviz-table"><caption>${Z(n)}</caption><thead><tr>${i}</tr></thead><tbody>${a.join(``)}</tbody></table>`}var um=Object.freeze({shift:`top-left`,shift_option:`top-right`,base:`bottom-left`,option:`bottom-right`});function dm(e,t,n){let{labels:r}=t,i=e.slot===`tap`||e.slot===`hold`?r[e.slot]:[`function`,`overlay`,`caption`,`action`].includes(e.kind)?``:r.layers[e.layer]??e.layer??``,a=e.mergedLayer?`${i?`${i}, `:``}${r.layers[e.mergedLayer]??e.mergedLayer}`:i,o=``;if(e.value!==void 0){let t=n(e.value);o=`${t?`${t} · `:``}${function(e){return Array.from(e).map(e=>`U+${e.codePointAt(0).toString(16).toUpperCase().padStart(4,`0`)}`).join(` `)}(e.value)}`,e.kind===`dead`&&(o=`${r.deadKey} · ${o}`)}else e.name&&e.name!==e.text&&(o=e.name);return`<div class="keyviz-mag-cell keyviz-mag-${um[e.slot]??(e.span?`span-${e.span}`:`wide`)} keyviz-kind-${e.kind}"><span class="keyviz-mag-char">${Z(e.text)}</span>`+(a?`<span class="keyviz-mag-layer">${Z(a)}</span>`:``)+(o?`<span class="keyviz-mag-name">${Z(o)}</span>`:``)+`</div>`}function eh(e,t,n){let r=t.legends.map(t=>dm(t,e,n)),i=r.length===0?`<div class="keyviz-mag-cell keyviz-mag-wide"><span class="keyviz-mag-name">${Z(e.labels.legendEmpty)}</span></div>`:``;return`<div class="keyviz-mag-cap${t.legends.some(e=>Object.prototype.hasOwnProperty.call(um,e.slot)||e.span)?` keyviz-mag-grid`:``}">${r.join(``)}${i}</div>`+(t.description?`<p class="keyviz-mag-finger">${Z(t.description)}</p>`:``)}function th(e,t=``){return`<span class="keyviz-swatch ${Z(e.join(` `))}" aria-hidden="true"><svg viewBox="0 0 24 24" focusable="false"><rect class="keyviz-cap" x="1" y="1" width="22" height="22" rx="4"/>${t}</svg></span>`}function nh(e,t={}){let{labels:n}=e,r=[],i=e.slots.filter(({slot:e})=>tu.includes(e));if(i.length>1){let e=[`shift`,`shift_option`,`base`,`option`].map(e=>{let t=i.find(t=>t.slot===e),r=t?n.layers[t.layer]??t.layer:``;return`<span class="keyviz-legend-slot keyviz-mag-${um[e]}">${Z(r)}</span>`});r.push(`<div class="keyviz-legend-item"><span class="keyviz-legend-cap">${e.join(``)}</span><span>${Z(n.legendSlots)}</span></div>`)}e.keys.some(e=>e.deadState)&&r.push(`<div class="keyviz-legend-item">${th([`keyviz-dead`,`keyviz-dead-hatched`],`<path class="keyviz-dead-hatch" d="M 1 13 L 13 1 M 1 23 L 23 1 M 11 23 L 23 11"/>`)}<span>${Z(n.legendDead)}</span></div>`),e.keys.some(e=>e.classes.includes(`keyviz-blank`))&&r.push(`<div class="keyviz-legend-item">${th([`keyviz-blank`])}<span>${Z(n.legendEmpty)}</span></div>`);let a=new Set;for(let t of e.keys)for(let e of t.legends)if(e.kind===`text`&&Array.from(e.text).length>1)for(let t of e.text)(t===`⍽`||t===`␣`)&&a.add(t);for(let e of a)r.push(`<div class="keyviz-legend-item"><span class="keyviz-legend-mark" aria-hidden="true">${e}</span><span>${Z(n.legendSpace)}</span></div>`);let o=``;if(t.colors===`fingers`){let e=Object.keys(n.fingers).map(e=>`<li class="keyviz-legend-item">${th([`keyviz-hand-left`,`keyviz-finger-${e}`])}${th([`keyviz-hand-right`,`keyviz-finger-${e}`])}<span>${Z(n.fingers[e])}</span></li>`);o=rh(n.fingersTitle,e)}else if(t.colors&&typeof t.colors==`object`){let e=t.colors.items.map(e=>`<li class="keyviz-legend-item${e.label?``:` keyviz-legend-step`}">${th(e.classes)}`+(e.label?`<span>${Z(e.label)}</span>`:``)+`</li>`);o=rh(t.colors.title,e)}return r.length===0&&!o?``:`<details class="keyviz-key-legend"${t.open?` open`:``}><summary>${Z(n.legendToggle)}</summary><p class="keyviz-legend-title">${Z(n.legendTitle)}</p><div class="keyviz-legend-items">${r.join(``)}</div>${o}</details>`}function rh(e,t){return`<p class="keyviz-legend-title">${Z(e)}</p><ul class="keyviz-legend-colors">${t.join(``)}</ul>`}function ih(e){return{x:e.x+e.w/2,y:e.y+e.h/2}}function ah(e,t,n){let r=ih(t),i=null,a=1/0;for(let o of e){if(o===t)continue;let e=ih(o),s=e.x-r.x,c=e.y-r.y,l={left:-s,right:s,up:-c,down:c}[n],u=Math.abs(n===`left`||n===`right`?c:s);if(l<=.01)continue;let d=l+u*2;d<a&&(a=d,i=o)}return i}function oh(e,t,n){if(n!==`start`&&n!==`end`)throw Error(`keyviz: no row edge ${n}`);let r=ih(t),i=t;for(let a of e){let e=ih(a);Math.abs(e.y-r.y)>=t.h/2||(n===`start`?e.x<ih(i).x:e.x>ih(i).x)&&(i=a)}return i}var sh=`http://www.w3.org/2000/svg`,ch=Object.freeze([`fill`,`fill-opacity`,`stroke`,`stroke-width`,`stroke-dasharray`,`stroke-opacity`,`opacity`,`font-family`,`font-size`,`font-weight`,`paint-order`,`filter`]),lh=Object.freeze([`tabindex`,`role`,`aria-pressed`,`aria-describedby`]);function uh(e,t={}){let n=e.cloneNode(!0),r=[e,...e.querySelectorAll(`*`)],i=[n,...n.querySelectorAll(`*`)];r.forEach((e,t)=>{let n=i[t],r=getComputedStyle(e),a=ch.map(e=>`${e}:${r.getPropertyValue(e)}`).join(`;`);n.setAttribute(`style`,a);for(let e of lh)n.removeAttribute(e);n.removeAttribute(`class`)});let[a,o,s,c]=n.getAttribute(`viewBox`).split(/\s+/).map(Number);if(n.setAttribute(`xmlns`,sh),n.setAttribute(`width`,String(s)),n.setAttribute(`height`,String(c)),t.background){let e=document.createElementNS(sh,`rect`);for(let[n,r]of Object.entries({x:a,y:o,width:s,height:c,fill:t.background}))e.setAttribute(n,String(r));n.insertBefore(e,n.firstChild)}return new XMLSerializer().serializeToString(n)}function dh(e){let t=URL.createObjectURL(new Blob([e],{type:`image/svg+xml`}));return new Promise((e,n)=>{let r=new Image;r.onload=()=>{let i=document.createElement(`canvas`);i.width=r.naturalWidth*2,i.height=r.naturalHeight*2;let a=i.getContext(`2d`);a.scale(2,2),a.drawImage(r,0,0),URL.revokeObjectURL(t),i.toBlob(t=>{t?e(t):n(Error(`keyviz: the browser could not encode the PNG`))},`image/png`)},r.onerror=()=>{URL.revokeObjectURL(t),n(Error(`keyviz: the browser could not draw the board SVG`))},r.src=t})}function eg(e,t){let n=URL.createObjectURL(e),r=document.createElement(`a`);r.href=n,r.download=t,document.body.append(r),r.click(),r.remove(),setTimeout(()=>URL.revokeObjectURL(n),0)}function tg(e){let t=e.normalize(`NFKD`).replace(/[̀-ͯ]/g,``).replace(/[^\p{L}\p{N}]+/gu,`-`).replace(/^-+|-+$/g,``).toLowerCase();return t===``?`keyboard`:t}function ng(e){let t=!1,n=null,r=()=>t=!0,i=()=>{t=!1;let e=n;n=null,e?.()},a=()=>t&&setTimeout(i,0),o=e.ownerDocument;return e.addEventListener(`pointerdown`,r),o.addEventListener(`pointerup`,a),o.addEventListener(`pointercancel`,a),{run(e){t?n=e:e()},stop(){n=null,e.removeEventListener(`pointerdown`,r),o.removeEventListener(`pointerup`,a),o.removeEventListener(`pointercancel`,a)}}}var rg=new WeakSet,ig=0,ag=Object.freeze({Home:`start`,End:`end`}),og=Object.freeze({ArrowLeft:`left`,ArrowRight:`right`,ArrowUp:`up`,ArrowDown:`down`}),sg=`keyviz.legend.open`,cg=1,lg=8,ug=6;function dg(e,t){let n=document.createElement(`div`);n.className=`keyviz-control ${t}`;let r=document.createElement(`label`);r.htmlFor=e;let i=document.createElement(`select`);return i.id=e,n.append(r,i),{wrapper:n,label:r,select:i}}function e_(e,t,n){e.replaceChildren(...t.map(([e,t])=>{let n=document.createElement(`option`);return n.value=e,n.textContent=t,n})),e.value=n}var t_=600;function n_(e){let t=document.createElement(`canvas`).getContext(`2d`),n=new Map,r=(r,i)=>{let a=`${i} 100px ${getComputedStyle(e).getPropertyValue(`--keyviz-font`).trim()}`,o=`${a}|${r}`;if(!n.has(o)){t.font=a,t.textBaseline=`middle`;let e=t.measureText(r),i=e.actualBoundingBoxAscent,s=e.actualBoundingBoxDescent;n.set(o,{centre:(i-s)/200,height:(i+s)/100,width:e.width/100})}return n.get(o)};return r.forget=()=>n.clear(),r}function r_(e,t){if(rg.has(e))throw Error(`keyviz: this container already holds a keyboard`);rg.add(e);let n=`keyviz-${++ig}`,r={...t,options:{...t.options??{}},layerState:t.layerState??nl},i=null,a=t.focusKey??null,o=null,s=!1,c=null,l=!1,u=new Map,d=document.createElement(`div`);d.className=`keyviz-root`;let f=document.createElement(`div`);f.className=`keyviz-toolbar`;let p=dg(`${n}-layer`,`keyviz-layer-control`),m=dg(`${n}-geometry`,`keyviz-geometry-control`),h=document.createElement(`button`);h.type=`button`,h.className=`keyviz-export keyviz-export-svg`;let g=document.createElement(`button`);g.type=`button`,g.className=`keyviz-export keyviz-export-png`;let _=document.createElement(`div`);_.className=`keyviz-dead-panel`;let v=document.createElement(`p`),y=document.createElement(`button`);y.type=`button`,_.append(v,y);let b=document.createElement(`div`);b.className=`keyviz-board`;let x=document.createElement(`div`);x.className=`keyviz-magnifier`,x.id=`${n}-magnifier`,x.setAttribute(`role`,`tooltip`),x.hidden=!0;let S=document.createElement(`p`);S.className=`keyviz-status`,S.setAttribute(`role`,`status`);let C=document.createElement(`div`);C.className=`keyviz-legend-host`;let w=document.createElement(`details`);w.className=`keyviz-details`;let T=document.createElement(`summary`),E=document.createElement(`div`);E.className=`keyviz-table-host`,w.append(T,E),d.append(f,b,_,x,S,C),t.table!==!1&&d.append(w),e.replaceChildren(d);let D=null,O=new Set,k=new MutationObserver(le);k.observe(b,{attributes:!0,characterData:!0,childList:!0,subtree:!0});let A=e=>b.querySelector(`[data-key-id="${CSS.escape(e)}"] > .keyviz-button`),j=()=>typeof r.onLayerState==`function`,ee=n_(d),M=e=>t=>Math.max(e(t),ee(t,t_).width),te=M(ds),P=M(cp),re=(e,t,n,r)=>dc(e,t,n,r,te),ie=({kind:e,text:t})=>e===`caption`?P(t):null,ae=()=>N(r.look??ne[0]),F=()=>r.overlays??{};function oe(){let{labels:e}=i,t=r.controls??{},n=[];if(t.layers){p.label.textContent=e.layerSelector;let t=eu(r.model,e,F(),is).map(e=>[e.id,e.label]),a=function(e){return e.deadKey===null?e.layer:e.layer===`all`?al+e.deadKey:`${al}${e.deadKey}+${e.layer}`}(r.layerState);if(!t.some(([e])=>e===a)){let{deadKey:n,layer:o}=r.layerState,s=n===null?``:`${e.deadKeyChoice} ${i.deadKeyLegend} + `;t.push([a,`${s}${e.layers[o]??o}`])}e_(p.select,t,a),n.push(p.wrapper)}t.geometries?.length&&(m.label.textContent=e.geometrySelector,e_(m.select,t.geometries.map(t=>[t,e.geometries?.[t]??so(t).name]),r.geometry.id),n.push(m.wrapper)),r.exports&&(h.textContent=e.exportSvg,g.textContent=e.exportPng,n.push(h,g)),f.replaceChildren(...n),f.hidden=n.length===0}function se(e){var o;i=su(r.model,r.geometry,function(){let{layer:e,deadKey:t}=r.layerState,n=ae(),i=r.onKey||r.onMove?r.options.keys:ot(r.geometry,r.options.keys),a={...r.options,keys:i};return j()||e===`all`&&t===null?{...a,look:n,layerState:r.layerState}:{...a,look:n,...ul(r.layerState,F())}}()),i.keys.some(e=>e.id===a)||(a=i.keys.find(e=>!e.figure&&!e.classes.includes(`keyviz-blank`))?.id??null);let s=ae();d.dataset.look=s,typeof r.onMove==`function`?d.dataset.movable=`true`:delete d.dataset.movable,ce(cm(i,{focusId:a,id:n,look:s,ink:ee,width:ie,actionLegend:re})),oe(),v.textContent=(o=i).deadKey===null?``:iu(o.labels.deadPanel,{key:o.deadKeyLegend}),y.textContent=i.labels.deadPanelClose,_.hidden=i.deadKey===null;let c=C.querySelector(`.keyviz-key-legend`)?.open??(typeof sessionStorage<`u`&&sessionStorage.getItem(sg)===`true`);C.innerHTML=r.legend===!1?``:nh(i,{colors:r.colorLegend??null,open:c}),T.textContent=i.labels.tableView,t.table!==!1&&(E.innerHTML=lm(i)),L(),e&&a&&function(e){e&&(document.activeElement===e?st({target:e}):e.focus())}(A(a))}function ce(e){le(k.takeRecords());let t=b.firstElementChild;if(D!==null&&t!==null&&t.childElementCount===e.keys.length+cg&&D.open===e.open&&D.keys.length===e.keys.length){let n=Array.from(t.children).slice(cg),r=n.map((e,t)=>t).filter(t=>O.has(n[t])||D.keys[t]!==e.keys[t]);if(r.length>0){let i=document.createElementNS(t.namespaceURI,`svg`);i.innerHTML=r.map(t=>e.keys[t]).join(``);let a=Array.from(i.children);r.forEach((e,r)=>t.replaceChild(a[r],n[e]))}}else b.innerHTML=e.open+e.keys.join(``)+e.close;D=e,O.clear(),k.takeRecords()}function le(e){for(let{target:t}of e){let e=(t.closest?t:t.parentElement)?.closest(`[data-key-id]`);e?O.add(e):D=null}}function ue(e){let t=A(a);t&&t.setAttribute(`tabindex`,`-1`),a=e;let n=A(e);n.setAttribute(`tabindex`,`0`),n.focus()}function I(e,t){let{labels:n}=i;if(t.deadKey!==null&&t.deadKey!==e.deadKey)return iu(n.deadKeyOpen,{key:is(r.model.deadKeys[t.deadKey].terminator)});if(t.deadKey===null&&e.deadKey!==null||t.layer===`all`)return n.deadKeyClosed;let a=Object.prototype.hasOwnProperty.call(F(),t.layer)?F()[t.layer]?.name??n.layers[t.layer]??t.layer:n.layers[t.layer]??t.layer;return iu(n.layerShown,{layer:a})}function de(e,t){let n=r.layerState;return e!==n&&(j()?r.onLayerState(e):(r.layerState=e,se(t)),S.textContent=I(n,e),!0)}function et(e){let t=i.keys.find(t=>t.id===e);if(!t||t.figure)return;a=e;let n=null;r.layerKeys!==!1&&(t.deadState?n={deadKey:t.deadState}:t.modifier&&(n={modifier:t.modifier})),n&&de(ll(r.model,r.layerState,n,F()),!0),r.onKey&&r.onKey({key:t,view:i})}function tt(e){if(typeof r.characterName!=`function`)return null;let t=[];for(let n of Array.from(e)){if(!u.has(n)){let e=r.characterName(n);e&&typeof e.then==`function`?(u.set(n,null),e.then(e=>{u.set(n,e??null),!l&&c&&(nt(),rt())})):u.set(n,e??null)}let e=u.get(n);if(!e)return null;t.push(e)}return t.join(` + `)}function nt(){let e=i.keys.find(e=>e.id===c);if(!e)return L();x.innerHTML=eh(i,e,tt)}function rt(){let e=A(c);if(!e)return;x.style.left=`0`;let t=e.getBoundingClientRect(),n=d.getBoundingClientRect(),r=x.getBoundingClientRect(),i=t.left-n.left+t.width/2-r.width/2;i=Math.max(0,Math.min(i,n.width-r.width));let a=t.top-n.top-r.height-lg;a<0&&(a=t.bottom-n.top+lg),x.style.left=`${Math.floor(i)}px`,x.style.top=`${Math.round(a)}px`}function it(e){if(r.magnifier===!1)return;let t=A(e);t&&(c&&c!==e&&at(),c=e,t.parentElement.classList.add(`keyviz-magnified`),t.setAttribute(`aria-describedby`,x.id),nt(),x.hidden=!1,rt())}function at(){let e=c?A(c):null;e&&(e.parentElement.classList.remove(`keyviz-magnified`),e.removeAttribute(`aria-describedby`))}function L(){at(),c=null,x.hidden=!0}function st(e){let t=e.target.closest?.(`[data-key-id]`);t&&e.target.matches(`:focus-visible`)&&it(t.getAttribute(`data-key-id`))}function R(e,t){let n=document.elementFromPoint(e,t)?.closest?.(`[data-key-id]`);return n&&b.contains(n)?n:null}function ct(){if(o){d.classList.remove(`keyviz-dragging`);for(let e of b.querySelectorAll(`.keyviz-drag-source, .keyviz-drop-target`))e.classList.remove(`keyviz-drag-source`,`keyviz-drop-target`);o=null}}let z=()=>uh(b.querySelector(`svg.keyviz`),{background:getComputedStyle(b).backgroundColor}),B=[[b,`click`,function(e){if(s){s=!1;return}let t=e.target.closest(`[data-key-id]`);t&&et(t.getAttribute(`data-key-id`))}],[b,`keydown`,function(e){let t=e.target.closest(`[data-key-id]`);if(!t)return;let n=t.getAttribute(`data-key-id`);if(Object.prototype.hasOwnProperty.call(og,e.key)||Object.prototype.hasOwnProperty.call(ag,e.key)){let t=i.keys.find(e=>e.id===n),r=i.keys.filter(e=>!e.figure),a=Object.prototype.hasOwnProperty.call(og,e.key)?ah(r,t,og[e.key]):oh(r,t,ag[e.key]);a&&(ue(a.id),it(a.id)),e.preventDefault()}else if(e.key===`Enter`||e.key===` `)et(n),e.preventDefault();else if(e.key===`Escape`){let t=c!==null;L(),a=n,(de(ll(r.model,r.layerState,{escape:!0},F()),!0)||t)&&e.preventDefault()}}],[b,`pointerover`,function(e){let t=e.target.closest?.(`[data-key-id]`);t&&it(t.getAttribute(`data-key-id`))}],[b,`focusin`,st],[b,`focusout`,function(e){b.contains(e.relatedTarget)||L()}],[d,`pointerleave`,L],[b,`pointerdown`,function(e){if(typeof r.onMove!=`function`||e.button!==0)return;let t=e.target.closest?.(`[data-key-id]`);t&&(s=!1,o={from:t.getAttribute(`data-key-id`),x:e.clientX,y:e.clientY,moving:!1})}],[document,`pointermove`,function(e){if(!o)return;if(!o.moving){if(Math.hypot(e.clientX-o.x,e.clientY-o.y)<ug)return;o.moving=!0,L(),d.classList.add(`keyviz-dragging`),b.querySelector(`[data-key-id="${CSS.escape(o.from)}"]`)?.classList.add(`keyviz-drag-source`)}for(let e of b.querySelectorAll(`.keyviz-drop-target`))e.classList.remove(`keyviz-drop-target`);let t=R(e.clientX,e.clientY);t&&t.getAttribute(`data-key-id`)!==o.from&&t.classList.add(`keyviz-drop-target`),e.preventDefault()}],[document,`pointerup`,function(e){if(!o)return;let{from:t,moving:n}=o;if(ct(),!n)return;s=!0;let i=R(e.clientX,e.clientY)?.getAttribute(`data-key-id`);i&&i!==t&&r.onMove({from:t,to:i,copy:e.ctrlKey||e.altKey})}],[document,`pointercancel`,ct],[p.select,`change`,function(){de(ll(r.model,r.layerState,{select:dl(p.select.value)},F()),!1)}],[m.select,`change`,function(){let e=m.select.value;typeof r.onGeometry==`function`?r.onGeometry(e):(r.geometry=so(e),se(!1))}],[y,`click`,function(){de(ll(r.model,r.layerState,{escape:!0},F()),!1),a&&A(a)?.focus()}],[C,`toggle`,function(e){e.target.matches(`.keyviz-key-legend`)&&typeof sessionStorage<`u`&&sessionStorage.setItem(sg,String(e.target.open))},!0],[h,`click`,()=>eg(new Blob([z()],{type:`image/svg+xml`}),`${tg(i.name)}.svg`)],[g,`click`,()=>dh(z()).then(e=>eg(e,`${tg(i.name)}.png`))]];for(let[e,t,n,r]of B)e.addEventListener(t,n,r===!0);se(!1);let V=()=>{ee.forget(),se(b.contains(document.activeElement))},H=ng(b),U=()=>H.run(V);return document.fonts?.addEventListener(`loadingdone`,U),{update(e){if(l)throw Error(`keyviz: update after destroy`);r={...r,...e,options:{...r.options,...e.options??{}}},e.focusKey!==void 0&&(a=e.focusKey),se(b.contains(document.activeElement))},element:d,view(){return i},layerState(){return r.layerState},exportSvg:z,exportPng(){return dh(z())},destroy(){if(l)throw Error(`keyviz: destroyed twice`);l=!0,document.fonts?.removeEventListener(`loadingdone`,U),H.stop();for(let[e,t,n,r]of B)e.removeEventListener(t,n,r===!0);k.disconnect(),d.remove(),rg.delete(e)}}}var i_=function(e,t=`iso`){let n=(e,t)=>Object.prototype.hasOwnProperty.call(e,t)?e[t]:void 0,r=n(ao,e),i=r&&n(r,t);if(!i)throw Error(`keyviz: no default geometry for « ${e} », « ${t} »`);return i}(`macos`),a_=`<?xml version="1.1" encoding="UTF-8"?>
<!DOCTYPE keyboard SYSTEM "file://localhost/System/Library/DTDs/KeyboardLayout.dtd">
<keyboard group="126" id="-2605091" maxout="1" name="Ergopti_v2_2_2">
	<layouts>
		<layout first="0" last="0" mapSet="layout" modifiers="commonModifiers"/>
	</layouts>
	<modifierMap id="commonModifiers" defaultIndex="0">
		<keyMapSelect mapIndex="0">
			<modifier keys=""/>
		</keyMapSelect>
		<keyMapSelect mapIndex="1">
			<modifier keys="caps"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="2">
			<modifier keys="anyShift"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="3">
			<modifier keys="anyShift caps"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="4">
			<modifier keys="anyControl anyOption? anyShift? caps? command?"/>
			<modifier keys="anyControl? anyOption? anyShift? caps? command"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="5">
			<modifier keys="anyOption caps?"/>
		</keyMapSelect>
		<keyMapSelect mapIndex="6">
			<modifier keys="anyOption anyShift caps?"/>
		</keyMapSelect>
	</modifierMap>
	<keyMapSet id="layout">
		<keyMap index="0">
			<key code="0" action="a"/>
			<key code="1" action="i"/>
			<key code="2" action="e"/>
			<key code="3" action="u"/>
			<key code="4" action="v"/>
			<key code="5" action="."/>
			<key code="6" action="é"/>
			<key code="7" action="à"/>
			<key code="8" action="j"/>
			<key code="9" action=","/>
			<key code="10" output="$"/>
			<key code="11" action="k"/>
			<key code="12" action="è"/>
			<key code="13" action="y"/>
			<key code="14" action="o"/>
			<key code="15" action="w"/>
			<key code="16" action="f"/>
			<key code="17" action="b"/>
			<key code="18" action="1"/>
			<key code="19" action="2"/>
			<key code="20" action="3"/>
			<key code="21" action="4"/>
			<key code="22" action="6"/>
			<key code="23" action="5"/>
			<key code="24" output="="/>
			<key code="25" action="9"/>
			<key code="26" action="7"/>
			<key code="27" output="%"/>
			<key code="28" action="8"/>
			<key code="29" action="0"/>
			<key code="30" action="¨"/>
			<key code="31" action="c"/>
			<key code="32" action="g"/>
			<key code="33" action="z"/>
			<key code="34" action="h"/>
			<key code="35" action="x"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" action="t"/>
			<key code="38" action="s"/>
			<key code="39" action="q"/>
			<key code="40" action="n"/>
			<key code="41" action="r"/>
			<key code="42" action="^"/>
			<key code="43" action="l"/>
			<key code="44" action="&#x0027;"/>
			<key code="45" action="m"/>
			<key code="46" action="d"/>
			<key code="47" action="p"/>
			<key code="48" output="&#x0009;"/>
			<key code="49" action=" "/>
			<key code="50" action="ê"/>
			<key code="51" output="&#x0008;"/>
			<key code="53" output="&#x001B;"/>
			<key code="65" output="."/>
			<key code="67" output="*"/>
			<key code="69" output="+"/>
			<key code="71" output="&#x001B;"/>
			<key code="75" output="/"/>
			<key code="76" output="&#x000D;"/>
			<key code="78" output="-"/>
			<key code="81" output="="/>
			<key code="82" output="0"/>
			<key code="83" output="1"/>
			<key code="84" output="2"/>
			<key code="85" output="3"/>
			<key code="86" output="4"/>
			<key code="87" output="5"/>
			<key code="88" output="6"/>
			<key code="89" output="7"/>
			<key code="91" output="8"/>
			<key code="92" output="9"/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
		<keyMap index="1">
			<key code="0" action="A"/>
			<key code="1" action="I"/>
			<key code="2" action="E"/>
			<key code="3" action="U"/>
			<key code="4" action="V"/>
			<key code="5" action="."/>
			<key code="6" action="É"/>
			<key code="7" action="À"/>
			<key code="8" action="J"/>
			<key code="9" action=","/>
			<key code="10" output="$"/>
			<key code="11" action="K"/>
			<key code="12" action="È"/>
			<key code="13" action="Y"/>
			<key code="14" action="O"/>
			<key code="15" action="W"/>
			<key code="16" action="F"/>
			<key code="17" action="B"/>
			<key code="18" action="1"/>
			<key code="19" action="2"/>
			<key code="20" action="3"/>
			<key code="21" action="4"/>
			<key code="22" action="6"/>
			<key code="23" action="5"/>
			<key code="24" output="="/>
			<key code="25" action="9"/>
			<key code="26" action="7"/>
			<key code="27" output="%"/>
			<key code="28" action="8"/>
			<key code="29" action="0"/>
			<key code="30" action="¨"/>
			<key code="31" action="C"/>
			<key code="32" action="G"/>
			<key code="33" action="Z"/>
			<key code="34" action="H"/>
			<key code="35" action="X"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" action="T"/>
			<key code="38" action="S"/>
			<key code="39" action="Q"/>
			<key code="40" action="N"/>
			<key code="41" action="R"/>
			<key code="42" action="^"/>
			<key code="43" action="L"/>
			<key code="44" action="&#x0027;"/>
			<key code="45" action="M"/>
			<key code="46" action="D"/>
			<key code="47" action="P"/>
			<key code="48" output="&#x0009;"/>
			<key code="49" action=" "/>
			<key code="50" action="Ê"/>
			<key code="51" output="&#x0008;"/>
			<key code="53" output="&#x001B;"/>
			<key code="65" output="."/>
			<key code="67" output="*"/>
			<key code="69" output="+"/>
			<key code="71" output="&#x001B;"/>
			<key code="75" output="/"/>
			<key code="76" output="&#x000D;"/>
			<key code="78" output="-"/>
			<key code="81" output="="/>
			<key code="82" output="0"/>
			<key code="83" output="1"/>
			<key code="84" output="2"/>
			<key code="85" output="3"/>
			<key code="86" output="4"/>
			<key code="87" output="5"/>
			<key code="88" output="6"/>
			<key code="89" output="7"/>
			<key code="91" output="8"/>
			<key code="92" output="9"/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
		<keyMap index="2">
			<key code="0" action="A"/>
			<key code="1" action="I"/>
			<key code="2" action="E"/>
			<key code="3" action="U"/>
			<key code="4" action="V"/>
			<key code="5" output="\xA0:"/>
			<key code="6" action="É"/>
			<key code="7" action="À"/>
			<key code="8" action="J"/>
			<key code="9" output=" ;"/>
			<key code="10" output=" €"/>
			<key code="11" action="K"/>
			<key code="12" action="È"/>
			<key code="13" action="Y"/>
			<key code="14" action="O"/>
			<key code="15" action="W"/>
			<key code="16" action="F"/>
			<key code="17" action="B"/>
			<key code="18" action="1"/>
			<key code="19" action="2"/>
			<key code="20" action="3"/>
			<key code="21" action="4"/>
			<key code="22" action="6"/>
			<key code="23" action="5"/>
			<key code="24" output="º"/>
			<key code="25" action="9"/>
			<key code="26" action="7"/>
			<key code="27" output=" %"/>
			<key code="28" action="8"/>
			<key code="29" action="0"/>
			<key code="30" action="_"/>
			<key code="31" action="C"/>
			<key code="32" action="G"/>
			<key code="33" action="Z"/>
			<key code="34" action="H"/>
			<key code="35" action="X"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" action="T"/>
			<key code="38" action="S"/>
			<key code="39" action="Q"/>
			<key code="40" action="N"/>
			<key code="41" action="R"/>
			<key code="42" output=" !"/>
			<key code="43" action="L"/>
			<key code="44" output=" ?"/>
			<key code="45" action="M"/>
			<key code="46" action="D"/>
			<key code="47" action="P"/>
			<key code="48" output="&#x0009;"/>
			<key code="49" action="-"/>
			<key code="50" action="Ê"/>
			<key code="51" output="&#x0008;"/>
			<key code="53" output="&#x001B;"/>
			<key code="65" output="."/>
			<key code="67" output="*"/>
			<key code="69" output="+"/>
			<key code="71" output="&#x001B;"/>
			<key code="75" output="/"/>
			<key code="76" output="&#x000D;"/>
			<key code="78" output="-"/>
			<key code="81" output="="/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
		<keyMap index="3">
			<key code="0" action="a"/>
			<key code="1" action="i"/>
			<key code="2" action="e"/>
			<key code="3" action="u"/>
			<key code="4" action="v"/>
			<key code="5" output="\xA0:"/>
			<key code="6" action="é"/>
			<key code="7" action="à"/>
			<key code="8" action="j"/>
			<key code="9" output=" ;"/>
			<key code="10" output=" €"/>
			<key code="11" action="k"/>
			<key code="12" action="è"/>
			<key code="13" action="y"/>
			<key code="14" action="o"/>
			<key code="15" action="w"/>
			<key code="16" action="f"/>
			<key code="17" action="b"/>
			<key code="18" action="1"/>
			<key code="19" action="2"/>
			<key code="20" action="3"/>
			<key code="21" action="4"/>
			<key code="22" action="6"/>
			<key code="23" action="5"/>
			<key code="24" output="º"/>
			<key code="25" action="9"/>
			<key code="26" action="7"/>
			<key code="27" output=" %"/>
			<key code="28" action="8"/>
			<key code="29" action="0"/>
			<key code="30" action="_"/>
			<key code="31" action="c"/>
			<key code="32" action="g"/>
			<key code="33" action="z"/>
			<key code="34" action="h"/>
			<key code="35" action="x"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" action="t"/>
			<key code="38" action="s"/>
			<key code="39" action="q"/>
			<key code="40" action="n"/>
			<key code="41" action="r"/>
			<key code="42" output=" !"/>
			<key code="43" action="l"/>
			<key code="44" output=" ?"/>
			<key code="45" action="m"/>
			<key code="46" action="d"/>
			<key code="47" action="p"/>
			<key code="48" output="&#x0009;"/>
			<key code="49" action="-"/>
			<key code="50" action="ê"/>
			<key code="51" output="&#x0008;"/>
			<key code="53" output="&#x001B;"/>
			<key code="65" output="."/>
			<key code="67" output="*"/>
			<key code="69" output="+"/>
			<key code="71" output="&#x001B;"/>
			<key code="75" output="/"/>
			<key code="76" output="&#x000D;"/>
			<key code="78" output="-"/>
			<key code="81" output="="/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
		<keyMap index="4">
			<key code="0" output="a"/>
			<key code="1" output="i"/>
			<key code="2" output="e"/>
			<key code="3" output="u"/>
			<key code="4" output="v"/>
			<key code="5" output="."/>
			<key code="6" output="c"/>
			<key code="7" output="v"/>
			<key code="8" output="j"/>
			<key code="9" output=","/>
			<key code="10" output="$"/>
			<key code="11" output="k"/>
			<key code="12" output="z"/>
			<key code="13" output="y"/>
			<key code="14" output="o"/>
			<key code="15" output="w"/>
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
			<key code="30" output="¨"/>
			<key code="31" output="c"/>
			<key code="32" output="g"/>
			<key code="33" output="z"/>
			<key code="34" output="h"/>
			<key code="35" output="x"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" output="t"/>
			<key code="38" output="s"/>
			<key code="39" output="q"/>
			<key code="40" output="n"/>
			<key code="41" output="r"/>
			<key code="42" output="^"/>
			<key code="43" output="l"/>
			<key code="44" output="&#x0027;"/>
			<key code="45" output="m"/>
			<key code="46" output="d"/>
			<key code="47" output="p"/>
			<key code="48" output="&#x0009;"/>
			<key code="49" output=" "/>
			<key code="50" output="x"/>
			<key code="51" output="&#x0008;"/>
			<key code="53" output="&#x001B;"/>
			<key code="65" output="."/>
			<key code="67" output="*"/>
			<key code="69" output="+"/>
			<key code="71" output="&#x001B;"/>
			<key code="75" output="/"/>
			<key code="76" output="&#x000D;"/>
			<key code="78" output="-"/>
			<key code="81" output="="/>
			<key code="82" output="0"/>
			<key code="83" output="1"/>
			<key code="84" output="2"/>
			<key code="85" output="3"/>
			<key code="86" output="4"/>
			<key code="87" output="5"/>
			<key code="88" output="6"/>
			<key code="89" output="7"/>
			<key code="91" output="8"/>
			<key code="92" output="9"/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
		<keyMap index="5">
			<key code="0" action="&#x003C;"/>
			<key code="1" action="&#x003E;"/>
			<key code="2" output="{"/>
			<key code="3" output="}"/>
			<key code="4" output="|"/>
			<key code="5" action=":"/>
			<key code="6" action="/"/>
			<key code="7" output="\\"/>
			<key code="8" output="&#x0022;"/>
			<key code="9" action=";"/>
			<key code="10" output="€"/>
			<key code="11" output="…"/>
			<key code="12" action="\`"/>
			<key code="13" output="@"/>
			<key code="14" action="œ"/>
			<key code="15" output="ù"/>
			<key code="16" output="\xA0»"/>
			<key code="17" output="«\xA0"/>
			<key code="18" output="¹"/>
			<key code="19" output="²"/>
			<key code="20" output="³"/>
			<key code="21" output="⁴"/>
			<key code="22" output="⁶"/>
			<key code="23" output="⁵"/>
			<key code="24" output="°"/>
			<key code="25" output="⁹"/>
			<key code="26" output="⁷"/>
			<key code="27" output="‰"/>
			<key code="28" output="⁸"/>
			<key code="29" output="⁰"/>
			<key code="30" action="-"/>
			<key code="31" output="ç"/>
			<key code="32" output="~"/>
			<key code="33" output="%"/>
			<key code="34" output="#"/>
			<key code="35" output="*"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" action="["/>
			<key code="38" action="("/>
			<key code="39" output="’"/>
			<key code="40" action=")"/>
			<key code="41" action="]"/>
			<key code="42" output="!"/>
			<key code="43" action="="/>
			<key code="44" output="?"/>
			<key code="45" action="&#x0026;"/>
			<key code="46" action="$"/>
			<key code="47" action="+"/>
			<key code="49" action="_"/>
			<key code="50" output="^"/>
			<key code="71" output="&#x001B;"/>
			<key code="76" output="&#x000D;"/>
			<key code="81" output="="/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
		<keyMap index="6">
			<key code="0" output="≤"/>
			<key code="1" output="≥"/>
			<key code="2" action="ᵉ"/>
			<key code="3" action="µ"/>
			<key code="4" output="¦"/>
			<key code="5" output="·"/>
			<key code="6" output="÷"/>
			<key code="7" action="ᵢ"/>
			<key code="8" output="j"/>
			<key code="9" output="…"/>
			<key code="10" action="¤"/>
			<key code="11" action="+"/>
			<key code="12" output="„"/>
			<key code="13" output="€"/>
			<key code="14" action="Œ"/>
			<key code="15" output="Ù"/>
			<key code="16" output="”"/>
			<key code="17" output="“"/>
			<key code="18" output="₁"/>
			<key code="19" output="₂"/>
			<key code="20" output="₃"/>
			<key code="21" output="₄"/>
			<key code="22" output="₆"/>
			<key code="23" output="₅"/>
			<key code="24" output="ª"/>
			<key code="25" output="₉"/>
			<key code="26" output="₇"/>
			<key code="27" output="‱"/>
			<key code="28" output="₈"/>
			<key code="29" output="₀"/>
			<key code="30" output="★"/>
			<key code="31" output="Ç"/>
			<key code="32" output="≈"/>
			<key code="33" output="‰"/>
			<key code="34" output="%"/>
			<key code="35" output="×"/>
			<key code="36" output="&#x000D;"/>
			<key code="37" action="¨"/>
			<key code="38" output="—"/>
			<key code="39" action="¤"/>
			<key code="40" output="–"/>
			<key code="41" action="ℝ"/>
			<key code="42" output="¡"/>
			<key code="43" output="≠"/>
			<key code="44" output="¿"/>
			<key code="45" output="−"/>
			<key code="46" output="§"/>
			<key code="47" output="±"/>
			<key code="49" output=" - "/>
			<key code="50" action="^"/>
			<key code="71" output="&#x001B;"/>
			<key code="76" output="&#x000D;"/>
			<key code="81" output="="/>
			<key code="96" output="&#x0010;"/>
			<key code="97" output="&#x0010;"/>
			<key code="98" output="&#x0010;"/>
			<key code="99" output="&#x0010;"/>
			<key code="100" output="&#x0010;"/>
			<key code="101" output="&#x0010;"/>
			<key code="103" output="&#x0010;"/>
			<key code="105" output="&#x0010;"/>
			<key code="106" output="&#x0010;"/>
			<key code="107" output="&#x0010;"/>
			<key code="109" output="&#x0010;"/>
			<key code="111" output="&#x0010;"/>
			<key code="113" output="&#x0010;"/>
			<key code="114" output="&#x0005;"/>
			<key code="115" output="&#x0001;"/>
			<key code="116" output="&#x000B;"/>
			<key code="117" output="&#x007F;"/>
			<key code="118" output="&#x0010;"/>
			<key code="119" output="&#x0004;"/>
			<key code="120" output="&#x0010;"/>
			<key code="121" output="&#x000C;"/>
			<key code="122" output="&#x0010;"/>
			<key code="123" output="&#x001C;"/>
			<key code="124" output="&#x001D;"/>
			<key code="125" output="&#x001F;"/>
			<key code="126" output="&#x001E;"/>
		</keyMap>
	</keyMapSet>
	<actions>
		<action id="a">
			<when state="none" output="a"/>
			<when state="s1_circumflex" output="â"/>
			<when state="s2_currency" output="؋"/>
			<when state="s3_diaeresis" output="ä"/>
			<when state="s4_greek" output="α"/>
			<when state="s5_superscript" output="ᵃ"/>
			<when state="s6_subscript" output="ₐ"/>
		</action>
		<action id="à">
			<when state="none" output="à"/>
			<when state="s1_circumflex" output="æ"/>
			<when state="s5_superscript" output="ᵡ"/>
		</action>
		<action id="b">
			<when state="none" output="b"/>
			<when state="s1_circumflex" output="ó"/>
			<when state="s2_currency" output="₿"/>
			<when state="s4_greek" output="β"/>
			<when state="s5_superscript" output="ᵇ"/>
			<when state="s6_subscript" output="ᵦ"/>
		</action>
		<action id="c">
			<when state="none" output="c"/>
			<when state="s1_circumflex" output="ç"/>
			<when state="s2_currency" output="¢"/>
			<when state="s3_diaeresis" output="©"/>
			<when state="s4_greek" output="ψ"/>
			<when state="s5_superscript" output="ᶜ"/>
		</action>
		<action id="d">
			<when state="none" output="d"/>
			<when state="s1_circumflex" output="★"/>
			<when state="s2_currency" output="₫"/>
			<when state="s4_greek" output="δ"/>
			<when state="s5_superscript" output="ᵈ"/>
			<when state="s6_subscript" output="ᴅ"/>
		</action>
		<action id="e">
			<when state="none" output="e"/>
			<when state="s1_circumflex" output="ê"/>
			<when state="s2_currency" output="€"/>
			<when state="s3_diaeresis" output="ë"/>
			<when state="s4_greek" output="ε"/>
			<when state="s5_superscript" output="ᵉ"/>
			<when state="s6_subscript" output="ₑ"/>
		</action>
		<action id="è">
			<when state="none" output="è"/>
			<when state="s1_circumflex" output="í"/>
			<when state="s5_superscript" output="ᵞ"/>
			<when state="s6_subscript" output="ᵧ"/>
		</action>
		<action id="é">
			<when state="none" output="é"/>
			<when state="s1_circumflex" output="œ"/>
			<when state="s4_greek" output="η"/>
			<when state="s5_superscript" output="ᵟ"/>
		</action>
		<action id="ê">
			<when state="none" output="ê"/>
			<when state="s1_circumflex" output="á"/>
			<when state="s4_greek" output="ϕ"/>
			<when state="s5_superscript" output="ᵠ"/>
			<when state="s6_subscript" output="ᵩ"/>
		</action>
		<action id="ᵉ">
			<when state="none" next="s5_superscript"/>
		</action>
		<action id="f">
			<when state="none" output="f"/>
			<when state="s1_circumflex" output="⚐"/>
			<when state="s2_currency" output="ƒ"/>
			<when state="s4_greek" output="φ"/>
			<when state="s5_superscript" output="ᶠ"/>
			<when state="s6_subscript" output="ꜰ"/>
		</action>
		<action id="g">
			<when state="none" output="g"/>
			<when state="s1_circumflex" output="ĝ"/>
			<when state="s2_currency" output="₲"/>
			<when state="s4_greek" output="γ"/>
			<when state="s5_superscript" output="ᵍ"/>
			<when state="s6_subscript" output="ᵧ"/>
			<when state="s7_RR" output="ℊ"/>
		</action>
		<action id="h">
			<when state="none" output="h"/>
			<when state="s1_circumflex" output="ĥ"/>
			<when state="s2_currency" output="₴"/>
			<when state="s3_diaeresis" output="ḧ"/>
			<when state="s4_greek" output="η"/>
			<when state="s5_superscript" output="ʰ"/>
			<when state="s6_subscript" output="ₕ"/>
		</action>
		<action id="i">
			<when state="none" output="i"/>
			<when state="s1_circumflex" output="î"/>
			<when state="s2_currency" output="﷼"/>
			<when state="s3_diaeresis" output="ï"/>
			<when state="s4_greek" output="ι"/>
			<when state="s5_superscript" output="ⁱ"/>
			<when state="s6_subscript" output="ᵢ"/>
		</action>
		<action id="ᵢ">
			<when state="none" next="s6_subscript"/>
		</action>
		<action id="j">
			<when state="none" output="j"/>
			<when state="s1_circumflex" output="j"/>
			<when state="s4_greek" output="ξ"/>
			<when state="s5_superscript" output="ʲ"/>
			<when state="s6_subscript" output="ⱼ"/>
		</action>
		<action id="k">
			<when state="none" output="k"/>
			<when state="s1_circumflex" output="☺"/>
			<when state="s2_currency" output="₭"/>
			<when state="s4_greek" output="κ"/>
			<when state="s5_superscript" output="ᵏ"/>
			<when state="s6_subscript" output="ₖ"/>
		</action>
		<action id="l">
			<when state="none" output="l"/>
			<when state="s1_circumflex" output="†"/>
			<when state="s2_currency" output="₺"/>
			<when state="s4_greek" output="λ"/>
			<when state="s5_superscript" output="ˡ"/>
			<when state="s6_subscript" output="ₗ"/>
			<when state="s7_RR" output="ℓ"/>
		</action>
		<action id="m">
			<when state="none" output="m"/>
			<when state="s1_circumflex" output="✅"/>
			<when state="s2_currency" output="₥"/>
			<when state="s4_greek" output="μ"/>
			<when state="s5_superscript" output="ᵐ"/>
			<when state="s6_subscript" output="ₘ"/>
		</action>
		<action id="n">
			<when state="none" output="n"/>
			<when state="s1_circumflex" output="ñ"/>
			<when state="s2_currency" output="₦"/>
			<when state="s3_diaeresis" output=" "/>
			<when state="s4_greek" output="ν"/>
			<when state="s5_superscript" output="ⁿ"/>
			<when state="s6_subscript" output="ₙ"/>
		</action>
		<action id="o">
			<when state="none" output="o"/>
			<when state="s1_circumflex" output="ô"/>
			<when state="s2_currency" output="௹"/>
			<when state="s3_diaeresis" output="ö"/>
			<when state="s4_greek" output="ο"/>
			<when state="s5_superscript" output="ᵒ"/>
			<when state="s6_subscript" output="ₒ"/>
		</action>
		<action id="p">
			<when state="none" output="p"/>
			<when state="s1_circumflex" output="¶"/>
			<when state="s2_currency" output="₱"/>
			<when state="s4_greek" output="π"/>
			<when state="s5_superscript" output="ᵖ"/>
			<when state="s6_subscript" output="ₚ"/>
		</action>
		<action id="q">
			<when state="none" output="q"/>
			<when state="s1_circumflex" output="☒"/>
			<when state="s4_greek" output="χ"/>
		</action>
		<action id="r">
			<when state="none" output="r"/>
			<when state="s1_circumflex" output="º"/>
			<when state="s2_currency" output="₽"/>
			<when state="s3_diaeresis" output="®"/>
			<when state="s4_greek" output="ρ"/>
			<when state="s5_superscript" output="ʳ"/>
			<when state="s6_subscript" output="ᵣ"/>
		</action>
		<action id="s">
			<when state="none" output="s"/>
			<when state="s1_circumflex" output="ß"/>
			<when state="s2_currency" output="₪"/>
			<when state="s3_diaeresis" output="\xA0"/>
			<when state="s4_greek" output="σ"/>
			<when state="s5_superscript" output="ˢ"/>
			<when state="s6_subscript" output="ₛ"/>
		</action>
		<action id="t">
			<when state="none" output="t"/>
			<when state="s1_circumflex" output="!"/>
			<when state="s2_currency" output="₸"/>
			<when state="s3_diaeresis" output="™"/>
			<when state="s4_greek" output="τ"/>
			<when state="s5_superscript" output="ᵗ"/>
			<when state="s6_subscript" output="ₜ"/>
		</action>
		<action id="u">
			<when state="none" output="u"/>
			<when state="s1_circumflex" output="û"/>
			<when state="s2_currency" output="元"/>
			<when state="s3_diaeresis" output="ü"/>
			<when state="s4_greek" output="θ"/>
			<when state="s5_superscript" output="ᵘ"/>
			<when state="s6_subscript" output="ᵤ"/>
		</action>
		<action id="v">
			<when state="none" output="v"/>
			<when state="s1_circumflex" output="✓"/>
			<when state="s4_greek" output="ν"/>
			<when state="s5_superscript" output="ᵛ"/>
			<when state="s6_subscript" output="ᵥ"/>
		</action>
		<action id="w">
			<when state="none" output="w"/>
			<when state="s1_circumflex" output="ù"/>
			<when state="s2_currency" output="₩"/>
			<when state="s3_diaeresis" output="ẅ"/>
			<when state="s4_greek" output="ω"/>
			<when state="s5_superscript" output="ʷ"/>
		</action>
		<action id="x">
			<when state="none" output="x"/>
			<when state="s1_circumflex" output="✕"/>
			<when state="s3_diaeresis" output="ẍ"/>
			<when state="s5_superscript" output="ˣ"/>
			<when state="s6_subscript" output="ₓ"/>
		</action>
		<action id="y">
			<when state="none" output="y"/>
			<when state="s1_circumflex" output="ŷ"/>
			<when state="s2_currency" output="¥"/>
			<when state="s3_diaeresis" output="ÿ"/>
			<when state="s4_greek" output="υ"/>
			<when state="s5_superscript" output="ʸ"/>
			<when state="s6_subscript" output="ᵧ"/>
		</action>
		<action id="z">
			<when state="none" output="z"/>
			<when state="s1_circumflex" output="ẑ"/>
			<when state="s4_greek" output="ζ"/>
			<when state="s5_superscript" output="ᶻ"/>
		</action>
		<action id="œ">
			<when state="none" output="œ"/>
			<when state="s5_superscript" output="ꟹ"/>
			<when state="s6_subscript" output="ɶ"/>
		</action>
		<action id="µ">
			<when state="none" next="s4_greek"/>
		</action>
		<action id="A">
			<when state="none" output="A"/>
			<when state="s1_circumflex" output="Â"/>
			<when state="s2_currency" output="₳"/>
			<when state="s3_diaeresis" output="Ä"/>
			<when state="s4_greek" output="Α"/>
			<when state="s5_superscript" output="ᴬ"/>
			<when state="s6_subscript" output="ᴀ"/>
		</action>
		<action id="À">
			<when state="none" output="À"/>
			<when state="s1_circumflex" output="Æ"/>
		</action>
		<action id="B">
			<when state="none" output="B"/>
			<when state="s1_circumflex" output="Ó"/>
			<when state="s2_currency" output="฿"/>
			<when state="s4_greek" output="Β"/>
			<when state="s5_superscript" output="ᴮ"/>
			<when state="s6_subscript" output="ʙ"/>
			<when state="s7_RR" output="ℬ"/>
		</action>
		<action id="C">
			<when state="none" output="C"/>
			<when state="s1_circumflex" output="Ç"/>
			<when state="s2_currency" output="₵"/>
			<when state="s3_diaeresis" output="©"/>
			<when state="s4_greek" output="Ψ"/>
			<when state="s5_superscript" output="ꟲ"/>
			<when state="s6_subscript" output="ᴄ"/>
			<when state="s7_RR" output="ℂ"/>
		</action>
		<action id="D">
			<when state="none" output="D"/>
			<when state="s1_circumflex" output="☆"/>
			<when state="s2_currency" output="₯"/>
			<when state="s4_greek" output="Δ"/>
			<when state="s5_superscript" output="ᴰ"/>
			<when state="s6_subscript" output="ᴅ"/>
		</action>
		<action id="E">
			<when state="none" output="E"/>
			<when state="s1_circumflex" output="Ê"/>
			<when state="s2_currency" output="₠"/>
			<when state="s3_diaeresis" output="Ë"/>
			<when state="s4_greek" output="Ε"/>
			<when state="s5_superscript" output="ᴱ"/>
			<when state="s6_subscript" output="ᴇ"/>
			<when state="s7_RR" output="⅀"/>
		</action>
		<action id="È">
			<when state="none" output="È"/>
			<when state="s1_circumflex" output="Í"/>
		</action>
		<action id="É">
			<when state="none" output="É"/>
			<when state="s1_circumflex" output="Œ"/>
			<when state="s4_greek" output="Η"/>
		</action>
		<action id="Ê">
			<when state="none" output="Ê"/>
			<when state="s1_circumflex" output="Á"/>
		</action>
		<action id="F">
			<when state="none" output="F"/>
			<when state="s1_circumflex" output="⚑"/>
			<when state="s2_currency" output="₣"/>
			<when state="s4_greek" output="Φ"/>
			<when state="s5_superscript" output="ꟳ"/>
			<when state="s6_subscript" output="ꜰ"/>
			<when state="s7_RR" output="ℱ"/>
		</action>
		<action id="G">
			<when state="none" output="G"/>
			<when state="s1_circumflex" output="Ĝ"/>
			<when state="s2_currency" output="₲"/>
			<when state="s4_greek" output="Γ"/>
			<when state="s5_superscript" output="ᴳ"/>
			<when state="s6_subscript" output="ɢ"/>
			<when state="s7_RR" output="ℊ"/>
		</action>
		<action id="H">
			<when state="none" output="H"/>
			<when state="s1_circumflex" output="Ĥ"/>
			<when state="s2_currency" output="₴"/>
			<when state="s3_diaeresis" output="Ḧ"/>
			<when state="s4_greek" output="Η"/>
			<when state="s5_superscript" output="ᴴ"/>
			<when state="s6_subscript" output="ʜ"/>
			<when state="s7_RR" output="ℋ"/>
		</action>
		<action id="I">
			<when state="none" output="I"/>
			<when state="s1_circumflex" output="Î"/>
			<when state="s2_currency" output="៛"/>
			<when state="s3_diaeresis" output="Ï"/>
			<when state="s4_greek" output="Ι"/>
			<when state="s5_superscript" output="ᴵ"/>
			<when state="s6_subscript" output="ɪ"/>
		</action>
		<action id="J">
			<when state="none" output="J"/>
			<when state="s1_circumflex" output="J"/>
			<when state="s4_greek" output="Ξ"/>
			<when state="s5_superscript" output="ᴶ"/>
			<when state="s6_subscript" output="ᴊ"/>
			<when state="s7_RR" output="ℐ"/>
		</action>
		<action id="K">
			<when state="none" output="K"/>
			<when state="s1_circumflex" output="☻"/>
			<when state="s2_currency" output="₭"/>
			<when state="s4_greek" output="Κ"/>
			<when state="s5_superscript" output="ᴷ"/>
			<when state="s6_subscript" output="ᴋ"/>
		</action>
		<action id="L">
			<when state="none" output="L"/>
			<when state="s1_circumflex" output="‡"/>
			<when state="s2_currency" output="₤"/>
			<when state="s4_greek" output="Λ"/>
			<when state="s5_superscript" output="ᴸ"/>
			<when state="s6_subscript" output="ʟ"/>
			<when state="s7_RR" output="ℒ"/>
		</action>
		<action id="M">
			<when state="none" output="M"/>
			<when state="s1_circumflex" output="☑"/>
			<when state="s2_currency" output="ℳ"/>
			<when state="s4_greek" output="Μ"/>
			<when state="s5_superscript" output="ᴹ"/>
			<when state="s6_subscript" output="ᴍ"/>
			<when state="s7_RR" output="ℳ"/>
		</action>
		<action id="N">
			<when state="none" output="N"/>
			<when state="s1_circumflex" output="Ñ"/>
			<when state="s2_currency" output="₦"/>
			<when state="s3_diaeresis" output=" "/>
			<when state="s4_greek" output="Ν"/>
			<when state="s5_superscript" output="ᴺ"/>
			<when state="s6_subscript" output="ɴ"/>
			<when state="s7_RR" output="ℕ"/>
		</action>
		<action id="O">
			<when state="none" output="O"/>
			<when state="s1_circumflex" output="Ô"/>
			<when state="s2_currency" output="૱"/>
			<when state="s3_diaeresis" output="Ö"/>
			<when state="s4_greek" output="Ο"/>
			<when state="s5_superscript" output="ᴼ"/>
			<when state="s6_subscript" output="ᴏ"/>
		</action>
		<action id="P">
			<when state="none" output="P"/>
			<when state="s1_circumflex" output="⁂"/>
			<when state="s2_currency" output="₧"/>
			<when state="s4_greek" output="Π"/>
			<when state="s5_superscript" output="ᴾ"/>
			<when state="s7_RR" output="ℙ"/>
		</action>
		<action id="Q">
			<when state="none" output="Q"/>
			<when state="s1_circumflex" output="☐"/>
			<when state="s4_greek" output="Χ"/>
			<when state="s5_superscript" output="ꟴ"/>
			<when state="s6_subscript" output="ꞯ"/>
			<when state="s7_RR" output="ℚ"/>
		</action>
		<action id="R">
			<when state="none" output="R"/>
			<when state="s1_circumflex" output="°"/>
			<when state="s2_currency" output="₹"/>
			<when state="s3_diaeresis" output="®"/>
			<when state="s4_greek" output="Ρ"/>
			<when state="s5_superscript" output="ᴿ"/>
			<when state="s6_subscript" output="ʀ"/>
			<when state="s7_RR" output="ℝ"/>
		</action>
		<action id="ℝ">
			<when state="none" next="s7_RR"/>
		</action>
		<action id="S">
			<when state="none" output="S"/>
			<when state="s1_circumflex" output="ẞ"/>
			<when state="s2_currency" output="₷"/>
			<when state="s3_diaeresis" output="\xA0"/>
			<when state="s4_greek" output="Σ"/>
			<when state="s6_subscript" output="ꜱ"/>
			<when state="s7_RR" output="⅀"/>
		</action>
		<action id="T">
			<when state="none" output="T"/>
			<when state="s1_circumflex" output="¡"/>
			<when state="s2_currency" output="₮"/>
			<when state="s3_diaeresis" output="™"/>
			<when state="s4_greek" output="Τ"/>
			<when state="s5_superscript" output="ᵀ"/>
			<when state="s6_subscript" output="ᴛ"/>
			<when state="s7_RR" output="ℭ"/>
		</action>
		<action id="U">
			<when state="none" output="U"/>
			<when state="s1_circumflex" output="Û"/>
			<when state="s2_currency" output="圓"/>
			<when state="s3_diaeresis" output="Ü"/>
			<when state="s4_greek" output="Θ"/>
			<when state="s5_superscript" output="ᵁ"/>
			<when state="s6_subscript" output="ᴜ"/>
			<when state="s7_RR" output="ℿ"/>
		</action>
		<action id="V">
			<when state="none" output="V"/>
			<when state="s1_circumflex" output="✔"/>
			<when state="s4_greek" output="Ν"/>
			<when state="s5_superscript" output="ⱽ"/>
			<when state="s6_subscript" output="ᴠ"/>
		</action>
		<action id="W">
			<when state="none" output="W"/>
			<when state="s1_circumflex" output="Ù"/>
			<when state="s2_currency" output="₩"/>
			<when state="s3_diaeresis" output="Ẅ"/>
			<when state="s4_greek" output="Ω"/>
			<when state="s5_superscript" output="ᵂ"/>
			<when state="s6_subscript" output="ᴡ"/>
		</action>
		<action id="X">
			<when state="none" output="X"/>
			<when state="s1_circumflex" output="✖"/>
			<when state="s3_diaeresis" output="Ẍ"/>
			<when state="s5_superscript" output="ˣ"/>
			<when state="s6_subscript" output="ᵪ"/>
			<when state="s7_RR" output="ℛ"/>
		</action>
		<action id="Y">
			<when state="none" output="Y"/>
			<when state="s1_circumflex" output="Ŷ"/>
			<when state="s2_currency" output="円"/>
			<when state="s3_diaeresis" output="Ÿ"/>
			<when state="s4_greek" output="Υ"/>
			<when state="s6_subscript" output="ʏ"/>
		</action>
		<action id="Z">
			<when state="none" output="Z"/>
			<when state="s1_circumflex" output="Ẑ"/>
			<when state="s4_greek" output="Ζ"/>
			<when state="s6_subscript" output="ᴢ"/>
			<when state="s7_RR" output="ℨ"/>
		</action>
		<action id="Œ">
			<when state="none" output="Œ"/>
			<when state="s6_subscript" output="ɶ"/>
		</action>
		<action id=" ">
			<when state="none" output=" "/>
			<when state="s1_circumflex" output="^"/>
			<when state="s2_currency" output="¤"/>
			<when state="s3_diaeresis" output="¨"/>
			<when state="s4_greek" output="µ"/>
			<when state="s5_superscript" output="ᵉ"/>
			<when state="s6_subscript" output="ᵢ"/>
			<when state="s7_RR" output="ℝ"/>
		</action>
		<action id="¨">
			<when state="none" next="s3_diaeresis"/>
			<when state="s1_circumflex" output="/"/>
			<when state="s3_diaeresis" output="¨"/>
		</action>
		<action id="$">
			<when state="none" output="$"/>
			<when state="s2_currency" output="£"/>
		</action>
		<action id="&#x0026;">
			<when state="none" output="&#x0026;"/>
			<when state="s2_currency" output="৳"/>
		</action>
		<action id="&#x0027;">
			<when state="none" output="&#x0027;"/>
			<when state="s1_circumflex" output="⚠"/>
			<when state="s2_currency" output="£"/>
			<when state="s4_greek" output="ς"/>
			<when state="s7_RR" output="ℜ"/>
		</action>
		<action id="&#x003C;">
			<when state="none" output="&#x003C;"/>
			<when state="s7_RR" output="⟪"/>
		</action>
		<action id="&#x003E;">
			<when state="none" output="&#x003E;"/>
			<when state="s7_RR" output="⟫"/>
		</action>
		<action id="(">
			<when state="none" output="("/>
			<when state="s5_superscript" output="⁽"/>
			<when state="s6_subscript" output="₍"/>
			<when state="s7_RR" output="⟦"/>
		</action>
		<action id=")">
			<when state="none" output=")"/>
			<when state="s5_superscript" output="⁾"/>
			<when state="s6_subscript" output="₎"/>
			<when state="s7_RR" output="⟧"/>
		</action>
		<action id="+">
			<when state="none" output="+"/>
			<when state="s5_superscript" output="⁺"/>
			<when state="s6_subscript" output="₊"/>
		</action>
		<action id=",">
			<when state="none" output=","/>
			<when state="s1_circumflex" output="➜"/>
			<when state="s5_superscript" output="ᶿ"/>
		</action>
		<action id="-">
			<when state="none" output="-"/>
			<when state="s2_currency" output="£"/>
			<when state="s4_greek" output="Μ"/>
			<when state="s5_superscript" output="⁻"/>
			<when state="s6_subscript" output="₋"/>
		</action>
		<action id=".">
			<when state="none" output="."/>
			<when state="s1_circumflex" output="•"/>
			<when state="s5_superscript" output="ᵝ"/>
		</action>
		<action id="/">
			<when state="none" output="/"/>
			<when state="s1_circumflex" output="⁄"/>
			<when state="s5_superscript" output="̸"/>
			<when state="s6_subscript" output="̸"/>
		</action>
		<action id="0">
			<when state="none" output="0"/>
			<when state="s5_superscript" output="⁰"/>
			<when state="s6_subscript" output="₀"/>
		</action>
		<action id="1">
			<when state="none" output="1"/>
			<when state="s1_circumflex" output="➀"/>
			<when state="s3_diaeresis" output="➊"/>
			<when state="s5_superscript" output="¹"/>
			<when state="s6_subscript" output="₁"/>
		</action>
		<action id="2">
			<when state="none" output="2"/>
			<when state="s1_circumflex" output="➁"/>
			<when state="s3_diaeresis" output="➋"/>
			<when state="s5_superscript" output="²"/>
			<when state="s6_subscript" output="₂"/>
		</action>
		<action id="3">
			<when state="none" output="3"/>
			<when state="s1_circumflex" output="➂"/>
			<when state="s3_diaeresis" output="➌"/>
			<when state="s5_superscript" output="³"/>
			<when state="s6_subscript" output="₃"/>
		</action>
		<action id="4">
			<when state="none" output="4"/>
			<when state="s1_circumflex" output="➃"/>
			<when state="s3_diaeresis" output="➍"/>
			<when state="s5_superscript" output="⁴"/>
			<when state="s6_subscript" output="₄"/>
		</action>
		<action id="5">
			<when state="none" output="5"/>
			<when state="s1_circumflex" output="➄"/>
			<when state="s3_diaeresis" output="➎"/>
			<when state="s5_superscript" output="⁵"/>
			<when state="s6_subscript" output="₅"/>
		</action>
		<action id="6">
			<when state="none" output="6"/>
			<when state="s1_circumflex" output="➅"/>
			<when state="s3_diaeresis" output="➏"/>
			<when state="s5_superscript" output="⁶"/>
			<when state="s6_subscript" output="₆"/>
		</action>
		<action id="7">
			<when state="none" output="7"/>
			<when state="s1_circumflex" output="➆"/>
			<when state="s3_diaeresis" output="➐"/>
			<when state="s5_superscript" output="⁷"/>
			<when state="s6_subscript" output="₇"/>
		</action>
		<action id="8">
			<when state="none" output="8"/>
			<when state="s1_circumflex" output="➇"/>
			<when state="s3_diaeresis" output="➑"/>
			<when state="s5_superscript" output="⁸"/>
			<when state="s6_subscript" output="₈"/>
		</action>
		<action id="9">
			<when state="none" output="9"/>
			<when state="s1_circumflex" output="➈"/>
			<when state="s3_diaeresis" output="➒"/>
			<when state="s5_superscript" output="⁹"/>
			<when state="s6_subscript" output="₉"/>
		</action>
		<action id=":">
			<when state="none" output=":"/>
			<when state="s1_circumflex" output="▶"/>
		</action>
		<action id=";">
			<when state="none" output=";"/>
			<when state="s1_circumflex" output="↪"/>
		</action>
		<action id="=">
			<when state="none" output="="/>
			<when state="s5_superscript" output="⁼"/>
			<when state="s6_subscript" output="₌"/>
		</action>
		<action id="[">
			<when state="none" output="["/>
			<when state="s5_superscript" output="˹"/>
			<when state="s6_subscript" output="˻"/>
			<when state="s7_RR" output="⟦"/>
		</action>
		<action id="]">
			<when state="none" output="]"/>
			<when state="s5_superscript" output="˺"/>
			<when state="s6_subscript" output="˼"/>
			<when state="s7_RR" output="⟧"/>
		</action>
		<action id="^">
			<when state="none" next="s1_circumflex"/>
			<when state="s1_circumflex" output="^"/>
		</action>
		<action id="_">
			<when state="none" output="_"/>
			<when state="s1_circumflex" output="\\"/>
			<when state="s2_currency" output="€"/>
			<when state="s4_greek" output="Ω"/>
		</action>
		<action id="\`">
			<when state="none" output="\`"/>
			<when state="s2_currency" output="₰"/>
		</action>
		<action id="¤">
			<when state="none" next="s2_currency"/>
		</action>
	</actions>
	<terminators>
		<when state="s1_circumflex" output="^"/>
		<when state="s2_currency" output="¤"/>
		<when state="s3_diaeresis" output="¨"/>
		<when state="s4_greek" output="µ"/>
		<when state="s5_superscript" output="ᵉ"/>
		<when state="s6_subscript" output="ᵢ"/>
		<when state="s7_RR" output="ℝ"/>
	</terminators>
</keyboard>`;function o_(e,t,n){e.replaceChildren(),n||(e.lang=`en`),r_(e,{model:ee(a_,{convention:`iso`}),geometry:so(i_),options:n?{name:t,labels:n}:{name:t},controls:{layers:!0,geometries:Object.keys(io)},exports:!0,colorLegend:`fingers`})}export{o_ as start};