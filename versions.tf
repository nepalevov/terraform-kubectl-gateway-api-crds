terraform {
  required_version = ">= 1.9"

  required_providers {
    kubectl = {
      source  = "alekc/kubectl"
      version = ">= 2.1"
    }
    http = {
      source  = "hashicorp/http"
      version = ">= 3.4"
    }
  }
}
