terraform {
  backend "gcs" {
    bucket = "tt-kc-dev-tfstate"
    prefix = "contracts"
  }
  required_providers {
    google = { source = "hashicorp/google" }
  }
}

provider "google" {
  project = "tt-kc-dev"
  region  = "us-central1"
}

# One quality scan per contract file in contracts/
locals {
  contracts = {
    for f in fileset("${path.module}/contracts", "*.yaml") :
    trimsuffix(f, ".yaml") => yamldecode(file("${path.module}/contracts/${f}"))
  }
}

resource "google_dataplex_datascan" "contract" {
  for_each     = local.contracts
  location     = "us-central1"
  data_scan_id = "cafe-${each.key}-contract"
  labels       = { owner = each.value.owner }

  data {
    resource = "//bigquery.googleapis.com/projects/tt-kc-dev/datasets/${each.value.dataset}/tables/${each.value.table}"
  }

  execution_spec {
    trigger {
      on_demand {}
    }
  }

  data_quality_spec {
    dynamic "rules" {
      for_each = each.value.rules
      content {
        name      = rules.value.name
        column    = try(rules.value.column, null)
        dimension = rules.value.dimension # every rule must name its dimension
        threshold = try(rules.value.threshold, null)

        dynamic "non_null_expectation" {
          for_each = try(rules.value.non_null, false) ? [1] : []
          content {}
        }
        dynamic "range_expectation" {
          for_each = can(rules.value.range) ? [rules.value.range] : []
          content {
            min_value = try(range_expectation.value.min, null)
            max_value = try(range_expectation.value.max, null)
          }
        }
        dynamic "set_expectation" {
          for_each = can(rules.value.set) ? [rules.value.set] : []
          content {
            values = set_expectation.value
          }
        }
        dynamic "uniqueness_expectation" {
          for_each = try(rules.value.unique, false) ? [1] : []
          content {}
        }
      }
    }
  }
}
