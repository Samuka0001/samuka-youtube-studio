@echo off
setlocal DisableDelayedExpansion
title Samuka Estudio
set "SAMUKA_LAUNCHER=%~f0"
powershell.exe -NoLogo -NoProfile -Command "$s=[IO.File]::ReadAllText($env:SAMUKA_LAUNCHER); $p=[regex]::Split($s,'(?m)^::SAMUKA_PS\r?$'); $q=[regex]::Split($p[1],'(?m)^::SAMUKA_PY\r?$'); try { & ([scriptblock]::Create($q[0])) } catch { Write-Host $_.Exception.Message -ForegroundColor Red; exit 1 }"
set "SAMUKA_EXIT=%errorlevel%"
if not "%SAMUKA_EXIT%"=="0" pause
exit /b %SAMUKA_EXIT%
::SAMUKA_PS
$ErrorActionPreference='Stop'
function Refresh-Path {
    $env:Path = [Environment]::GetEnvironmentVariable('Path','Machine') + ';' + [Environment]::GetEnvironmentVariable('Path','User') + ';' + $env:Path
}
function Install-PackageId($id) {
    if (!(Get-Command winget.exe -ErrorAction SilentlyContinue)) { throw 'Instale o Instalador de Aplicativo da Microsoft Store e abra este CMD novamente.' }
    Write-Host "Instalando $id..."
    & winget.exe install --id $id --exact --source winget --accept-source-agreements --accept-package-agreements
    Refresh-Path
}
function Find-Python {
    $known = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python312\python.exe'
    foreach ($exe in @('py.exe',$known,'python.exe')) {
        $app=Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
        if (!$app -or $app.Source -like '*\Microsoft\WindowsApps\python.exe') { continue }
        $flags=@()
        if ($exe -eq 'py.exe') { $flags=@('-3') }
        $actual = & $app.Source @flags -c 'import sys; print(sys.executable) if sys.version_info >= (3,9) else sys.exit(1)'
        if ($LASTEXITCODE -eq 0 -and $actual) { return $actual }
    }
}
$python=Find-Python
if (!$python) { Install-PackageId 'Python.Python.3.12'; $python=Find-Python }
if (!$python) { throw 'Python indisponivel. Feche a janela e abra este CMD novamente.' }
foreach ($pkg in ([ordered]@{'rclone.exe'='Rclone.Rclone';'ffmpeg.exe'='Gyan.FFmpeg';'ffprobe.exe'='Gyan.FFmpeg';'yt-dlp.exe'='yt-dlp.yt-dlp';'deno.exe'='DenoLand.Deno'}).GetEnumerator()) {
    if (!(Get-Command $pkg.Key -ErrorAction SilentlyContinue)) { Install-PackageId $pkg.Value }
    if (!(Get-Command $pkg.Key -ErrorAction SilentlyContinue)) { throw "Falta $($pkg.Key). Confira a instalacao acima e reabra este CMD." }
}
$remotes=@(& rclone.exe listremotes)
if ($LASTEXITCODE -ne 0) { throw 'Nao foi possivel ler a configuracao do rclone.' }
if ($remotes -notcontains 'samuka:') {
    & rclone.exe config create samuka drive scope drive
    if ($LASTEXITCODE -ne 0) { throw 'Autorizacao do Google interrompida. Abra o CMD para tentar novamente.' }
}
if (!(Test-Path (Join-Path $env:LOCALAPPDATA 'SamukaEstudio\fila.txt'))) {
    Start-Process 'https://samuka0001.github.io/samuka-drive-pro/samuka-estudio.html'
    Write-Host 'No Estudio, abra Configurar Windows e copie o codigo da fila.'
}
$env:PYTHONUTF8='1'
& $python -c "import os,pathlib; s=pathlib.Path(os.environ['SAMUKA_LAUNCHER']).read_text(encoding='utf-8'); exec(compile(s.split(chr(10)+'::SAMUKA_PY'+chr(10),1)[1], 'samuka_worker.py', 'exec'))"
exit $LASTEXITCODE
::SAMUKA_PY
"""Fila privada do Samuka Estúdio. Executar uma instância por fila."""
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from uuid import UUID

