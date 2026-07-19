const String indexHtml = r'''<!DOCTYPE html><html><head><meta charset="utf-8">
<title>millipede — sessions</title><style>
body{font-family:system-ui;margin:0;background:#f5f5f7;color:#1d1d1f}
@media(prefers-color-scheme:dark){body{background:#1d1d1f;color:#f5f5f7}}
header{padding:16px 24px;font-weight:600;border-bottom:1px solid #8884}
.grid{padding:16px 24px;display:grid;gap:12px;grid-template-columns:repeat(auto-fill,minmax(280px,1fr))}
a.card{display:block;padding:14px;border:1px solid #8884;border-radius:10px;text-decoration:none;color:inherit}
a.card:hover{border-color:#0a84ff}
.mut{color:#8a8a8e;font-size:.8rem;margin-top:4px}
.badge{float:right;font-size:.7rem;font-weight:700;padding:2px 8px;border-radius:10px}
.pass{background:#34c75922;color:#2a9d4a}.fail{background:#ff3b3022;color:#d33}.none{background:#8883;color:#888}
.empty{padding:40px 24px;color:#8a8a8e}
</style></head><body>
<header>millipede — recorded sessions</header>
<div id="root" class="grid"></div>
<script>
fetch('/api/sessions').then(r=>r.json()).then(list=>{
  const root=document.getElementById('root');
  if(!list.length){root.className='';root.innerHTML='<div class=empty>No sessions yet. Run a millipede test, then reload.</div>';return;}
  root.innerHTML=list.map(s=>{
    const v=s.verdict&&s.verdict.status;
    const cls=v==='passed'?'pass':v==='failed'?'fail':'none';
    const txt=v?v.toUpperCase():'— no verdict';
    return '<a class="card" href="/s/'+s.id+'"><span class="badge '+cls+'">'+txt+'</span>'
      +'<div><b>'+(s.app||s.id)+'</b></div>'
      +'<div class="mut">'+(s.device||'')+' · '+(s.startedAt||'')+'</div>'
      +'<div class="mut">'+s.steps+' steps</div></a>';
  }).join('');
});
</script></body></html>''';

