// ==UserScript==
// @name Samuka YouTube Studio - POC
// @namespace samuka.youtube
// @version 0.0.1
// @match https://www.youtube.com/*
// @match https://m.youtube.com/*
// @match https://gemini.google.com/*
// @grant GM.setValue
// @grant GM.getValue
// @run-at document-idle
// ==/UserScript==
(async function(){
'use strict';
const host=location.hostname, key='samuka-poc-probe';
const panel=document.createElement('div');
panel.style.cssText='position:fixed;bottom:80px;right:12px;z-index:2147483647;background:#17191e;color:white;padding:14px;border-radius:12px;width:min(300px,85vw);font:14px system-ui;box-shadow:0 4px 24px #0008';
const title=document.createElement('strong');title.textContent='Samuka • Teste técnico';panel.append(title);
const out=document.createElement('pre');out.style.cssText='white-space:pre-wrap;max-height:35vh;overflow:auto;color:white';panel.append(out);
const log=s=>out.textContent+=s+'\n';
function button(label,fn){const b=document.createElement('button');b.textContent=label;b.style.cssText='display:block;width:100%;margin:6px 0;padding:10px;background:#333;color:white;border:1px solid #666;border-radius:8px';b.onclick=async()=>{try{await fn()}catch(e){log('ERRO: '+e.message)}};panel.append(b)}
log(host);
log('GM storage: '+(typeof GM!=='undefined'&&typeof GM.setValue==='function'&&typeof GM.getValue==='function'));
button('Gravar teste compartilhado',async()=>{await GM.setValue(key,JSON.stringify({source:host,time:Date.now()}));log('Gravado. Abra a outra plataforma e leia.')});
button('Ler teste compartilhado',async()=>{log(String(await GM.getValue(key,'Nenhum teste encontrado')))});
button('Testar segundos',()=>{const cases=[['02:22',142],['01:02:03',3723],['00:00:01.250',1.25]];for(const [s,want] of cases){const got=s.split(':').reduce((a,b)=>a*60+Number(b),0);log(s+' = '+got+'s '+(got===want?'OK':'FALHA'))}});
button('Verificar elementos da página',()=>{log('Vídeo HTML: '+!!document.querySelector('video'));log('Editor de texto: '+!!document.querySelector('[contenteditable="true"],textarea'));log('Segmentos de legenda visíveis: '+document.querySelectorAll('ytd-transcript-segment-renderer').length)});
button('Copiar diagnóstico',async()=>{await navigator.clipboard.writeText(out.textContent);log('Copiado')});
button('Fechar',()=>panel.remove());document.body.append(panel);
})();
