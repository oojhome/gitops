image=$1
vm_dir=$2
ovmf_vars=$3

if [ ! -e "$vm_dir/disk.qcow2" ]; then
  cp --reflink=auto --sparse=always "$image" "$vm_dir/disk.qcow2"
  chmod u+w "$vm_dir/disk.qcow2"
fi

if [ ! -e "$vm_dir/efi-vars.fd" ]; then
  install -m 0600 "$ovmf_vars" "$vm_dir/efi-vars.fd"
fi