REMOTE = "samuka:"
CONFIG = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "SamukaEstudio"
ID = re.compile(r"[A-Za-z0-9_-]{1,160}")
PUBLIC_ERROR = "Confira a conexão, o espaço livre e a disponibilidade do vídeo. Detalhes no Windows."


def run(args):
    result = subprocess.run(args, capture_output=True, encoding="utf-8", errors="replace")
    if result.returncode:
        raise RuntimeError(result.stderr[-1500:] or "Ferramenta encerrou com erro.")
    return result.stdout


ERROS = [("Private video|unavailable|removed", "Vídeo indisponível ou privado."), ("Sign in|not a bot", "O YouTube pediu login. Atualize o yt-dlp e tente de novo."),
         ("No space left", "Sem espaço livre no disco."), ("Requested format|format is not available", "Qualidade indisponível para este vídeo.")]


def explain(text):
    return next((m for p, m in ERROS if re.search(p, text or "", re.I)), PUBLIC_ERROR)


def stream(args, on_tick):
    """Executa mostrando progresso; on_tick(pct, speed, eta) devolve True para cancelar."""
    p = subprocess.Popen(args, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, encoding="utf-8", errors="replace")
    last, tail, t0 = "", [], 0
    for line in p.stdout:
        tail = (tail + [line])[-15:]
        m = re.match(r"PROG\s+([\d.]+)%\s+(\S+)\s+(\S+)", line)
        if m and time.time() - t0 > 5:
            t0 = time.time()
            if on_tick(float(m[1]), m[2], m[3]):
                p.kill(); p.wait(); raise InterruptedError("cancelado")
    if p.wait():
        raise RuntimeError("".join(tail))


def drive(folder, *args):
    if not isinstance(folder, str) or not ID.fullmatch(folder):
        raise ValueError("Pasta inválida.")
    return run(["rclone", *map(str, args), "--drive-root-folder-id", folder])


def upload_video(queue, job, temp, dest, name, output, context=None):
    args = ["rclone", "copyto", str(output), REMOTE + name, "--drive-root-folder-id", dest,
            *(["--immutable"] if context is not None else []), "--stats", "8s", "--stats-log-level", "NOTICE", "--use-json-log"]
    with subprocess.Popen(args, stderr=subprocess.PIPE, encoding="utf-8", errors="replace") as proc:
        last_error = ""
        last_pct = -1
        try:
            for line in proc.stderr:
                try:
                    record = json.loads(line)
                except ValueError:
                    continue
                if record.get("level") == "error":
                    last_error = record.get("msg", "")
                stats = record.get("stats") or {}
                total = stats.get("totalBytes") or 0
                if total > 0:
                    pct = min(99, int(100 * stats.get("bytes", 0) / total))
                    if pct != last_pct:
                        write(queue, job, {**(context or {}), "state":"Enviando ao Drive", "name":name, "pct":pct}, temp)
                        last_pct = pct
            if proc.wait():
                raise RuntimeError(last_error or "Falha no envio ao Drive.")
        finally:
            if proc.poll() is None:
                proc.kill()


def read(queue, name):
    return json.loads(drive(queue, "cat", REMOTE + name))


def write(queue, job, data, temp):
    path = temp / "status.json"
    data = {**data, "job": job, "updatedAt": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime())}
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    drive(queue, "copyto", path, REMOTE + "status-" + job + ".json", "--ignore-times")


def heartbeat(queue):
    while True:
        try:
            with tempfile.TemporaryDirectory(prefix="samuka-hb-") as d:
                f = Path(d) / "hb.json"
                f.write_text(json.dumps({"t": time.time()}), encoding="utf-8")
                drive(queue, "copyto", f, REMOTE + "heartbeat.json", "--ignore-times")
        except Exception:
            pass
        time.sleep(20)


def cancelled(queue, job):
    return bool(drive(queue, "lsf", REMOTE, "--include", f"cancel-{job}.json").strip())


def hms(v):
    v = int(v)
    return f"{v//60:02d}m{v%60:02d}s"


