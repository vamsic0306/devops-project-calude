# variables.tf
# terraform/variables.tf
variable "region"        { default = "ap-south-1" }
variable "cluster_name"  { default = "shopease-eks" }
variable "env"           { default = "production" }
variable "k8s_version"   { default = "1.29" }
variable "node_type"     { default = "t3.medium" }
variable "min_nodes"     { default = 2 }
variable "max_nodes"     { default = 6 }
variable "desired_nodes" { default = 3 }