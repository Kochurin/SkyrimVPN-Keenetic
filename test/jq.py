"""Замена jq для теста: только те запросы, что есть в keenetic.sh"""
import json, sys
sys.stdout.reconfigure(encoding='utf-8', newline='\n')
a = sys.argv[1:]
if '--arg' in a:
    print(json.dumps({'name': a[a.index('--arg') + 2]}, ensure_ascii=False)); sys.exit()
raw = sys.stdin.buffer.read().decode('utf-8')
if raw.strip():
    d = json.loads(raw); q = a[-1]
    if q == '.all[]': print('\n'.join(d['all']))
    else:
        v = d.get(q.split()[0][1:])
        if v is not None: print(v)
