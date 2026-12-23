variable "create" {
  description = "Whether to install the Gateway API CRDs"
  type        = bool
  default     = true
  nullable    = false
}

variable "gateway_api_version" {
  description = "Gateway API release version to install, e.g. `v1.7.1`. When `null`, the latest vendored version will be used"
  type        = string
  default     = null

  validation {
    condition     = var.gateway_api_version == null || can(regex("^v[0-9]+\\.[0-9]+\\.[0-9]+(-[0-9A-Za-z.]+)?$", var.gateway_api_version))
    error_message = "The version must be `vX.Y.Z`"
  }

  validation {
    condition     = var.gateway_api_version == null || var.manifests_source != "bundled" || contains(keys(local.index.versions), var.gateway_api_version)
    error_message = "Gateway API ${coalesce(var.gateway_api_version, "null")} is not bundled with this module. Bundled versions: ${join(", ", keys(local.index.versions))}. Use a bundled version, upgrade the module, or set `manifests_source = \"remote\"` to download it directly from the upstream release"
  }

  validation {
    condition     = var.manifests_source != "remote" || var.gateway_api_version != null
    error_message = "gateway_api_version is required when manifests_source is `remote`"
  }
}

variable "manifests_source" {
  description = "Where the manifests come from: `bundled` (vendored in this module, default) or `remote` (downloaded from the upstream GitHub release)"
  type        = string
  default     = "bundled"
  nullable    = false

  validation {
    condition     = contains(["bundled", "remote"], var.manifests_source)
    error_message = "manifests_source must be `bundled` or `remote`"
  }
}

variable "manifests_sha256" {
  description = "Expected SHA-256 for a given version of `standard-install.yaml` for `manifests_source = \"remote\"` mode"
  type        = string
  default     = null

  validation {
    condition     = var.manifests_sha256 == null || can(regex("^[0-9a-f]{64}$", var.manifests_sha256))
    error_message = "manifests_sha256 must be a lowercase hex SHA-256 (64 characters)"
  }
}

variable "field_manager" {
  description = "Server-side apply field manager name used for the CRDs"
  type        = string
  default     = "terraform-kubectl-gateway-api-crds"
  nullable    = false

  validation {
    condition     = length(var.field_manager) >= 1 && length(var.field_manager) <= 128
    error_message = "field_manager must be between 1 and 128 characters long (a Kubernetes API limit)"
  }
}

variable "force_conflicts" {
  description = "Whether to take over fields owned by other field managers (kubectl, Helm, a controller) when applying. Set to `false` to fail on conflicts instead"
  type        = bool
  default     = true
  nullable    = false
}

variable "keep_crds_on_destroy" {
  description = "Whether the CRDs stay in the cluster when this module is destroyed or removed. Warning: deleting a CRD deletes every Gateway, HTTPRoute, etc. of that kind in the cluster"
  type        = bool
  default     = true
  nullable    = false
}
