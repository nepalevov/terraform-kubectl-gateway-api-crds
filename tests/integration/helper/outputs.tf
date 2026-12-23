output "object" {
  description = "Raw `gateways.gateway.networking.k8s.io` CustomResourceDefinition object fetched from the cluster"
  value       = data.kubernetes_resource.gateways_crd.object
}

output "bundle_version" {
  description = "Gateway API version currently installed"
  value       = try(data.kubernetes_resource.gateways_crd.object.metadata.annotations["gateway.networking.k8s.io/bundle-version"], "")
}
