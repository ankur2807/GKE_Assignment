REGION="asia-south1"

echo "1. Deleting Kubernetes Resources (This tears down the Load Balancer)..."
# We delete the ingress and service first to ensure the external load balancer is properly destroyed
kubectl delete ingress secure-app-ingress
kubectl delete service secure-app-svc
kubectl delete deployment secure-app
kubectl delete backendconfig app-backend-config

echo "2. Deleting GKE Cluster (This will take 5-10 minutes)..."
gcloud container clusters delete secure-app-cluster --region=$REGION --quiet

echo "3. Deleting Cloud Armor Security Policy..."
gcloud compute security-policies delete app-security-policy --quiet

echo "4. Deleting Cloud NAT and Router..."
gcloud compute routers nats delete app-nat --router=app-router --region=$REGION --quiet
gcloud compute routers delete app-router --region=$REGION --quiet

echo "5. Deleting Firewall Rules..."
gcloud compute firewall-rules delete allow-internal-peering allow-health-checks --quiet

echo "6. Deleting Subnets..."
gcloud compute networks subnets delete app-subnet --region=$REGION --quiet
gcloud compute networks subnets delete shared-subnet --region=$REGION --quiet

echo "7. Deleting Custom VPC Networks (This automatically removes the peering)..."
gcloud compute networks delete app-vpc shared-vpc --quiet

echo "==========================================="
echo " Cleanup 100% Complete! "
echo "==========================================="