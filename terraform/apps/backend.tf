terraform {
  backend "gcs" {
    bucket = "sl-minetest-v2-tfstate"
    prefix = "apps/state"
  }
}