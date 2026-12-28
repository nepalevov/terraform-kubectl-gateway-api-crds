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

  verified = local.expected_sha256 == null || local.content_sha256 == local.expected_sha256

  # HACK: parsed natively, not by `data.kubectl_file_documents`: its keys are unknown at plan time under a module-level `depends_on`, which breaks `for_each`
  # The regex skips chunks without a top-level key (e.g. the license header) because `yamldecode()` fails on them
  # output: { "<Kind>/<name>" = "<yaml>" }
  manifests = {
    for d in split("\n---\n", "\n${local.content == null ? "" : local.content}\n") :
    "${yamldecode(d).kind}/${yamldecode(d).metadata.name}" => d
    if local.verified && can(regex("(?m)^[^#[:space:]]", d))
  }
}
