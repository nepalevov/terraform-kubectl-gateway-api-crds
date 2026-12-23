# Contributing

## Development

- Run `pre-commit run -a` before pushing (requires Terraform, TFLint, terraform-docs, ShellCheck, actionlint)
- Run `terraform test` for the offline unit tests in [`tests/`](tests)
- When behavior towards the cluster changes, also verify against a real cluster with the integration tests in [`tests/integration`](tests/integration): `terraform init -test-directory=tests/integration && terraform test -test-directory=tests/integration`. We recommend a fresh [kind](https://kind.sigs.k8s.io/) cluster named `terraform-testing`, created with `kind create cluster --name terraform-testing`
- Pull request titles must follow [Conventional Commits](https://www.conventionalcommits.org/) specification

## How the bundled manifests are maintained

`manifests/` contains byte-for-byte copies of each stable upstream release's `standard-install.yaml`, indexed (with SHA-256 and the tag's commit) in `manifests/index.json`

Terraform module verifies the bundled file against the index on every plan

A weekly workflow runs [`scripts/vendor.sh`](scripts/vendor.sh), which downloads new stable releases and opens a pull request. Merging it releases a new minor version of this module
