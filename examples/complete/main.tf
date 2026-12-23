terraform {
  required_version = ">= 1.9"

  required_providers {
    kubectl = {
      source  = "alekc/kubectl"
      version = ">= 2.1"
    }
  }
}

provider "kubectl" {
  config_path      = "~/.kube/config"
  load_config_file = true
}

module "gateway_api_crds" {
  source  = "nepalevov/gateway-api-crds/kubectl"
  version = "~> 1.0"

  # Set to false to make the module a no-op (e.g. per environment)
  create = true

  gateway_api_version = "v1.4.1"

  # "remote": download the manifests from the upstream GitHub release
  # "bundled" (default): use the manifests vendored in this module
  manifests_source = "remote"

  # curl -sL https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.1/standard-install.yaml | sha256sum
  manifests_sha256 = "73b91b77f6be023a8c92c969fc664e5bd3b1a28aea59eac9ebc904607354dad2"

  # Server-side apply identity
  field_manager = "platform-gateway-api-crds"

  # Take over fields owned by other field managers
  force_conflicts = true

  keep_crds_on_destroy = true
}

resource "kubectl_manifest" "gateway_class" {
  yaml_body = yamlencode({
    apiVersion = "gateway.networking.k8s.io/v1"
    kind       = "GatewayClass"
    metadata = {
      name = "example"
    }
    spec = {
      controllerName = "example.com/gateway-controller"
    }
  })

  # The output is known only after the CRDs are applied
  depends_on = [module.gateway_api_crds.gateway_api_version]
}

output "gateway_api_version" {
  description = "Gateway API version installed in the cluster"
  value       = module.gateway_api_crds.gateway_api_version
}
