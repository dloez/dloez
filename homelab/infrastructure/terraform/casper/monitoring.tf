resource "vultr_vpc" "homelab" {
  region         = var.region
  description    = "dloez-${var.name}-vpc"
  v4_subnet      = "10.40.0.0"
  v4_subnet_mask = 24
}

resource "vultr_firewall_group" "monitoring" {
  description = "dloez-${var.name}-monitoring-firewall"
}

resource "vultr_firewall_rule" "monitoring_http" {
  for_each = local.vultr_families

  firewall_group_id = vultr_firewall_group.monitoring.id
  protocol          = "tcp"
  ip_type           = each.key
  subnet            = each.value.subnet
  subnet_size       = each.value.size
  port              = "80"
  notes             = "HTTP, Let's Encrypt HTTP-01 and the HTTPS redirect"
}

resource "vultr_firewall_rule" "monitoring_icmp" {
  for_each = local.vultr_families

  firewall_group_id = vultr_firewall_group.monitoring.id
  protocol          = "icmp"
  ip_type           = each.key
  subnet            = each.value.subnet
  subnet_size       = each.value.size
  notes             = "ICMP, including ICMPv6 neighbour discovery"
}

resource "vultr_firewall_rule" "monitoring_ingest" {
  firewall_group_id = vultr_firewall_group.monitoring.id
  protocol          = "tcp"
  ip_type           = "v4"
  subnet            = var.home_ipv4
  subnet_size       = 32
  port              = "443"
  notes             = "HTTPS ingest from home"
}

resource "vultr_firewall_rule" "monitoring_ssh" {
  count = nonsensitive(length(var.ssh_allowed_cidrs))

  firewall_group_id = vultr_firewall_group.monitoring.id
  protocol          = "tcp"
  ip_type           = local.ssh_rules[count.index].family == "IPv6" ? "v6" : "v4"
  subnet            = local.ssh_rules[count.index].start
  subnet_size       = tonumber(split("/", var.ssh_allowed_cidrs[count.index])[1])
  port              = "22"
  notes             = "SSH, opened temporarily"
}

resource "vultr_instance" "monitoring" {
  region            = var.region
  plan              = var.monitoring_plan
  os_id             = data.vultr_os.ubuntu.id
  label             = "dloez-${var.name}-monitoring-server"
  hostname          = "monitoring"
  enable_ipv6       = true
  activation_email  = false
  ddos_protection   = false
  firewall_group_id = vultr_firewall_group.monitoring.id
  ssh_key_ids       = [vultr_ssh_key.casper.id]
  vpc_ids           = [vultr_vpc.homelab.id]
  user_data         = local.monitoring_user_data
  tags              = [var.name, "monitoring"]
  backups           = "disabled"

  depends_on = [vultr_firewall_rule.monitoring_http, vultr_firewall_rule.monitoring_icmp, vultr_firewall_rule.monitoring_ingest]

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [user_data, os_id, ssh_key_ids]
  }
}

locals {
  monitoring_ipv4 = vultr_instance.monitoring.main_ip
  monitoring_ipv6 = cidrhost("${vultr_instance.monitoring.v6_main_ip}/128", 0)

  monitoring_sync_settings = join("", [for key, value in {
    subdir = "homelab/apps/casper-monitoring"
    stack  = "/srv/monitoring"
    unit   = "monitoring.service"
  } : "${key}=${value}\n"])

  monitoring_managed_files = {
    "/usr/local/sbin/casper-render"             = { mode = "0755", content = file("${path.module}/files/monitoring-render.sh") }
    "/usr/local/sbin/casper-sync"               = { mode = "0755", content = file("${path.module}/files/casper-sync.sh") }
    "/etc/casper-sync/allowed-mergers"          = { mode = "0644", content = file("${path.module}/files/allowed-mergers") }
    "/etc/casper-sync/settings"                 = { mode = "0644", content = local.monitoring_sync_settings }
    "/etc/systemd/system/monitoring.service"    = { mode = "0644", content = file("${path.module}/files/monitoring.service") }
    "/etc/systemd/system/casper-sync.service"   = { mode = "0644", content = file("${path.module}/files/casper-sync.service") }
    "/etc/systemd/system/casper-sync.timer"     = { mode = "0644", content = file("${path.module}/files/casper-sync.timer") }
    "/etc/apt/apt.conf.d/52pangolin-unattended" = { mode = "0644", content = file("${path.module}/files/apt-unattended-upgrades.conf") }
    "/etc/ssh/sshd_config.d/60-pangolin.conf"   = { mode = "0644", content = file("${path.module}/files/sshd-pangolin.conf") }
    "/etc/docker/daemon.json"                   = { mode = "0644", content = file("${path.module}/files/docker-daemon.json") }
    "/etc/sysctl.d/60-casper.conf"              = { mode = "0644", content = file("${path.module}/files/sysctl-casper.conf") }
  }

  monitoring_user_data = templatefile("${path.module}/files/cloud-init.yaml.tftpl", {
    hostname      = "monitoring"
    docker_key    = file("${path.module}/files/docker-archive-keyring.asc")
    managed_files = local.monitoring_managed_files
    runcmd = [
      ["sysctl", "--system"],
      ["systemctl", "daemon-reload"],
      ["systemctl", "restart", "ssh"],
      ["systemctl", "enable", "monitoring.service"],
      ["systemctl", "enable", "casper-sync.timer"],
      ["systemctl", "start", "casper-sync.service"],
      ["systemctl", "start", "casper-sync.timer"],
    ]
  })

  monitoring_records = {
    A    = local.monitoring_ipv4
    AAAA = local.monitoring_ipv6
  }
}

resource "cloudflare_dns_record" "ingest" {
  for_each = local.monitoring_records

  zone_id = data.cloudflare_zone.dashboard.id
  name    = var.ingest_hostname
  type    = each.key
  content = each.value
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"
}
