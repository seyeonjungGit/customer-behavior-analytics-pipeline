#!/bin/bash
set -e

NETWORK_NAME="infra_network"

if docker network inspect "$NETWORK_NAME" >/dev/null 2>&1; then
  echo "Network '$NETWORK_NAME' already exists, skipping."
else
  docker network create "$NETWORK_NAME"
  echo "Created network '$NETWORK_NAME'."
fi
