#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")"
cluster=craftech

kube() {
    kubectl --context "kind-$cluster" --namespace craftech "$@"
}

pod_template() {
    kube get "deployment/$1" --ignore-not-found -o jsonpath='{.spec.template}'
}

check_route() {
    local method=$1 path=$2 status
    status=$(curl --silent --show-error --fail --noproxy '*' --max-time 5 \
        --retry 15 --retry-all-errors --retry-delay 1 --output /dev/null \
        --write-out '%{http_code}' --request "$method" "http://localhost$path")
    echo "$method $path -> HTTP $status"
    [[ "$status" == 200 ]]
}

clusters=$(kind get clusters)
if grep -Fxq "$cluster" <<< "$clusters"; then
    echo "Reutilizando el cluster $cluster."
    kind export kubeconfig --name "$cluster"
else
    kind create cluster --name "$cluster" --config kind-config.yaml --wait 180s
fi

# Traefik usa una cuenta de servicio y permisos limitados a este namespace.
kube apply -f namespace.yaml
kube apply -k traefik/
kube rollout status deployment/traefik --timeout=180s

docker build -t craftech-backend:local ../backend
docker build -t craftech-frontend:local ../frontend
kind load docker-image --name "$cluster" craftech-backend:local craftech-frontend:local

kube apply -k postgres/
kube apply -f backend/configmap.yaml -f backend/secret.yaml
kube rollout status deployment/postgres --timeout=180s

# La plantilla del Job es inmutable. Recrearlo permite migrar en cada despliegue.
kube delete job migrate-job --ignore-not-found --cascade=foreground
kube apply -f backend/migrate-job.yaml
if ! kube wait --for=condition=complete job/migrate-job --timeout=200s; then
    kube logs job/migrate-job --all-containers
    exit 1
fi

declare -A previous
for app in backend frontend; do
    previous[$app]=$(pod_template "$app")
done
kube apply -k .
for app in backend frontend; do
    # Las etiquetas :local se reutilizan. Evitar un segundo rollout si apply ya lo inició.
    if [[ "${previous[$app]}" == "$(pod_template "$app")" ]]; then
        kube rollout restart "deployment/$app"
    fi
    kube rollout status "deployment/$app" --timeout=180s
done

# Esperar a que Traefik publique las dos rutas.
check_route GET /
check_route GET /app/dashboard/default
check_route OPTIONS /api/users/login
echo "Aplicación disponible en http://localhost"
