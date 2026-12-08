data "cloudflare_zone" "base" {
  filter = {
    name = var.base_domain
  }
}

locals {
  app_hostnames = [
    "enbraile.vip",
    "pkmn.enbraile.vip",
    "api-staging.enbraile.vip",
    "api-staging.pkmn.enbraile.vip",
    "staging.pkmn.enbraile.vip",
  ]

  hostnames = setunion([var.dashboard_hostname], local.app_hostnames)

  records = merge(
    { for name in local.hostnames : "${name}/A" => { name = name, type = "A", content = local.ipv4 } },
    { for name in local.hostnames : "${name}/AAAA" => { name = name, type = "AAAA", content = local.ipv6 } },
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