def clip(source, output, start, end):
    duration = float(run(["ffprobe", "-v", "error", "-show_entries", "format=duration",
                          "-of", "csv=p=0", str(source)]).strip())
    if not all(isinstance(v, (int, float)) and math.isfinite(v) for v in (start, end)) or not 0 <= start < end <= duration + 0.05:
        raise ValueError("Intervalo de corte inválido.")
    run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-ss", str(start), "-i", str(source),
         "-t", str(end-start), "-map", "0:v:0", "-map", "0:a:0?", "-c:v", "libx264",
         "-preset", "veryfast", "-threads", "2", "-pix_fmt", "yuv420p", "-c:a", "aac",
         "-movflags", "+faststart", str(output)])


def process(queue, job, temp):
    data = read(queue, "job-" + job + ".json")
    dest = data["dest"]
    if not isinstance(dest, str) or not ID.fullmatch(dest) or dest == queue:
        raise ValueError("Pasta de destino inválida.")
    audio = data.get("q") == "audio"
    height = {"720": 720, "480": 480}.get(str(data.get("q")), 1080)
    output = temp / ("media.m4a" if audio else "media.mp4")
    extra = {}

    def tick(pct, speed, eta):
        write(queue, job, {"state": "Baixando", "pct": pct, "speed": speed, "eta": eta}, temp)
        return cancelled(queue, job)
    if data["type"] == "download":
        video = data["video"]
        if not re.fullmatch(r"[A-Za-z0-9_-]{11}", video):
            raise ValueError("Identificador do YouTube inválido.")
        write(queue, job, {"state": "Baixando", "pct": 0}, temp)
        fmt = ["-x", "--audio-format", "m4a", "-f", "ba[ext=m4a]/ba"] if audio else [
            "-f", f"bv[vcodec^=avc1][height<={height}]+ba[ext=m4a]/b[ext=mp4][vcodec^=avc1][height<={height}]/bv*[height<={height}]+ba/b",
            "--merge-output-format", "mp4"]
        sec = []
        ss, to = data.get("ss"), data.get("to")
        if ss is not None and to is not None:
            if not (isinstance(ss, (int, float)) and isinstance(to, (int, float)) and 0 <= ss < to):
                raise ValueError("Trecho inválido.")
            sec = ["--download-sections", f"*{ss}-{to}", "--force-keyframes-at-cuts"]
        stream(["yt-dlp", "--ignore-config", "--no-playlist", "--color", "never", "--newline", "--windows-filenames",
                "--progress-template", "download:PROG %(progress._percent_str)s %(progress._speed_str)s %(progress._eta_str)s",
                *fmt, *sec, "--write-info-json", "-o", str(temp / "media.%(ext)s"), "--", "https://www.youtube.com/watch?v=" + video], tick)
        if not audio and run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name",
                              "-of", "csv=p=0", str(output)]).strip() != "h264":
            fixed = temp / "h264.mp4"
            run(["ffmpeg", "-nostdin", "-loglevel", "error", "-y", "-i", str(output), "-c:v", "libx264", "-preset", "veryfast",
                 "-pix_fmt", "yuv420p", "-c:a", "aac", str(fixed)])
            output = fixed
        title = json.loads((temp / "media.info.json").read_text(encoding="utf-8")).get("title") or video
        label = re.sub(r'[^\w .()-]', '', title)[:60].strip(' .') or video
        if sec:
            label += f" ({hms(ss)}-{hms(to)})"
    elif data["type"] == "cut":
        source_job = str(UUID(data["source"]))
        src = read(queue, "status-"+source_job+".json")
        if src.get("state") != "Pronto no Drive" or not re.fullmatch(r"[\w .()-]+\.mp4", src["name"]):
            raise ValueError("Vídeo original indisponível.")
        write(queue, job, {"state":"Preparando corte"}, temp)
        source = temp / "original.mp4"
        drive(src["dest"], "copyto", REMOTE+src["name"], source)
        clip(source, output, data["start"], data["end"])
        base = re.sub(r" \([0-9a-f-]{36}\)\.mp4$", "", src["name"])[:50]
        label = f"{base} corte {hms(data['start'])}-{hms(data['end'])}"
    else:
        raise ValueError("Tipo de pedido desconhecido.")
    name = f"{label} ({job}){output.suffix}"
    write(queue, job, {"state": "Enviando ao Drive", "name": name}, temp)
    upload_video(queue, job, temp, dest, name, output)
    item = {"ID": child_id(dest, name)}
    write(queue, job, {"state":"Pronto no Drive","file":item["ID"],"job":job,"dest":dest,"name":name,"audio":audio,**extra}, temp)


