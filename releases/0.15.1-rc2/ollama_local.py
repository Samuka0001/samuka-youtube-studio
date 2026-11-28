"""Optional PC-only Ollama bridge. No installs, pulls or remote endpoints."""
import argparse, json, urllib.request, subprocess, platform, sys
from pathlib import Path
BASE='http://127.0.0.1:11434'
def request(path, payload=None):
    req=urllib.request.Request(BASE+path, data=None if payload is None else json.dumps(payload).encode(), headers={'Content-Type':'application/json'})
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(req, timeout=600) as r:
        return json.load(r)
def analyze(prompt, model, context=4096, call=request):
    if not prompt.strip() or len(prompt.encode())>context*2: raise ValueError('Prompt vazio ou longo demais para o limite conservador; use Gemini para vídeos longos.')
    if model not in [m['name'] for m in call('/api/tags').get('models',[])]: raise ValueError('Modelo não instalado; nenhum download será iniciado.')
    result=call('/api/generate', {'model':model,'prompt':prompt,'stream':False,'format':'json','keep_alive':0,'options':{'num_ctx':context,'num_thread':2,'temperature':0.1}})
    if not result.get('done') or result.get('done_reason')=='length': raise ValueError('Resposta incompleta; use Gemini.')
    obj=json.loads(result['response'])
    if not isinstance(obj,dict) or not isinstance(obj.get('cuts'),list) or not obj['cuts']: raise ValueError('Resposta sem cortes; use Gemini.')
    return obj

def main():
    p=argparse.ArgumentParser();p.add_argument('--check',action='store_true');p.add_argument('--model');p.add_argument('--prompt',type=Path);p.add_argument('--output',type=Path);a=p.parse_args()
    if a.check:
        print(platform.platform(),platform.processor());
        if platform.system()=='Windows':
            subprocess.run(['powershell','-NoProfile','-Command','Get-CimInstance Win32_ComputerSystem | Select-Object TotalPhysicalMemory,NumberOfLogicalProcessors; Get-CimInstance Win32_OperatingSystem | Select-Object FreePhysicalMemory'],check=False)
        print(json.dumps(request('/api/tags'),ensure_ascii=False));return
    if not all([a.model,a.prompt,a.output]): p.error('Informe --model, --prompt e --output')
    if a.output.exists(): raise ValueError('Arquivo de saída já existe')
    obj=analyze(a.prompt.read_text(encoding='utf-8-sig'),a.model)
    with a.output.open('x',encoding='utf-8') as f: json.dump(obj,f,ensure_ascii=False,indent=2)
if __name__=='__main__':
    try: main()
    except Exception as e: print('ERRO:',e,file=sys.stderr);sys.exit(1)
