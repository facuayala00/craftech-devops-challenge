#!/usr/bin/env bash
set -euo pipefail

# Al borrar el cluster también se eliminan los datos del volumen local de Postgres.
kind delete cluster --name craftech
