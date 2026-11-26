locals {
  # Role parts are merged into one multi-part user-data, so roles compose
  # (e.g. a Vault server that is also a Teleport agent).
  role_parts = compact([
    var.teleport_role == "control_plane" ? "teleport-control-plane.yaml.tftpl" : "",
    var.teleport_role == "agent" ? "teleport-agent.yaml.tftpl" : "",
    var.vault_role == "server" ? "vault-server.yaml.tftpl" : "",
    var.grafana_role == "server" ? "grafana.yaml.tftpl" : "",
    var.pihole_role == "server" ? "pihole.yaml.tftpl" : "",
    var.openvpn_role == "server" ? "openvpn.yaml.tftpl" : "",
    var.immich_role == "server" ? "immich.yaml.tftpl" : "",
    var.nas_role == "server" ? "nas.yaml.tftpl" : "",
  ])
  has_role   = length(local.role_parts) > 0
  needs_acme = var.teleport_role == "control_plane" || var.vault_role == "server"

  # pihole role: gravity.db contents as SQL. Group names map to ids, "Default" is 0.
  pihole_group_ids = var.pihole == null ? {} : merge(
    { Default = 0 },
    { for i, g in var.pihole.groups : g.name => i + 1 },
  )
  pihole_gravity_sql = var.pihole == null ? "" : templatefile("${path.module}/templates/pihole-gravity.sql.tftpl", {
    groups       = var.pihole.groups
    adlists      = var.pihole.adlists
    domains      = var.pihole.domains
    clients      = var.pihole.clients
    group_ids    = local.pihole_group_ids
    domain_types = { allow = 0, deny = 1, regex_allow = 2, regex_deny = 3 }
  })

  # Templates ignore vars they don't reference, so every part gets the same set.
  template_vars = {
    username             = "ubuntu"
    ssh_public_key       = var.ssh_public_key
    nodename             = var.vm_name
    cluster_name         = var.teleport_cluster_name
    teleport_join_token  = var.teleport_join_token == null ? "" : var.teleport_join_token
    teleport_proxy_ip    = var.teleport_proxy_ip == null ? "" : var.teleport_proxy_ip
    vault_domain         = var.vault_domain
    vault_ip             = split("/", var.ip_address)[0]
    cloudflare_api_token = var.cloudflare_api_token == null ? "" : var.cloudflare_api_token
    acme_staging         = var.acme_staging
    image_baked          = var.image_baked
    # grafana role
    grafana_admin_password = var.grafana_admin_password == null ? "" : var.grafana_admin_password
    grafana_dashboards     = var.grafana_dashboards
    grafana_root_url       = var.grafana_root_url
    grafana_public_host    = regex("^https?://([^/:]+)", var.grafana_root_url)[0]
    vm_ip                  = split("/", var.ip_address)[0]
    k8s_api_server         = var.prometheus_k8s == null ? "" : var.prometheus_k8s.api_server
    k8s_token              = var.prometheus_k8s == null ? "" : var.prometheus_k8s.token
    k8s_ca_crt             = var.prometheus_k8s == null ? "" : var.prometheus_k8s.ca_crt
    node_targets           = var.prometheus_node_targets
    pihole_targets         = var.prometheus_pihole_targets
    prometheus_rules       = var.prometheus_rules
    has_data_disk          = var.data_disk != null
    teleport_apps          = var.teleport_apps
    # pihole role
    pihole_admin_password  = var.pihole_admin_password == null ? "" : var.pihole_admin_password
    pihole_image           = var.pihole == null ? "" : var.pihole.image
    pihole_exporter_image  = var.pihole == null ? "" : var.pihole.exporter_image
    pihole_timezone        = var.pihole == null ? "" : var.pihole.timezone
    pihole_upstreams       = var.pihole == null ? [] : var.pihole.upstreams
    pihole_web_headers     = var.pihole == null ? [] : var.pihole.web_headers
    pihole_gravity_sql_b64 = base64encode(local.pihole_gravity_sql)
    # openvpn role (OpenVPN wants dotted netmasks, not CIDR prefixes)
    openvpn_port            = var.openvpn == null ? 0 : var.openvpn.port
    openvpn_network         = var.openvpn == null ? "" : var.openvpn.network
    openvpn_server          = var.openvpn == null ? "" : "${cidrhost(var.openvpn.network, 0)} ${cidrnetmask(var.openvpn.network)}"
    openvpn_push_routes     = var.openvpn == null ? [] : [for r in var.openvpn.push_routes : "${cidrhost(r, 0)} ${cidrnetmask(r)}"]
    openvpn_dns_servers     = var.openvpn == null ? [] : var.openvpn.dns_servers
    openvpn_ca_cert_b64     = var.openvpn == null ? "" : base64encode(var.openvpn.ca_cert)
    openvpn_server_cert_b64 = var.openvpn == null ? "" : base64encode(var.openvpn.server_cert)
    openvpn_server_key_b64  = var.openvpn == null ? "" : base64encode(var.openvpn.server_key)
    openvpn_tls_crypt_b64   = var.openvpn == null ? "" : base64encode(var.openvpn.tls_crypt_key)
    openvpn_totp_secrets    = var.openvpn == null ? {} : var.openvpn.totp_secrets
    # immich role
    immich_compose_b64 = var.immich == null ? "" : base64encode(var.immich.compose)
    immich_version     = var.immich == null ? "" : var.immich.version
    immich_db_password = var.immich == null ? "" : var.immich.db_password
    # nas role
    nas_share       = var.nas == null ? "" : var.nas.share
    nas_user        = var.nas == null ? "" : var.nas.user
    nas_password    = var.nas == null ? "" : var.nas.password
    nas_hosts_allow = var.nas == null ? [] : var.nas.hosts_allow
    nas_nfs_clients = var.nas == null ? [] : var.nas.nfs_clients
  }
}

