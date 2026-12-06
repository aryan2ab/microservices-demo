terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

variable "my_ip_cidr" {
  type        = string
  description = "Your public IP as x.x.x.x/32"
}

provider "aws" {
  region = "ap-southeast-2"
}

data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_security_group" "boutique" {
  name        = "online-boutique-tf-sg"
  description = "SSH and frontend from my IP only"

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }
  ingress {
    from_port   = 30326
    to_port     = 30326
    protocol    = "tcp"
    cidr_blocks = [var.my_ip_cidr]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_instance" "boutique" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = "t3.small"
  availability_zone      = "ap-southeast-2b"
  key_name               = "online-boutique-key"
  vpc_security_group_ids = [aws_security_group.boutique.id]

  root_block_device {
    volume_size           = 20
    volume_type           = "gp3"
    delete_on_termination = true
  }

  user_data = <<-EOT
    #!/bin/bash
    exec > /var/log/boutique-setup.log 2>&1
    set -x
    dd if=/dev/zero of=/swapfile bs=1M count=2048
    chmod 600 /swapfile
    mkswap /swapfile
    swapon /swapfile
    echo '/swapfile none swap sw 0 0' >> /etc/fstab
    dnf install -y git
    curl -sfL https://get.k3s.io | sh -
    export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
    until k3s kubectl get nodes 2>/dev/null | grep -q ' Ready'; do sleep 5; done
    git clone https://github.com/aryan2ab/microservices-demo.git /home/ec2-user/microservices-demo
    chown -R ec2-user:ec2-user /home/ec2-user/microservices-demo
    k3s kubectl create namespace boutique
    k3s kubectl apply -n boutique -k /home/ec2-user/microservices-demo/kubernetes-manifests
    mkdir -p /home/ec2-user/.kube
    cp /etc/rancher/k3s/k3s.yaml /home/ec2-user/.kube/config
    chown -R ec2-user:ec2-user /home/ec2-user/.kube
    echo "SETUP FINISHED"
  EOT

  tags = {
    Name = "online-boutique-k3s-terraform"
  }
}

output "public_ip" {
  value = aws_instance.boutique.public_ip
}

output "frontend_url" {
  value = "http://${aws_instance.boutique.public_ip}:30326"
}