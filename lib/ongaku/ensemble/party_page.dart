/*
 *     Breeze — an Apple Music style edition of Musify.
 *     Based on Musify, Copyright (C) 2026 Valeri Gokadze.
 *
 *     This program is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version. See <https://www.gnu.org/licenses/>.
 */

/// Breeze 3.0 « Mode soirée »: the little page the host's phone serves to
/// friends on the same Wi-Fi. One file, no outside script, font or style:
/// only the song covers come from YouTube's image server. Texts arrive as
/// JSON in a script block and are only ever set with `textContent`, so a
/// song name can never become markup.
///
/// Breeze 3.1: the key that lets a friend's Breeze join without asking is
/// not in the page any more (plain HTTP: anyone reading the Wi-Fi saw it).
/// The QR code carries it after the `#` of the address, a part browsers
/// keep to themselves; the page's script adds it to « Ouvrir dans Breeze ».
library;

import 'dart:convert';

/// The page, its settings in a JSON block marked with [nonce].
String partyPageHtml({
  required String lang,
  required String nonce,
  required Map<String, Object?> config,
}) {
  // `<` escaped so that no text can close the script block.
  final json = jsonEncode(config)
      .replaceAll('<', r'\u003c')
      .replaceAll('>', r'\u003e');
  return _template
      .replaceAll('{{LANG}}', lang == 'fr' ? 'fr' : 'en')
      .replaceAll('{{NONCE}}', nonce)
      .replaceFirst('{{CONFIG}}', json);
}

