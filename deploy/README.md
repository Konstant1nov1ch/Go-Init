# Стенд Go-Init

На Mac нужны Lima, Terraform, kubectl, Flux CLI, Helm и htpasswd. Terraform поднимает две Ubuntu VM через Lima/VZ, ставит K3s и подключает worker. Kubeconfig лучше держать отдельно от существующего контекста.

```bash
export LIMA_HOME="$HOME/.lima"
terraform -chdir=terraform init
terraform -chdir=terraform apply

umask 077
limactl shell go-init-control sudo cat /etc/rancher/k3s/k3s.yaml \
  | sed 's@127.0.0.1:6443@127.0.0.1:16443@' > stand.kubeconfig
export KUBECONFIG="$PWD/stand.kubeconfig"
kubectl get nodes
bash deploy/bootstrap.sh /path/to/private/stand-credentials
```

`bootstrap.sh` создаёт секреты из отдельных локальных файлов. При повторном запуске нужно использовать ту же директорию. Пароль `demo` лежит в файле `demo`, пароль Grafana для пользователя `admin` — в файле `grafana`.

GitHub Actions на `main` проверяет Go-сервисы и собирает фронтенд. Четыре образа приложения для Linux ARM64 публикуются в GHCR с полным SHA коммита. После успешной сборки workflow обновляет ветку `stand`. Flux опрашивает её из кластера, применяет манифесты и ждёт готовности подов. Для первого запуска нужна хотя бы одна успешная сборка и доступ к образам в GHCR.

```bash
kubectl -n go-init get pod,pvc
flux get kustomizations -n go-init
kubectl -n go-init port-forward svc/go-init-frontend 18080:8080
```

Локальный адрес приложения — `http://127.0.0.1:18080`. Для внешней проверки можно направить HTTPS-туннель на этот порт. Nginx запрашивает пароль `demo`, принимает GraphQL по POST и проксирует скачивание подписанных ссылок MinIO.

```bash
python3 deploy/smoke.py http://127.0.0.1:18080 /path/to/private/stand-credentials/demo
kubectl -n monitoring port-forward svc/monitoring-grafana 13000:80
```

В Grafana открыть [Go-Init / стенд](http://127.0.0.1:13000/d/go-init-stand). Prometheus хранит данные три дня. Prometheus проверяет доступность реплик и заполнение диска. Сработавшие алерты видны в Alertmanager.
