import argparse
import base64
import io
import json
import time
import urllib.request
import zipfile
from pathlib import Path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("url")
    parser.add_argument("password_file", type=Path)
    parser.add_argument("--user", default="demo")
    args = parser.parse_args()
    base = args.url.rstrip("/")
    credentials = f"{args.user}:{args.password_file.read_text().strip()}"
    auth = "Basic " + base64.b64encode(credentials.encode()).decode()

    def request(path, payload=None):
        headers = {"Authorization": auth}
        if payload is not None:
            headers["Content-Type"] = "application/json"
            payload = json.dumps(payload).encode()
        with urllib.request.urlopen(
            urllib.request.Request(base + path, data=payload, headers=headers), timeout=15
        ) as response:
            return response.read()

    def graphql(query, variables):
        result = json.loads(request("/graphql", {"query": query, "variables": variables}))
        if result.get("errors"):
            raise RuntimeError(result["errors"])
        data, = result["data"].values()
        if not data["success"]:
            raise RuntimeError(data.get("message"))
        return data["template"]

    revision = json.loads(request("/version.json"))["revision"]
    print(f"Версия: {revision}", flush=True)
    name = f"stand-{time.strftime('%H%M%S', time.gmtime())}"
    template = graphql(
        "mutation($in:CreateTemplateInput!){createTemplate(input:$in){success message template{id status}}}",
        {"in": {
            "name": name,
            "endpoints": [{"protocol": "GRPC", "role": "SERVER"}],
            "database": {"type": "POSTGRESQL", "ddl": "CREATE TABLE widgets (id integer PRIMARY KEY);"},
            "docker": {"imageName": name},
        }},
    )
    template_id = template["id"]
    print(f"Шаблон: {name} ({template_id})", flush=True)
    print(template["status"], flush=True)

    deadline = time.monotonic() + 60
    while template["status"] not in {"COMPLETED", "FAILED"} and time.monotonic() < deadline:
        time.sleep(2)
        current = graphql(
            "query($id:ID!){getTemplate(id:$id){success message template{status zipUrl error}}}",
            {"id": template_id},
        )
        if current["status"] != template["status"]:
            print(current["status"], flush=True)
        template = current

    if template["status"] != "COMPLETED":
        raise RuntimeError(f"Генерация не завершилась: {template['status']}, {template.get('error')}")

    path = template["zipUrl"]
    if not path or not path.startswith("/archives/"):
        raise RuntimeError("Ожидалась ссылка на архив на том же домене")
    archive = request(path)
    with zipfile.ZipFile(io.BytesIO(archive)) as bundle:
        names = bundle.namelist()
        if bundle.testzip() is not None or not any(name.endswith("/go.mod") or name == "go.mod" for name in names):
            raise RuntimeError("ZIP повреждён или не содержит go.mod")
        print(f"ZIP скачан: {len(archive)} байт, {len(names)} записей")


if __name__ == "__main__":
    main()
