# resolve paths relative to this script, not the caller's CWD
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "source me...."

# Get latest image information
echo "Finding latest images..."
chmod +x "$SCRIPT_DIR/scripts/get_latest_images.py"
eval $("$SCRIPT_DIR/scripts/get_latest_images.py")

echo "Using server image: $SERVER_IMAGE_NAME ($SERVER_IMAGE_ID)"
echo "Using worker image: $WORKER_IMAGE_NAME ($WORKER_IMAGE_ID)"

# by putting these here we don't have to use the deploy.sh script to
# build, we can just "terraform apply"
export TF_VAR_server_image_id=$SERVER_IMAGE_ID
export TF_VAR_worker_image_id=$WORKER_IMAGE_ID

# just to test we're in
echo
echo "Current private images..."
openstack image list --private
