# terraform-kubectl-gateway-api-crds

Terraform module which installs the [Kubernetes Gateway API](https://github.com/kubernetes-sigs/gateway-api) standard-channel Custom Resource Definitions (CRDs) into a cluster.

- **Bundled** mode (default): the official `standard-install.yaml` of every [supported release](manifests/) is vendored in this module, nothing is downloaded per run
- **Remote** mode: module downloads manifests from the upstream (GitHub release), so you can install a version even before this module bundles it
- Server-side apply, adopting existing CRDs and taking their ownership
- Never deletes the CRDs on destroy (default) to avoid accidental removal of related resources (Gateways, HTTPRoutes, etc.)

## Usage

```hcl
provider "kubectl" {
  config_path = "~/.kube/config"
}

module "gateway_api_crds" {
  source  = "nepalevov/gateway-api-crds/kubectl"
  version = "~> 1.0"

  gateway_api_version = "v1.7.1"
}
```

> [!tip]
> Always pin `gateway_api_version`. When unset (default), the module installs the **latest** version it bundles, so upgrading the module itself can lead to unintentional CRDs upgrade

See [examples](https://github.com/nepalevov/terraform-kubectl-gateway-api-crds/tree/main/examples) for complete configurations

### Install a custom version

[Bundled versions](manifests/) are the stable releases `>= v1.5.0`. Custom version can be installed with `manifests_source = "remote"`:

```hcl
module "gateway_api_crds" {
  source  = "nepalevov/gateway-api-crds/kubectl"
  version = "~> 1.0"

  manifests_source    = "remote"
  gateway_api_version = "v1.4.1"
  manifests_sha256    = "<sha256>" # curl -sL https://github.com/kubernetes-sigs/gateway-api/releases/download/v1.4.1/standard-install.yaml | sha256sum
}
```

- If a given version is already bundled:
  - the bundled checksum is verified automatically
  - a warning appears suggesting to use the bundled copy instead
- Optionally specify a `manifests_sha256`; otherwise Terraform prints a warning

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.9 |
| <a name="requirement_http"></a> [http](#requirement\_http) | >= 3.4 |
| <a name="requirement_kubectl"></a> [kubectl](#requirement\_kubectl) | >= 2.1 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_http"></a> [http](#provider\_http) | >= 3.4 |
| <a name="provider_kubectl"></a> [kubectl](#provider\_kubectl) | >= 2.1 |
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

## Resources

| Name | Type |
| ---- | ---- |
| [kubectl_manifest.this](https://registry.terraform.io/providers/alekc/kubectl/latest/docs/resources/manifest) | resource |
| [terraform_data.checksum](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [http_http.this](https://registry.terraform.io/providers/hashicorp/http/latest/docs/data-sources/http) | data source |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_create"></a> [create](#input\_create) | Whether to install the Gateway API CRDs | `bool` | `true` | no |
| <a name="input_field_manager"></a> [field\_manager](#input\_field\_manager) | Server-side apply field manager name used for the CRDs | `string` | `"terraform-kubectl-gateway-api-crds"` | no |
| <a name="input_force_conflicts"></a> [force\_conflicts](#input\_force\_conflicts) | Whether to take over fields owned by other field managers (kubectl, Helm, a controller) when applying. Set to `false` to fail on conflicts instead | `bool` | `true` | no |
| <a name="input_gateway_api_version"></a> [gateway\_api\_version](#input\_gateway\_api\_version) | Gateway API release version to install, e.g. `v1.7.1`. When `null`, the latest vendored version will be used | `string` | `null` | no |
| <a name="input_keep_crds_on_destroy"></a> [keep\_crds\_on\_destroy](#input\_keep\_crds\_on\_destroy) | Whether the CRDs stay in the cluster when this module is destroyed or removed. Warning: deleting a CRD deletes every Gateway, HTTPRoute, etc. of that kind in the cluster | `bool` | `true` | no |
| <a name="input_manifests_sha256"></a> [manifests\_sha256](#input\_manifests\_sha256) | Expected SHA-256 for a given version of `standard-install.yaml` for `manifests_source = "remote"` mode | `string` | `null` | no |
| <a name="input_manifests_source"></a> [manifests\_source](#input\_manifests\_source) | Where the manifests come from: `bundled` (vendored in this module, default) or `remote` (downloaded from the upstream GitHub release) | `string` | `"bundled"` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_gateway_api_version"></a> [gateway\_api\_version](#output\_gateway\_api\_version) | Gateway API version. Reference it from dependent resources to wait until the CRDs are applied |
<!-- END_TF_DOCS -->

## FAQ

### I already have CRDs in the cluster, what will happen?

CRDs will be adopted without `terraform import`. The module applies CRDs with [server-side apply](https://kubernetes.io/docs/reference/using-api/server-side-apply/). Fields owned by another field manager (e.g. `kubectl`, a Helm chart, a gateway controller) are taken over because `force_conflicts` defaults to `true`; set it to `false` to fail on conflicts instead

Make sure nothing else keeps reconciling the CRDs afterwards (for example disable the CRD installation of your gateway controller's chart), otherwise the two will overwrite each other. Do not use this module on clusters where the platform manages the Gateway API CRDs for you (for example GKE with the managed Gateway controller), check your platform's documentation

### How do I upgrade or downgrade?

Upgrading `gateway_api_version` is a plain apply. Upstream's `safe-upgrades` admission policy (installed by the bundle) rejects installing a version older than the policy's floor (e.g. for `v1.7.x` reject anything before `v1.7.0`) and rejects installing experimental CRDs over standard ones

The error message names the policy; delete the `safe-upgrades.gateway.networking.k8s.io` `ValidatingAdmissionPolicy` yourself if you really need to override it

### What happens to the CRDs on `terraform destroy`?

Nothing, by default. Deleting a CRD deletes every `Gateway`, `HTTPRoute`, etc resources of that kind in the cluster, so with `keep_crds_on_destroy = true` (the default) `terraform destroy` and removing the module leave the CRDs in the cluster

To remove them, either run `kubectl delete crd <name>` yourself, or set `keep_crds_on_destroy = false` before destroying

### Why does my `kubernetes_manifest` of type `Gateway` fail with "no matches for kind" on a fresh cluster?

Kubernetes provider requires CRDs to exist at **plan** time, so if you're deploying Gateway API objects (`Gateway`/`HTTPRoute`/etc) from the same Terraform code, apply this module first (e.g. `terraform apply -target=module.gateway_api_crds`) or consider using `kubectl_manifest` for your `Gateway`/`HTTPRoute` objects.

It's also a good idea to reference the `gateway_api_version` output in the `depends_on` to order resources installation after the CRDs

### Can I use `depends_on` on the module call?

Yes, with bundled manifests, e.g `depends_on = [module.eks]` works fine.

It does **not** work with remote manifests (`manifests_source = "remote"`), or with a `gateway_api_version` that is only known after apply (for example, taken from another resource's output). Terraform can't read the manifests during plan and fails with `Invalid for_each argument`

In that cases, either use the bundled manifests with a static `gateway_api_version`, or apply the dependency first (`terraform apply -target=module.eks`) and then run a normal apply

### Why is my plan so large?

The provider prints every manifest in the plan (`yaml_body_parsed`), so a first install prints a huge diff. An upgrade prints only the **changed** CRD schemas.

The module keeps this output on purpose: CRDs contain no secrets, and the diff is the only way to see what an upgrade changes in the cluster before applying. Masking it would shrink the plan but hide that.

CI/CD tools with log size limits may truncate the output; review the [Gateway API release notes](https://github.com/kubernetes-sigs/gateway-api/releases) for the changes

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md)
