locals {
  labels = {
    homelab = var.name
  }

  managed_files = {
    "/usr/local/sbin/casper-render"                = { mode = "0755", content = file("${path.module}/files/casper-render.sh") }
    "/usr/local/sbin/casper-sync"                  = { mode = "0755", content = file("${path.module}/files/casper-sync.sh") }
    "/usr/local/sbin/casper-db-backup"             = { mode = "0755", content = file("${path.module}/files/casper-db-backup.sh") }
    "/etc/systemd/system/pangolin.service"         = { mode = "0644", content = file("${path.module}/files/pangolin.service") }
    "/etc/systemd/system/casper-sync.service"      = { mode = "0644", content = file("${path.module}/files/casper-sync.service") }
    "/etc/systemd/system/casper-sync.timer"        = { mode = "0644", content = file("${path.module}/files/casper-sync.timer") }
    "/etc/systemd/system/casper-db-backup.service" = { mode = "0644", content = file("${path.module}/files/casper-db-backup.service") }
    "/etc/systemd/system/casper-db-backup.timer"   = { mode = "0644", content = file("${path.module}/files/casper-db-backup.timer") }
    "/etc/logrotate.d/pangolin-traefik"            = { mode = "0644", content = file("${path.module}/files/logrotate-pangolin-traefik") }
    "/etc/apt/apt.conf.d/52pangolin-unattended"    = { mode = "0644", content = file("${path.module}/files/apt-unattended-upgrades.conf") }
    "/etc/ssh/sshd_config.d/60-pangolin.conf"      = { mode = "0644", content = file("${path.module}/files/sshd-pangolin.conf") }
  }

  user_data = templatefile("${path.module}/files/cloud-init.yaml.tftpl", {
    hostname      = var.name
    docker_key    = file("${path.module}/files/docker-archive-keyring.asc")
    managed_files = local.managed_files
  })

  any_ip = ["0.0.0.0/0", "::/0"]
}

resource "hcloud_ssh_key" "owner" {
  name       = "${var.name}-owner"
  public_key = var.ssh_public_key
  labels     = local.labels
}

resource "hcloud_firewall" "casper" {
  name   = var.name
  labels = local.labels

  rule {
    description = "ICMP"
    direction   = "in"
    protocol    = "icmp"
    source_ips  = local.any_ip
  }

  rule {
    description = "HTTP, Let's Encrypt HTTP-01 and the HTTPS redirect"
    direction   = "in"
    protocol    = "tcp"
    port        = "80"
    source_ips  = local.any_ip
  }

  rule {
    description = "HTTPS, dashboard and resources"
    direction   = "in"
    protocol    = "tcp"
    port        = "443"
    source_ips  = local.any_ip
  }

  rule {
    description = "WireGuard, site tunnels"
    direction   = "in"
    protocol    = "udp"
    port        = "51820"
    source_ips  = local.any_ip
  }

  dynamic "rule" {
    for_each = nonsensitive(length(var.ssh_allowed_cidrs)) > 0 ? ["ssh"] : []
    content {
      description = "SSH, opened temporarily"
      direction   = "in"
      protocol    = "tcp"
      port        = "22"
      source_ips  = var.ssh_allowed_cidrs
    }
  }
}

resource "hcloud_primary_ip" "ipv4" {
  name              = "${var.name}-ipv4"
  type              = "ipv4"
  location          = var.location
  auto_delete       = false
  delete_protection = true
  labels            = local.labels

  lifecycle {
    prevent_destroy = true
  }
}

resource "hcloud_primary_ip" "ipv6" {
  name              = "${var.name}-ipv6"
  type              = "ipv6"
  location          = var.location
  auto_delete       = false
  delete_protection = true
  labels            = local.labels

  lifecycle {
    prevent_destroy = true
  }
}

resource "hcloud_server" "casper" {
  name                     = var.name
  server_type              = var.server_type
  keep_disk                = true
  image                    = var.image
  location                 = var.location
  ssh_keys                 = [hcloud_ssh_key.owner.id]
  firewall_ids             = [hcloud_firewall.casper.id]
  user_data                = local.user_data
  backups                  = true
  delete_protection        = true
  rebuild_protection       = true
  shutdown_before_deletion = true
  labels                   = local.labels

  public_net {
    ipv4_enabled = true
    ipv4         = hcloud_primary_ip.ipv4.id
    ipv6_enabled = true
    ipv6         = hcloud_primary_ip.ipv6.id
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [user_data, image, ssh_keys]
  }
}
