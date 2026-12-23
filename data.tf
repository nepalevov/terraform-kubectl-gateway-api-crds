data "http" "this" {
  count = var.create && local.remote ? 1 : 0

  url = "https://github.com/kubernetes-sigs/gateway-api/releases/download/${local.version}/standard-install.yaml"

  retry {
    attempts = 3
  }

  lifecycle {
    postcondition {
      condition     = self.status_code == 200
      error_message = "Failed to download Gateway API ${local.version} standard-install.yaml: HTTP ${self.status_code}. Check that the release exists and publishes this asset"
    }
  }
}

# Splits the multi-document YAML into one document per object, keyed by API path
data "kubectl_file_documents" "this" {
  count = var.create ? 1 : 0

  content = local.content

  lifecycle {
    precondition {
      condition     = local.expected_sha256 == null || local.content_sha256 == local.expected_sha256
      error_message = "Gateway API ${local.version} manifests checksum mismatch: expected ${coalesce(local.expected_sha256, "none")}, got ${coalesce(local.content_sha256, "none")}"
    }
  }
}
