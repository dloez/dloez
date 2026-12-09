data "cloudflare_zone" "base" {
  filter = {
    name = var.base_domain
  }
}

data "cloudflare_zone" "dashboard" {
  filter = {
    name = var.dashboard_zone
  }
}

locals {
  hostnames = [var.base_domain, "*.${var.base_domain}"]

  records = merge(
    { for name in local.hostnames : "${name}/A" => { name = name, type = "A", content = local.ipv4 } },
    { for name in local.hostnames : "${name}/AAAA" => { name = name, type = "AAAA", content = local.ipv6 } },
  )

  apps_with_subnames = ["dj", "showdown"]

  ipv4_only_hostnames = ["server.showdown"]

  resolver_hostname = "dns"

  dashboard_records = {
    A    = local.ipv4
    AAAA = local.ipv6
  }

  app_records = merge(
    { for app in local.apps_with_subnames : "${app}/A" => { name = "${app}.${var.base_domain}", type = "A", content = local.ipv4 } },
    { for app in local.apps_with_subnames : "${app}/AAAA" => { name = "${app}.${var.base_domain}", type = "AAAA", content = local.ipv6 } },
  )

  app_subname_records = merge(
    { for app in local.apps_with_subnames : "*.${app}/A" => { name = "*.${app}.${var.base_domain}", type = "A", content = local.ipv4 } },
    { for app in local.apps_with_subnames : "*.${app}/AAAA" => { name = "*.${app}.${var.base_domain}", type = "AAAA", content = local.ipv6 } },
  )
}

resource "cloudflare_dns_record" "pangolin" {
  for_each = local.records

  zone_id = data.cloudflare_zone.base.id
  name    = each.value.name
  type    = each.value.type
  content = each.value.content
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"
}

resource "cloudflare_dns_record" "dashboard" {
  for_each = local.dashboard_records

  zone_id = data.cloudflare_zone.dashboard.id
  name    = var.dashboard_hostname
  type    = each.key
  content = each.value
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"
}

resource "cloudflare_dns_record" "ui" {
  for_each = local.dashboard_records

  zone_id = data.cloudflare_zone.dashboard.id
  name    = var.ui_hostname
  type    = each.key
  content = each.value
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"
}

resource "cloudflare_dns_record" "app" {
  for_each = local.app_records

  zone_id = data.cloudflare_zone.base.id
  name    = each.value.name
  type    = each.value.type
  content = each.value.content
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"
}

resource "cloudflare_dns_record" "app_subnames" {
  for_each = local.app_subname_records

  zone_id = data.cloudflare_zone.base.id
  name    = each.value.name
  type    = each.value.type
  content = each.value.content
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"

  depends_on = [cloudflare_dns_record.app]
}

resource "cloudflare_dns_record" "ipv4_only" {
  for_each = toset(local.ipv4_only_hostnames)

  zone_id = data.cloudflare_zone.base.id
  name    = "${each.value}.${var.base_domain}"
  type    = "A"
  content = local.ipv4
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"

  depends_on = [cloudflare_dns_record.app_subnames]
}

resource "cloudflare_dns_record" "resolver" {
  zone_id = data.cloudflare_zone.dashboard.id
  name    = "${local.resolver_hostname}.${var.dashboard_zone}"
  type    = "A"
  content = local.ipv4
  ttl     = 300
  proxied = false
  comment = "OpenTofu: dloez homelab/infrastructure/terraform/casper"
}
