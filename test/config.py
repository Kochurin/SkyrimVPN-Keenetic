"""Проверяет связи внутри конфига Mihomo. Сам движок проверяет его командой xkeen -mtest"""
import sys, yaml
c = yaml.safe_load(open(sys.argv[1], encoding='utf-8'))
groups = {g['name'] for g in c['proxy-groups']}
for g in c['proxy-groups']:
    assert set(g['use']) <= set(c['proxy-providers']), g
    assert set(g.get('proxies', [])) <= groups | {'DIRECT'}, g
for r in c['rules']:
    p = r.split(',')
    assert (p[1] if p[0] == 'MATCH' else p[2]) in groups | {'DIRECT'}, r
    if p[0] == 'RULE-SET': assert p[1] in c['rule-providers'], r
assert c['rules'][-1].startswith('MATCH'), 'последнее правило'
assert c['external-controller'].startswith('127.0.0.1'), 'управление только с роутера'
assert all(isinstance(v, list) for v in c['proxy-providers']['skyrim']['header'].values())
assert c['find-process-mode'] == 'off'
