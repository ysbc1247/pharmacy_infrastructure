#!/usr/bin/env python3
"""Exercise the real pinned gateway without host ports or application data."""
import json
from pathlib import Path
import subprocess
import time
import uuid

ROOT = Path(__file__).resolve().parents[3]
GATEWAY_IMAGE = "nginxinc/nginx-unprivileged@sha256:3af0c10d960cc2502427fe1219c52989d309e7d65596869c60a34fd2fa2406f0"
INIT_IMAGE = "public.ecr.aws/amazonlinux/amazonlinux@sha256:97daa826f6597bd39ab9dee373290b6ce8220f1686fce5e83b51294a45f7484d"
SERVER = r'''
from http.server import BaseHTTPRequestHandler,ThreadingHTTPServer
import json,threading,time
class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass
    def do_GET(self):
        body=self.rfile.read(int(self.headers.get('Content-Length','0')))
        result=json.dumps({'port':self.server.server_port,'path':self.path,'method':self.command,
          'body':body.hex(),'authorization':self.headers.get('Authorization'),
          'contentType':self.headers.get('Content-Type'),'selector':self.headers.get('X-Pharmnote-Runtime')}).encode()
        self.send_response(503 if self.path=='/failure' else 200)
        self.send_header('Content-Type','application/json');self.send_header('Content-Length',str(len(result)))
        self.end_headers();self.wfile.write(result)
    do_POST=do_GET
for port in (8081,8082):
    threading.Thread(target=ThreadingHTTPServer(('127.0.0.1',port),Handler).serve_forever,daemon=True).start()
while True: time.sleep(1)
'''
CLIENT = r'''
import http.client,json
def request(selector,path='/api/v1/example?a=1%202',method='GET',body=None):
    connection=http.client.HTTPConnection('127.0.0.1',8080,timeout=5)
    headers={'Authorization':'Bearer synthetic','Content-Type':'application/octet-stream'}
    if selector is not None: headers['X-Pharmnote-Runtime']=selector
    connection.request(method,path,body=body,headers=headers)
    response=connection.getresponse();data=response.read();status=response.status;connection.close()
    return status,data
for selector,port in [('main',8081),('uat',8082)]:
    status,data=request(selector);data=json.loads(data)
    assert status==200 and data['port']==port and data['path']=='/api/v1/example?a=1%202',data
    assert data['authorization']=='Bearer synthetic' and data['selector'] is None,data
payload=bytes(range(256))*4
status,data=request('uat',method='POST',body=payload);data=json.loads(data)
assert status==200 and data['body']==payload.hex() and data['method']=='POST',data
assert data['contentType']=='application/octet-stream',data
for selector in (None,'unknown','uat, main'):
    assert request(selector)[0]==421,selector
assert request('uat','/failure')[0]==503
assert request('main')[0]==200
print('Gateway: main/UAT separation, query/body/auth fidelity, unknown-selector rejection and no error fallback passed')
'''


def main():
    suffix = uuid.uuid4().hex[:10]
    names = [f"uat-gateway-upstream-{suffix}", f"uat-gateway-{suffix}", f"uat-gateway-init-{suffix}"]
    volume = f"uat-gateway-tmp-{suffix}"
    def docker(*args, check=True):
        return subprocess.run(["docker", *args], check=check, text=True, capture_output=True)
    try:
        docker("volume", "create", volume)
        # Reproduce Fargate's root-owned 0755 empty volume, not Docker's copy of
        # the image's permissive /tmp directory. The reviewed init must fix it.
        docker("run", "--rm", "--name", names[2], "--read-only", "--user", "0:0",
               "--memory", "16m", "--mount", f"type=volume,source={volume},destination=/gateway-tmp",
               "--entrypoint", "/bin/sh", INIT_IMAGE, "-ec",
               'test "$(stat -c %u:%g:%a /gateway-tmp)" = "0:0:755"; chown 101:101 /gateway-tmp; chmod 700 /gateway-tmp')
        docker("run", "--detach", "--name", names[0], "--entrypoint", "python", "pharmnote-uat-operator:test", "-c", SERVER)
        docker("run", "--detach", "--name", names[1], "--network", f"container:{names[0]}",
               "--read-only", "--memory", "32m", "--memory-swap", "32m", "--user", "101:101",
               "--mount", f"type=volume,source={volume},destination=/tmp", "--env", "NGINX_CONFIG=" + (ROOT / "environments/prototype/shared-gateway.conf").read_text(),
               "--entrypoint", "/bin/sh", GATEWAY_IMAGE, "-ec",
               'printf \'%s\' "$NGINX_CONFIG" > /tmp/nginx.conf; exec nginx -c /tmp/nginx.conf -g \'daemon off;\'')
        for _ in range(30):
            if docker("exec", names[1], "wget", "-q", "-O", "-", "http://127.0.0.1:8080/gateway-health", check=False).returncode == 0:
                break
            time.sleep(1)
        result = docker("exec", names[0], "python", "-c", CLIENT, check=False)
        print(result.stdout)
        if result.returncode:
            print(result.stderr)
            print(docker("logs", names[1], check=False).stderr)
            raise RuntimeError("Gateway integration failed")
    finally:
        for name in reversed(names):
            docker("rm", "--force", "--volumes", name, check=False)
        docker("volume", "rm", volume)
        remaining = docker("ps", "-a", "--filter", f"name={suffix}", "--format", "{{.Names}}").stdout.strip()
        assert not remaining, "Task-owned gateway containers remain"


if __name__ == "__main__":
    main()
