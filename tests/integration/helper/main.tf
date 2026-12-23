# Test helper (see https://developer.hashicorp.com/terraform/language/tests#modules)
# reads the gateways CRD from the cluster

data "kubernetes_resource" "gateways_crd" {
  api_version = "apiextensions.k8s.io/v1"
  kind        = "CustomResourceDefinition"

  metadata {
    name = "gateways.gateway.networking.k8s.io"
  }
}
