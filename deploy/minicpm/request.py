"""Bounded stdin bridge to local vLLM. Receives media bytes, never remote URLs."""
import base64
import json
import sys
import urllib.error
import urllib.request
from pathlib import Path

raw = sys.stdin.buffer.read(10_000_001)
if len(raw) > 10_000_000:
    sys.exit("Input too large")
data = json.loads(raw)
parts = []
for field, kind, mime in [('image', 'image_url', 'image/jpeg'), ('audio', 'audio_url', 'audio/wav')]:
    if field in data:
        value = data[field]
        media = base64.b64decode(value, validate=True)
        if field == 'image' and media.startswith(b'\x89PNG'):
            mime = 'image/png'
        parts.append({'type': kind, kind: {'url': f'data:{mime};base64,{value}'}})
if not parts or not isinstance(data.get('prompt'), str) or not 0 < len(data['prompt']) <= 4000:
    sys.exit('Expected a prompt and a JPEG/PNG or WAV')
parts.append({'type':'text','text':data['prompt']})
payload = json.dumps({'model':'minicpm-o-4.5','messages':[{'role':'user','content':parts}],
                      'temperature':0,'max_tokens':256,'chat_template_kwargs':{'enable_thinking':False}}).encode()
token = Path(__file__).with_name("token").read_text().strip()
request = urllib.request.Request("http://127.0.0.1:19455/v1/chat/completions", data=payload,
    headers={"Content-Type": "application/json", "Authorization": "Bearer " + token})
try:
    with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(request, timeout=90) as response:
        msg = json.load(response)['choices'][0]['message']['content']
        if not msg:
            sys.exit('Empty MiniCPM result')
        print(json.dumps({'text': msg}, ensure_ascii=False))
except urllib.error.HTTPError as exc:
    sys.exit(f"MiniCPM {exc.code}")
except urllib.error.URLError:
    sys.exit("MiniCPM unavailable")
