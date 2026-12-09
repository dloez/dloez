locals {
  labels = {
    homelab = var.name
  }

  managed_files = {
    "/usr/local/sbin/casper-render"                = { mode = "0755", content = file("${path.module}/files/casper-render.sh") }
    "/usr/local/sbin/casper-apply"                 = { mode = "0755", content = file("${path.module}/files/casper-apply.sh") }
    "/usr/local/sbin/casper-sync"                  = { mode = "0755", content = file("${path.module}/files/casper-sync.sh") }
    "/usr/local/sbin/casper-db-backup"             = { mode = "0755", content = file("${path.module}/files/casper-db-backup.sh") }
    "/usr/local/sbin/casper-geoip"                 = { mode = "0755", content = file("${path.module}/files/casper-geoip.sh") }
    "/etc/casper-sync/allowed-mergers"             = { mode = "0644", content = file("${path.module}/files/allowed-mergers") }
    "/etc/systemd/system/pangolin.service"         = { mode = "0644", content = file("${path.module}/files/pangolin.service") }
    "/etc/systemd/system/casper-sync.service"      = { mode = "0644", content = file("${path.module}/files/casper-sync.service") }
    "/etc/systemd/system/casper-sync.timer"        = { mode = "0644", content = file("${path.module}/files/casper-sync.timer") }
    "/etc/systemd/system/casper-db-backup.service" = { mode = "0644", content = file("${path.module}/files/casper-db-backup.service") }
    "/etc/systemd/system/casper-db-backup.timer"   = { mode = "0644", content = file("${path.module}/files/casper-db-backup.timer") }
    "/etc/systemd/system/casper-geoip.service"     = { mode = "0644", content = file("${path.module}/files/casper-geoip.service") }
    "/etc/systemd/system/casper-geoip.timer"       = { mode = "0644", content = file("${path.module}/files/casper-geoip.timer") }
    "/etc/logrotate.d/pangolin-traefik"            = { mode = "0644", content = file("${path.module}/files/logrotate-pangolin-traefik") }
    "/etc/apt/apt.conf.d/52pangolin-unattended"    = { mode = "0644", content = file("${path.module}/files/apt-unattended-upgrades.conf") }
    "/etc/ssh/sshd_config.d/60-pangolin.conf"      = { mode = "0644", content = file("${path.module}/files/sshd-pangolin.conf") }
    "/etc/docker/daemon.json"                      = { mode = "0644", content = file("${path.module}/files/docker-daemon.json") }
    "/etc/modules-load.d/wireguard.conf"           = { mode = "0644", content = file("${path.module}/files/modules-load-wireguard.conf") }
    "/etc/sysctl.d/60-casper.conf"                 = { mode = "0644", content = file("${path.module}/files/sysctl-casper.conf") }
  }

  user_data = templatefile("${path.module}/files/cloud-init.yaml.tftpl", {
    hostname      = var.name
    docker_key    = file("${path.module}/files/docker-archive-keyring.asc")
    managed_files = local.managed_files
  })

}

resource "upcloud_server" "casper" {
  hostname = var.name
  title    = var.name
  zone     = var.zone
  plan     = var.plan
  metadata = true
  firewall = true
  labels   = local.labels

  user_data = local.user_data

  template {
    storage = var.template
    size    = var.disk_size
    tier    = "standard"
  }

  network_interface {
    index             = 1
    type              = "public"
    ip_address_family = "IPv4"
  }

  network_interface {
    index             = 2
    type              = "public"
    ip_address_family = "IPv6"
  }

  login {
    user              = "root"
    keys              = [var.ssh_public_key]
    create_password   = false
    password_delivery = "none"
  }

  simple_backup {
    plan = "dailies"
    time = "0300"
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [user_data, login, template[0].storage, template[0].tier]
  }
}

