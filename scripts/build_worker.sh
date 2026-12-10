#!/bin/bash

# Exit on any error
set -e

# Get the directory containing this script
SCRIPT_DIR="$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )"
PROJECT_ROOT="$( cd "$SCRIPT_DIR/.." && pwd )"

# Change to project root directory
cd "$PROJECT_ROOT"

# Build on the latest ubuntu base image
BASE_IMAGE_ID="$("$PROJECT_ROOT/packer/server/find-latest-base.sh")"
echo "Building worker image on base: $BASE_IMAGE_ID"

cd packer/worker && packer build -var "base_image_id=$BASE_IMAGE_ID" .
