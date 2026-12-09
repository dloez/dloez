locals {
  sync_settings = join("", [for key, value in {
    subdir = "homelab/apps/casper"
    stack  = "/srv/pangolin"
    unit   = "pangolin.service"
  } : "${key}=${value}\n"])

  managed_files = {
    "/usr/local/sbin/casper-render"                = { mode = "0755", content = file("${path.module}/files/casper-render.sh") }
    "/usr/local/sbin/casper-apply"                 = { mode = "0755", content = file("${path.module}/files/casper-apply.sh") }
    "/usr/local/sbin/casper-sync"                  = { mode = "0755", content = file("${path.module}/files/casper-sync.sh") }
    "/usr/local/sbin/casper-db-backup"             = { mode = "0755", content = file("${path.module}/files/casper-db-backup.sh") }
    "/usr/local/sbin/casper-geoip"                 = { mode = "0755", content = file("${path.module}/files/casper-geoip.sh") }
    "/etc/casper-sync/allowed-mergers"             = { mode = "0644", content = file("${path.module}/files/allowed-mergers") }
    "/etc/casper-sync/settings"                    = { mode = "0644", content = local.sync_settings }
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
    hostname      = "pangolin"
    docker_key    = file("${path.module}/files/docker-archive-keyring.asc")
    managed_files = local.managed_files
    runcmd = [
      ["sysctl", "--system"],
      ["modprobe", "wireguard"],
      ["systemctl", "daemon-reload"],
      ["systemctl", "restart", "ssh"],
      ["systemctl", "enable", "pangolin.service"],
      ["systemctl", "enable", "--now", "casper-db-backup.timer"],
      ["systemctl", "enable", "--now", "casper-geoip.timer"],
      ["systemctl", "enable", "casper-sync.timer"],
      ["systemctl", "start", "casper-sync.service"],
      ["systemctl", "start", "casper-sync.timer"],
    ]
  })

}

locals {
  ssh_rules = [for cidr in var.ssh_allowed_cidrs : {
    family = length(regexall(":", cidr)) > 0 ? "IPv6" : "IPv4"
    start  = cidrhost(cidr, 0)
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
}
