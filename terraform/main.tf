terraform {
  required_version = ">= 1.5"
}

locals {
  nodes = {
    go-init-control = { cpus = 2, memory = "3GiB", disk = "20GiB", guest_port = 6443, host_port = 16443 }
    go-init-worker  = { cpus = 4, memory = "8GiB", disk = "30GiB", guest_port = 30080, host_port = 18080 }
  }
}

resource "terraform_data" "vm" {
  for_each = local.nodes
  input    = each.key

  provisioner "local-exec" {
    command     = "limactl start --tty=false --name ${each.key} - <<< \"$VM_CONFIG\""
    interpreter = ["bash", "-c"]
    environment = {
      VM_CONFIG = templatefile("${path.module}/lima.yaml.tftpl", each.value)
    }
  }

  provisioner "local-exec" {
    when    = destroy
    command = "limactl delete --force ${self.input}"
  }
}

resource "terraform_data" "k3s" {
  depends_on       = [terraform_data.vm]
  triggers_replace = [var.k3s_version, filesha256("${path.module}/install-k3s.sh")]

  provisioner "local-exec" {
    command = "bash \"${path.module}/install-k3s.sh\" \"${var.k3s_version}\""
  }
}

variable "k3s_version" {
  type    = string
  default = "v1.35.5+k3s1"
}
