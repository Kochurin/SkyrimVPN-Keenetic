#!/bin/sh
# ============================================================================
#  SkyrimVPN для Keenetic и Netcraze
#
#  1. Проверяет роутер: Entware, версию KeeneticOS, память, место.
#  2. Ставит XKeen (github.com/jameszeroX/XKeen) с движком Mihomo.
#  3. Подключает вашу подписку SkyrimVPN и выбирает быстрый сервер.
#  4. Российские сайты идут напрямую, остальное через VPN.
#
#  Прошивку не меняет. Потом: команда skyrim
# ============================================================================

VERSION="0.1.0"
BOT="t.me/SkyrimVPN_bot"
SUPPORT="t.me/SkyrimVPN_help_bot"
XKEEN_URLS="https://raw.githubusercontent.com/jameszeroX/XKeen/main/install.sh https://cdn.jsdelivr.net/gh/jameszeroX/XKeen@main/install.sh"

OPT="${SKYRIM_OPT:-/opt}"            # подменяется только в тестах
TTY="${SKYRIM_TTY:-/dev/tty}"
TMP="${SKYRIM_TMP:-/tmp}"
DIR="$OPT/etc/skyrim"                # ссылка, отпечаток, прежний конфиг
CONF="$OPT/etc/mihomo/config.yaml"
SELF="$OPT/bin/skyrim"
MARK="# SkyrimVPN: файл создаёт команда skyrim"
API="http://127.0.0.1:19090"
NEED_FREE_KB=120000
GOOD_RAM_KB=200000

if [ -t 1 ]; then R='\033[1;31m'; G='\033[1;32m'; Y='\033[1;33m'; B='\033[1;36m'; W='\033[1;37m'; N='\033[0m'
else R=''; G=''; Y=''; B=''; W=''; N=''; fi
say()  { printf "${B}▸${N} %s\n" "$*"; }
ok()   { printf "${G}✔${N} %s\n" "$*"; }
warn() { printf "${Y}!${N} %s\n" "$*"; }
err()  { printf "${R}✖ %s${N}\n" "$*"; }
die()  { err "$*"; printf "  Поддержка: %s\n" "$SUPPORT"; exit 1; }
ask()  { printf "${W}%s${N} " "$1"; read -r ANSWER <&3 || ANSWER=""; }
yes_no() { ask "$1 [y/N]:"; case "$ANSWER" in y|Y|д|Д|yes|да|Да) return 0 ;; esac; return 1; }

# ---------------------------------------------------------------- роутер
router_info() { ndmc -c 'show version' 2>/dev/null; }
router_field() { router_info | sed -n "s/^ *$1: *//p" | head -n 1 | tr -d '\r"'; }

check_router() {
	say "Проверяю роутер…"
	[ "$(id -u)" = "0" ] || die "Зайдите на роутер как root: ssh root@192.168.1.1 -p 222"
	command -v ndmc >/dev/null 2>&1 || die "Это не Keenetic и не Netcraze. Для OpenWrt есть github.com/Kochurin/SkyrimVPN-Router"
	command -v opkg >/dev/null 2>&1 && [ -d "$OPT/etc/init.d" ] || die "Не установлена среда Entware. Как поставить её на флешку, написано в инструкции, шаг 2."

	OS_VER=$(router_field release); MODEL=$(router_field model)
	local major="${OS_VER%%.*}"
	case "$major" in ''|*[!0-9]*) die "Не удалось узнать версию KeeneticOS." ;; esac
	[ "$major" -ge 4 ] || die "KeeneticOS $OS_VER слишком старая, нужна 4.0 или новее. Обновите её в настройках роутера."
	printf "  %s, KeeneticOS %s\n" "${MODEL:-Keenetic}" "$OS_VER"

	local ram free
	ram=$(awk '/MemTotal/ {print $2}' "${SKYRIM_MEMINFO:-/proc/meminfo}")
	[ "$ram" -ge "$GOOD_RAM_KB" ] || {
		warn "Памяти $((ram / 1024)) МБ. Движку VPN лучше от 256 МБ, на таком роутере он может перезапускаться."
		yes_no "Всё равно продолжить?" || exit 0
	}
	[ -f "$CONF" ] && return 0
	free=$(df -k "$OPT" | awk 'NR > 1 && $(NF-2) ~ /^[0-9]+$/ {print $(NF-2); exit}')
	[ "${free:-0}" -ge "$NEED_FREE_KB" ] || die "Мало места: свободно $((${free:-0} / 1024)) МБ, нужно от $((NEED_FREE_KB / 1024)) МБ. Поставьте Entware на флешку."
}

