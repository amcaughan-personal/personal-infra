include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "${get_repo_root()}/infra/aws/terragrunt/modules/service-linked-roles"
}

inputs = {
  services = [
    # EC2 Spot: without it, spot requests (e.g. eks-platform's Karpenter nodes) fail and
    # fall back to on-demand.
    "spot.amazonaws.com",
    # EKS: whoever creates a cluster or node group needs these to exist, or be allowed to create
    # roles. eks-platform's cluster-up role isn't.
    "eks.amazonaws.com",
    "eks-nodegroup.amazonaws.com",
  ]
}
