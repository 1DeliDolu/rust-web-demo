#!/bin/bash
# Hem Rust API hem de Next.js web uygulamasını başlatır


# Başlatılacak servisleri docker-compose ile ayağa kaldır
echo "[DB] Docker compose ile veritabanı başlatılıyor..."
docker compose -f infra/docker-compose.yml up -d

# CLI args: support --restart-port <port>
RESTART_PORTS=()
while [ "$#" -gt 0 ]; do
	case "$1" in
		--restart-port)
			RESTART_PORTS+=("$2")
			shift 2
			;;
		--restart-port=*)
			RESTART_PORTS+=("${1#*=}")
			shift
			;;
		restart-3001)
			RESTART_PORTS+=("3001")
			shift
			;;
		--help|-h)
			echo "Usage: $0 [--restart-port <port>]"
			exit 0
			;;
		*)
			# unknown, ignore
			shift
			;;
	esac
done

# Veritabanı portu (host tarafında) - proje docker ayarına göre 3307 olarak maplenmiş
DB_HOST=localhost
DB_PORT=3307
DB_USER=app
DB_PASS=app

echo "[DB] MySQL servisinin hazır olmasını bekliyorum: $DB_HOST:$DB_PORT"
MAX_RETRIES=30
RETRY=0

# Portable port check: try /dev/tcp (bash), then nc, then ss
check_port() {
	HOST="$1"
	PORT="$2"

	# try bash's /dev/tcp (fast when using bash)
	if bash -c "</dev/tcp/$HOST/$PORT" >/dev/null 2>&1; then
		return 0
	fi

	# try nc if available
	if command -v nc >/dev/null 2>&1; then
		nc -z "$HOST" "$PORT" >/dev/null 2>&1 && return 0 || return 1
	fi

	# try ss as last resort
	if command -v ss >/dev/null 2>&1; then
		ss -ltn "sport = :$PORT" >/dev/null 2>&1 && return 0 || return 1
	fi

	return 1
}

# Kill processes listening on a TCP port using ss or lsof (safe, reports actions)
kill_port() {
	PORT="$1"
	echo "[CTL] Attempting to stop processes listening on port $PORT..."
	PIDS=""
	if command -v ss >/dev/null 2>&1; then
		# ss output contains pid=###, capture those
		PIDS=$(ss -ltnp 2>/dev/null | awk -vP="$PORT" '$4 ~ ":"P"$" { if(match($0, /pid=[0-9]+/)) { pid=substr($0, RSTART+4, RLENGTH-4); print pid } }' | sort -u)
	elif command -v lsof >/dev/null 2>&1; then
		PIDS=$(lsof -t -i tcp:"$PORT" 2>/dev/null || true)
	else
		echo "[CTL] Neither ss nor lsof available; cannot detect processes for port $PORT"
		return 1
	fi

	if [ -z "$PIDS" ]; then
		echo "[CTL] No processes found listening on port $PORT"
		return 0
	fi

	for pid in $PIDS; do
		if [ -n "$pid" ]; then
			echo "[CTL] Killing PID $pid (port $PORT)"
			kill "$pid" 2>/dev/null || kill -9 "$pid" 2>/dev/null || true
		fi
	done

	# small grace period
	sleep 1
	return 0
}

until check_port "$DB_HOST" "$DB_PORT"; do
	RETRY=$((RETRY+1))
	if [ $RETRY -ge $MAX_RETRIES ]; then
		echo "[DB] MySQL portu $DB_HOST:$DB_PORT açılmadı, çıkılıyor."
		exit 1
	fi
	echo "[DB] Bekleniyor... ($RETRY/$MAX_RETRIES)"
	sleep 2
done
echo "[DB] MySQL portu hazır."

# API (Rust)
API_PORT=3001
is_port_open() {
	HOST=localhost
	PORT=$1
	check_port "$HOST" "$PORT"
	return $?
}

# Track child PIDs we start so we only wait on those
CHILD_PIDS=()


if is_port_open $API_PORT; then
	echo "[API] Port $API_PORT zaten kullanımda."
	# If user requested restart for this port, kill processes and start fresh
	if printf '%s\n' "${RESTART_PORTS[@]}" | grep -xq "$API_PORT"; then
		kill_port "$API_PORT"
		# after killing, wait a moment and re-check
		sleep 1
		if is_port_open $API_PORT; then
			echo "[API] Port $API_PORT hala kullanımda, atlıyorum."
		else
			cd apps/api
			echo "[API] cargo run başlatılıyor (restart)..."
			cargo run &
			API_PID=$!
			CHILD_PIDS+=("$API_PID")
			cd ../..
		fi
	else
		echo "[API] Yeni bir API başlatılmayacak."
		# try to find PID
		API_PID=$(pgrep -a shop-api | awk '{print $1}' | head -n1 || true)
		if [ -n "$API_PID" ]; then
			echo "[API] Bulunan PID: $API_PID"
		fi
	fi
    
else
	cd apps/api
	echo "[API] cargo run başlatılıyor..."
	cargo run &
	API_PID=$!
	CHILD_PIDS+=("$API_PID")
	cd ../..
fi

# Web (Next.js)
# Next.js dev server listens on 3000 by default
WEB_PORT=3000
if is_port_open $WEB_PORT; then
	echo "[Web] Port $WEB_PORT zaten kullanımda."
	if printf '%s\n' "${RESTART_PORTS[@]}" | grep -xq "$WEB_PORT"; then
		kill_port "$WEB_PORT"
		sleep 1
		if is_port_open $WEB_PORT; then
			echo "[Web] Port $WEB_PORT hala kullanımda, atlıyorum."
		else
			cd apps/web
			echo "[Web] npm run dev başlatılıyor (restart)..."
			npm run dev &
			WEB_PID=$!
			CHILD_PIDS+=("$WEB_PID")
			cd ../..
		fi
	else
		WEB_PID=$(pgrep -f "next dev" | head -n1 || true)
		if [ -n "$WEB_PID" ]; then
			echo "[Web] Bulunan PID: $WEB_PID"
		fi
	fi
else
	cd apps/web
	echo "[Web] npm run dev başlatılıyor..."
	npm run dev &
	WEB_PID=$!
	CHILD_PIDS+=("$WEB_PID")
	cd ../..
fi

# PID'leri göster

echo "API PID: $API_PID"
echo "Web PID: $WEB_PID"

echo "Çıkmak için Ctrl+C yapabilirsiniz."

# Arka planda çalışan işlemleri bekle
if [ ${#CHILD_PIDS[@]} -gt 0 ]; then
	echo "Waiting for child processes started by this script: ${CHILD_PIDS[*]}"
	wait "${CHILD_PIDS[@]}"
else
	echo "No child processes started by this script to wait for. Exiting."
fi
