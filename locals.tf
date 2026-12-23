locals {
  # { latest, versions = { <tag> = { sha256, ... } } }
  index = jsondecode(file("${path.module}/manifests/index.json"))

  remote  = var.manifests_source == "remote"
  version = coalesce(var.gateway_api_version, local.index.latest)
  bundled = contains(keys(local.index.versions), local.version)

  # In bundled mode the checksum always comes from the index; in remote mode - explicit input, then the index lookup (if exists)
  expected_sha256 = local.remote && var.manifests_sha256 != null ? var.manifests_sha256 : try(local.index.versions[local.version].sha256, null)

  content = !var.create ? null : (local.remote ? one(data.http.this[*].response_body) : file("${path.module}/manifests/${local.version}.yaml"))

  # HACK: computed separately (not inline in the precondition), so a failed checksum condition references only the hash and does not dump the whole manifest into the error log
  content_sha256 = local.content == null ? null : sha256(local.content)

  manifests = var.create ? data.kubectl_file_documents.this[0].manifests : {}
}
