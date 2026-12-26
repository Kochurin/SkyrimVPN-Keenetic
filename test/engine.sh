#!/bin/sh
# Конфиг на настоящем Mihomo: sh test/engine.sh путь/к/mihomo
# Слушает только 127.0.0.1, VPN и прокси в системе не включает. Вместо серверов VPN выход в обычный интернет
MI=$1; [ -x "$MI" ] || { echo "Нужен путь к mihomo"; exit 1; }
cd "$(dirname "$0")/.." || exit 1
win() { cygpath -m "$1" 2>/dev/null || echo "$1"; }
T=$PWD/test/tmp-engine; rm -rf "$T"; mkdir -p "$T/opt/etc/skyrim" "$T/web" "$T/bin"; M=$T/opt/etc/mihomo
echo 0123abcd >"$T/opt/etc/skyrim/hwid"
cat >"$T/gen.sh" <<'X'
SKYRIM_LIB=1; . ./keenetic.sh
URL='https://sub.example.org/api/sub/AbC_12-3'; UA=passwall2; HWID=0123abcd; OS_VER=4.3.6; MODEL='Giga (KN-1011)'
write_config
X
SKYRIM_OPT=$T/opt dash "$T/gen.sh"
bad=0; is() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; bad=1; fi; }
is "движок принимает конфиг" '"$MI" -t -d "$(win "$M")" -f "$(win "$M/config.yaml")" >"$T/t.log" 2>&1'
python - "$(win "$T")" <<'X'
import sys, base64, urllib.parse as u
t = sys.argv[1]; key = 'jNXHt1yRo0vDuchQlIP6Z0ZvjT3KtzVI-T4E7RoLJS0'
v = 'vless://11111111-1111-1111-1111-111111111111@127.0.0.1:9?type=%s&security=reality&pbk=' + key + '&sid=ab&sni=a.com&fp=chrome&encryption=none#'
L = [(v % n) + u.quote(x) for n, x in (('tcp', 'Быстрый | АВТО'), ('tcp', '⬇️ Если не работает ⬇️'), ('grpc', 'Финляндия gRPC'), ('tcp', 'Россия, Москва'), ('tcp', 'Мобильный #1'), ('tcp', 'LTE Швейцария #1'), ('xhttp', 'Италия xhttp'))]
L += ['hysteria2://pw@127.0.0.1:9?sni=a.com#' + u.quote('Эстония Hysteria2'), 'socks5://127.0.0.1:17900#' + u.quote('⚡️ Польша')]
open(t + '/web/sub', 'wb').write(base64.b64encode('\n'.join(L).encode()))
s = open(t + '/opt/etc/mihomo/config.yaml', encoding='utf-8').read()
s = s.replace('https://sub.example.org/api/sub/AbC_12-3', 'http://127.0.0.1:18099/sub').replace('log-level: warning', 'log-level: info')
s = s.replace('redir-port: 5000\ntproxy-port: 5001\nallow-lan: true', 'mixed-port: 17890\nbind-address: 127.0.0.1\nallow-lan: false')
open(t + '/live.yaml', 'w', encoding='utf-8', newline='\n').write(s)
X
# «Живой сервер VPN»: отдельный процесс, выпускает в обычный интернет
mkdir -p "$T/exit"; printf 'mixed-port: 17900\nbind-address: 127.0.0.1\nallow-lan: false\nmode: direct\ndns: {enable: true, ipv6: false, nameserver: [77.88.8.8, 8.8.8.8]}\n' >"$T/exit/config.yaml"
server_on() { "$MI" -d "$(win "$T/exit")" >>"$T/exit.log" 2>&1 & X=$!; }
server_on; sleep 1
python -m http.server 18099 --bind 127.0.0.1 -d "$(win "$T/web")" >"$T/web.log" 2>&1 & W=$!
"$MI" -d "$(win "$M")" -f "$(win "$T/live.yaml")" >"$T/run.log" 2>&1 & E=$!
trap 'kill $E $W $X 2>/dev/null' EXIT
i=0; while [ $i -lt 20 ] && ! grep -q 'gstatic.com:443' "$T/exit.log" 2>/dev/null; do sleep 1; i=$((i + 1)); done; sleep 3
printf '#!/bin/sh\nexec python "%s/test/jq.py" "$@"\n' "$PWD" >"$T/bin/jq"; chmod +x "$T/bin/jq"
sk() { printf "$1" >"$T/tty"; shift; PATH="$T/bin:$PATH" SKYRIM_OPT=$T/opt SKYRIM_TTY=$T/tty SKYRIM_TMP=$T dash keenetic.sh "$@" >"$T/out" 2>&1; }
KEY=$(cat "$T/opt/etc/skyrim/secret")
curl -s --noproxy '*' -H "Authorization: Bearer $KEY" http://127.0.0.1:19090/proxies | python -c "
import json, sys
d = json.loads(sys.stdin.buffer.read())['proxies']
a, f = d['VPN']['all'], d['Быстрый']['all']
assert len(a) == 8 and not any('АВТО' in x or '⬇' in x for x in a), a
assert sorted(f) == sorted(['⚡️ Польша', 'Финляндия gRPC', 'Италия xhttp', 'Эстония Hysteria2']), f" 2>"$T/groups"
is "все виды ссылок прочитаны, лишнее отсеяно, автовыбор без России и LTE" '[ ! -s "$T/groups" ]'
i=0; while [ $i -lt 15 ]; do sk '' status && break; i=$((i + 1)); sleep 1; done   # skyrim после установки ждёт так же
is "автовыбор нашёл живой сервер" 'grep -q "сейчас ⚡️ Польша" "$T/out" && grep -q "Работает" "$T/out"'
for x in ya.ru:ya vk.com:vk www.example.com:ex dzen.ru:dz www.kaspersky.com:kas; do
	(curl -s -o /dev/null -m 15 -w '%{http_code}' -x http://127.0.0.1:17890 "https://${x%:*}" >"$T/${x#*:}") & P="$P $!"; done; wait $P
is "ya.ru напрямую и открывается" '! grep -q 000 "$T/ya" && grep -q "ya.ru:443 match DomainSuffix(ru) using DIRECT" "$T/run.log"'
is "vk.com напрямую и открывается" '! grep -q 000 "$T/vk" && grep -q "vk.com:443 match DomainSuffix(vk.com) using DIRECT" "$T/run.log"'
is "зарубежный сайт через VPN" '! grep -q 000 "$T/ex" && grep -q "www.example.com:443 match Match using VPN" "$T/run.log"'
i=0; while [ $i -lt 40 ] && [ ! -s "$M/rule-sets/ru-ip.mrs" ]; do sleep 1; i=$((i + 1)); done   # после неудачи движок повторяет сам
is "список российских IP скачан через VPN" '[ -s "$M/rule-sets/ru-ip.mrs" ]'
sk '2\n' server; is "выбор сервера с эмодзи в имени" 'grep -q "Выбран" "$T/out"'
n=$(grep -c '/sub' "$T/web.log"); sk '' update; is "обновление подписки" 'grep -q "Подписка обновлена" "$T/out" && [ $(grep -c /sub "$T/web.log") -gt $n ]'
D=$(python -c "import urllib.parse as u; print(u.quote('Россия, Москва'))")
printf '{"name":"Россия, Москва"}' | curl -s --noproxy '*' -X PUT -H "Authorization: Bearer $KEY" --data-binary @- http://127.0.0.1:19090/proxies/VPN
sk '' status; is "мёртвый сервер виден" 'grep -q "не отвечает" "$T/out"'
n=$(grep -c '/sub' "$T/web.log"); sk '' update; is "подписка обновляется и при мёртвом VPN" '[ $(grep -c /sub "$T/web.log") -gt $n ]'
kill $X; sleep 1; printf '{"name":"Быстрый"}' | curl -s --noproxy '*' -X PUT -H "Authorization: Bearer $KEY" --data-binary @- http://127.0.0.1:19090/proxies/VPN
curl -s -o /dev/null -m 4 -x http://127.0.0.1:17890 https://www.example.com
server_on; i=0; back=0
while [ $i -lt 20 ]; do
	[ "$(curl -s -o /dev/null -m 4 -w '%{http_code}' -x http://127.0.0.1:17890 https://www.example.com)" = 200 ] && { back=1; break; }
	i=$((i + 1)); sleep 1
done
is "сервер пропал и вернулся: VPN ожил сам" '[ $back = 1 ]'
is "без ключа управление закрыто" '[ "$(curl -s -o /dev/null -w "%{http_code}" --noproxy "*" http://127.0.0.1:19090/proxies)" = 401 ]'
grep -E "kaspersky|dzen" "$T/run.log" | grep match | head -2 | sed 's/.*msg=/      /'
[ $bad = 0 ] && echo "ДВИЖОК: ВСЁ ПРОШЛО" || { echo "ЕСТЬ ОШИБКИ"; cat "$T/groups"; grep -E 'warning|error' "$T/run.log" | tail -12 | cut -c1-260; exit 1; }