def cycle(queue, completed):
    items = json.loads(drive(queue, "lsjson", REMOTE, "--files-only"))
    names = {item["Name"] for item in items}
    for item in sorted(items, key=lambda entry: entry["ModTime"]):
        name = item["Name"]
        match = re.fullmatch(r"job-([a-f0-9-]{36})\.json", name)
        if not match:
            continue
        job = str(UUID(match[1]))
        if job in completed:
            continue
        if "status-"+job+".json" in names and read(queue, "status-"+job+".json").get("state") in {"Pronto no Drive", "Falhou", "Cancelado"}:
            completed.add(job)
            continue
        with tempfile.TemporaryDirectory(prefix="samuka-") as folder:
            temp = Path(folder)
            try:
                if "cancel-" + job + ".json" in names:
                    raise InterruptedError("cancelado")
                process(queue, job, temp)
            except InterruptedError:
                write(queue, job, {"state": "Cancelado"}, temp)
            except Exception as exc:
                print(str(exc), flush=True)
                write(queue, job, {"state":"Falhou","error":explain(str(exc))}, temp)
            completed.add(job)


ROOT = "1O1MaAt1e0vX1EaLbIbyvaVWDwlVgXM61"


def drive_id(item):
    value = item.get("ID") or item.get("OrigID")
    if not isinstance(value, str) or not ID.fullmatch(value):
        raise RuntimeError("Drive não retornou ID para: " + str(item.get("Name", "?")))
    return value


def child_id(parent, name, folder=False):
    items = json.loads(drive(parent, "lsjson", REMOTE, "--dirs-only" if folder else "--files-only"))
    matches = [x for x in items if x.get("Name") == name]
    if len(matches) != 1:
        raise RuntimeError("Esperava um único item no Drive: " + name)
    return drive_id(matches[0])


def cut_id(job, index):
    return f"{job}-{index:03d}"


def safe_name(value, fallback, limit=60):
    value = re.sub(r'[<>:"/\\|?*\x00-\x1f]', '-', str(value or ''))
    value = re.sub(r'\s+', ' ', value).strip(' .')[:limit].rstrip(' .') or fallback
    if re.fullmatch(r'(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\..*)?', value):
        value = '_' + value
    return value


def ensure_folder(parent, name):
    items = json.loads(drive(parent, "lsjson", REMOTE, "--dirs-only"))
    matches = [x for x in items if x.get("Name") == name]
    if not matches:
        drive(parent, "mkdir", REMOTE + name)
    return child_id(parent, name, True)


def production_path(data, job):
    return [safe_name(data.get("client"), "Sem cliente"),
            safe_name(data.get("project"), "Sem projeto"),
            safe_name(data.get("title"), "Video", 45) + " [" + data["videoId"] + "]",
            job]


def cut_name(video, job, index, cut, organized=False):
    if organized:
        return f"{index} - {safe_name(cut.get('title'), 'Corte', 90)}.mp4"
    return f"{video}-{cut_id(job, index)}.mp4"


def existing_cuts(items, video, job, cuts, organized=False):
    result = {}
    for i, c in enumerate(cuts, 1):
        name = cut_name(video, job, i, c, organized)
        matches = [x for x in items if x.get("Name") == name]
        if len(matches) > 1:
            raise ValueError("Arquivo duplicado no Drive: " + name)
        if matches:
            if matches[0].get("Size", 0) <= 0:
                raise ValueError("Arquivo vazio no Drive; revisão manual: " + name)
            result[name] = matches[0]
    return result


