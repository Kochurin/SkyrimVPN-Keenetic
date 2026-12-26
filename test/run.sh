#!/bin/sh
# Поддельный роутер: sh test/run.sh. Настоящий роутер и сеть не нужны
cd "$(dirname "$0")/.." || exit 1
SRC=$PWD; BASE=$PWD/test/tmp; rm -rf "$BASE"; mkdir -p "$BASE"

mk() { # новый роутер в папке $1
	D=$BASE/$1; mkdir -p "$D/opt/bin" "$D/opt/sbin" "$D/opt/etc/init.d" "$D/opt/etc/mihomo" "$D/tmp" "$D/bin" "$D/mod"
	touch "$D/mod/xt_TPROXY.ko"; echo "MemTotal: 512000 kB" >"$D/mem"; echo "50:ff:20:00:00:01" >"$D/mac"
	echo 4.3.6 >"$D/ver"; cat test/sub-links.txt >"$D/sub"; : >"$D/log"
	cat >"$D/bin/id" <<'X'
#!/bin/sh
echo 0
X
	cat >"$D/bin/ndmc" <<X
#!/bin/sh
printf '\n          release: %s\n            model: Giga (KN-1011)\n' "\$(cat $D/ver)"
X
	cat >"$D/bin/opkg" <<X
#!/bin/sh
echo "opkg \$*" >>$D/log
X
	cat >"$D/bin/df" <<'X'
#!/bin/sh
printf 'Filesystem 1K-blocks Used Available Use%% Mounted\n/dev/sda1 4000000 1000 3000000 1%% /opt\n'
X
	cat >"$D/bin/curl" <<X
#!/bin/sh
echo "curl \$*" >>$D/log
out=""; prev=""; for a in "\$@"; do [ "\$prev" = "-o" ] && out="\$a"; prev="\$a"; done
case "\$*" in
	*jameszeroX*) cat $SRC/test/xkeen-tail.sh >"\$out" ;;
	*sub.example*) cat $D/sub >"\$out" ;;
	*delay*) echo '{"delay":87}' ;;
	*PUT*) : ;;
	*%D0*) echo '{"now":"⚡️ Польша"}' ;;
	*proxies/VPN*) echo '{"now":"Быстрый","all":["Быстрый","⚡️ Польша","Италия"]}' ;;
	*) exit 22 ;;
esac
X
	cat >"$D/bin/jq" <<X
#!/bin/sh
exec python "$SRC/test/jq.py" "\$@"
X
	cat >"$D/xkeen" <<X
