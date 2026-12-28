# Unit tests. Offline: nothing here talks to a Kubernetes cluster or to GitHub
#
# Run: terraform test

provider "kubectl" {
  host             = "https://127.0.0.1:1"
  load_config_file = false
}

mock_provider "http" {}

variables {
  # any bundled version that is not the latest one (otherwise "pinned" and "default" cannot be told apart)
  bundled_version = "v1.6.0"
  # any version that is not bundled (does not need to exist in the upstream)
  unbundled_version = "v9.9.9"
}

run "create_false_is_a_noop" {
  command = plan

  variables {
    create = false
  }

  assert {
    condition     = length(kubectl_manifest.this) == 0
    error_message = "0 manifests are expected to be planned when create = false"
  }
}

run "manifests_are_planned_by_default" {
  command = plan

  assert {
    condition     = length(kubectl_manifest.this) > 0
    error_message = "at least 1 manifest is expected"
  }
}

run "latest_bundled_version_is_the_default" {
  command = plan

  assert {
    condition = strcontains(
      kubectl_manifest.this["CustomResourceDefinition/gateways.gateway.networking.k8s.io"].yaml_body,
      "gateway.networking.k8s.io/bundle-version: ${jsondecode(file("manifests/index.json")).latest}\n"
    )
    error_message = "without a pinned version, the gateways CRD is expected to be the latest bundled (marked `latest` in manifests/index.json)"
  }
}

run "pinned_version_is_used" {
  command = plan

  variables {
    gateway_api_version = var.bundled_version
  }

  assert {
    condition = strcontains(
      kubectl_manifest.this["CustomResourceDefinition/gateways.gateway.networking.k8s.io"].yaml_body,
      "gateway.networking.k8s.io/bundle-version: ${var.bundled_version}\n"
    )
    error_message = "the gateways CRD is expected to be exactly the pinned version"
  }
}

run "only_crds_wait_for_establishment" {
  command = plan

  assert {
    condition = alltrue([
      for k, r in kubectl_manifest.this : length(r.wait_for) == (startswith(k, "CustomResourceDefinition/") ? 1 : 0)
    ])
    error_message = "every CRD (and nothing else) is expected to wait for the Established condition"
  }
}

run "every_document_is_planned" {
  command = plan

  assert {
    # the regex counts top-level `kind:` lines directly
    condition     = length(kubectl_manifest.this) == length(regexall("(?m)^kind:", file("manifests/${jsondecode(file("manifests/index.json")).latest}.yaml")))
    error_message = "the number of planned manifests must exactly match the file"
  }
}

run "keys_are_kind_and_name" {
  command = plan

  assert {
    condition     = alltrue([for k in keys(kubectl_manifest.this) : can(regex("^[A-Za-z]+/[^/]+$", k))])
    error_message = "every key is expected to have the form <Kind>/<name>, got: ${join(", ", keys(kubectl_manifest.this))}"
  }
}

run "defaults_reach_every_manifest" {
  command = plan

  assert {
    condition = alltrue([
      for k, r in kubectl_manifest.this :
      r.server_side_apply && r.apply_only && r.force_conflicts && r.field_manager == "terraform-kubectl-gateway-api-crds"
    ])
    error_message = "every manifest is expected to have server_side_apply = true, apply_only = true, force_conflicts = true and field_manager = \"terraform-kubectl-gateway-api-crds\""
  }
}

run "keep_crds_on_destroy_false_reaches_every_manifest" {
  command = plan

  variables {
    keep_crds_on_destroy = false
  }

  assert {
    condition     = alltrue([for k, r in kubectl_manifest.this : !r.apply_only])
    error_message = "apply_only is expected to be the inverse of keep_crds_on_destroy"
  }
}

run "force_conflicts_false_reaches_every_manifest" {
  command = plan

  variables {
    force_conflicts = false
  }

  assert {
    condition     = alltrue([for k, r in kubectl_manifest.this : !r.force_conflicts])
    error_message = "every manifest is expected to not take over fields owned by other field managers"
  }
}

run "custom_field_manager_reaches_every_manifest" {
  command = plan

  variables {
    field_manager = join("", [for i in range(128) : "a"]) # the longest name Kubernetes accepts
  }

  assert {
    condition     = alltrue([for k, r in kubectl_manifest.this : r.field_manager == var.field_manager && length(r.field_manager) == 128])
    error_message = "every manifest is expected to be applied by the custom field manager"
  }
}

run "empty_field_manager_is_rejected" {
  command = plan

  variables {
    field_manager = ""
  }

  expect_failures = [var.field_manager]
}

run "too_long_field_manager_is_rejected" {
  command = plan

  variables {
    field_manager = join("", [for i in range(129) : "a"]) # 1 over the Kubernetes limit of 128
  }

  expect_failures = [var.field_manager]
}

run "unbundled_version_is_rejected_in_bundled_mode" {
  command = plan

  variables {
    gateway_api_version = var.unbundled_version
  }

  expect_failures = [var.gateway_api_version]
}

run "version_without_leading_v_is_rejected" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = "9.9.9"
    manifests_sha256    = "0000000000000000000000000000000000000000000000000000000000000000" # silence the "unverified" check
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = "apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: fake\n"
    }
  }

  expect_failures = [var.gateway_api_version]
}

run "remote_without_a_version_is_rejected" {
  command = plan

  variables {
    manifests_source = "remote"
  }

  expect_failures = [var.gateway_api_version]
}

run "unknown_manifests_source_is_rejected" {
  command = plan

  variables {
    manifests_source = "git"
  }

  expect_failures = [var.manifests_source]
}

run "malformed_sha256_is_rejected" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = var.unbundled_version # an unbundled version silences the "already bundled" check
    manifests_sha256    = "ABC"                 # intentionally not a lowercase hex sha256
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = "apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: fake\n"
    }
  }

  expect_failures = [var.manifests_sha256]
}

run "failed_download_is_reported" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = var.unbundled_version
    manifests_sha256    = "0000000000000000000000000000000000000000000000000000000000000000"
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 404
      response_body = "Not Found"
    }
  }

  expect_failures = [data.http.this[0]]
}

run "tampered_download_of_a_bundled_version_is_rejected" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = var.bundled_version
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = "tampered"
    }
  }

  expect_failures = [
    terraform_data.checksum[0],
    check.remote_manifests_already_bundled # ignore the "already bundled" check
  ]
}

run "wrong_explicit_sha256_is_rejected" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = var.unbundled_version
    manifests_sha256    = "0000000000000000000000000000000000000000000000000000000000000000"
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = "apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: fake\n"
    }
  }

  expect_failures = [terraform_data.checksum[0]]
}

run "matching_explicit_sha256_is_accepted" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = var.unbundled_version
    manifests_sha256    = sha256("apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: fake\n")
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = "apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: fake\n"
    }
  }

  assert {
    condition     = length(kubectl_manifest.this) == 1
    error_message = "the 1 document of the verified download is expected to be planned"
  }
}

run "unbundled_version_without_sha256_warns" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = "v9.9.9" # not bundled
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = "apiVersion: v1\nkind: ConfigMap\nmetadata:\n  name: fake\n"
    }
  }

  expect_failures = [check.remote_manifests_unverified]
}

run "bundled_version_in_remote_mode_warns" {
  command = plan

  variables {
    manifests_source    = "remote"
    gateway_api_version = var.bundled_version
  }

  override_data {
    target = data.http.this[0]
    values = {
      status_code   = 200
      response_body = file("manifests/v1.6.0.yaml") # keep in sync with var.bundled_version
    }
  }

  expect_failures = [check.remote_manifests_already_bundled]
}
