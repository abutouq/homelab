variable "vm_name" {
  type = string
}
variable "vm_id" {
  type = number
}
variable "node_name" {
  type = string
}
# Node holding template_vm_id, when it isn't node_name. The provider clones
# there and migrates the result to node_name.
variable "template_node" {
  type    = string
  default = null
}
variable "template_vm_id" {
  type = number
}
variable "ip_address" {
  type = string
}
variable "gateway" {
  type = string
}
variable "ssh_public_key" {
  type = string
}
variable "teleport_role" {
  type        = string
  default     = "none"
  description = "Teleport role to configure via cloud-init on first boot (composes with vault_role): \"none\" (nothing installed), \"control_plane\" (auth+proxy+ssh, fresh CA -- this is the actual Teleport cluster), or \"agent\" (ssh_service agent that joins the control plane with teleport_join_token)."
  validation {
    condition     = contains(["none", "control_plane", "agent"], var.teleport_role)
    error_message = "teleport_role must be one of: none, control_plane, agent."
  }
}
variable "teleport_join_token" {
  type        = string
  default     = null
  sensitive   = true
  description = "Static node/app join token. The control plane registers it; agents use it to join at first boot."
}
variable "teleport_proxy_ip" {
  type        = string
  default     = null
  description = "Agents only: pin teleport_cluster_name to this IP in /etc/hosts. Needed until the public DNS record points at the control plane; set to null after cutover."
}
variable "teleport_cluster_name" {
  type        = string
  default     = "teleport.homebytes.space"
  description = "Only used when teleport_role = \"control_plane\"."
}
variable "vault_role" {
  type        = string
  default     = "none"
  description = "Vault role to configure via cloud-init on first boot: \"none\" (nothing installed) or \"server\" (single-node raft Vault server with a Let's Encrypt cert, reachable directly on the LAN at https://<vault_domain> (port 443)). Init/unseal stays manual."
  validation {
    condition     = contains(["none", "server"], var.vault_role)
    error_message = "vault_role must be one of: none, server."
  }
}
variable "vault_domain" {
  type        = string
  default     = "vault.homebytes.space"
  description = "Only used when vault_role = \"server\". Needs a DNS A record pointing at this VM's IP -- certbot's DNS-01 challenge doesn't create one."
}
variable "cloudflare_api_token" {
  type        = string
  default     = null
  sensitive   = true
  description = "Cloudflare token (Zone:DNS:Edit on homebytes.space) for certbot's DNS-01 challenge and renewals. Required for teleport_role = \"control_plane\" and vault_role = \"server\"."
}
variable "acme_staging" {
  type        = bool
  default     = false
  description = "Use Let's Encrypt staging (untrusted certs, no rate limits) -- flip on while iterating on VM recreation, since every recreate issues a new cert."
}

variable "image_baked" {
  type        = bool
  default     = false
  description = "True when template_vm_id is a Packer image with Teleport/Vault/Grafana/OpenVPN/certbot already installed (packer/*.pkr.hcl). cloud-init then skips package installs. The vault, teleport control_plane, grafana and openvpn roles require it."
}

variable "grafana_role" {
  type        = string
  default     = "none"
  description = "Grafana role to configure via cloud-init on first boot: \"none\" or \"server\" (starts the Grafana server baked into the image, on port 3000)."
  validation {
    condition     = contains(["none", "server"], var.grafana_role)
    error_message = "grafana_role must be one of: none, server."
  }
}

variable "memory_mb" {
  type        = number
  default     = null
  description = "RAM in MB; null keeps the template's 2 GB. Changing it reboots the VM."
}

variable "cpu_type" {
  type        = string
  default     = null
  description = "Proxmox CPU type, e.g. \"x86-64-v3\" (needs AVX2 on the host: pve and pve-02 yes, external-services no) or \"host\". null keeps the template's default (kvm64). Changing it reboots the VM."
}

variable "cpu_cores" {
  type        = number
  default     = 2
  description = "Only applied together with cpu_type; matches the templates' 2 cores."
}

variable "grafana_admin_password" {
  type        = string
  default     = null
  sensitive   = true
  description = "Grafana admin password (grafana role). Applied when Grafana first creates its database, i.e. on a fresh VM."
}

variable "grafana_dashboards" {
  type        = map(string)
  default     = {}
  description = "Dashboard files for the grafana role: relative path (subdirectory = Grafana folder) -> gzip+base64 JSON (base64gzip)."
}

variable "grafana_root_url" {
  type        = string
  default     = "https://grafana.teleport.homebytes.space/"
  description = "Public URL Grafana is browsed at (grafana role): the Teleport app served by the kube agent. Must match, or logins fail with \"origin not allowed\"."
}

variable "prometheus_k8s" {
  type = object({
    api_server = string # host:port of the K8s API (kube-vip VIP)
    token      = string
    ca_crt     = string
  })
  default     = null
  sensitive   = true
  description = "grafana role: read-only K8s identity (from k8s-addons via Vault) for scraping the cluster through the API proxy. null = no cluster jobs."
}

variable "prometheus_node_targets" {
  type        = list(string)
  default     = []
  description = "grafana role: host:port node-exporter targets scraped directly (e.g. the Proxmox hosts)."
}