#!/bin/sh
echo "xkeen \$*" >>$D/log
[ "\$1" = "-mtest" ] && [ -f $D/badconf ] && exit 1
exit 0
X
	chmod +x "$D"/bin/* "$D/xkeen"
}
go() { # $1 папка, $2 ответы, дальше команда
	D=$BASE/$1; printf "$2" >"$D/tty"; shift 2
	PATH="$D/bin:$PATH" SKYRIM_OPT="$D/opt" SKYRIM_TTY="$D/tty" SKYRIM_TMP="$D/tmp" SKYRIM_MEMINFO="$D/mem" SKYRIM_MAC="$D/mac" SKYRIM_MODULES="$D/mod" SKYRIM_SLEEP=0 FAKE="$D" \
		dash "$SRC/keenetic.sh" "$@" >"$D/out" 2>&1; echo $? >"$D/code"
}
is() { if eval "$2"; then echo "ok    $1"; else echo "FAIL  $1"; sed 's/^/      /' "$D/out" | tail -n 12; fi; }
U='https://sub.example.org/api/sub/AbC_12-3'

t_install() { mk a; go a "мусор\n$U\n" install
	C=$D/opt/etc/mihomo/config.yaml
	is "чистая установка" '[ $(cat $D/code) = 0 ] && grep -q "Готово" $D/out'
	is "XKeen без вопросов, только Mihomo" 'grep -q "xkeen -i auto cores=mihomo geo=off geoipset=off cron=off" $D/log'
	is "ссылка в конфиге" 'grep -qF "$U" $C'
	is "роутер занимает одно место: отпечаток один" '[ $(cat $D/opt/etc/skyrim/hwid | wc -c) = 65 ] && grep -q "$(cat $D/opt/etc/skyrim/hwid)" $C && grep "sub.example" $D/log | grep -q "x-hwid: $(cat $D/opt/etc/skyrim/hwid)"'
	is "конфиг читается как YAML" 'python test/config.py $C'
	go a "" status; is "статус" 'grep -q "сейчас ⚡️ Польша" $D/out && grep -q "87 мс" $D/out'
	go a "3\n" server; is "выбор сервера" 'grep -q "Выбран: Италия" $D/out'
	go a "9\n" server; is "неверный номер" '[ $(cat $D/code) = 1 ]'
	go a "" report; is "в отчёте нет секретов" '! grep -q -e sub.example -e "$(cat $D/opt/etc/skyrim/hwid)" -e "$(cat $D/opt/etc/skyrim/secret)" $D/out'
	H=$(cat $D/opt/etc/skyrim/hwid); go a "$U\n" sub; is "смена ссылки не меняет отпечаток" '[ "$H" = "$(cat $D/opt/etc/skyrim/hwid)" ]'
	go a "y\n" remove; is "удаление" '[ ! -e $C ] && [ ! -e $D/opt/etc/skyrim ] && [ ! -e $D/opt/bin/skyrim ] && grep -q "xkeen -stop" $D/log'; }
t_keep() { mk b; cp "$D/xkeen" "$D/opt/sbin/xkeen"; cp "$D/xkeen" "$D/opt/sbin/mihomo"; echo "mine: 1" >"$D/opt/etc/mihomo/config.yaml"
	go b "n\n" install; is "отказ не трогает чужой конфиг" 'grep -q "mine: 1" $D/opt/etc/mihomo/config.yaml'
	go b "y\n$U\n" install; is "чужой конфиг сохранён" 'grep -q "mine: 1" $D/opt/etc/skyrim/config.before.yaml'
	go b "$U\n" install; is "повторная установка не портит копию" 'grep -q "mine: 1" $D/opt/etc/skyrim/config.before.yaml'
	go b "y\n" remove; is "чужой конфиг вернулся" 'grep -q "mine: 1" $D/opt/etc/mihomo/config.yaml'; }
t_sub() { mk c; base64 <test/sub-links.txt >"$D/sub"; go c "$U\n" install; is "подписка в base64" 'grep -q "подписке: 3" $D/out'
	mk d; cat test/sub-clash.yaml >"$D/sub"; go d "$U\n" install; is "подписка в формате Clash" 'grep -q "подписке: 2" $D/out'
	mk e; echo 'vless://x@0.0.0.0:1?type=tcp#Limit' >"$D/sub"; go e "$U\n" install; is "лимит устройств: понятное сообщение, ничего не поставлено" 'grep -q "заняты все места" $D/out && ! grep -q "opkg install" $D/log'
	mk f; go f "http://a.ru/x\nhttps://a.ru/x'\''; reboot\nhttps://a.ru/\$(id)\n" install; is "опасные ссылки отклонены" '[ $(cat $D/code) = 1 ] && [ ! -e $D/opt/etc/mihomo/config.yaml ]'; }
t_bad() { mk g; echo 3.9.8 >"$D/ver"; go g "" install; is "старая прошивка" 'grep -q "слишком старая" $D/out'
	mk h; rm "$D/mod/xt_TPROXY.ko"; go h "n\n" install; is "нет компонента Netfilter" 'grep -q "Netfilter" $D/out && ! grep -q "curl" $D/log'
	mk i; echo "MemTotal: 120000 kB" >"$D/mem"; go i "n\n" install; is "мало памяти" 'grep -q "117 МБ" $D/out && [ ! -s $D/log ]'
	mk j; touch "$D/badconf"; go j "$U\n" install; is "движок не принял конфиг: установка не врёт" '[ $(cat $D/code) = 1 ] && ! grep -q "Готово" $D/out'; }

for t in t_install t_keep t_sub t_bad; do ($t >"$BASE/$t.txt" 2>&1) & done; wait
cat "$BASE"/t_*.txt; echo; if grep -q FAIL "$BASE"/t_*.txt; then echo "ЕСТЬ ОШИБКИ"; exit 1; fi; echo "ВСЁ ПРОШЛО: $(cat "$BASE"/t_*.txt | grep -c '^ok')"