const _template = r'''<!DOCTYPE html>
<html lang="{{LANG}}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="referrer" content="no-referrer">
<meta name="color-scheme" content="dark">
<meta name="theme-color" content="#14121a">
<title>Breeze</title>
<style nonce="{{NONCE}}">
:root{--accent:#ff2e7e;--glass:rgba(255,255,255,.08);--rim:rgba(255,255,255,.16);--text:#fff;--dim:rgba(255,255,255,.62)}
*{box-sizing:border-box;margin:0}
body{min-height:100vh;font:16px/1.35 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;color:var(--text);
background:radial-gradient(120% 70% at 15% 0%,rgba(255,46,126,.45),transparent 60%),radial-gradient(90% 60% at 100% 30%,rgba(110,70,255,.35),transparent 60%),#14121a;
background-attachment:fixed;padding:20px 16px calc(28px + env(safe-area-inset-bottom))}
main{max-width:560px;margin:0 auto;display:flex;flex-direction:column;gap:14px}
h1{font-size:28px;font-weight:800;letter-spacing:-.5px}
h2{font-size:13px;font-weight:700;text-transform:uppercase;letter-spacing:.6px;color:var(--dim);margin:6px 4px 0}
.card{background:var(--glass);border:1px solid var(--rim);border-radius:18px;padding:12px;
-webkit-backdrop-filter:blur(18px) saturate(1.4);backdrop-filter:blur(18px) saturate(1.4)}
.row{display:flex;align-items:center;gap:12px;padding:6px 2px}
.row+.row{border-top:1px solid rgba(255,255,255,.08)}
.art{width:48px;height:48px;border-radius:10px;background:rgba(255,255,255,.1);overflow:hidden;flex:none}
.art img{display:block;width:100%;height:100%;object-fit:cover}
.big .art{width:64px;height:64px;border-radius:12px}
.txt{flex:1;min-width:0}
.t{font-weight:650;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.a{color:var(--dim);font-size:14px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
form{display:flex;gap:8px}
#name{display:block;width:100%;margin-top:8px}
#results:not(:empty){margin-top:8px}
input{flex:1;min-width:0;font:inherit;color:var(--text);background:rgba(255,255,255,.1);border:1px solid var(--rim);
border-radius:12px;padding:11px 12px;outline:none}
input:focus{border-color:var(--accent)}
button{font:inherit;font-weight:700;color:#fff;background:var(--accent);border:0;border-radius:12px;padding:10px 14px;cursor:pointer;flex:none}
button[disabled]{background:rgba(255,255,255,.16);color:var(--dim)}
.note{color:var(--dim);font-size:14px;padding:2px 4px}
.msg{min-height:20px;font-size:14px;color:#ffd1e2;padding:0 4px}
.msg:empty{min-height:0;margin-bottom:-14px}
.app{display:block;text-align:center;color:var(--dim);font-size:14px;padding:8px;text-decoration:underline}
.hidden{display:none}
</style>
</head>
<body>
<main>
<h1 id="title"></h1>
<h2 id="nowLabel"></h2>
<div class="card big" id="now"></div>
<div id="party" class="hidden">
<h2 id="searchLabel"></h2>
<div class="card">
<form id="form"><input id="q" type="search" maxlength="100" autocomplete="off" enterkeyhint="search"><button id="go" type="submit"></button></form>
<input id="name" maxlength="30" autocomplete="nickname">
<div id="results"></div>
</div>
</div>
<div class="msg" id="msg" role="status" aria-live="polite"></div>
<h2 id="nextLabel"></h2>
<div class="card" id="next"></div>
<p class="note" id="left"></p>
<a class="app hidden" id="app"></a>
</main>
<script type="application/json" id="cfg">{{CONFIG}}</script>
<script nonce="{{NONCE}}">
(function(){
"use strict";
var cfg=JSON.parse(document.getElementById("cfg").textContent);
var s=cfg.s,api=cfg.api,ended=false,fails=0,searching=false;
function $(id){return document.getElementById(id)}
function el(tag,cls,text){var e=document.createElement(tag);if(cls)e.className=cls;if(text!=null)e.textContent=text;return e}
function fmt(t,k,v){return t.split("{"+k+"}").join(v)}
function say(t){$("msg").textContent=t||""}
function art(url){var b=el("div","art");if(url&&/^https:\/\/i\.ytimg\.com\//.test(url)){var i=el("img");i.alt="";i.loading="lazy";
i.referrerPolicy="no-referrer";i.addEventListener("error",function(){i.remove()});i.src=url;b.appendChild(i)}return b}
function songRow(song,extra){var r=el("div","row");r.appendChild(art(song.image));var x=el("div","txt");
x.appendChild(el("div","t",song.title||""));var sub=song.artist||"";if(song.by)sub=(sub?sub+" · ":"")+fmt(s.by,"name",song.by);
x.appendChild(el("div","a",sub));r.appendChild(x);if(extra)r.appendChild(extra);return r}
$("title").textContent=fmt(s.title,"host",cfg.host);
$("nowLabel").textContent=s.now;$("nextLabel").textContent=s.next;$("searchLabel").textContent=s.search;
$("q").placeholder=s.hint;$("go").textContent=s.go;$("name").placeholder=s.name;
try{$("name").value=localStorage.getItem("breezeName")||""}catch(e){}
$("name").addEventListener("change",function(){try{localStorage.setItem("breezeName",$("name").value)}catch(e){}});
var key=(/^#k=([A-Za-z0-9_-]{16,64})$/.exec(location.hash)||[])[1];
if(cfg.app){$("app").textContent=s.app;$("app").href=key?cfg.app.replace("#Intent","&k="+key+"#Intent"):cfg.app;$("app").classList.remove("hidden")}
function end(){ended=true;say(s.ended);$("form").classList.add("hidden");$("results").textContent=""}
function call(path,opts){return fetch(api+path,Object.assign({cache:"no-store",credentials:"omit"},opts||{})).then(function(r){
if(r.status===404||r.status===410){end();throw 0}
if(r.status===429){say(s.slow);throw 0}
if(!r.ok){throw 1}
fails=0;return r.json()})}
var shown="";
function render(st){
var key=JSON.stringify(st);if(key===shown)return;shown=key;
$("party").classList.toggle("hidden",!st.party);
var now=$("now");now.textContent="";
if(st.now)now.appendChild(songRow(st.now));else now.appendChild(el("p","note",s.nothing));
var next=$("next");next.textContent="";
(st.next||[]).forEach(function(n){next.appendChild(songRow(n))});
if(!(st.next||[]).length)next.appendChild(el("p","note",s.nothing));
var left="";
if(st.paused)left=s.paused;else if(typeof st.left==="number")left=st.left===1?s.leftOne:fmt(s.left,"n",st.left);
$("left").textContent=left}
function poll(){if(ended||document.visibilityState!=="visible")return;
call("state").then(render).catch(function(e){if(e!==0&&++fails>=3)end()})}
$("form").addEventListener("submit",function(ev){ev.preventDefault();
var q=$("q").value.trim();if(!q||searching||ended)return;searching=true;say("");
call("search?q="+encodeURIComponent(q)).then(function(res){
var box=$("results");box.textContent="";
(res.songs||[]).forEach(function(song){var b=el("button",null,s.add);b.type="button";
b.addEventListener("click",function(){b.disabled=true;
call("add",{method:"POST",headers:{"Content-Type":"application/json"},body:JSON.stringify({id:song.id,by:$("name").value.slice(0,30)})})
.then(function(r){var m={added:s.added,paused:s.paused,limit:s.limit,duplicate:s.duplicate}[r.result];
if(r.result==="added"){b.textContent=s.added;say("")}else{b.disabled=false;say(m||s.error)}
poll()}).catch(function(e){b.disabled=false;if(e!==0)say(s.error)})});
box.appendChild(songRow(song,b))});
if(!(res.songs||[]).length)box.appendChild(el("p","note",s.noResults))})
.catch(function(e){if(e!==0)say(s.error)}).then(function(){searching=false})});
poll();setInterval(poll,4000);
document.addEventListener("visibilitychange",poll);
})();
</script>
</body>
</html>
''';