check_netfilter() {
	# Без этого компонента прошивки правила перехвата не создаются
	find "${SKYRIM_MODULES:-/lib/modules}" -name 'xt_TPROXY.ko' 2>/dev/null | grep -q . && return 0
	warn "Не вижу компонент «Модули ядра подсистемы Netfilter»."
	echo "  Включите его: «Управление» → «Параметры системы» → «Изменить набор компонентов»."
	echo "  Если пункта нет, сначала отметьте там «Протокол IPv6». Роутер перезагрузится."
	yes_no "Компонент точно включён, продолжить?" || exit 0
}

# ---------------------------------------------------------------- подписка
# Ссылка попадает в YAML и в curl, поэтому принимаем только обычные символы адреса
valid_url() { printf '%s' "$1" | grep -Eq '^https://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9._~/?&=%+@:,-]+$'; }

ask_url() {
	printf "\nСсылка есть в боте %s: «Подписка» → «Скопировать ссылку».\n" "$BOT"
	local try=0
	while [ $try -lt 5 ]; do
		ask "Вставьте ссылку на подписку:"
		URL=$(printf '%s' "$ANSWER" | tr -d ' \r\t')
		valid_url "$URL" && return 0
		err "Ссылка должна начинаться с https://. Скопируйте её в боте заново."
		try=$((try + 1))
	done
	die "Без ссылки продолжить нельзя."
}

# Отпечаток постоянный: роутер занимает одно место в лимите устройств даже после переустановки
hwid() {
	[ -s "$DIR/hwid" ] && { cat "$DIR/hwid"; return; }
	local mac; mac=$(cat "${SKYRIM_MAC:-/sys/class/net/eth0/address}" 2>/dev/null || cat /sys/class/net/br0/address 2>/dev/null)
	[ -n "$mac" ] || mac=$(head -c 32 /dev/urandom | md5sum)
	printf '%s-%s' "$mac" "$MODEL" | sha256sum | cut -d' ' -f1 | tee "$DIR/hwid"
}
# Только безопасные для заголовка и YAML символы
clean() { printf '%s' "$1" | tr -cd 'A-Za-z0-9 ._()-' | cut -c1-60; }

fetch_sub() { # $1 имя программы, $2 файл
	curl -fsSL -m 40 --retry 2 -A "$1" -H "x-hwid: $HWID" -H "x-device-os: KeeneticOS" \
		-H "x-ver-os: $(clean "$OS_VER")" -H "x-device-model: $(clean "$MODEL")" -o "$2" "$URL"
}