locals {
  upcloud_ipv4 = one([for nic in upcloud_server.casper.network_interface : nic.ip_address if nic.type == "public" && nic.ip_address_family == "IPv4"])
  upcloud_ipv6 = one([for nic in upcloud_server.casper.network_interface : nic.ip_address if nic.type == "public" && nic.ip_address_family == "IPv6"])

  ssh_rules = [for cidr in var.ssh_allowed_cidrs : {
    family = length(regexall(":", cidr)) > 0 ? "IPv6" : "IPv4"
    start  = cidrhost(cidr, 0)
    end    = cidrhost(cidr, -1)
  }]

  open_ports = [
    { protocol = "tcp", port = "80", comment = "HTTP, Let's Encrypt HTTP-01 and the HTTPS redirect" },
    { protocol = "tcp", port = "443", comment = "HTTPS, dashboard and resources" },
    { protocol = "udp", port = "51820", comment = "WireGuard, site tunnels" },
  ]

  resolver_ports = [
    { protocol = "udp", port = "53", comment = "DNS from home, secondary resolver" },
    { protocol = "tcp", port = "53", comment = "DNS over TCP from home, secondary resolver" },
    { protocol = "tcp", port = "853", comment = "DNS over TLS from home, secondary resolver" },
  ]

  reply_ports = [
    { family = "IPv4", port = "53", comment = "DNS replies" },
    { family = "IPv6", port = "53", comment = "DNS replies" },
    { family = "IPv4", port = "123", comment = "NTP replies" },
    { family = "IPv6", port = "123", comment = "NTP replies" },
    { family = "IPv4", port = "67", comment = "DHCP replies" },
    { family = "IPv6", port = "547", comment = "DHCPv6 replies" },
  ]
}

resource "upcloud_firewall_rules" "casper" {
  server_id = upcloud_server.casper.id

  dynamic "firewall_rule" {
    for_each = [for pair in setproduct(local.open_ports, ["IPv4", "IPv6"]) : merge(pair[0], { family = pair[1] })]
    content {
      action                 = "accept"
      direction              = "in"
      family                 = firewall_rule.value.family
      protocol               = firewall_rule.value.protocol
      destination_port_start = firewall_rule.value.port
      destination_port_end   = firewall_rule.value.port
      comment                = firewall_rule.value.comment
    }
  }

  dynamic "firewall_rule" {
    for_each = ["IPv4", "IPv6"]
    content {
      action    = "accept"
      direction = "in"
      family    = firewall_rule.value
      protocol  = "icmp"
      comment   = "ICMP, including ICMPv6 neighbour discovery and router advertisements"
    }
  }

  dynamic "firewall_rule" {
    for_each = local.resolver_ports
    content {
      action                 = "accept"
      direction              = "in"
      family                 = "IPv4"
      protocol               = firewall_rule.value.protocol
      source_address_start   = var.home_ipv4
      source_address_end     = var.home_ipv4
      destination_port_start = firewall_rule.value.port
      destination_port_end   = firewall_rule.value.port
      comment                = firewall_rule.value.comment
    }
  }

  dynamic "firewall_rule" {
    for_each = ["IPv4", "IPv6"]
    content {
      action                 = "drop"
      direction              = "in"
      family                 = firewall_rule.value
      protocol               = "udp"
      destination_port_start = "53"
      destination_port_end   = "53"
      comment                = "Drop DNS queries from anywhere else, before the DNS reply rule could let one in"
    }
  }

  dynamic "firewall_rule" {
    for_each = local.reply_ports
    content {
      action            = "accept"
      direction         = "in"
      family            = firewall_rule.value.family
      protocol          = "udp"
      source_port_start = firewall_rule.value.port
      source_port_end   = firewall_rule.value.port
      comment           = firewall_rule.value.comment
    }
  }

  dynamic "firewall_rule" {
    for_each = range(nonsensitive(length(var.ssh_allowed_cidrs)))
    content {
      action                 = "accept"
      direction              = "in"
      family                 = local.ssh_rules[firewall_rule.value].family
      protocol               = "tcp"
      source_address_start   = local.ssh_rules[firewall_rule.value].start
      source_address_end     = local.ssh_rules[firewall_rule.value].end
      destination_port_start = "22"
      destination_port_end   = "22"
      comment                = "SSH, opened temporarily"
    }
  }

  firewall_rule {
    action    = "drop"
    direction = "in"
    comment   = "Drop everything else coming in"
  }

  firewall_rule {
    action    = "accept"
    direction = "out"
    comment   = "Allow everything going out"
  }
}
