#!/bin/bash

# Exit the script immediately if any command fails
set -e

REGION="asia-south1"

echo "Fetching your current Cloud Shell IP..."
MY_IP=$(curl -s ifconfig.me)/32
echo "Your IP is $MY_IP"

echo "==========================================="
echo " Phase 1: Networking & VPC Peering"
echo "==========================================="
gcloud compute networks create app-vpc --subnet-mode=custom
gcloud compute networks create shared-vpc --subnet-mode=custom

gcloud compute networks subnets create app-subnet --network=app-vpc --range=10.0.0.0/24 --region=$REGION
gcloud compute networks subnets create shared-subnet --network=shared-vpc --range=10.1.0.0/24 --region=$REGION

gcloud compute networks peerings create app-to-shared --network=app-vpc --peer-network=shared-vpc
gcloud compute networks peerings create shared-to-app --network=shared-vpc --peer-network=app-vpc

gcloud compute firewall-rules create allow-internal-peering --network=app-vpc --allow=tcp,udp,icmp --source-ranges=10.1.0.0/24
gcloud compute firewall-rules create allow-health-checks --network=app-vpc --allow=tcp --source-ranges=130.211.0.0/22,35.191.0.0/16

gcloud compute routers create app-router --network=app-vpc --region=$REGION
gcloud compute routers nats create app-nat --router=app-router --region=$REGION --auto-allocate-nat-external-ips --nat-all-subnet-ip-ranges

echo "==========================================="
echo " Phase 2: Secure Kubernetes (GKE) Setup"
echo "==========================================="
gcloud container clusters create secure-app-cluster \
    --region=$REGION \
    --network=app-vpc \
    --subnetwork=app-subnet \
    --num-nodes=1 \
    --disk-size=50GB \
    --enable-ip-alias \
    --enable-private-nodes \
    --master-ipv4-cidr=172.16.0.0/28 \
    --enable-master-authorized-networks \
    --master-authorized-networks=$MY_IP

# Ensure kubectl is configured to use the newly created cluster
gcloud container clusters get-credentials secure-app-cluster --region=$REGION

echo "==========================================="
echo " Phase 3: Cloud Armor Security Policy"
echo "==========================================="
gcloud compute security-policies create app-security-policy --description="Policy to protect GKE Ingress"
gcloud compute security-policies rules create 1000 --security-policy=app-security-policy --action=deny-403 --src-ip-ranges="203.0.113.0/24" --description="Block malicious IP range"
gcloud compute security-policies rules create 2000 --security-policy=app-security-policy --action=deny-403 --expression="evaluatePreconfiguredExpr('sqli-v33-stable')" --description="Block SQL Injection attacks"

echo "==========================================="
echo " Phase 4: Application Deployment"
echo "==========================================="
# Create the YAML file dynamically using a Heredoc
cat <<EOF > infrastructure.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: secure-app
spec:
  replicas: 1
  selector:
    matchLabels:
      app: secure-app
  template:
    metadata:
      labels:
        app: secure-app
    spec:
      containers:
      - name: echoserver
        image: gcr.io/google-containers/echoserver:1.4
        ports:
        - containerPort: 8080
---
apiVersion: v1
kind: Service
metadata:
  name: secure-app-svc
  annotations:
    cloud.google.com/backend-config: '{"default": "app-backend-config"}'
spec:
  type: NodePort
  selector:
    app: secure-app
  ports:
  - port: 80
    targetPort: 8080
---
apiVersion: cloud.google.com/v1
kind: BackendConfig
metadata:
  name: app-backend-config
spec:
  securityPolicy:
    name: "app-security-policy"
---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: secure-app-ingress
spec:
  defaultBackend:
    service:
      name: secure-app-svc
      port:
        number: 80
EOF

# Apply the generated YAML file to the cluster
kubectl apply -f infrastructure.yaml

echo "==========================================="
echo " Deployment Triggered Successfully!"
echo " Run: 'kubectl get ingress secure-app-ingress --watch' to see when your public IP is ready."
echo "==========================================="