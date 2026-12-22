terraform {
  backend "gcs" {
    bucket = "sl-minetest-v2-tfstate"
    prefix = "infra/state"
  }
}