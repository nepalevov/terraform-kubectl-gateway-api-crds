output "gateway_api_version" {
  description = "Gateway API version. Reference it from dependent resources to wait until the CRDs are applied"
  value       = local.version

  depends_on = [kubectl_manifest.this]
}
