from pathlib import Path
from playwright.sync_api import sync_playwright
import json
source=Path(__file__).with_name('Samuka-0151a15.user.js').read_text()
key='samuka-poc-v2'; vid='abcdefghijk'; url='https://www.youtube.com/watch?v='+vid
with sync_playwright() as p:
 browser=p.chromium.launch(executable_path=__import__('os').environ.get('SAMUKA_CHROMIUM') or __import__('shutil').which('chromium'),args=['--no-sandbox'])
 page=browser.new_page(viewport={'width':390,'height':844},is_mobile=True,has_touch=True)
 page.route('**/*',lambda r:r.fulfill(status=200,content_type='text/html',body='<html><body></body></html>'))
 page.goto(url)
 page.evaluate('''() => {window.db={};window.GM={getValue:async(k,d)=>db[k]??d,setValue:async(k,v)=>{db[k]=v}};document.body.innerHTML='<video></video><ytd-watch-flexy video-id="abcdefghijk"></ytd-watch-flexy><button id="show">Mostrar transcrição</button>';Object.defineProperty(document.querySelector('video'),'duration',{value:120});document.querySelector('#show').onclick=()=>{document.body.insertAdjacentHTML('beforeend','<ytd-transcript-segment-renderer>0:00 Primeira fala</ytd-transcript-segment-renderer><ytd-transcript-segment-renderer>0:40 Segunda fala</ytd-transcript-segment-renderer>')};}''')
 page.add_script_tag(content=source)
 panel=page.locator('#samuka-poc');panel.wait_for()
 panel.get_by_role('button',name='Analisar vídeo · automático',exact=True).click()
 page.wait_for_function("() => !!db['samuka-poc-v2']")
 d=page.evaluate("JSON.parse(db['samuka-poc-v2'])");assert len(d['rows'])==2 and d['rows'][1]['start']==40
 print('PASS painel fechado: abertura e horários')
 panel.get_by_role('button',name='Retomar produção',exact=True).click()
 panel.get_by_text('Retomar análise no Gemini',exact=True).wait_for()
 print('PASS retomada por botão')
 page.evaluate("() => {const d=JSON.parse(db['samuka-poc-v2']);const k='samuka-poc-v2-production-'+d.id;const c=JSON.parse(db[k]);c.job={jobId:'job1'};c.receipt={jobId:'job1'};c.stage='published';db[k]=JSON.stringify(c);db['samuka-poc-v2-status-job1']=JSON.stringify({job:'job1',state:'Gerando corte',current:2,total:5,done:1,pct:20});}")
 panel.get_by_text('Corte 2 de 5',exact=False).wait_for(timeout=10000)
 print('PASS progresso remoto simulado')
 panel.get_by_role('button',name='Retomar produção',exact=True).click()
 panel.get_by_text('Pedido já confirmado no Drive.',exact=True).first.wait_for()
 print('PASS retomada de pedido confirmado')
 browser.close()
