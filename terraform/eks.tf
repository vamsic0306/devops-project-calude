# eks.tf
# terraform/eks.tf
module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.2.0"

  cluster_name    = var.cluster_name
  cluster_version = var.k8s_version

  vpc_id                         = module.vpc.vpc_id
  subnet_ids                     = module.vpc.private_subnets
  cluster_endpoint_public_access = true

  # EKS Managed Add-ons
  cluster_addons = {
    coredns                = { most_recent = true }
    kube-proxy             = { most_recent = true }
    vpc-cni                = { most_recent = true }
    aws-ebs-csi-driver     = { most_recent = true }
  }

  # Node Groups
  eks_managed_node_groups = {
    main = {
      name           = "shopease-node-group"
      instance_types = [var.node_type]
      min_size       = var.min_nodes
      max_size       = var.max_nodes
      desired_size   = var.desired_nodes

      # Spot instances for non-prod (50% cheaper)
      capacity_type  = "ON_DEMAND"

      labels = { role = "application" }
      taints = []

      iam_role_additional_policies = {
        AmazonEBSCSIDriverPolicy = "arn:aws:iam::aws:policy/service-role/AmazonEBSCSIDriverPolicy"
      }

      update_config = { max_unavailable_percentage = 33 }
    }

    # Spot node group for non-critical workloads
    spot = {
      name           = "shopease-spot-group"
      instance_types = ["t3.medium", "t3a.medium", "t3.large"]
      min_size       = 0
      max_size       = 10
      desired_size   = 0
      capacity_type  = "SPOT"
      labels         = { role = "spot" }
      taints = [{
        key    = "spot"
        value  = "true"
        effect = "NO_SCHEDULE"
      }]
    }
  }

  tags = { Environment = var.env }
}

# OIDC Provider for IRSA (IAM Roles for Service Accounts)
data "aws_iam_openid_connect_provider" "eks" {
  url = module.eks.cluster_oidc_issuer_url
  depends_on = [module.eks]
}

# IAM Role for AWS Load Balancer Controller
module "lb_controller_irsa" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role-for-service-accounts-eks"
  role_name = "aws-load-balancer-controller"
  attach_load_balancer_controller_policy = true
  oidc_providers = {
    main = {
      provider_arn               = module.eks.oidc_provider_arn
      namespace_service_accounts = ["kube-system:aws-load-balancer-controller"]
    }
  }
}