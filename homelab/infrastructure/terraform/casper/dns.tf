data "cloudflare_zone" "base" {
  filter = {
    name = var.base_domain
  }
}

locals {
  app_hostnames = []

  hostnames = setunion([var.dashboard_hostname], local.app_hostnames)

  records = merge(
    { for name in local.hostnames : "${name}/A" => { name = name, type = "A", content = hcloud_primary_ip.ipv4.ip_address } },
    { for name in local.hostnames : "${name}/AAAA" => { name = name, type = "AAAA", content = cidrhost(hcloud_primary_ip.ipv6.ip_network, 1) } },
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
