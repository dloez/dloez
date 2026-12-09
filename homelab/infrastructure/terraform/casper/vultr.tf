data "vultr_os" "ubuntu" {
  filter {
    name   = "name"
    values = [var.os]
  }
}

resource "vultr_ssh_key" "casper" {
  name    = "dloez-${var.name}-ssh"
  ssh_key = var.ssh_public_key
}

resource "vultr_firewall_group" "pangolin" {
  description = "dloez-${var.name}-pangolin-firewall"
}

moved {
  from = vultr_firewall_group.casper
  to   = vultr_firewall_group.pangolin
}

locals {
  vultr_families = {
    v4 = { subnet = "0.0.0.0", size = 0 }
    v6 = { subnet = "::", size = 0 }
  }

  vultr_open_rules = {
    for pair in setproduct(local.open_ports, keys(local.vultr_families)) :
    "${pair[0].protocol}-${pair[0].port}-${pair[1]}" => merge(pair[0], { ip_type = pair[1] })
  }

  vultr_resolver_rules = {
    for rule in local.resolver_ports : "${rule.protocol}-${rule.port}" => rule
  }
}

resource "vultr_firewall_rule" "open" {
  for_each = local.vultr_open_rules

  firewall_group_id = vultr_firewall_group.pangolin.id
  protocol          = each.value.protocol
  ip_type           = each.value.ip_type
  subnet            = local.vultr_families[each.value.ip_type].subnet
  subnet_size       = local.vultr_families[each.value.ip_type].size
  port              = each.value.port
  notes             = each.value.comment
}

resource "vultr_firewall_rule" "icmp" {
  for_each = local.vultr_families

  firewall_group_id = vultr_firewall_group.pangolin.id
  protocol          = "icmp"
  ip_type           = each.key
  subnet            = each.value.subnet
  subnet_size       = each.value.size
  notes             = "ICMP, including ICMPv6 neighbour discovery"
}

resource "vultr_firewall_rule" "resolver" {
  for_each = local.vultr_resolver_rules

  firewall_group_id = vultr_firewall_group.pangolin.id
  protocol          = each.value.protocol
  ip_type           = "v4"
  subnet            = var.home_ipv4
  subnet_size       = 32
  port              = each.value.port
  notes             = each.value.comment
}

resource "vultr_firewall_rule" "ssh" {
  count = nonsensitive(length(var.ssh_allowed_cidrs))

  firewall_group_id = vultr_firewall_group.pangolin.id
  protocol          = "tcp"
  ip_type           = local.ssh_rules[count.index].family == "IPv6" ? "v6" : "v4"
  subnet            = local.ssh_rules[count.index].start
  subnet_size       = tonumber(split("/", var.ssh_allowed_cidrs[count.index])[1])
  port              = "22"
  notes             = "SSH, opened temporarily"
}

resource "vultr_instance" "pangolin" {
  region            = var.region
  plan              = var.plan
  os_id             = var.snapshot == "" ? data.vultr_os.ubuntu.id : null
  snapshot_id       = var.snapshot == "" ? null : var.snapshot
  label             = "dloez-${var.name}-pangolin-server"
  hostname          = "pangolin"
  enable_ipv6       = true
  activation_email  = false
  ddos_protection   = false
  firewall_group_id = vultr_firewall_group.pangolin.id
  ssh_key_ids       = [vultr_ssh_key.casper.id]
  vpc_ids           = [vultr_vpc.homelab.id]
  user_data         = local.user_data
  tags              = [var.name, "pangolin"]

  depends_on = [vultr_firewall_rule.open, vultr_firewall_rule.icmp, vultr_firewall_rule.resolver]

  backups = "enabled"
  backups_schedule {
    type = "daily"
    hour = 3
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [user_data, os_id, snapshot_id, ssh_key_ids, hostname]
  }
}

moved {
  from = vultr_instance.casper
  to   = vultr_instance.pangolin
}

locals {
  ipv4 = vultr_instance.pangolin.main_ip
  ipv6 = cidrhost("${vultr_instance.pangolin.v6_main_ip}/128", 0)
}
