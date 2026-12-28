#!/usr/bin/env bash
# La caja de Tendalia: una base PostgreSQL de práctica que corre dentro de tu taller.
# Uso, desde tu proyecto:  bash ../tendalia-fuentes/caja.sh enciende | avanza AAAA-MM-DD | dia | reinicia

CONTENEDOR=tendalia-caja
PUERTO=5432
DATOS="$(cd "$(dirname "$0")" && pwd)/caja" # el estado inicial y los cambios de cada día
CLAVE_LECTURA=solo-lectura                  # contraseña de práctica

falla() { echo "$*" >&2; exit 1; }

# psql corre dentro de la base, como administrador; ahí no pide contraseña
# con -c va </dev/null: si no, se come lo que el alumno teclea mientras tanto
sql() { docker exec -i "$CONTENEDOR" psql -U postgres -v ON_ERROR_STOP=1 -qtA "$@"; }

estado() { docker inspect -f '{{.State.Status}}' "$CONTENEDOR" 2>/dev/null; }

# hasta qué día va se anota en el comentario de la tabla: así lectura no ve ninguna tabla de más
hasta() { sql -c "SELECT obj_description('ventas'::regclass)" </dev/null; }

prendida() {
  [ "$(estado)" = running ] || falla "La caja está apagada. Enciéndela con: bash ../tendalia-fuentes/caja.sh enciende"
}

# aplica un archivo .sql y anota su día en la misma transacción: o entra todo, o nada
aplica() { # archivo, día, sentencias extra
  sed "s/^COMMIT;\$/$3 COMMENT ON TABLE ventas IS '$2'; COMMIT;/" "$1" | sql >/dev/null
}

enciende() {
  local salida
  case "$(estado)" in
    running) ;;
    "")
      echo "Creando la caja. Si es la primera vez, descarga la base y puede tardar un minuto."
      # la contraseña de administrador es al azar y no se guarda: nadie la necesita
      salida=$(docker run -d --name "$CONTENEDOR" -p "127.0.0.1:$PUERTO:5432" \
        -e POSTGRES_PASSWORD="$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')" postgres:16 2>&1) || {
        docker rm -v "$CONTENEDOR" >/dev/null 2>&1
        no_arranco "$salida"
      }
      ;;
    *) salida=$(docker start "$CONTENEDOR" 2>&1) || no_arranco "$salida" ;;
  esac

  local i
  for i in $(seq 60); do
    docker exec "$CONTENEDOR" pg_isready -q -h 127.0.0.1 && break
    [ "$i" = 60 ] && falla "La base no contestó en un minuto. Mira qué dice con: docker logs $CONTENEDOR"
    sleep 1
  done

  if [ "$(sql -c "SELECT to_regclass('ventas') IS NULL" </dev/null)" = t ]; then
    local primero
    primero=$(ls "$DATOS" | sed -n 's/^publicado=\(.*\)\.csv$/\1/p' | head -n 1)
    aplica "$DATOS/estado-inicial.sql" "$primero" \
      "CREATE ROLE lectura LOGIN PASSWORD '$CLAVE_LECTURA'; GRANT SELECT ON ventas TO lectura;" ||
      falla "No pude cargar el estado inicial desde $DATOS."
  fi
  echo "Caja encendida en 127.0.0.1, puerto $PUERTO. Va en $(hasta). Usuario: lectura, contraseña: $CLAVE_LECTURA"
}

no_arranco() {
  case "$1" in
    *"port is already allocated"* | *"address already in use"*)
      falla "El puerto $PUERTO ya está ocupado por otro programa u otro contenedor. Ciérralo y vuelve a encender." ;;
    *) falla "Docker no pudo encender la caja: $1" ;;
  esac
}

avanza() {
  local dia=$1 ultimo toca
  [[ $dia =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || falla "Escribe el día así: bash ../tendalia-fuentes/caja.sh avanza 2027-02-02"
  prendida
  ultimo=$(hasta) || falla "La base no contesta. Corre enciende y vuelve a intentar."
  [[ $dia > $ultimo ]] || falla "El $dia ya está aplicado: la caja va en $ultimo. No cambié nada."
  [ -f "$DATOS/dia-$dia.sql" ] || falla "No hay cambios para el $dia. La caja va en $ultimo. No cambié nada."
  toca=$(date -d "$ultimo + 1 day" +%F)
  [ "$dia" = "$toca" ] || falla "Antes va el $toca: los días se aplican en orden. No cambié nada."
  aplica "$DATOS/dia-$dia.sql" "$dia" "" || falla "No pude aplicar el $dia. No cambié nada."
  echo "Listo: la caja va en $dia."
}

reinicia() {
  local respuesta
  echo "Esto borra la caja y la deja como el primer día. Tus archivos no se tocan."
  read -r -p "Escribe si para confirmar: " respuesta
  [ "$respuesta" = si ] || falla "No cambié nada."
  docker rm -f -v "$CONTENEDOR" >/dev/null 2>&1
  enciende
}

command -v docker >/dev/null || falla "Aquí no hay Docker. Este comando se corre dentro de tu taller."
docker info >/dev/null 2>&1 || falla "Docker está apagado o todavía arrancando. Espera un minuto; si sigue, apaga y enciende el taller."

case "${1:-}" in
  enciende) enciende ;;
  avanza) avanza "${2:-}" ;;
  dia) prendida; echo "La caja va en $(hasta)." ;;
  reinicia) reinicia ;;
  *) falla "Uso: bash ../tendalia-fuentes/caja.sh enciende | avanza AAAA-MM-DD | dia | reinicia" ;;
esac