const String reportHtml = r'''<!DOCTYPE html><html><head><meta charset="utf-8">
<title>millipede — report</title><style>
:root{--bg:#f5f5f7;--bd:#d1d1d6;--fg:#1d1d1f;--mut:#86868b;--acc:#0071e3;--ok:#34c759;--err:#ff3b30;--sel:#e8f4fd}
@media(prefers-color-scheme:dark){:root{--bg:#1d1d1f;--bd:#424245;--fg:#f5f5f7;--acc:#0a84ff;--sel:#0a84ff33}}
*{box-sizing:border-box}body{margin:0;font-family:system-ui;background:var(--bg);color:var(--fg)}
.hd{display:flex;justify-content:space-between;align-items:center;gap:12px;padding:12px 16px;border-bottom:1px solid var(--bd)}
.mut{color:var(--mut);font-size:.72rem;margin-top:3px}
.badge{font-size:.72rem;font-weight:700;padding:4px 12px;border-radius:20px;white-space:nowrap}
.pass{background:#34c75922;color:#2a9d4a}.fail{background:#ff3b3022;color:#d33}.none{background:#8883;color:#888}
.split{display:flex;height:calc(100vh - 58px)}
.steps{flex:0 0 320px;border-right:1px solid var(--bd);overflow:auto}
.step{display:flex;gap:8px;align-items:center;padding:7px 12px;font-size:.78rem;cursor:pointer;border-left:3px solid transparent}
.step:hover{background:var(--sel)}.step.sel{background:var(--sel);border-left-color:var(--acc)}
.step .seq{color:var(--mut);width:16px}.step .tool{font-family:ui-monospace,monospace;color:var(--acc)}
.step .tgt{margin-left:auto;color:var(--mut);max-width:150px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.detail{flex:1;display:flex;flex-direction:column;overflow:auto}
.cap{padding:8px 14px;font-size:.78rem;border-bottom:1px solid var(--bd)}
.shot{display:flex;justify-content:center;padding:14px}
.sw{position:relative;display:inline-block}.sw img{max-height:420px;display:block;border:1px solid var(--bd);border-radius:8px}
.box{position:absolute;border:1px solid var(--mut);border-radius:2px;pointer-events:none}
.box.act{border:2px solid var(--acc);background:#0071e322}
.toggle{font-size:.7rem;color:var(--acc);cursor:pointer;padding:0 14px 8px;user-select:none}
.tabs{display:flex;border-top:1px solid var(--bd);border-bottom:1px solid var(--bd);font-size:.74rem}
.tab{padding:6px 14px;cursor:pointer;color:var(--mut)}.tab.on{color:var(--acc);border-bottom:2px solid var(--acc);font-weight:600}
.pane{padding:8px 14px;font-family:ui-monospace,monospace;font-size:.72rem;white-space:pre-wrap}
.row{display:flex;gap:10px;padding:3px 0;border-bottom:1px solid var(--bd)}
</style></head><body><div id="app"></div>
<script>
var id=location.pathname.split('/').pop();
var S=null,sel=0,tab='Network',showAll=false;
fetch('/api/sessions/'+id).then(r=>r.json()).then(d=>{S=d;render();});
function elementsAt(i){var els=[],screen=null;for(var k=0;k<=i&&k<S.events.length;k++){var e=S.events[k];if(e.tool==='snapshot'&&e.result&&e.result.elements){els=e.result.elements;screen=e.result.screen||null;}}return{els:els,screen:screen};}
function badge(v){var s=v&&v.status;var c=s==='passed'?'pass':s==='failed'?'fail':'none';return '<span class="badge '+c+'">'+(s?s.toUpperCase():'— no verdict')+'</span>';}
function tgt(e){var a=e.args||{};if(a.id)return a.to_id?a.id+'→'+a.to_id:a.id;if(a.text!=null)return JSON.stringify(a.text);return '';}
function render(){var m=S.meta,ev=S.events;
  document.getElementById('app').innerHTML=
   '<div class="hd"><div><div><b>'+(m.app||m.id)+'</b></div>'
   +'<div class="mut">'+(m.device||'')+' · '+(m.startedAt||'')+' · '+ev.length+' steps'+(m.gitCommit?' · '+m.gitCommit:'')+'</div></div>'+badge(m.verdict)+'</div>'
   +'<div class="split"><div class="steps">'+ev.map(stepRow).join('')+'</div><div class="detail" id="detail"></div></div>';
  var rows=document.querySelectorAll('.step');
  for(var i=0;i<rows.length;i++){rows[i].onclick=function(){sel=+this.dataset.i;renderDetail();};}
  renderDetail();
}
function stepRow(e,i){return '<div class="step'+(i===sel?' sel':'')+'" data-i="'+i+'"><span class="seq">'+e.seq+'</span><span class="tool">'+e.tool+'</span><span class="tgt">'+(e.error?'⚠ '+e.error:tgt(e))+'</span></div>';}
function renderDetail(){
  var rows=document.querySelectorAll('.step');
  for(var i=0;i<rows.length;i++)rows[i].classList.toggle('sel',+rows[i].dataset.i===sel);
  var e=S.events[sel];var d=document.getElementById('detail');
  var shot=e.shot?('/shots/'+S.meta.id+'/'+e.shot.split('/').pop()):null;
  d.innerHTML='<div class="cap"><b>Step '+e.seq+'</b> · <span style="font-family:ui-monospace,monospace;color:var(--acc)">'+e.tool+'</span>'+(tgt(e)?' · '+tgt(e):'')+' · <span class="mut">'+e.elapsedMs+' ms</span></div>'
   +(shot?'<div class="shot"><div class="sw" id="sw"><img id="img" src="'+shot+'"></div></div><div class="toggle" id="tg">'+(showAll?'▾ hide element boxes':'▸ show all element boxes')+'</div>':'<div class="pane mut">no screenshot for this step</div>')
   +'<div class="tabs">'+['Network','Logs','Route','Args'].map(function(t){return '<div class="tab'+(t===tab?' on':'')+'" data-t="'+t+'">'+t+'</div>';}).join('')+'</div><div class="pane" id="pane"></div>';
  if(shot){document.getElementById('img').onload=drawBoxes;var tg=document.getElementById('tg');if(tg)tg.onclick=function(){showAll=!showAll;renderDetail();};}
  var tabs=document.querySelectorAll('.tab');
  for(var j=0;j<tabs.length;j++)tabs[j].onclick=function(){tab=this.dataset.t;renderPane();};
  renderPane();
}
function drawBoxes(){
  var img=document.getElementById('img'),sw=document.getElementById('sw');
  var old=sw.querySelectorAll('.box');for(var i=0;i<old.length;i++)old[i].remove();
  var ea=elementsAt(sel);if(!ea.screen||!ea.els.length)return;
  var k=img.clientWidth/ea.screen.w;var actId=(S.events[sel].args||{}).id;
  ea.els.forEach(function(el){var r=el.rect;if(!r)return;if(!showAll&&el.id!==actId)return;
    var b=document.createElement('div');b.className='box'+(el.id===actId?' act':'');
    b.style.left=(r.x*k)+'px';b.style.top=(r.y*k)+'px';b.style.width=(r.w*k)+'px';b.style.height=(r.h*k)+'px';
    sw.appendChild(b);});
}
function renderPane(){
  var tabs=document.querySelectorAll('.tab');
  for(var i=0;i<tabs.length;i++)tabs[i].classList.toggle('on',tabs[i].dataset.t===tab);
  var p=document.getElementById('pane');var e=S.events[sel];
  if(tab==='Args'){p.textContent=JSON.stringify({args:e.args,result:e.result,error:e.error},null,2);return;}
  var kind={Network:'get_network',Logs:'get_logs',Route:'wait_for_route'}[tab];
  var src=null;for(var k=sel;k<S.events.length;k++){if(S.events[k].tool===kind){src=S.events[k].result;break;}}
  if(tab==='Network'){var reqs=(src&&src.requests)||[];p.innerHTML=reqs.length?reqs.map(function(r){return '<div class="row"><span>'+r.method+'</span><span>'+r.url+'</span><span style="margin-left:auto;color:'+(r.status>=400?'var(--err)':'var(--ok)')+'">'+r.status+'</span><span style="width:60px;text-align:right">'+r.durationMs+' ms</span></div>';}).join(''):'<span class="mut">no network captured near this step</span>';}
  else if(tab==='Logs'){var logs=(src&&src.logs)||[];p.textContent=logs.length?logs.map(function(l){return typeof l==='string'?l:((l.level?'['+l.level+'] ':'')+(l.message!=null?l.message:JSON.stringify(l)));}).join('\n'):'no logs captured near this step';}
  else{p.textContent=src?JSON.stringify(src,null,2):'no route info captured near this step';}
}
</script></body></html>''';
