# helm-nginx
helm install nginx01 bitnami/nginx `
	--version=25.2.14 `
	--namespace nginx-demo `
	--values=deployment.yml

kubectl port-forward svc/nginx01 8080:80