def studio_cycle():
    folders = json.loads(drive(ROOT, "lsjson", REMOTE, "--dirs-only"))
    queues = [drive_id(x) for x in folders if x["Name"] == "Fila de produção"]
    if not queues:
        return
    if len(queues) != 1:
        raise ValueError("Mais de uma fila de produção encontrada.")
    queue = queues[0]
    if not any(x["Name"] == "Cortes finalizados" for x in folders):
        drive(ROOT, "mkdir", REMOTE + "Cortes finalizados")
    root_dest = child_id(ROOT, "Cortes finalizados", True)
    items = json.loads(drive(queue, "lsjson", REMOTE, "--files-only"))
    names = {x["Name"] for x in items}
    for name in sorted(names):
        if not re.fullmatch(r"[a-f0-9-]{36}\.json", name):
            continue
        try:
            job = str(UUID(name[:-5]))
        except ValueError:
            continue
        archive_name = "archive-" + job + ".json"
        if archive_name in names:
            archive = read(queue, archive_name)
            if archive.get("jobId") != job or archive.get("archived") is not False:
                continue
        status_name = "status-" + job + ".json"
        retry_name = "retry-" + job + ".json"
        if status_name in names and read(queue, status_name).get("state") in {"Pronto no Drive", "Falhou", "Cancelado"}:
            if retry_name not in names or read(queue, status_name).get("state") != "Falhou":
                continue
            if read(queue, retry_name).get("jobId") != job:
                continue
            with tempfile.TemporaryDirectory() as d:
                write(queue, job, {"state":"Na fila"}, Path(d))
            drive(queue, "deletefile", REMOTE + retry_name)
        with tempfile.TemporaryDirectory(prefix="samuka-studio-") as d:
            temp = Path(d)
            i = 0
            cuts = []
            outputs = []
            try:
                data = read(queue, name)
                print("Processando pedido:", job, flush=True)
                video = data["videoId"]
                cuts = data["cuts"]
                if data.get("schema") != 1 or data.get("jobId") != job or not re.fullmatch(r"[A-Za-z0-9_-]{11}", video) or not isinstance(cuts, list) or not cuts or len(cuts)>100:
                    raise ValueError("Fila inválida")
                seen_intervals = set()
                for c in cuts:
                    if not all(type(c[k]) in (int,float) and math.isfinite(c[k]) for k in ("start","end")) or not 0 <= c["start"] < c["end"]:
                        raise ValueError("Intervalo inválido")
                    interval = (c["start"], c["end"])
                    if interval in seen_intervals:
                        raise ValueError("Intervalo duplicado")
                    seen_intervals.add(interval)
                if cancelled(queue, job):
                    raise InterruptedError()
                dest = root_dest
                organized = data.get("organizationVersion") == 1
                if organized:
                    for part in production_path(data, job):
                        dest = ensure_folder(dest, part)
                existing = existing_cuts(json.loads(drive(dest,"lsjson",REMOTE,"--files-only")), video, job, cuts, organized)
                outputs = [{"file":drive_id(existing[n]),"name":n,"cutId":cut_id(job,k),"title":str(c.get("title","")),"start":c["start"],"end":c["end"]} for k,c in enumerate(cuts,1) for n in [cut_name(video,job,k,c,organized)] if n in existing]
                pending = [(i,c) for i,c in enumerate(cuts,1) if cut_name(video,job,i,c,organized) not in existing]
                if pending:
                    write(queue,job,{"state":"Baixando original","pct":0,"total":len(cuts),"done":len(cuts)-len(pending),"outputs":outputs},temp)
                    def tick(pct,speed,eta):
                        write(queue,job,{"state":"Baixando original","pct":pct,"speed":speed,"eta":eta,"total":len(cuts),"done":len(cuts)-len(pending),"outputs":outputs},temp)
                        return cancelled(queue,job)
                    stream(["yt-dlp","--ignore-config","--no-playlist","--newline","--color","never","--progress-template","download:PROG %(progress._percent_str)s %(progress._speed_str)s %(progress._eta_str)s","-f","bv*[height<=1080]+ba/b[height<=1080]","--merge-output-format","mp4","--remux-video","mp4","-o",str(temp / "original.%(ext)s"),"--","https://www.youtube.com/watch?v="+video],tick)
                for i,c in enumerate(cuts,1):
                    if cancelled(queue,job):
                        raise InterruptedError()
                    outname=cut_name(video,job,i,c,organized)
                    if outname in existing:
                        continue
                    if outname not in existing:
                        print(f"Corte {i} de {len(cuts)}", flush=True)
                        write(queue,job,{"state":"Gerando corte","current":i,"total":len(cuts),"done":len(outputs),"outputs":outputs,"cutId":cut_id(job,i)},temp)
                        output=temp/outname
                        clip(temp/"original.mp4",output,c["start"],c["end"])
                        actual = float(run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(output)]).strip())
                        if not math.isfinite(actual) or abs(actual-(c["end"]-c["start"])) > 0.25:
                            raise ValueError(f"Corte {i}: duração real {actual:.3f}s difere do intervalo solicitado")
                        latest = existing_cuts(json.loads(drive(dest,"lsjson",REMOTE,"--files-only")),video,job,cuts,organized)
                        if outname in latest:
                            raise ValueError("Arquivo apareceu durante processamento; tente novamente sem sobrescrever")
                        upload_video(queue,job,temp,dest,outname,output,{"current":i,"total":len(cuts),"done":len(outputs),"outputs":outputs,"cutId":cut_id(job,i)})
                        output.unlink()
                    item={"ID": child_id(dest, outname)}
                    outputs.append({"file":item["ID"],"name":outname,"cutId":cut_id(job,i),"title":str(c.get("title","")),"start":c["start"],"end":c["end"]})
                    write(queue,job,{"state":"Corte entregue","current":i,"total":len(cuts),"done":len(outputs),"outputs":outputs},temp)
                write(queue,job,{"state":"Pronto no Drive","job":job,"videoId":video,"dest":dest,"outputs":outputs,"pct":100,"total":len(cuts),"done":len(outputs)},temp)
                print("Produção finalizada:", len(outputs), "cortes. Aguardando novos pedidos...", flush=True)
            except InterruptedError:
                write(queue,job,{"state":"Cancelado"},temp)
            except Exception as exc:
                print("YouTube Studio:",exc,flush=True)
                write(queue,job,{"state":"Falhou","error":explain(str(exc)) if explain(str(exc)) != PUBLIC_ERROR else ("Corte " + str(i) + ": falha no processamento ou envio" if i else "Falha ao preparar ou baixar o pedido"),"current":i,"total":len(cuts),"done":len(outputs),"outputs":outputs,"failedCutId":cut_id(job,i) if i else None},temp)