data "cloudinit_config" "this" {
  count         = local.has_role ? 1 : 0
  gzip          = false
  base64_encode = false

  part {
    content_type = "text/cloud-config"
    content      = templatefile("${path.module}/templates/base.yaml.tftpl", local.template_vars)
  }

  dynamic "part" {
    for_each = local.role_parts
    content {
      content_type = "text/cloud-config"
      content      = templatefile("${path.module}/templates/${part.value}", local.template_vars)
      # Append lists (packages, write_files, runcmd) across parts instead of
      # letting a later part replace an earlier one's.
      merge_type = "list(append)+dict(no_replace,recurse_list)+str()"
    }
  }
}

resource "proxmox_virtual_environment_file" "cloud_init" {
  count        = local.has_role ? 1 : 0
  content_type = "snippets"
  datastore_id = "local"
  node_name    = var.node_name

  source_raw {
    data      = sensitive(data.cloudinit_config.this[0].rendered)
    file_name = "cloud-init-${var.vm_name}.yaml"
  }
}

resource "proxmox_virtual_environment_vm" "this" {
  name      = var.vm_name
  node_name = var.node_name
  vm_id     = var.vm_id

  clone {
    vm_id     = var.template_vm_id
    node_name = var.template_node # null = same node as the VM
    full      = true
  }

  # Pinned rather than inherited: Packer's clone builder defaults templates to the
  # emulated LSI controller, and guests on it froze for good when the node's SSD
  # stalled on writes (2026-10-06), while virtio-scsi guests recovered.
  scsi_hardware = "virtio-scsi-pci"

  # Omitted unless cpu_type is set, so other VMs keep the template's CPU. The
  # default (kvm64) hides SSE4.2/AVX/AVX2 from guests; binaries built for
  # x86-64-v3 (e.g. the claude CLI) then spin forever instead of starting.
  # cores is restated because the provider's cpu block defaults it to 1.
  dynamic "cpu" {
    for_each = var.cpu_type == null ? [] : [1]
    content {
      type  = var.cpu_type
      cores = var.cpu_cores
    }
  }

  # Omitted unless set, so other VMs keep the template's 2 GB.
  dynamic "memory" {
    for_each = var.memory_mb == null ? [] : [1]
    content {
      dedicated = var.memory_mb
    }
  }

  # Only with a data disk: the template's boot disk is restated as scsi0 (same
  # store and size, so nothing moves) next to the data VM's volume on scsi1.
  # Destroying this VM leaves that volume alone, since the data VM owns it.
  dynamic "disk" {
    for_each = var.data_disk == null ? [] : [1]
    content {
      datastore_id = "local-lvm"
      interface    = "scsi0"
      size         = 20
    }
  }
  dynamic "disk" {
    for_each = var.data_disk == null ? [] : [var.data_disk]
    content {
      datastore_id      = disk.value.datastore_id
      path_in_datastore = disk.value.path_in_datastore
      file_format       = "raw"
      size              = disk.value.size
      interface         = "scsi1"
      discard           = "on"
    }
  }

  initialization {
    # A custom user-data file replaces the generated one; base.yaml.tftpl
    # creates the ubuntu user in that case.
    dynamic "user_account" {
      for_each = local.has_role ? [] : [1]
      content {
        username = "ubuntu"
        keys     = [var.ssh_public_key]
      }
    }

    user_data_file_id = local.has_role ? proxmox_virtual_environment_file.cloud_init[0].id : null

    dynamic "dns" {
      for_each = var.dns_servers == null ? [] : [1]
      content {
        servers = var.dns_servers
      }
    }

    ip_config {
      ipv4 {
        address = var.ip_address
        gateway = var.gateway
      }
    }
  }

  lifecycle {
    # Disks come from the template; after that, Proxmox CSI hot-plugs PV disks
    # that Terraform must not try to detach.
    ignore_changes = [disk]

    precondition {
      condition     = !local.needs_acme || nonsensitive(var.cloudflare_api_token != null)
      error_message = "cloudflare_api_token is required when teleport_role = \"control_plane\" or vault_role = \"server\" (certbot DNS-01)."
    }
    precondition {
      condition     = var.image_baked || (var.vault_role == "none" && var.grafana_role == "none" && var.openvpn_role == "none" && var.teleport_role != "control_plane")
      error_message = "The vault, grafana, openvpn and teleport control_plane roles need a Packer image (image_baked = true); their cloud-init no longer installs packages."
    }
    precondition {
      condition     = var.grafana_role == "none" || nonsensitive(var.grafana_admin_password != null)
      error_message = "grafana_admin_password is required when grafana_role = \"server\" (otherwise Grafana keeps admin/admin)."
    }
    precondition {
      condition     = var.pihole_role == "none" || (var.pihole != null && nonsensitive(var.pihole_admin_password != null))
      error_message = "pihole and pihole_admin_password are required when pihole_role = \"server\"."
    }
    precondition {
      condition     = var.pihole_role == "none" || var.dns_servers != null
      error_message = "Set dns_servers when pihole_role = \"server\": the VM must not resolve through the Pi-hole it is about to become."
    }
    precondition {
      condition     = var.openvpn_role == "none" || nonsensitive(var.openvpn != null)
      error_message = "openvpn is required when openvpn_role = \"server\"."
    }
    precondition {
      condition     = var.immich_role == "none" || (nonsensitive(var.immich != null) && var.data_disk != null)
      error_message = "immich and data_disk are required when immich_role = \"server\"."
    }
    precondition {
      condition     = var.nas_role == "none" || (nonsensitive(var.nas != null) && var.data_disk != null)
      error_message = "nas and data_disk are required when nas_role = \"server\"."
    }
    precondition {
      condition     = var.teleport_role == "none" || nonsensitive(var.teleport_join_token != null)
      error_message = "teleport_join_token is required when teleport_role is \"control_plane\" or \"agent\"."
    }
  }
}
