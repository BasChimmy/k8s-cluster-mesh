I want this to be poc project about k8s cluster mesh solution

Scenario: is to

i want to create 2 different kubernetes clusters using minikube 
first cluster is for apps 

applications cluster (we will deploy 2 single applications in this cluster into 2 different namespaces)
- apps require database connection to mariadb database which is running in second cluster

ns: customer-apps-1
ns: customer-apps-2


second cluster is for database (using mariadb)

ns: database-customer-1
ns: database-customer-2


goal: The goal of this POC project is to demonstrate the ability to connect applications running in one Kubernetes cluster to a database running in another Kubernetes cluster using a mesh solution.

stack:  I want to POC with submariner

I need you to brainstorm the architecture and steps required to set up this POC project
