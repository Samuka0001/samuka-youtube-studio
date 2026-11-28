"""Local, standalone transcript library. No network calls or production mutations."""
import argparse, json, math, os, re, tempfile, unicodedata
from pathlib import Path
from urllib.parse import urlparse, parse_qs
from http.server import BaseHTTPRequestHandler, HTTPServer

def norm(s):
    return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold()) if not unicodedata.combining(c))

def record(data, client, channel=''):
    url=urlparse(data.get('url',''))
    vid=data.get('videoId') or parse_qs(url.query).get('v',[''])[0]
    if not re.fullmatch(r'[\w-]{11}',vid, re.ASCII): raise ValueError('ID inválido')
    if url.geturl() and (url.hostname not in ('www.youtube.com','m.youtube.com','youtube.com') or parse_qs(url.query).get('v')!=[vid]): raise ValueError('URL incompatível')
    channel=(channel or data.get('channel') or '').strip(); client=client.strip()
    if not client or not channel: raise ValueError('Cliente e canal obrigatórios')
    rows=[]
    for r in data['rows']:
        t=r['start']; s=r['text']
        if type(t) not in (int,float) or not math.isfinite(t) or t<0 or (rows and t<rows[-1]['start']) or not isinstance(s,str) or not s.strip(): raise ValueError('Segmento inválido')
        rows.append({'start':t,'text':s.strip()})
    if not rows: raise ValueError('Transcrição vazia')
    return dict(videoId=vid,client=client,channel=channel,title=data.get('title') or vid,source=data.get('source','unknown'),rows=rows)

def add(db, r):
    k=(norm(r['client']),r['videoId'])
    if any((norm(x['client']),x['videoId'])==k for x in db): return False
    db.append(r); return True

def search(db,q,client='',channel=''):
    q=norm(q.strip()); out=[]
    if not q:return out
    for r in db:
        if client and norm(client) not in norm(r['client']):continue
        if channel and norm(channel) not in norm(r['channel']):continue
        for row in r['rows']:
            if q in norm(row['text']):
                out.append({**{k:r[k] for k in ('client','channel','title','videoId')},**row,'url':f'https://www.youtube.com/watch?v={r["videoId"]}&t={int(row["start"])}s'})
                if len(out)>=500:return out
    return out

def save(path,db):
    path.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.NamedTemporaryFile(mode='w',encoding='utf-8',dir=path.parent,delete=False) as f:
        json.dump(db,f,ensure_ascii=False); name=f.name
    os.replace(name,path)

def main():
    p=argparse.ArgumentParser();p.add_argument('--db',type=Path,default=Path.home()/ 'SamukaLibrary'/'library.json');p.add_argument('--port',type=int,default=8765);a=p.parse_args()
    db=json.loads(a.db.read_text(encoding='utf-8')) if a.db.exists() else []
    class Handler(BaseHTTPRequestHandler):
        def reply(self,status,data,kind='application/json'):
            b=data.encode('utf-8');self.send_response(status);self.send_header('Content-Type',kind+'; charset=utf-8');self.send_header('Content-Length',str(len(b)));self.send_header('Cache-Control','no-store');self.end_headers();self.wfile.write(b)
        def do_GET(self):
            u=urlparse(self.path);q=parse_qs(u.query)
            if u.path=='/':self.reply(200,Path(__file__).with_name('library.html').read_text(encoding='utf-8'),'text/html')
            elif u.path=='/search':self.reply(200,json.dumps(search(db,*[q.get(k,[''])[0] for k in ('q','client','channel')]),ensure_ascii=False))
            else:self.reply(404,'{}')
        def do_POST(self):
            if self.path!='/import' or self.headers.get('Origin')!=f'http://127.0.0.1:{a.port}':self.reply(403,'{}');return
            try:
                n=int(self.headers['Content-Length']);
                if not 0<n<=20_000_000:raise ValueError('Arquivo grande demais')
                x=json.loads(self.rfile.read(n));r=record(x['data'],x['client'],x.get('channel',''));new=list(db);ok=add(new,r)
                if ok:save(a.db,new);db[:]=new
                self.reply(200,json.dumps({'added':ok}))
            except Exception as e:self.reply(400,json.dumps({'error':str(e)}))
    print(f'Abra http://127.0.0.1:{a.port} — Ctrl+C para fechar');HTTPServer(('127.0.0.1',a.port),Handler).serve_forever()
if __name__=='__main__':main()
