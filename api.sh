#!/usr/bin/env bash
# La API de las máquinas de Tendalia: corre dentro de tu taller y la programa api.py.
# Uso, desde tu proyecto:  bash ../tendalia-fuentes/api.sh enciende | apaga | estado

AQUI="$(cd "$(dirname "$0")" && pwd)"
PUERTO=${API_PUERTO:-8000}
LLAVE=llave-de-practica # llave de práctica: abre solo esta API inventada
USO="Uso: bash ../tendalia-fuentes/api.sh enciende | apaga | estado | llave si|no | falla caida|limite|error|lenta|corte N | normal"

falla() { echo "$*" >&2; exit 1; }

# encendida solo si el número guardado sigue siendo nuestro api.py (no el de otro programa)
encendida() {
  [ -f "$AQUI/api.pid" ] &&
    tr '\0' ' ' 2>/dev/null <"/proc/$(cat "$AQUI/api.pid")/cmdline" | grep -qF "${AQUI##*/}/api.py"
}

resumen() {
  local donde="apagada" llave=no puesta=ninguna nombre numero
  encendida && donde="encendida en http://127.0.0.1:$PUERTO"
  [ -f "$AQUI/api.llave" ] && llave="si ($LLAVE)"
  if [ -f "$AQUI/api.falla" ]; then
    read -r nombre numero _ <"$AQUI/api.falla"
    puesta=$nombre
    [ "$nombre" = corte ] && puesta="corte $numero"
  fi
  echo "API $donde · llave: $llave · falla: $puesta"
}

enciende() {
  if encendida; then
    echo "Ya estaba encendida. $(resumen)"
    return
  fi
  local python=python3 pid i
  "$python" -V >/dev/null 2>&1 || python=python
  : >"$AQUI/api.salida"
  # nohup y & la dejan corriendo aunque cierres esta terminal
  API_PUERTO=$PUERTO API_LLAVE=$LLAVE PYTHONUTF8=1 nohup "$python" "$AQUI/api.py" \
    >>"$AQUI/api.salida" 2>&1 </dev/null &
  pid=$!
  echo "$pid" >"$AQUI/api.pid"
  for i in $(seq 100); do
    grep -q lista "$AQUI/api.salida" && { resumen; return; }
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  kill "$pid" 2>/dev/null
  rm -f "$AQUI/api.pid"
  falla "No pude encender la API. $(cat "$AQUI/api.salida")"
}

apaga() {
  if encendida; then
    local pid i
    pid=$(cat "$AQUI/api.pid")
    kill "$pid"
    for i in $(seq 50); do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
  fi
  rm -f "$AQUI/api.pid"
  resumen
}

# la marca (la hora exacta) avisa a api.py que la cuenta empieza de cero
pon() { # nombre, número
  echo "$1 $2 $(date +%s%N)" >"$AQUI/api.falla.tmp" && mv "$AQUI/api.falla.tmp" "$AQUI/api.falla"
  resumen
}

case "${1:-}" in
  enciende) enciende ;;
  apaga) apaga ;;
  estado) resumen ;;
  llave)
    case "${2:-}" in
      si) touch "$AQUI/api.llave" ;;
      no) rm -f "$AQUI/api.llave" ;;
      *) falla "Escribe llave si o llave no." ;;
    esac
    resumen ;;
  falla)
    case "${2:-}" in
      caida | limite | error | lenta) pon "$2" 0 ;;
      corte)
        [[ ${3:-} =~ ^[1-9][0-9]{0,5}$ ]] || falla "Di cuántas peticiones contesta antes de apagarse: falla corte 3"
        pon corte "$3" ;;
      *) falla "Esa falla no existe. Las que hay: caida, limite, error, lenta y corte N." ;;
    esac ;;
  normal) rm -f "$AQUI/api.falla"; resumen ;;
  *) falla "$USO" ;;
esac
