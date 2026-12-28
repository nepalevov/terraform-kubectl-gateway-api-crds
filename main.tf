resource "terraform_data" "checksum" {
  count = var.create ? 1 : 0

  lifecycle {
    precondition {
      condition     = local.verified
      error_message = "Gateway API ${local.version} manifests checksum mismatch: expected ${coalesce(local.expected_sha256, "none")}, got ${coalesce(local.content_sha256, "none")}"
    }
  }
}

resource "kubectl_manifest" "this" {
  for_each = local.manifests

  yaml_body = each.value

  server_side_apply = true # HACK: Required to avoid 256 KiB client-side `last-applied-configuration` annotation limit
  field_manager     = var.field_manager
  force_conflicts   = var.force_conflicts

  apply_only = var.keep_crds_on_destroy

  dynamic "wait_for" {
    for_each = startswith(each.key, "CustomResourceDefinition/") ? [1] : []

    content {
      condition {
        type   = "Established"
        status = "True"
      }
    }
  }
}

check "remote_manifests_unverified" {
  assert {
    condition     = !(var.create && local.remote && local.expected_sha256 == null)
    error_message = "Variable `manifests_sha256` is not set, Gateway API ${local.version} manifest can't be verified"
  }
}

check "remote_manifests_already_bundled" {
  assert {
    condition     = !(var.create && local.remote && local.bundled)
    error_message = "Gateway API ${local.version} is already bundled, consider removing `manifests_source` (or set it to \"bundled\")"
  }
}
