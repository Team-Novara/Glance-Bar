import http.server
import json
import os
import shutil
import signal
import subprocess
import tempfile
import threading
import time
from pathlib import Path

browser = os.environ.get('FIREFOX_BIN') or shutil.which('firefox') or shutil.which('firefox-esr')
if not browser:
    raise SystemExit('Firefox was not found')
print(subprocess.check_output([browser, '--version'], text=True).strip(), flush=True)
slots = {'a': threading.Event(), 'b': threading.Event()}
opened = {k: threading.Event() for k in slots}
class Handler(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args): pass
    def do_GET(self):
        key = self.path.removeprefix('/')
        if key.startswith('start-') and key[-1] in slots:
            k = key[-1]
            html = f'<html><body><a id="save" download href="/{k}">Save</a><script>setTimeout(()=>document.querySelector("a").click(), 400)</script></body></html>'.encode()
            self.send_response(200)
            self.send_header('Content-Type','text/html')
            self.send_header('Content-Length',str(len(html)))
            self.end_headers()
            self.wfile.write(html)
            print('Firefox opened a local test page', k, flush=True)
            return
        if key not in slots:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header('Content-Disposition', f'attachment; filename="glance-{key}.bin"')
        self.send_header('Content-Type', 'application/octet-stream')
        self.send_header('Content-Length', str(1024 * 512))
        self.end_headers()
        try:
            self.wfile.write(b'x' * 262144)
            self.wfile.flush()
            opened[key].set()
            slots[key].wait(85)
            self.wfile.write(b'y' * 262144)
        except (BrokenPipeError, ConnectionResetError):
            pass

def await_state(folder, parts, completed, timeout=65):
    last = None
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        files = [p for p in folder.iterdir() if p.is_file()]
        # Firefox can leave a zero-length final-name placeholder before promotion.
        last = (sum(p.suffix == '.part' for p in files),
                sum(p.suffix == '.bin' and p.stat().st_size == 524288 for p in files))
        if last == (parts, completed):
            print(f'Observed {parts} .part marker(s) and {completed} completed fixture(s)', flush=True)
            return
        time.sleep(.1)
    raise RuntimeError(f'Expected {(parts, completed)}, last observation {last}, requests: {[(k,v.is_set()) for k,v in opened.items()]}')

srv = http.server.ThreadingHTTPServer(('127.0.0.1', 0), Handler)
threading.Thread(target=srv.serve_forever, daemon=True).start()
with tempfile.TemporaryDirectory(prefix='glance-firefox-xdg-') as tmp:
    base = Path(tmp)
    folder = base / 'chosen-downloads'
    config = base / 'xdg-config'
    folder.mkdir()
    config.mkdir()
    (config / 'user-dirs.dirs').write_text(f'XDG_DOWNLOAD_DIR="{folder}"\n')
    cache = base / 'cache'
    data = base / 'data'
    runtime = base / 'runtime'
    for d in [cache, data, runtime]: d.mkdir(mode=0o700)
    profiles = {}
    processes = []
    try:
        for k in slots:
            profile = base / ('profile-' + k)
            profile.mkdir()
            settings = {
               'browser.download.folderList': 2,
               'browser.download.dir': str(folder),
               'browser.download.useDownloadDir': True,
               'browser.download.always_ask_before_handling_new_types': False,
               'browser.helperApps.neverAsk.saveToDisk': 'application/octet-stream',
               'browser.shell.checkDefaultBrowser': False,
               'network.proxy.type': 0,
               'browser.aboutwelcome.enabled': False,
               'dom.security.https_first': False,
               'datareporting.policy.dataSubmissionPolicyBypassNotification': True,
               'browser.startup.page': 0,
               'browser.startup.homepage_override.mstone': 'ignore',
            }
            (profile / 'user.js').write_text(''.join(f'user_pref({json.dumps(key)}, {json.dumps(value)});\n' for key,value in settings.items()))
            with (base / ('firefox-' + k + '.log')).open('wb') as log:
                proc=subprocess.Popen([browser,'--headless','--no-remote','--profile',str(profile),'-new-window',f'http://127.0.0.1:{srv.server_port}/start-{k}'],env=dict(os.environ,XDG_CONFIG_HOME=str(config),XDG_DATA_HOME=str(data),XDG_CACHE_HOME=str(cache),XDG_RUNTIME_DIR=str(runtime)),stdout=log,stderr=log,start_new_session=True)
            processes.append(proc)
        await_state(folder, 2, 0)
        slots['a'].set()
        await_state(folder, 1, 1)
        slots['b'].set()
        await_state(folder, 0, 2)
        print('PASS: two controlled local Firefox ESR downloads in the selected Linux directory.',flush=True)
    finally:
        for gate in slots.values(): gate.set()
        for proc in processes:
            if proc.poll() is None:
                os.killpg(proc.pid,signal.SIGTERM)
        for proc in processes:
            try: proc.wait(6)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid,signal.SIGKILL)
srv.shutdown()
