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
