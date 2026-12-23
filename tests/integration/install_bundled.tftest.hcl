# Integration test: a plain install of a bundled version on a real cluster. Needs a kind cluster without Gateway API CRDs preinstalled
#
# Run: terraform init -test-directory=tests/integration && terraform test -test-directory=tests/integration -filter=tests/integration/install_bundled.tftest.hcl

provider "kubectl" {
  config_context = "kind-terraform-testing" # HACK: additional protection by hardcoding the context name, so that the test does not accidentally run against a real cluster
}

# Only for tests; used by the `helper` module, to read the CRD back from the cluster
provider "kubernetes" {
  config_context = "kind-terraform-testing"
}

variables {
  keep_crds_on_destroy = false # cleanup after the test passes
}

run "install_latest" {
  command = apply

  variables {
    gateway_api_version = jsondecode(file("manifests/index.json")).latest
  }

  assert {
    condition     = length(kubectl_manifest.this) > 0
    error_message = "at least 1 manifest is expected to be applied"
  }

  # `live_uid` is read from the cluster: the object exists. `drift` is empty when the live object matches the manifest
  assert {
    condition     = alltrue([for k, r in kubectl_manifest.this : r.live_uid != "" && r.drift == ""])
    error_message = "every manifest is expected to exist in the cluster and match what was applied"
  }
}

run "crd_is_at_latest" {
  module {
    source = "./tests/integration/helper"
  }

  assert {
    condition     = output.bundle_version == jsondecode(file("manifests/index.json")).latest
    error_message = "the gateways CRD in the cluster is expected to be at the latest bundled version, got '${output.bundle_version}'"
  }
}
