# TFLint config for both stacks (used by .github/workflows/terraform.yml):
#   tflint --chdir=terraform/<stack> --config=$PWD/terraform/.tflint.hcl
config {
  # Registry modules are checked by Trivy and Checkov; TFLint looks at our own code.
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

# AWS rules: invalid instance types, deprecated arguments and similar mistakes, before plan.
plugin "aws" {
  enabled = true
  version = "0.50.0"
  source  = "github.com/terraform-linters/tflint-ruleset-aws"
}
