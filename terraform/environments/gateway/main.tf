module "gateway" {
  source = "../../modules/private-http-api"

  name                       = local.name
  vpc_link_subnet_ids        = local.eks_subnet_ids
  backend_listener_arn       = aws_lb_listener.probe.arn
  vpc_link_security_group_id = aws_security_group.vpc_link.id
  allowed_origins            = var.allowed_origins
  route_keys                 = var.route_keys
  authorizer_id              = var.authorizer_id
  authorization_type         = var.authorization_type
  throttling_burst_limit     = 50
  throttling_rate_limit      = 25
  log_retention_days         = 7
}

data "aws_eks_node_group" "probe" {
  cluster_name    = var.eks_cluster_name
  node_group_name = var.eks_node_group_name
}

data "aws_eks_cluster" "probe" {
  name = var.eks_cluster_name
}

locals {
  node_group_asg_name = data.aws_eks_node_group.probe.resources[0].autoscaling_groups[0].name
  eks_vpc_id          = data.aws_eks_cluster.probe.vpc_config[0].vpc_id
  eks_subnet_ids      = data.aws_eks_cluster.probe.vpc_config[0].subnet_ids
  eks_node_sg_id      = data.aws_eks_cluster.probe.vpc_config[0].cluster_security_group_id
}

resource "aws_security_group" "probe_nlb" {
  name_prefix = "${local.name}-nlb-"
  description = "Entrada do NLB somente pelo VPC Link e saida somente para o NodePort EKS."
  vpc_id      = local.eks_vpc_id

  ingress = []
  egress  = []

  tags = { Name = "${local.name}-nlb" }
}

resource "aws_security_group" "vpc_link" {
  name_prefix = "${local.name}-vpclink-"
  description = "SG dedicado das ENIs do API Gateway VPC Link."
  vpc_id      = local.eks_vpc_id

  ingress = []
  egress  = []

  tags = { Name = "${local.name}-vpclink" }
}

resource "aws_vpc_security_group_egress_rule" "vpc_link_to_nlb" {
  security_group_id            = aws_security_group.vpc_link.id
  description                  = "VPC Link para listener HTTP do NLB interno."
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.probe_nlb.id
}

resource "aws_vpc_security_group_ingress_rule" "nlb_from_vpc_link" {
  security_group_id            = aws_security_group.probe_nlb.id
  description                  = "Entrada no NLB somente das ENIs do VPC Link."
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.vpc_link.id
}

resource "aws_vpc_security_group_egress_rule" "nlb_to_eks_nodes" {
  security_group_id            = aws_security_group.probe_nlb.id
  description                  = "NLB para o NodePort do backend de prova."
  ip_protocol                  = "tcp"
  from_port                    = 32080
  to_port                      = 32080
  referenced_security_group_id = local.eks_node_sg_id
}

resource "aws_vpc_security_group_ingress_rule" "eks_nodes_from_nlb" {
  security_group_id            = local.eks_node_sg_id
  description                  = "Aceita o NodePort somente do NLB privado do Gateway."
  ip_protocol                  = "tcp"
  from_port                    = 32080
  to_port                      = 32080
  referenced_security_group_id = aws_security_group.probe_nlb.id
}

resource "aws_lb" "probe" {
  name                             = "${var.environment}-gateway-probe"
  internal                         = true
  load_balancer_type               = "network"
  subnets                          = local.eks_subnet_ids
  security_groups                  = [aws_security_group.probe_nlb.id]
  enable_cross_zone_load_balancing = true

  tags = { Name = "${local.name}-nlb" }
}

resource "aws_lb_target_group" "probe" {
  name                 = "${var.environment}-gateway-probe"
  port                 = 32080
  protocol             = "TCP"
  target_type          = "instance"
  vpc_id               = local.eks_vpc_id
  preserve_client_ip   = false
  deregistration_delay = 30

  health_check {
    enabled             = true
    protocol            = "HTTP"
    port                = "traffic-port"
    path                = "/health"
    matcher             = "200-399"
    interval            = 30
    healthy_threshold   = 3
    unhealthy_threshold = 3
  }

  tags = { Name = "${local.name}-target" }
}

resource "aws_lb_listener" "probe" {
  load_balancer_arn = aws_lb.probe.arn
  port              = 80
  protocol          = "TCP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.probe.arn
  }
}

resource "aws_autoscaling_attachment" "probe" {
  autoscaling_group_name = local.node_group_asg_name
  lb_target_group_arn    = aws_lb_target_group.probe.arn
}