variable "prometheus_rules" {
  type        = map(string)
  default     = {}
  description = "grafana role: Prometheus rule files: filename -> base64 YAML, loaded from /etc/prometheus/rules/."
}

variable "dns_servers" {
  type        = list(string)
  default     = null
  description = "Nameservers for the VM (cloud-init). null keeps Proxmox's default, the node's own resolvers."
}

variable "teleport_apps" {
  type        = map(string)
  default     = {}
  description = "Agents only: Teleport apps served by this VM's agent, name -> URI (e.g. a web UI bound to localhost). Each is reachable at <name>.teleport.homebytes.space."
}

variable "pihole_role" {
  type        = string
  default     = "none"
  description = "Pi-hole role to configure via cloud-init on first boot: \"none\" or \"server\" (Pi-hole + its Prometheus exporter in Docker, DNS on port 53, web UI on localhost:80)."
  validation {
    condition     = contains(["none", "server"], var.pihole_role)
    error_message = "pihole_role must be one of: none, server."
  }
}

variable "pihole_admin_password" {
  type        = string
  default     = null
  sensitive   = true
  description = "pihole role: web UI / API password (also used by the exporter)."
}

variable "pihole" {
  type = object({
    image          = string
    exporter_image = string
    timezone       = string
    upstreams      = list(string)
    web_headers    = list(string)
    groups         = list(object({ name = string, description = optional(string, "") }))
    adlists        = list(object({ url = string, enabled = optional(bool, true), comment = optional(string, ""), groups = optional(list(string)) }))
    domains        = list(object({ domain = string, type = string, enabled = optional(bool, true), comment = optional(string, ""), groups = optional(list(string)) }))
    clients        = list(object({ ip = string, comment = optional(string, ""), groups = list(string) }))
  })
  default     = null
  description = "pihole role: images, settings and the gravity.db contents (groups, blocklists, domain rules, clients; group names, \"Default\" is built in). adlists/domains without groups apply to every group."
}

variable "prometheus_pihole_targets" {
  type        = list(string)
  default     = []
  description = "grafana role: host:port pihole-exporter targets."
}

variable "openvpn_role" {
  type        = string
  default     = "none"
  description = "OpenVPN role to configure via cloud-init on first boot: \"none\" or \"server\" (routed OpenVPN on UDP, clients NATed onto the LAN). Needs the Packer image (packer/openvpn.pkr.hcl)."
  validation {
    condition     = contains(["none", "server"], var.openvpn_role)
    error_message = "openvpn_role must be one of: none, server."
  }
}

variable "data_disk" {
  type = object({
    datastore_id      = string
    path_in_datastore = string # a volume owned by a separate, never-started data VM
    size              = number
  })
  default     = null
  description = "Persistent disk attached as scsi1, owned by another VM so it survives destroying/recreating this one. Shows up in the guest as /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_drive-scsi1."
}

variable "immich_role" {
  type        = string
  default     = "none"
  description = "Immich role to configure via cloud-init on first boot: \"none\" or \"server\" (Immich in Docker on data_disk mounted at /data, web UI on localhost:2283). Restores the newest dump in /data/library/backups when Postgres has no data yet."
  validation {
    condition     = contains(["none", "server"], var.immich_role)
    error_message = "immich_role must be one of: none, server."
  }
}

variable "immich" {
  type = object({
    compose     = string # docker-compose.yml contents
    version     = string # IMMICH_VERSION; must match the dump being restored
    db_password = string
  })
  default     = null
  sensitive   = true
  description = "immich role: the compose file, pinned Immich version and Postgres password."
}

variable "nas_role" {
  type        = string
  default     = "none"
  description = "NAS role to configure via cloud-init on first boot: \"none\" or \"server\" (Samba share of data_disk mounted at /srv/share)."
  validation {
    condition     = contains(["none", "server"], var.nas_role)
    error_message = "nas_role must be one of: none, server."
  }
}

variable "nas" {
  type = object({
    share       = optional(string, "share")
    user        = string
    password    = string
    hosts_allow = list(string)               # CIDRs allowed to connect (Samba hosts allow)
    nfs_clients = optional(list(string), []) # IPs allowed to mount /srv/share/k8s over NFS (K8s nodes); empty = no NFS
  })
  default     = null
  sensitive   = true
  description = "nas role: share name, the one Samba user, the networks allowed in, and the NFS clients for Kubernetes volumes."
}

variable "openvpn" {
  type = object({
    port          = optional(number, 1194)
    network       = optional(string, "10.8.0.0/24") # VPN client subnet
    push_routes   = list(string)                    # CIDRs routed through the VPN, e.g. the LAN
    dns_servers   = optional(list(string), [])      # pushed to clients
    ca_cert       = string
    server_cert   = string
    server_key    = string
    tls_crypt_key = string
    totp_secrets  = optional(map(string), {}) # client name -> base32 TOTP secret; non-empty turns on 2FA
  })
  default     = null
  sensitive   = true
  description = "openvpn role: listener, client subnet, pushed routes/DNS, the PKI (PEMs and tls-crypt key, generated by Terraform so a rebuilt VM keeps the same CA), and the TOTP secrets for 2FA."
}
