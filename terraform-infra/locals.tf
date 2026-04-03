# Single source of truth for repo paths under this Terraform root.
# Pass these into modules so asset sources and Lambda zip outputs stay aligned.
locals {
  # abspath avoids fragile ./assets when modules evaluate file() paths.
  assets_dir       = abspath("${path.root}/assets")
  lambda_build_dir = abspath("${path.root}/build/lambda")
}