# Печатает «сколько серверов» и «сколько настоящих»: вместо серверов сервис
# может прислать строки с сообщением и адресом 0.0.0.0
count_nodes() {
	local f="$1" text="$TMP/skyrim-sub.txt"
	if grep -q '^proxies:' "$f"; then
		awk '/^proxies:/ {p=1; next} /^[^ #-]/ {p=0}
			p && /server:/ {n++; if ($0 !~ /server: *["'\'']?(0\.0\.0\.0|127\.0\.0\.1)/) r++} END {print n+0, r+0}' "$f"
		return
	fi
	if grep -q '://' "$f"; then cp "$f" "$text"
	else { tr -d '\r\n' <"$f" | tr '_-' '/+'; echo; } | base64 -d >"$text" 2>/dev/null; fi
	awk '/^(vless|vmess|trojan|ss|hysteria2|hy2|tuic):\/\// {n++; if ($0 !~ /@(0\.0\.0\.0|127\.0\.0\.1)[:]/) r++} END {print n+0, r+0}' "$text"
	rm -f "$text"
}

check_sub() {
	say "Проверяю подписку…"
	local f="$TMP/skyrim-sub.raw" ua res
	HWID=$(hwid)
	for ua in "passwall2" "mihomo/1.19.0"; do
		if ! fetch_sub "$ua" "$f"; then continue; fi
		res=$(count_nodes "$f")
		if [ "${res#* }" -gt 0 ]; then
			rm -f "$f"; UA="$ua"; ok "Серверов в подписке: ${res#* }"; return 0
		fi
		if [ "${res% *}" -gt 0 ]; then
			rm -f "$f"; err "Вместо серверов пришло сообщение от сервиса."
			echo "  Обычно это значит: подписка закончилась или заняты все места для устройств."
			echo "  Проверьте в $BOT: «Подписка» → «Настройки» → «Управление устройствами»."
			return 1
		fi
	done
	rm -f "$f"; err "Подписка не загрузилась. Проверьте ссылку и интернет на роутере."; return 1
}

# ---------------------------------------------------------------- конфиг Mihomo
write_config() {
	mkdir -p "$DIR" "${CONF%/*}"
	[ -s "$DIR/secret" ] || head -c 16 /dev/urandom | md5sum | cut -d' ' -f1 >"$DIR/secret"
	# Чужой конфиг сохраняем один раз, наш прежний не нужен
	if [ -f "$CONF" ] && ! grep -qF "$MARK" "$CONF" && [ ! -f "$DIR/config.before.yaml" ]; then
		cp "$CONF" "$DIR/config.before.yaml"; ok "Прежний конфиг сохранён: $DIR/config.before.yaml"
	fi
	cat >"$CONF.new" <<EOF
$MARK
redir-port: 5000
tproxy-port: 5001
allow-lan: true
mode: rule
ipv6: false
log-level: warning
routing-mark: 255
unified-delay: true
find-process-mode: 'off'
external-controller: 127.0.0.1:19090
secret: '$(cat "$DIR/secret")'

profile:
  store-selected: true

# Имя сайта берём из самого соединения: подменённый провайдером DNS не мешает
sniffer:
  enable: true
  override-destination: true
  sniff:
    HTTP: { ports: [80, 8080-8880] }
    TLS: { ports: [443, 8443] }
    QUIC: { ports: [443, 8443] }

# Адреса спрашиваем через VPN: провайдер не подсунет вместо сайта свою заглушку.
# Для российских сайтов и серверов VPN берём обычный DNS, он работает и без VPN
dns:
  enable: true
  ipv6: false
  nameserver: ['https://1.1.1.1/dns-query#VPN', 'https://8.8.8.8/dns-query#VPN']
  nameserver-policy:
    '+.ru,+.su,+.xn--p1ai,+.vk.com,+.userapi.com': [77.88.8.8, 77.88.8.1]
  direct-nameserver: [77.88.8.8, 77.88.8.1]
  proxy-server-nameserver: [77.88.8.8, 8.8.8.8, 1.1.1.1]

proxy-providers:
  skyrim:
    type: http
    url: '$URL'
    path: ./providers/skyrim.yaml
    interval: 14400
    # Мимо VPN: если все серверы умерли, новый список всё равно скачается
    proxy: DIRECT
    exclude-filter: '⬇|АВТО'
    header:
      User-Agent: ['$UA']
      x-hwid: ['$HWID']
      x-device-os: ['KeeneticOS']
      x-ver-os: ['$(clean "$OS_VER")']
      x-device-model: ['$(clean "$MODEL")']

proxy-groups:
  - name: VPN
    type: select
    proxies: [Быстрый]
    use: [skyrim]
  # Российские серверы не берём: через них закрытые сайты не откроются.
  # Мобильные нужны при белых списках, дома они только медленнее
  - name: Быстрый
    type: url-test
    use: [skyrim]
    exclude-filter: 'Росси|🇷🇺|Мобильн|LTE'
    url: https://www.gstatic.com/generate_204
    interval: 300
    # Проверять сразу при запуске, а не после первых обрывов
    lazy: false
    tolerance: 100

rule-providers:
  ru-ip:
    type: http
    behavior: ipcidr
    format: mrs
    interval: 604800
    path: ./rule-sets/ru-ip.mrs
    url: https://github.com/MetaCubeX/meta-rules-dat/raw/refs/heads/meta/geo/geoip/ru.mrs
    proxy: VPN

rules:
  - IP-CIDR,10.0.0.0/8,DIRECT,no-resolve
  - IP-CIDR,172.16.0.0/12,DIRECT,no-resolve
  - IP-CIDR,192.168.0.0/16,DIRECT,no-resolve
  - DOMAIN-SUFFIX,ru,DIRECT
  - DOMAIN-SUFFIX,su,DIRECT
  - DOMAIN-SUFFIX,xn--p1ai,DIRECT
  - DOMAIN-SUFFIX,vk.com,DIRECT
  - DOMAIN-SUFFIX,userapi.com,DIRECT
  - RULE-SET,ru-ip,DIRECT
  - MATCH,VPN
EOF
	chmod 600 "$CONF.new" && mv "$CONF.new" "$CONF"
	printf '%s\n' "$URL" >"$DIR/url"; chmod 600 "$DIR/url" "$DIR/secret" "$DIR/hwid"
}

# ---------------------------------------------------------------- XKeen
xkeen_ready() { [ -x "$OPT/sbin/xkeen" ] && [ -x "$OPT/sbin/mihomo" ]; }

install_xkeen() {
	if xkeen_ready; then
		command -v jq >/dev/null 2>&1 || opkg install jq >/dev/null 2>&1 || die "Не ставится пакет jq. Попробуйте: opkg update"
		ok "XKeen и Mihomo уже стоят."; return 0
	fi
	say "Ставлю XKeen и Mihomo, это несколько минут…"
	opkg update >"$TMP/skyrim-opkg.log" 2>&1 && opkg install curl tar jq ca-bundle >>"$TMP/skyrim-opkg.log" 2>&1 ||
		die "Не поставились пакеты Entware. Подробности: $TMP/skyrim-opkg.log"
	if [ -x "$OPT/sbin/xkeen" ]; then
		"$OPT/sbin/xkeen" -um auto
	else
		local u f="$TMP/xkeen-install.sh" got=0
		for u in $XKEEN_URLS; do
			curl -fsSL -m 60 -o "$f" "$u" && head -n 1 "$f" | grep -q '^#!/bin/sh' && { got=1; break; }
		done
		[ $got = 1 ] || die "GitHub недоступен с роутера, XKeen не скачался. Попробуйте позже."
		# Последняя строка их установщика открывает меню с вопросами. Меняем её на режим без вопросов
		sed -i 's#^exec /opt/sbin/xkeen -i$#exec /opt/sbin/xkeen -i auto cores=mihomo geo=off geoipset=off cron=off#' "$f"
		grep -q '^exec /opt/sbin/xkeen -i auto cores=mihomo' "$f" || die "Установщик XKeen изменился, эта версия скрипта его не понимает. Напишите в поддержку."
		(cd "$TMP" && sh "$f" --stable <&3)
		rm -f "$f"
	fi
	xkeen_ready || die "XKeen не установился, причина написана выше."
	ok "XKeen и Mihomo установлены."
}

xk() { XKEEN_FOREGROUND=1 "$OPT/sbin/xkeen" "$@"; }

start_vpn() {
	say "Проверяю настройки и запускаю VPN…"
	xk -mihomo >/dev/null 2>&1
	xk -mtest >"$TMP/skyrim-mtest.log" 2>&1 || { tail -n 5 "$TMP/skyrim-mtest.log"; return 1; }
	xk -restart || return 1
}

# ---------------------------------------------------------------- управление
api() { local p="$1"; shift; curl -fsS --noproxy '*' -m 20 -H "Authorization: Bearer $(cat "$DIR/secret")" "$@" "$API$p"; }
# Имена групп в адресе: «Быстрый» уже закодирован
FAST='%D0%91%D1%8B%D1%81%D1%82%D1%80%D1%8B%D0%B9'
now() { api "/proxies/$1" 2>/dev/null | jq -r '.now // empty'; }
delay() { api "/proxies/VPN/delay?timeout=8000&url=https%3A%2F%2Fwww.gstatic.com%2Fgenerate_204" 2>/dev/null | jq -r '.delay // empty'; }

wait_vpn() {
	local i=0 ms
	while [ $i -lt 12 ]; do
		ms=$(delay); [ -n "$ms" ] && { ok "VPN работает, ответ за $ms мс."; return 0; }
		i=$((i + 1)); sleep "${SKYRIM_SLEEP:-5}"
	done
	return 1
}

do_status() {
	local cur ms
	cur=$(now VPN)
	[ -n "$cur" ] || { warn "VPN выключен."; return 1; }
	[ "$cur" = "Быстрый" ] && cur="автовыбор, сейчас $(now "$FAST")"
	printf "  Сервер: %s\n" "$cur"
	ms=$(delay)
	if [ -n "$ms" ]; then ok "Работает, ответ за $ms мс."; else warn "Сервер не отвечает. Выберите другой: skyrim server"; return 1; fi
}

do_server() {
	local list n pick body
	list="$TMP/skyrim-list"
	api /proxies/VPN 2>/dev/null | jq -r '.all[]' >"$list" || die "VPN выключен. Включите: skyrim on"
	awk '{ printf "  %2d  %s\n", NR, ($0 == "Быстрый" ? "Быстрый (сам выбирает лучший)" : $0) }' "$list"
	n=$(wc -l <"$list"); ask "Номер сервера:"
	case "$ANSWER" in ''|*[!0-9]*) die "Нужен номер из списка." ;; esac
	[ "$ANSWER" -ge 1 ] && [ "$ANSWER" -le "$n" ] || die "Нужен номер от 1 до $n."
	pick=$(sed -n "${ANSWER}p" "$list"); rm -f "$list"
	body=$(jq -cn --arg name "$pick" '{name: $name}')
	printf '%s' "$body" | api /proxies/VPN -X PUT -H 'Content-Type: application/json' --data-binary @- >/dev/null || die "Сервер не переключился."
	ok "Выбран: $pick"
}

do_update() { api /providers/proxies/skyrim -X PUT >/dev/null && ok "Подписка обновлена."; }

do_sub() { check_router; ask_url; check_sub || exit 1; write_config; start_vpn && wait_vpn; }

do_report() { # без ссылки на подписку, ключа и отпечатка
	printf "SkyrimVPN Keenetic %s\n%s, KeeneticOS %s, %s\n" "$VERSION" "$(router_field model)" "$(router_field release)" "$(uname -m)"
	awk '/MemTotal|MemAvailable/' "${SKYRIM_MEMINFO:-/proc/meminfo}"
	"$OPT/sbin/mihomo" -v 2>/dev/null | head -n 1
	do_status
}

do_remove() {
	yes_no "Убрать SkyrimVPN с роутера?" || exit 0
	xk -stop
	if [ -f "$DIR/config.before.yaml" ]; then
		cp "$DIR/config.before.yaml" "$CONF"; ok "Вернул ваш прежний конфиг Mihomo. Запустить его: xkeen -start"
	else
		rm -f "$CONF" "${CONF%/*}/providers/skyrim.yaml" "${CONF%/*}/rule-sets/ru-ip.mrs"
	fi
	rm -f "$DIR/url" "$DIR/secret" "$DIR/hwid" "$DIR/config.before.yaml" "$SELF"; rmdir "$DIR" 2>/dev/null
	ok "SkyrimVPN убран, интернет идёт напрямую. XKeen остался, удалить его: xkeen -remove"
	echo "  Место устройства освободите в боте: «Подписка» → «Настройки» → «Управление устройствами»."
}

do_install() {
	printf "\n${W}  SkyrimVPN для Keenetic${N} v%s\n\n" "$VERSION"
	check_router; check_netfilter
	mkdir -p "$DIR"
	command -v curl >/dev/null 2>&1 || { opkg update && opkg install curl ca-bundle; } >"$TMP/skyrim-opkg.log" 2>&1 || die "Не ставится curl. Проверьте интернет на роутере."
	if [ -f "$CONF" ] && ! grep -qF "$MARK" "$CONF"; then
		warn "На роутере уже настроен Mihomo. Я сохраню его конфиг и заменю своим."
		yes_no "Продолжить?" || exit 0
	fi
	ask_url; check_sub || exit 1
	install_xkeen
	write_config
	[ "$0" -ef "$SELF" ] 2>/dev/null || { cp "$0" "$SELF" && chmod +x "$SELF"; }
	start_vpn || die "VPN не запустился. Отчёт для поддержки: skyrim report"
	if wait_vpn; then
		printf "\n${G}Готово.${N} VPN работает для всех устройств дома, российские сайты идут напрямую.\n"
	else
		warn "VPN запущен, но серверы пока не отвечают. Через минуту проверьте: skyrim status"
	fi
	echo "  Управление: skyrim    Поддержка: $SUPPORT"
	echo "  Чтобы VPN был только у части устройств, создайте в роутере политику доступа «xkeen» и добавьте их в неё, затем: skyrim on"
}

menu() {
	while :; do
		printf "\n${W}  SkyrimVPN${N}\n"; do_status
		printf "\n  1  Выбрать сервер\n  2  Обновить подписку\n  3  Сменить ссылку\n  4  Включить или перезапустить\n  5  Выключить\n  6  Отчёт для поддержки\n  7  Удалить\n  0  Выход\n"
		ask "Номер:"
		case "$ANSWER" in
			1) (do_server) ;; 2) do_update ;; 3) (do_sub) ;; 4) start_vpn ;; 5) xk -stop ;; 6) do_report ;; 7) do_remove; exit 0 ;; *) exit 0 ;;
		esac
	done
}

main() {
	exec 3<"$TTY" || exec 3</dev/null
	case "${1:-}" in
		install) do_install ;;
		status) do_status ;; server) do_server ;; update) do_update ;; sub) do_sub ;;
		on) start_vpn ;; off) xk -stop ;; report) do_report ;; remove) do_remove ;;
		'') if [ -s "$DIR/url" ]; then menu; else do_install; fi ;;
		*) echo "skyrim [status|server|update|sub|on|off|report|remove]"; exit 1 ;;
	esac
}
[ -n "${SKYRIM_LIB:-}" ] || main "$@"