def main():
    CONFIG.mkdir(parents=True, exist_ok=True)
    config = CONFIG / "fila.txt"
    if "--setup" in sys.argv or not config.exists():
        queue = input("Cole o código da fila mostrado pelo Estúdio: ").strip()
        drive(queue, "lsjson", REMOTE, "--max-depth", "1")
        config.write_text(queue, encoding="utf-8")
    queue = config.read_text(encoding="utf-8").strip()
    for name in ["ffmpeg","ffprobe","yt-dlp","rclone","deno"]:
        if not shutil.which(name):
            raise SystemExit("Ferramenta ausente no PATH: "+name)
    import msvcrt
    with (CONFIG / "worker.lock").open("a+b") as lock:
        lock.seek(0)
        try:
            msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            raise SystemExit("O Estúdio já está rodando neste computador.")
        completed = set()
        for cmd in (["yt-dlp", "-U"], ["winget", "upgrade", "--id", "yt-dlp.yt-dlp", "--silent"]):
            try:
                run(cmd)
                break
            except Exception:
                pass
        threading.Thread(target=heartbeat, args=(queue,), daemon=True).start()
        print("Samuka Estúdio conectado. Deixe esta janela aberta.", flush=True)
        while True:
            try:
                cycle(queue, completed)
            except Exception as exc:
                print("Falha ao consultar o Drive:", exc, flush=True)
            try:
                studio_cycle()
            except Exception as exc:
                print("Falha na fila YouTube Studio:", exc, flush=True)
            time.sleep(15)


if __name__ == "__main__":
    main()
