#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Uso: $0 <staging|production> <image> <tag> [--skip-pull]" >&2
    exit 2
}

valid_tag() {
    [[ $1 != latest && $1 =~ ^[a-zA-Z0-9._-]+$ ]]
}

(( $# == 3 || $# == 4 )) || usage
[[ $# == 3 || $4 == --skip-pull ]] || usage
case "$1" in
    staging)    HOST_PORT=8081 ;;
    production) HOST_PORT=8080 ;;
    *) usage ;;
esac
[[ -n $2 && $2 != -* ]] || usage
if ! valid_tag "$3"; then
    echo "Tag inválido. Usá un tag explícito distinto de latest con letras, números, puntos, guiones o guiones bajos." >&2
    exit 2
fi

export DEPLOY_ENV="$1" IMAGE="$2" HOST_PORT
tag="$3"
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
state_dir="${DEPLOY_STATE_DIR:-$HOME/craftech-deploy}/$DEPLOY_ENV"
mkdir -p "$state_dir"
old_tag=""
if [[ -f "$state_dir/current_tag" ]]; then
    old_tag=$(<"$state_dir/current_tag")
    if ! valid_tag "$old_tag"; then
        echo "El archivo $state_dir/current_tag contiene un tag inválido." >&2
        exit 1
    fi
fi

compose() {
    docker compose -p "craftech-nginx-$DEPLOY_ENV" -f "$SCRIPT_DIR/docker-compose.yml" "$@"
}

verify() {
    local container_id health deadline=$((SECONDS + 45))
    local url="http://127.0.0.1:$HOST_PORT"
    container_id=$(compose ps -aq nginx) || return 1
    [[ -n $container_id ]] || return 1

    while (( SECONDS < deadline )); do
        health=$(docker inspect -f '{{.State.Health.Status}}' "$container_id") || return 1
        case "$health" in
            healthy)
                echo "Contenedor healthy. Verificando $url/healthz y $url/..."
                curl -fsS --max-time 5 -o /dev/null "$url/healthz" || return 1
                curl -fsS --max-time 5 -o /dev/null "$url/" || return 1
                return 0
                ;;
            unhealthy) break ;;
        esac
        sleep 1
    done
    echo "El contenedor de $DEPLOY_ENV no alcanzó el estado healthy." >&2
    return 1
}

deploy() {
    export IMAGE_TAG="$1"
    echo "Desplegando $IMAGE:$IMAGE_TAG en $DEPLOY_ENV..."
    compose up -d --force-recreate --remove-orphans "${pull_args[@]}" || return 1
    verify
}

pull_args=()
if [[ ${4:-} == --skip-pull ]]; then
    pull_args=(--pull never)
else
    docker pull "$IMAGE:$tag"
fi

if deploy "$tag"; then
    if [[ -n $old_tag && $old_tag != "$tag" ]]; then
        printf '%s\n' "$old_tag" > "$state_dir/previous_tag"
    fi
    printf '%s\n' "$tag" > "$state_dir/current_tag"
    echo "Despliegue verificado en $DEPLOY_ENV ($tag)."
    exit 0
fi

echo "Falló el despliegue de $tag en $DEPLOY_ENV." >&2
if [[ -z $old_tag ]]; then
    echo "Primer despliegue sin versión previa para rollback. Limpiando el ambiente." >&2
    compose down --remove-orphans
elif [[ $old_tag == "$tag" ]]; then
    echo "No hay una versión previa distinta para rollback ($tag)." >&2
elif deploy "$old_tag"; then
    echo "Rollback automático verificado. Se restauró $old_tag en $DEPLOY_ENV." >&2
else
    echo "También falló el rollback automático a $old_tag en $DEPLOY_ENV." >&2
fi
exit 1
