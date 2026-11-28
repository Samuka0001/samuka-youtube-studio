"""Optional standalone transcript worker; never modifies production files."""
import argparse, json, math, re, shutil, subprocess, tempfile
from pathlib import Path

def rows_from_json(data):
    rows=[]
    for e in data.get('events', []):
        text=''.join(s.get('utf8','') for s in e.get('segs',[])).strip()
        if text: rows.append({'start':e['tStartMs']/1000,'text':text})
    return validate(rows)

def validate(rows):
    if not rows or any(not math.isfinite(r['start']) or r['start']<0 or not r['text'].strip() or (i and r['start']<rows[i-1]['start']) for i,r in enumerate(rows)):
        raise ValueError('Transcrição vazia ou horários inválidos')
    return rows

def srt_rows(text):
    rows=[]
    for block in re.split(r'\n\s*\n',text.replace('\r','').strip()):
        lines=block.splitlines()
        for i,line in enumerate(lines):
            m=re.match(r'(\d+):(\d\d):(\d\d)[,.](\d{3})\s+-->',line)
            if m:
                h,mn,s,ms=map(int,m.groups()); rows.append({'start':h*3600+mn*60+s+ms/1000,'text':' '.join(lines[i+1:]).strip()});break
    return validate(rows)

def run(args):
    return subprocess.run(args,check=True,capture_output=True,text=True,encoding='utf-8',errors='replace').stdout

def extract(vid, whisper=None, model=None):
    if not re.fullmatch(r'[A-Za-z0-9_-]{11}',vid): raise ValueError('ID de vídeo inválido')
    url='https://www.youtube.com/watch?v='+vid
    base=['yt-dlp','--ignore-config','--no-playlist']
    info=json.loads(run(base+['--skip-download','--dump-single-json','--',url]))
    if info.get('id')!=vid: raise ValueError('Vídeo divergente')
    with tempfile.TemporaryDirectory(prefix='samuka-transcript-') as folder:
        p=Path(folder); out=str(p/'media.%(ext)s')
        for field,flag,source in [('subtitles','--write-subs','yt-dlp-manual'),('automatic_captions','--write-auto-subs','yt-dlp-auto')]:
            langs=[k for k,v in (info.get(field) or {}).items() if any(x.get('ext')=='json3' for x in v)]
            langs.sort(key=lambda k:(not k.startswith('pt'),not k.startswith('en'),k))
            if langs:
                run(base+['--skip-download',flag,'--sub-langs',re.escape(langs[0]),'--sub-format','json3','-o',out,'--',url])
                files=list(p.glob('*.json3'))
                if not files: raise RuntimeError('Legenda anunciada mas não baixada')
                rows=rows_from_json(json.loads(files[0].read_text(encoding='utf-8')));break
        else:
            if not whisper or not model: raise RuntimeError('Sem legenda JSON3. Whisper opcional não configurado.')
            if not Path(model).is_file() or not (Path(whisper).is_file() or shutil.which(whisper)): raise ValueError('Whisper ou modelo ausente; nenhum download automático')
            run(base+['-f','bestaudio','-o',out,'--',url]); audio=next(p.glob('media.*'))
            wav=p/'audio.wav';run(['ffmpeg','-nostdin','-i',str(audio),'-ar','16000','-ac','1','-c:a','pcm_s16le',str(wav)])
            run([whisper,'-m',model,'-f',str(wav),'-l','auto','-t','2','-osrt','-of',str(p/'speech')]);rows=srt_rows((p/'speech.srt').read_text(encoding='utf-8'));source='whisper-local'
        duration=info.get('duration')
        if duration and any(r['start']>=duration for r in rows): raise ValueError('Horário fora do vídeo')
        return {'videoId':vid,'source':source,'duration':duration,'rows':rows}

if __name__=='__main__':
    a=argparse.ArgumentParser();a.add_argument('video_id');a.add_argument('--whisper');a.add_argument('--model');a.add_argument('--output',required=True);v=a.parse_args()
    result=extract(v.video_id,v.whisper,v.model)
    with open(v.output,'x',encoding='utf-8') as f: json.dump(result,f,ensure_ascii=False)
